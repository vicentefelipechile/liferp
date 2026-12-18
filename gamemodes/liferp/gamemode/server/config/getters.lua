-- =========================================================================================================
-- LifeRP / server/config/getters.lua
-- Live payload accessors, domain validation wiring and revision bootstrap.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Schema = LifeRP.ConfigSchema
local Internal = LifeRP.Modules.Folder("config")

local Config = LifeRP.Modules.Table("config", "Config")
local Service = LifeRP.Modules.Table("config", "Service")
local state = LifeRP.Modules.Table("config", "state")
if state.payload == nil then
    state.payload = Schema.Defaults()
    state.publicPayload = Schema.SanitizePublic(Schema.Defaults())
    state.activeRevision = 0
    state.loaded = false
end
local listeners = LifeRP.Modules.Table("config", "listeners")

local function throw(code, message, fields)
    error(U.Thrown(code, message, fields), 0)
end

local function actorId(actor)
    if actor == Core.Console then return "console" end
    if IsValid(actor) then return tostring(actor:SteamID64()) end
    return "system"
end

local function now()
    return os.time()
end

local function copy(value) return U.Copy(value) end

local function checksum(payload)
    local json = Internal.Internal.Storage.JsonEncode(payload)
    local ok, hash = pcall(util.SHA1, json)
    if not ok or type(hash) ~= "string" then return nil end
    return hash
end

local function hasWeapon(class)
    if type(class) ~= "string" or class == "" then return true end
    return U.HasWeaponClass(class)
end

