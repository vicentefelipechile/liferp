-- =========================================================================================================
-- LifeRP / server/storage.lua
-- SQLite persistence, schema migrations, transactions and safe SQL helpers. All game data lives behind this module.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Storage = LifeRP.Core.Extend("storage")
local Shared = Storage.Shared

Storage.Protected(true)

local Service = {}
local migrations = {}

local PRUNE_AGE_SECONDS = 30 * 86400

local ready = false
local schemaVersion = 0
local depth = 0
local lastError = ""
local idCounter = 0

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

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

local function execStatement(query)
    rawQuery(query)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function Service.Ready()
    return ready
end

function Service.SchemaVersion()
    return schemaVersion
end

function Service.Now()
    return os.time()
end

function Service.JsonEncode(value)
    local ok, json = pcall(util.TableToJSON, value)
    if not ok or type(json) ~= "string" then throw("json_encode_failed", "Could not encode JSON.") end
    return json
end

function Service.JsonDecode(value, fallback)
    if type(value) ~= "string" or value == "" then return fallback end
    local ok, decoded = pcall(util.JSONToTable, value)
    if not ok or type(decoded) ~= "table" then return fallback end
    return decoded
end

function Service.Escape(value)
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
        return Service.Escape(Service.JsonEncode(value))
    end
    throw("invalid_value", "Unsupported SQL value type: " .. kind)
end

function Service.GenerateId(prefix)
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

function Service.Query(query)
    if not ready then throw("storage_unavailable", "Database is not ready.") end
    return rawQuery(query)
end

function Service.Execute(query)
    return Service.Query(query)
end

function Service.Row(query)
    local rows = Service.Query(query)
    return rows[1] or nil
end

function Service.Scalar(query)
    local row = Service.Row(query)
    if not row then return nil end
    local keys = {}
    for key in pairs(row) do keys[#keys + 1] = key end
    if #keys == 0 then return nil end
    table.sort(keys)
    return row[keys[1]]
end

function Service.Transaction(fn)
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

migrations[2] = function()
    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_weapon_tweaks (
            weapon_class TEXT PRIMARY KEY,
            damage_mult REAL NOT NULL DEFAULT 1,
            fire_rate_mult REAL NOT NULL DEFAULT 1,
            spread_mult REAL NOT NULL DEFAULT 1,
            recoil_mult REAL NOT NULL DEFAULT 1,
            clip_mult REAL NOT NULL DEFAULT 1,
            reload_mult REAL NOT NULL DEFAULT 1,
            automatic INTEGER NOT NULL DEFAULT -1,
            base_json TEXT NOT NULL DEFAULT '{}',
            updated_by TEXT NOT NULL DEFAULT '',
            updated_at INTEGER NOT NULL DEFAULT 0
        )
    ]])

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_weapon_usage_hourly (
            bucket TEXT NOT NULL,
            weapon_class TEXT NOT NULL,
            equip_seconds REAL NOT NULL DEFAULT 0,
            shots INTEGER NOT NULL DEFAULT 0,
            hits INTEGER NOT NULL DEFAULT 0,
            damage_players REAL NOT NULL DEFAULT 0,
            damage_world REAL NOT NULL DEFAULT 0,
            kills INTEGER NOT NULL DEFAULT 0,
            deaths INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY(bucket, weapon_class)
        )
    ]])
    execStatement("CREATE INDEX IF NOT EXISTS liferp_weapon_usage_class ON liferp_weapon_usage_hourly(weapon_class)")
end

