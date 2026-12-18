-- =========================================================================================================
-- LifeRP / server/storage.lua
-- SQLite persistence, schema migrations, transactions and safe SQL helpers.
-- All game data lives behind this module. No client ever receives raw SQL.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

local Storage = {}
local ready = false
local schemaVersion = 0
local depth = 0
local lastError = ""
local idCounter = 0

local function throw(code, message)
    error(U.Thrown(code, message), 0)
end

local function dbError()
    local message = "SQLite query failed"
    local ok, err = pcall(sql.LastError)
    if ok and type(err) == "string" and err ~= "" then message = err end
    lastError = message
    return U.Thrown("database_error", message)
end

local function rawQuery(query)
    local ok, result = pcall(sql.Query, query)
    if not ok then
        lastError = tostring(result)
        throw("database_error", lastError)
    end
    -- GMod returns false on failure and nil on successful statements without rows.
    if result == false then error(dbError(), 0) end
    lastError = ""
    return result or {}
end

local function rollback()
    local previousError = lastError
    local ok = pcall(rawQuery, "ROLLBACK")
    if not ok then
        ready = false
        Core.Diagnostics.Report("Storage", "rollback_failed", "SQLite rollback failed; restart required.")
    else
        -- rawQuery clears lastError on success; keep the failure that caused the rollback.
        lastError = previousError
    end
end

function Storage.Ready()
    return ready
end

function Storage.SchemaVersion()
    return schemaVersion
end

function Storage.Now()
    return os.time()
end

function Storage.Escape(value)
    local kind = type(value)
    if value == nil then return "NULL" end
    if kind == "boolean" then return value and "1" or "0" end
    if kind == "number" then
        if not U.IsFiniteNumber(value) then throw("invalid_value", "SQL numbers must be finite.") end
        if value == math.floor(value) then return string.format("%d", value) end
        return string.format("%.6f", value)
    end
    if kind == "string" then
        local ok, escaped = pcall(sql.SQLStr, value)
        if not ok or type(escaped) ~= "string" then throw("invalid_value", "Could not escape SQL string.") end
        return escaped
    end
    if kind == "table" then
        return Storage.Escape(Storage.JsonEncode(value))
    end
    throw("invalid_value", "Unsupported SQL value type: " .. kind)
end

function Storage.JsonEncode(value)
    local ok, json = pcall(util.TableToJSON, value)
    if not ok or type(json) ~= "string" then throw("json_encode_failed", "Could not encode JSON.") end
    return json
end

function Storage.JsonDecode(value, fallback)
    if type(value) ~= "string" or value == "" then return fallback end
    local ok, decoded = pcall(util.JSONToTable, value)
    if not ok or type(decoded) ~= "table" then return fallback end
    return decoded
end

function Storage.GenerateId(prefix)
    idCounter = idCounter + 1
    local entropy = table.concat({
        tostring(prefix or "id"),
        tostring(os.time()),
        tostring(math.floor((SysTime and SysTime() or 0) * 1000000)),
        tostring(idCounter),
        tostring(math.random(1, 2147483646)),
    }, "|")

    local ok, hash = pcall(util.SHA1, entropy)
    if not ok or type(hash) ~= "string" then
        hash = string.format("%08x%08x%08x", os.time(), idCounter, math.random(1, 2147483646))
    end
    return string.format("%s_%s", tostring(prefix or "id"), hash:sub(1, 32))
end

function Storage.Query(query)
    if not ready then throw("storage_unavailable", "Database is not ready.") end
    return rawQuery(query)
end

function Storage.Execute(query)
    return Storage.Query(query)
end

function Storage.Row(query)
    local rows = Storage.Query(query)
    return rows[1] or nil
end