local function appendDomainErrors(errors, moduleId, result)
    if type(result) ~= "table" or result.ok ~= false then return end
    local errorInfo = result.error or {}
    if type(errorInfo.fields) == "table" then
        for _, field in ipairs(errorInfo.fields) do
            errors[#errors + 1] = {
                key = field.key or moduleId,
                message = field.message or errorInfo.message or "Invalid value.",
            }
        end
    else
        errors[#errors + 1] = { key = moduleId, message = errorInfo.message or "Domain validation failed." }
    end
end

local function validatePayload(payload, checkResources)
    local schemaResult = Schema.Validate(payload, {
        hasWeapon = checkResources and hasWeapon or nil,
    })
    if not schemaResult.ok then
        throw("invalid_config", "Configuration validation failed.", schemaResult.errors)
    end

    local normalized = schemaResult.payload
    local errors = {}

    local domains = {
        { "Jobs", "ValidateConfig" },
        { "Inventory", "ValidateConfig" },
        { "Economy", "ValidateConfig" },
    }
    for _, domain in ipairs(domains) do
        local record = Core.GetRecord(domain[1])
        if record then
            if record.status ~= "running" then
                errors[#errors + 1] = {
                    key = domain[1],
                    message = "Module " .. domain[1] .. " is not running; publication is blocked.",
                }
            else
                local ok, result = pcall(LifeRP[domain[1]][domain[2]], normalized)
                if not ok then
                    errors[#errors + 1] = { key = domain[1], message = tostring(result) }
                else
                    appendDomainErrors(errors, domain[1], result)
                end
            end
        end
    end

    if #errors > 0 then
        throw("invalid_config", "Configuration validation failed.", errors)
    end

    return normalized, schemaResult.warnings or {}
end

local function currentPublic()
    return copy(state.publicPayload)
end

function Config.Get(key)
    local value = U.GetPath(state.payload, key)
    if value == nil then value = U.GetPath(Schema.Defaults(), key) end
    if type(value) == "table" then return copy(value) end
    return value
end

function Config.GetAll()
    return copy(state.payload)
end

function Config.GetPublic()
    return currentPublic()
end

function Config.GetRevision()
    return state.activeRevision
end

function Config.Validate(payload)
    return U.Try(function()
        local normalized, warnings = validatePayload(payload, true)
        return U.Ok({ payload = normalized, warnings = warnings })
    end)
end

local function notifyListeners(payload, previous)
    local failures = {}
    for owner, listener in pairs(listeners) do
        local ok, err = pcall(listener, copy(payload), copy(previous))
        if not ok then failures[#failures + 1] = owner .. ": " .. tostring(err) end
    end
    return failures
end

local function setLive(payload, revision)
    state.payload = copy(payload)
    state.publicPayload = Schema.SanitizePublic(payload)
    if revision then state.activeRevision = revision end
    state.loaded = true
end

local function broadcast()
    if not SERVER then return end
    Core.PushAll("config.sync", {
        revision = state.activeRevision,
        payload = currentPublic(),
    })
end

Service.OnChange = function(ownerId, fn)
    if type(ownerId) ~= "string" then return false, "invalid_listener" end
    if fn == nil then
        listeners[ownerId] = nil
        return true
    end
    if type(fn) ~= "function" then return false, "invalid_listener" end
    listeners[ownerId] = fn
    return true
end

function Config.OnChange(ownerId, fn)
    return Service.OnChange(ownerId, fn)
end

local function readMeta(key)
    local row = Internal.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Internal.Storage.Escape(key))
    return row and row.value or nil
end

local function writeMeta(key, value)
    Internal.Storage.Query(string.format(
        "INSERT OR REPLACE INTO liferp_meta(key, value) VALUES(%s, %s)",
        Internal.Storage.Escape(key), Internal.Storage.Escape(value)
    ))
end

local function insertRevision(status, author, baseRevision, payload, note)
    local json = Internal.Storage.JsonEncode(payload)
    return tonumber(Internal.Storage.Transaction(function()
        Internal.Storage.Query(string.format(
            "INSERT INTO liferp_config_revisions(status, author, created_at, base_revision, payload, checksum, note) "
                .. "VALUES(%s, %s, %d, %d, %s, %s, %s)",
            Internal.Storage.Escape(status), Internal.Storage.Escape(author), now(), tonumber(baseRevision) or 0,
            Internal.Storage.Escape(json), Internal.Storage.Escape(checksum(payload)), Internal.Storage.Escape(note or "")
        ))
        return Internal.Storage.Scalar("SELECT last_insert_rowid() AS id")
    end))
end

local function setRevisionStatus(revision, status)
    Internal.Storage.Query("UPDATE liferp_config_revisions SET status = " .. Internal.Storage.Escape(status)
        .. " WHERE revision = " .. tonumber(revision))
end

local function seedDefaults()
    local payload = Schema.Normalize(Schema.Defaults())
    local revision = insertRevision("active", "system", 0, payload, "Initial defaults")
    Internal.Storage.Transaction(function()
        Internal.Storage.Query("UPDATE liferp_config_revisions SET status = 'superseded' WHERE status = 'active' AND revision <> " .. tonumber(revision))
        writeMeta("config.active_revision", tostring(revision))
        writeMeta("config.schema_version", tostring(Schema.version))
    end)
    setLive(payload, revision)
    Core.Log("Config", "Seeded default configuration revision %d.", revision)
end

local function loadFromRevision(row)
    local payload = Internal.Storage.JsonDecode(row.payload, nil)
    if type(payload) ~= "table" then return nil, "invalid_json" end
    local schemaResult = Schema.Validate(payload, {})
    if not schemaResult.ok then return nil, "invalid_schema" end
    return schemaResult.payload
end

local function bootstrap()
    Internal.Storage.Query("UPDATE liferp_config_revisions SET status = 'orphaned' WHERE status = 'pending'")

    local stored = tonumber(readMeta("config.active_revision"))
    if stored then
        local row = Internal.Storage.Row("SELECT revision, status, payload FROM liferp_config_revisions WHERE revision = " .. stored)
        if row then
            local payload, reason = loadFromRevision(row)
            if payload then
                setLive(payload, tonumber(row.revision))
                writeMeta("config.schema_version", tostring(Schema.version))
                return
            end
            Core.Diagnostics.Report("Config", "active_revision_invalid", "Active revision failed validation: " .. tostring(reason))
        end
    end

    local candidates = Internal.Storage.Query([[
        SELECT revision, status, payload FROM liferp_config_revisions
        WHERE status IN ('active', 'superseded')
        ORDER BY revision DESC
    ]])
    for _, row in ipairs(candidates) do
        local payload = loadFromRevision(row)
        if payload then
            local revision = tonumber(row.revision)
            Internal.Storage.Transaction(function()
                Internal.Storage.Query("UPDATE liferp_config_revisions SET status = 'invalid' WHERE status = 'active' AND revision <> " .. revision)
                Internal.Storage.Query("UPDATE liferp_config_revisions SET status = 'active' WHERE revision = " .. revision)
                writeMeta("config.active_revision", tostring(revision))
                writeMeta("config.schema_version", tostring(Schema.version))
            end)
            setLive(payload, revision)
            Core.Diagnostics.Report("Config", "active_revision_recovered", "Recovered configuration revision " .. revision)
            return
        end
    end

    seedDefaults()
end

local function draftAuthor(actor)
    return actorId(actor)
end

local function loadDraft(author)
    local row = Internal.Storage.Row("SELECT id, author, base_revision, payload, updated_at FROM liferp_config_drafts WHERE author = "
        .. Internal.Storage.Escape(author) .. " ORDER BY updated_at DESC LIMIT 1")
    if not row then return nil end
    local payload = Internal.Storage.JsonDecode(row.payload, nil)
    return {
        id = row.id,
        baseRevision = tonumber(row.base_revision) or 0,
        payload = payload,
        updatedAt = tonumber(row.updated_at) or 0,
    }
end

local function diff(previous, payload)
    return Schema.ChangedKeys(previous, payload)
end

LifeRP.Modules.Define("config", {
    validatePayload = validatePayload,
    now = now,
    copy = copy,
    currentPublic = currentPublic,
    notifyListeners = notifyListeners,
    setLive = setLive,
    broadcast = broadcast,
    writeMeta = writeMeta,
    insertRevision = insertRevision,
    setRevisionStatus = setRevisionStatus,
    bootstrap = bootstrap,
    draftAuthor = draftAuthor,
    loadDraft = loadDraft,
    diff = diff,
})