migrations[3] = function()
    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_credit_accounts (
            steamid TEXT PRIMARY KEY,
            balance INTEGER NOT NULL DEFAULT 0 CHECK(balance >= 0),
            last_daily TEXT NOT NULL DEFAULT '',
            streak INTEGER NOT NULL DEFAULT 0 CHECK(streak >= 0),
            revision INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL
        )
    ]])

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_credit_ledger (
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
    execStatement("CREATE INDEX IF NOT EXISTS liferp_credit_ledger_ts ON liferp_credit_ledger(ts)")
    execStatement("CREATE INDEX IF NOT EXISTS liferp_credit_ledger_to ON liferp_credit_ledger(to_id)")

    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_credit_owned (
            steamid TEXT NOT NULL,
            entry_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            name TEXT NOT NULL,
            group_key TEXT NOT NULL DEFAULT '',
            quantity INTEGER NOT NULL CHECK(quantity > 0),
            equipped INTEGER NOT NULL DEFAULT 0 CHECK(equipped IN (0, 1)),
            appearance TEXT NOT NULL DEFAULT '{}',
            revision INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY(steamid, entry_id)
        )
    ]])
    execStatement("CREATE INDEX IF NOT EXISTS liferp_credit_owned_steam ON liferp_credit_owned(steamid)")
    execStatement("CREATE INDEX IF NOT EXISTS liferp_credit_owned_group ON liferp_credit_owned(steamid, group_key)")
end

migrations[4] = function()
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN secondary_damage_mult REAL NOT NULL DEFAULT 1")
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN force_mult REAL NOT NULL DEFAULT 1")
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN pellets_mult REAL NOT NULL DEFAULT 1")
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN range_mult REAL NOT NULL DEFAULT 1")
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN special_mult REAL NOT NULL DEFAULT 1")
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN cso_damage_mult REAL NOT NULL DEFAULT 1")
end

migrations[5] = function()
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN ammo TEXT NOT NULL DEFAULT ''")
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN secondary_ammo TEXT NOT NULL DEFAULT ''")
end

migrations[7] = function()
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN blast_damage_mult REAL NOT NULL DEFAULT 1")
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN blast_radius_mult REAL NOT NULL DEFAULT 1")
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN cso_secondary_mult REAL NOT NULL DEFAULT 1")
    execStatement("ALTER TABLE liferp_weapon_tweaks ADD COLUMN special_cost_mult REAL NOT NULL DEFAULT 1")
end

migrations[6] = function()
    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_wanted (
            character_id TEXT PRIMARY KEY,
            reason TEXT NOT NULL DEFAULT '',
            actor_steamid TEXT NOT NULL DEFAULT '',
            started_at INTEGER NOT NULL DEFAULT 0,
            expires_at INTEGER NOT NULL DEFAULT 0
        )
    ]])
    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_warrants (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            target_character_id TEXT NOT NULL,
            reason TEXT NOT NULL DEFAULT '',
            issuer_steamid TEXT NOT NULL DEFAULT '',
            issuer_character_id TEXT NOT NULL DEFAULT '',
            issued_at INTEGER NOT NULL DEFAULT 0,
            expires_at INTEGER NOT NULL DEFAULT 0,
            served INTEGER NOT NULL DEFAULT 0
        )
    ]])
    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_job_bans (
            character_id TEXT NOT NULL,
            job_id TEXT NOT NULL,
            until INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY(character_id, job_id)
        )
    ]])
end

migrations[9] = function()
    execStatement([[
        CREATE TABLE IF NOT EXISTS liferp_doors (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            map TEXT NOT NULL,
            entity_key TEXT NOT NULL,
            owner_steamid TEXT NOT NULL,
            owner_character_id TEXT NOT NULL,
            price INTEGER NOT NULL CHECK(price >= 0),
            locked INTEGER NOT NULL DEFAULT 1,
            purchased_at INTEGER NOT NULL,
            UNIQUE(map, entity_key)
        )
    ]])
    execStatement("CREATE INDEX IF NOT EXISTS liferp_doors_owner ON liferp_doors(owner_steamid)")
    execStatement("DROP TABLE IF EXISTS liferp_properties")
    execStatement("DELETE FROM liferp_items WHERE definition_id = 'portable_radio'")
    for _, pattern in ipairs({
        "dimensions:definitions", "radio_state", "radio_ads", "radio_world:%",
        "buyers:%", "economy_first_income", "restricted_goods", "clandestine_points:%",
        "clandestine_sales", "spatial_zones:%", "spatial_zones_draft:%",
    }) do
        execStatement("DELETE FROM liferp_meta WHERE key LIKE " .. Service.Escape(pattern))
    end