function Storage.Scalar(query)
    local row = Storage.Row(query)
    if not row then return nil end
    local keys = {}
    for key in pairs(row) do keys[#keys + 1] = key end
    if #keys == 0 then return nil end
    table.sort(keys)
    return row[keys[1]]
end

function Storage.Transaction(fn)
    if type(fn) ~= "function" then throw("invalid_transaction", "Transaction requires a function.") end
    if depth > 0 then return fn() end

    -- sql.Begin/Commit discard sql.Query's failure result on GMod.
    rawQuery("BEGIN IMMEDIATE")
    depth = 1
    local ok, result = pcall(fn)
    if not ok then
        rollback()
        depth = 0
        error(result, 0)
    end

    local commitOk, commitError = pcall(rawQuery, "COMMIT")
    depth = 0
    if not commitOk then
        rollback()
        error(commitError, 0)
    end
    return result
end

local function execStatement(query)
    rawQuery(query)
end

local migrations = {}

migrations[1] = function()
    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_schema (
            version INTEGER PRIMARY KEY,
            applied_at INTEGER NOT NULL
        )
    ]])

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        )
    ]])

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_characters (
            id TEXT PRIMARY KEY,
            steamid TEXT NOT NULL,
            name TEXT NOT NULL,
            job_id TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            last_seen INTEGER NOT NULL DEFAULT 0,
            revision INTEGER NOT NULL DEFAULT 0,
            UNIQUE(steamid, name)
        )
    ]])
    execStatement("CREATE INDEX IF NOT EXISTS liferp_characters_steamid ON liferp_characters(steamid)")

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_accounts (
            character_id TEXT PRIMARY KEY,
            balance INTEGER NOT NULL DEFAULT 0 CHECK(balance >= 0),
            revision INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL
        )
    ]])

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_containers (
            id TEXT PRIMARY KEY,
            character_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            cols INTEGER NOT NULL CHECK(cols > 0),
            rows INTEGER NOT NULL CHECK(rows > 0),
            revision INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL,
            UNIQUE(character_id, kind)
        )
    ]])

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_items (
            id TEXT PRIMARY KEY,
            character_id TEXT NOT NULL,
            definition_id TEXT NOT NULL,
            quantity INTEGER NOT NULL CHECK(quantity > 0),
            location TEXT NOT NULL,
            container_id TEXT,
            grid_x INTEGER,
            grid_y INTEGER,
            grid_w INTEGER,
            grid_h INTEGER,
            rotated INTEGER NOT NULL DEFAULT 0,
            slot TEXT,
            world_x REAL,
            world_y REAL,
            world_z REAL,
            world_ang REAL,
            world_map TEXT,
            world_entity INTEGER,
            op_id TEXT,
            revision INTEGER NOT NULL DEFAULT 0,
            metadata TEXT NOT NULL DEFAULT '{}',
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
        )
    ]])
    execStatement("CREATE INDEX IF NOT EXISTS liferp_items_character ON liferp_items(character_id)")
    execStatement("CREATE INDEX IF NOT EXISTS liferp_items_container ON liferp_items(container_id)")
    execStatement("CREATE INDEX IF NOT EXISTS liferp_items_location ON liferp_items(location)")
    execStatement("CREATE INDEX IF NOT EXISTS liferp_items_world_map ON liferp_items(world_map)")
    execStatement("CREATE INDEX IF NOT EXISTS liferp_items_op ON liferp_items(op_id)")
    execStatement("CREATE UNIQUE INDEX IF NOT EXISTS liferp_items_grid_unique ON liferp_items(container_id, grid_x, grid_y)")
    execStatement("CREATE UNIQUE INDEX IF NOT EXISTS liferp_items_slot_unique ON liferp_items(container_id, slot)")

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_requests (
            id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            actor TEXT,
            character_id TEXT,
            result TEXT NOT NULL,
            created_at INTEGER NOT NULL
        )
    ]])
    execStatement("CREATE INDEX IF NOT EXISTS liferp_requests_created ON liferp_requests(created_at)")

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_operations (
            id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            character_id TEXT NOT NULL,
            payload TEXT NOT NULL,
            status TEXT NOT NULL,
            error TEXT,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
        )
    ]])
    execStatement("CREATE INDEX IF NOT EXISTS liferp_operations_status ON liferp_operations(status)")

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_config_revisions (
            revision INTEGER PRIMARY KEY AUTOINCREMENT,
            status TEXT NOT NULL,
            author TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            base_revision INTEGER,
            payload TEXT NOT NULL,
            checksum TEXT,
            note TEXT
        )
    ]])

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_config_drafts (
            id TEXT PRIMARY KEY,
            author TEXT NOT NULL,
            base_revision INTEGER NOT NULL,
            payload TEXT NOT NULL,
            updated_at INTEGER NOT NULL
        )
    ]])

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_audit (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ts INTEGER NOT NULL,
            actor TEXT NOT NULL,
            action TEXT NOT NULL,
            target TEXT,
            details TEXT NOT NULL DEFAULT '{}'
        )
    ]])
    execStatement("CREATE INDEX IF NOT EXISTS liferp_audit_ts ON liferp_audit(ts)")

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_ledger (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ts INTEGER NOT NULL,
            actor TEXT,
            from_id TEXT,
            to_id TEXT,
            amount INTEGER NOT NULL CHECK(amount >= 0),
            reason TEXT NOT NULL,
            request_id TEXT UNIQUE
        )
    ]])
    execStatement("CREATE INDEX IF NOT EXISTS liferp_ledger_ts ON liferp_ledger(ts)")
    execStatement("CREATE INDEX IF NOT EXISTS liferp_ledger_from ON liferp_ledger(from_id)")
    execStatement("CREATE INDEX IF NOT EXISTS liferp_ledger_to ON liferp_ledger(to_id)")

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_properties (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            map TEXT NOT NULL,
            entity_key TEXT NOT NULL,
            owner_steamid TEXT NOT NULL,
            owner_character_id TEXT NOT NULL,
            price INTEGER NOT NULL CHECK(price >= 0),
            access TEXT NOT NULL DEFAULT '[]',
            locked INTEGER NOT NULL DEFAULT 1,
            purchased_at INTEGER NOT NULL,
            UNIQUE(map, entity_key)
        )
    ]])
    execStatement("CREATE INDEX IF NOT EXISTS liferp_properties_owner ON liferp_properties(owner_steamid)")

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_police (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            character_id TEXT NOT NULL,
            reason TEXT NOT NULL,
            actor_steamid TEXT NOT NULL,
            actor_character_id TEXT NOT NULL,
            started_at INTEGER NOT NULL,
            expires_at INTEGER NOT NULL,
            status TEXT NOT NULL,
            released_at INTEGER,
            release_actor TEXT
        )
    ]])
    execStatement("CREATE INDEX IF NOT EXISTS liferp_police_character ON liferp_police(character_id, status)")
    execStatement("CREATE INDEX IF NOT EXISTS liferp_police_expires ON liferp_police(status, expires_at)")
end

local function ensureSchemaTable()
    rawQuery([[
        CREATE TABLE IF NOT EXISTS liferp_schema (
            version INTEGER PRIMARY KEY,
            applied_at INTEGER NOT NULL
        )
    ]])
end

local function currentVersion()
    local rows = rawQuery("SELECT version FROM liferp_schema ORDER BY version")
    for index, row in ipairs(rows) do
        if tonumber(row.version) ~= index then
            throw("invalid_schema_history", "Schema history is not sequential; restart with a compatible backup.")
        end
    end
    return #rows
end

local function migrate()
    ensureSchemaTable()
    schemaVersion = currentVersion()
    local target = 0
    for version in pairs(migrations) do
        if version > target then target = version end
    end

    if schemaVersion > target then
        throw("unsupported_schema", "Database schema is newer than this LifeRP version; downgrades are blocked.")
    end

    for version = schemaVersion + 1, target do
        local migration = migrations[version]
        if not migration then
            throw("database_error", "Missing migration " .. version)
        end
        Storage.Transaction(function()
            migration()
            rawQuery("INSERT INTO liferp_schema(version, applied_at) VALUES(" .. version .. "," .. os.time() .. ")")
        end)
        schemaVersion = version
    end
end

local function prune()
    local cutoff = os.time() - (30 * 86400)
    local ok = pcall(function()
        Storage.Query("DELETE FROM liferp_requests WHERE created_at < " .. cutoff)
        Storage.Query("DELETE FROM liferp_operations WHERE status <> "
            .. Storage.Escape(Enums.OperationStatus.PENDING) .. " AND updated_at < " .. cutoff)
    end)
    if not ok then
        Core.Diagnostics.Report("Storage", "prune_failed", "Could not prune old requests and operations.")
    end
end

LifeRP.Core.Module("Storage", {
    version = "0.1.0",
    realm = Enums.Realm.SERVER,
    protected = true,
    api = {
        "Ready", "SchemaVersion", "Now", "Escape", "JsonEncode", "JsonDecode",
        "GenerateId", "Query", "Execute", "Row", "Scalar", "Transaction",
    },
    rawApi = { "Ready", "SchemaVersion", "Now", "Escape", "JsonEncode", "JsonDecode", "GenerateId" },
    description = "SQLite persistence, schema and transactions.",

    init = function(ctx)
        if not sql or type(sql.Query) ~= "function" then
            error("SQL library unavailable")
        end
        for _, name in ipairs({
            "Ready", "SchemaVersion", "Now", "Escape", "JsonEncode", "JsonDecode",
            "GenerateId", "Query", "Execute", "Row", "Scalar", "Transaction",
        }) do
            ctx.Api[name] = Storage[name]
        end
        ctx.SetService(Storage)
    end,

    start = function(ctx)
        if ready then return end
        migrate()
        ready = true
        prune()
        ctx.Log("Database ready. Schema version %d.", schemaVersion)
    end,

    stop = function()
        ready = false
    end,

    health = function()
        return {
            ready = ready,
            schemaVersion = schemaVersion,
            lastError = lastError,
        }
    end,
})