end

migrations[10] = function()
    execStatement("DELETE FROM liferp_meta WHERE key LIKE " .. Service.Escape("collection_nodes:%"))
end

migrations[11] = function()
    execStatement("ALTER TABLE liferp_doors ADD COLUMN title TEXT NOT NULL DEFAULT ''")
    execStatement("ALTER TABLE liferp_doors ADD COLUMN access TEXT NOT NULL DEFAULT '[]'")
end

-- Job is session-only state (AGENTS.md §6.2.3): characters carry no stored job.
migrations[8] = function()
    execStatement([[
        CREATE TABLE liferp_characters_new (
            id TEXT PRIMARY KEY,
            steamid TEXT NOT NULL,
            name TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            last_seen INTEGER NOT NULL DEFAULT 0,
            revision INTEGER NOT NULL DEFAULT 0,
            UNIQUE(steamid, name)
        )
    ]])
    execStatement("INSERT INTO liferp_characters_new(id, steamid, name, created_at, last_seen, revision) "
        .. "SELECT id, steamid, name, created_at, last_seen, revision FROM liferp_characters")
    execStatement("DROP TABLE liferp_characters")
    execStatement("ALTER TABLE liferp_characters_new RENAME TO liferp_characters")
    execStatement("CREATE INDEX IF NOT EXISTS liferp_characters_steamid ON liferp_characters(steamid)")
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
        Service.Transaction(function()
            migration()
            rawQuery("INSERT INTO liferp_schema(version, applied_at) VALUES(" .. version .. "," .. os.time() .. ")")
        end)
        schemaVersion = version
    end
end

local function prune()
    local cutoff = os.time() - PRUNE_AGE_SECONDS
    local ok = pcall(function()
        Service.Query("DELETE FROM liferp_requests WHERE created_at < " .. cutoff)
        Service.Query("DELETE FROM liferp_operations WHERE status <> "
            .. Service.Escape(Enums.OperationStatus.PENDING) .. " AND updated_at < " .. cutoff)
    end)
    if not ok then
        Core.Diagnostics.Report("Storage", "prune_failed", "Could not prune old requests and operations.")
    end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Storage.RawApi("Ready")
Storage.Api("Ready", Service.Ready)
Storage.RawApi("SchemaVersion")
Storage.Api("SchemaVersion", Service.SchemaVersion)
Storage.RawApi("Now")
Storage.Api("Now", Service.Now)
Storage.RawApi("Escape")
Storage.Api("Escape", Service.Escape)
Storage.RawApi("JsonEncode")
Storage.Api("JsonEncode", Service.JsonEncode)
Storage.RawApi("JsonDecode")
Storage.Api("JsonDecode", Service.JsonDecode)
Storage.RawApi("GenerateId")
Storage.Api("GenerateId", Service.GenerateId)
Storage.Api("Query", Service.Query)
Storage.Api("Execute", Service.Execute)
Storage.Api("Row", Service.Row)
Storage.Api("Scalar", Service.Scalar)
Storage.Api("Transaction", Service.Transaction)

Storage.Init(function(ctx)
    if not sql or type(sql.Query) ~= "function" then
        error("SQL library unavailable", 0)
    end
    ctx.SetService(Service)
end)

Storage.Stop(function()
    ready = false
end)

Storage.Health(function()
    return {
        ready = ready,
        schemaVersion = schemaVersion,
        lastError = lastError,
    }
end)

Storage.Start(function()
    if ready then return end
    migrate()
    ready = true
    -- Legacy test-probe keys left in liferp_meta by old tooling (AGENTS.md §6.2).
    Service.Query("DELETE FROM liferp_meta WHERE key IN ('probe_bodygroups', 'probe_stage')")
    prune()
    Core.Log("Storage", "Database ready. Schema version %d.", schemaVersion)
end)
