-- =========================================================================================================
-- LifeRP / server/config.lua
-- Config category root: live payload state, validation, revision bootstrap and change notification.
-- Children (config.drafts, config.history) implement the admin draft flow and revision history via their own handles.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Schema = LifeRP.ConfigSchema
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Config = LifeRP.Core.Extend("config")
local Shared = Config.Shared

Config.Requires("Storage")
Config.Protected(true)

Shared.state = Shared.state or {
    payload = Schema.Defaults(),
    publicPayload = Schema.SanitizePublic(Schema.Defaults()),
    activeRevision = 0,
    loaded = false,
}
Shared.listeners = Shared.listeners or {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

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
    local json = Shared.Storage.JsonEncode(payload)
    local ok, hash = pcall(util.SHA1, json)
    if not ok or type(hash) ~= "string" then return nil end
    return hash
end

local function hasWeapon(class)
    if type(class) ~= "string" or class == "" then return true end
    return U.HasWeaponClass(class)
end

local function hasModel(model)
    if type(model) ~= "string" or model == "" then return true end
    local ok, valid = pcall(util.IsValidModel, model)
    return ok and valid == true
end

local function hasMaterial(path)
    if type(path) ~= "string" or path == "" then return true end
    return file.Exists("materials/" .. path, "GAME") or file.Exists("materials/" .. path .. ".vmt", "GAME")
end

local function hasSound(path)
    if type(path) ~= "string" or path == "" then return true end
    return file.Exists("sound/" .. path, "GAME")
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

-- Wraps a handler with an async CAMI privilege gate; shared by the config child actions.
local function action(definition)
    return function(ply, data)
        return function(done)
            A.Check(ply, definition.privilege, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", definition.denied or "You are not allowed to perform this action."))
                    return
                end
                local function run()
                    return definition.handler and definition.handler(ply, data) or definition.build(ply, data)
                end
                local ok, result, captured = Core.Diagnostics.Capture(run)
                if not ok then
                    if U.IsThrown(captured.error) then
                        done(U.FromThrown(captured.error))
                    else
                        Core.Diagnostics.ReportCaptured("Config", "action_failed", captured,
                            "configuration admin action (privilege " .. tostring(definition.privilege) .. ") raised: "
                                .. Core.Diagnostics.ErrorText(captured.error), {
                                actor = tostring(ply:SteamID64() or ply:EntIndex()),
                                privilege = definition.privilege,
                                expected = "configuration handler/build returns a result table",
                                found = Core.Diagnostics.ErrorText(captured.error),
                                error = captured.error,
                            })
                        done(U.Err("internal_error", "The configuration action failed on the server."))
                    end
                    return
                end
                done(result)
            end)
        end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function validatePayload(payload, checkResources)
    local schemaResult = Schema.Validate(payload, {
        hasWeapon = checkResources and hasWeapon or nil,
        hasModel = checkResources and hasModel or nil,
        hasMaterial = checkResources and hasMaterial or nil,
        hasSound = checkResources and hasSound or nil,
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
            if record.status ~= Enums.ModuleStatus.RUNNING then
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
    return copy(Shared.state.publicPayload)
end

local function get(key)
    local value = U.GetPath(Shared.state.payload, key)
    if value == nil then value = U.GetPath(Schema.Defaults(), key) end
    if value == nil and Core.Diagnostics then
        Core.Diagnostics.Report("Config", "unknown_key",
            "Config.Get(" .. tostring(key) .. ") returned nil: key is missing from the payload and from schema defaults", {
                key = key,
                location = { source = "config:" .. tostring(key), line = 0 },
                expected = "every Config.Get key exists in schema entries with a value in Defaults()",
                found = "nil",
                help = "add the key to shared/schema/entries.lua and shared/schema/defaults.lua, or fix the caller",
            })
    end
    if type(value) == "table" then return copy(value) end
    return value
end

local function getAll()
    return copy(Shared.state.payload)
end

local function getPublic()
    return currentPublic()
end

local function getRevision()
    return Shared.state.activeRevision
end

local function validate(payload)
    return U.Try(function()
        local normalized, warnings = validatePayload(payload, true)
        return U.Ok({ payload = normalized, warnings = warnings })
    end)
end

local function notifyListeners(payload, previous)
    local failures = {}
    for owner, listener in pairs(Shared.listeners) do
        local ok, _, captured = Core.Diagnostics.Capture(listener, copy(payload), copy(previous))
        if not ok then
            Core.Diagnostics.ReportCaptured("Config", "listener_failed", captured,
                "config listener " .. tostring(owner) .. " raised: " .. Core.Diagnostics.ErrorText(captured.error), {
                    owner = owner,
                    expected = "config listeners apply the new payload without raising",
                    found = Core.Diagnostics.ErrorText(captured.error),
                    error = captured.error,
                })
            failures[#failures + 1] = owner .. ": " .. Core.Diagnostics.ErrorText(captured.error)
        end
    end
    return failures
end

local function setLive(payload, revision)
    Shared.state.payload = copy(payload)
    Shared.state.publicPayload = Schema.SanitizePublic(payload)
    if revision then Shared.state.activeRevision = revision end
    Shared.state.loaded = true
end

local function broadcast()
    if not SERVER then return end
    Core.PushAll("config.sync", {
        revision = Shared.state.activeRevision,
        payload = currentPublic(),
    })
end

local function onChange(ownerId, fn)
    if type(ownerId) ~= "string" then return false, "invalid_listener" end
    if fn == nil then
        Shared.listeners[ownerId] = nil
        return true
    end
    if type(fn) ~= "function" then return false, "invalid_listener" end
    Shared.listeners[ownerId] = fn
    return true
end

local function sync(ply)
    if not IsValid(ply) then return false end
    return Core.Push(ply, "config.sync", {
        revision = Shared.state.activeRevision,
        payload = currentPublic(),
    })
end

local function readMeta(key)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(key))
    return row and row.value or nil
end

local function writeMeta(key, value)
    Shared.Storage.Query(string.format(
        "INSERT OR REPLACE INTO liferp_meta(key, value) VALUES(%s, %s)",
        Shared.Storage.Escape(key), Shared.Storage.Escape(value)
    ))
end

local function insertRevision(status, author, baseRevision, payload, note)
    local json = Shared.Storage.JsonEncode(payload)
    return tonumber(Shared.Storage.Transaction(function()
        Shared.Storage.Query(string.format(
            "INSERT INTO liferp_config_revisions(status, author, created_at, base_revision, payload, checksum, note) "
                .. "VALUES(%s, %s, %d, %d, %s, %s, %s)",
            Shared.Storage.Escape(status), Shared.Storage.Escape(author), now(), tonumber(baseRevision) or 0,
            Shared.Storage.Escape(json), Shared.Storage.Escape(checksum(payload)), Shared.Storage.Escape(note or "")
        ))
        return Shared.Storage.Scalar("SELECT last_insert_rowid() AS id")
    end))
end

local function setRevisionStatus(revision, status)
    Shared.Storage.Query("UPDATE liferp_config_revisions SET status = " .. Shared.Storage.Escape(status)
        .. " WHERE revision = " .. tonumber(revision))
end

local function loadFromRevision(row)
    local payload = Shared.Storage.JsonDecode(row.payload, nil)
    if type(payload) ~= "table" then return nil, "invalid_json" end
    local schemaResult = Schema.Validate(payload, {})
    if not schemaResult.ok then return nil, "invalid_schema" end
    return schemaResult.payload
end

local function seedDefaults()
    local payload = Schema.Normalize(Schema.Defaults())
    local revision = insertRevision(Enums.ConfigRevisionStatus.ACTIVE, "system", 0, payload, "Initial defaults")
    Shared.Storage.Transaction(function()
        Shared.Storage.Query("UPDATE liferp_config_revisions SET status = " .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.SUPERSEDED) .. " WHERE status = " .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.ACTIVE) .. " AND revision <> " .. tonumber(revision))
        writeMeta("config.active_revision", tostring(revision))
        writeMeta("config.schema_version", tostring(Schema.version))
    end)
    setLive(payload, revision)
    Core.Log("Config", "Seeded default configuration revision %d.", revision)
end

local function bootstrap()
    Shared.Storage.Query("UPDATE liferp_config_revisions SET status = " .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.ORPHANED) .. " WHERE status = " .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.PENDING))

    local stored = tonumber(readMeta("config.active_revision"))
    if stored then
        local row = Shared.Storage.Row("SELECT revision, status, payload FROM liferp_config_revisions WHERE revision = " .. stored)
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

    local candidates = Shared.Storage.Query(
        "SELECT revision, status, payload FROM liferp_config_revisions WHERE status IN ("
            .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.ACTIVE) .. ", "
            .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.SUPERSEDED) .. ") ORDER BY revision DESC")
    for _, row in ipairs(candidates) do
        local payload = loadFromRevision(row)
        if payload then
            local revision = tonumber(row.revision)
            Shared.Storage.Transaction(function()
                Shared.Storage.Query("UPDATE liferp_config_revisions SET status = " .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.INVALID) .. " WHERE status = " .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.ACTIVE) .. " AND revision <> " .. revision)
                Shared.Storage.Query("UPDATE liferp_config_revisions SET status = " .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.ACTIVE) .. " WHERE revision = " .. revision)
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
    local row = Shared.Storage.Row("SELECT id, author, base_revision, payload, updated_at FROM liferp_config_drafts WHERE author = "
        .. Shared.Storage.Escape(author) .. " ORDER BY updated_at DESC LIMIT 1")
    if not row then return nil end
    local payload = Shared.Storage.JsonDecode(row.payload, nil)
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

-- Applies a validated payload as a new revision: pending row, listener notification with
-- rollback to the previous payload on rejection, then atomic activation. Publish and revert
-- differ only in note, audit details and messages, so the flow lives here once.
local function applyRevision(actor, normalized, note, auditAction, auditDetails, deleteDraftId, messages)
    local previousPayload = Shared.state.payload
    local previousRevision = Shared.state.activeRevision
    local author = actorId(actor)

    local revision = insertRevision(Enums.ConfigRevisionStatus.PENDING, author, Shared.state.activeRevision, normalized, note)
    if not revision then
        return nil, U.Err("database_error", messages.insert)
    end

    local failures = notifyListeners(normalized, previousPayload)
    if #failures > 0 then
        setRevisionStatus(revision, Enums.ConfigRevisionStatus.FAILED)
        notifyListeners(previousPayload, normalized)
        return nil, U.Err("apply_failed", messages.apply, failures)
    end

    setLive(normalized, revision)
    local commitOk, _, commitCaptured = Core.Diagnostics.Capture(function()
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("UPDATE liferp_config_revisions SET status = " .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.SUPERSEDED) .. " WHERE status = " .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.ACTIVE))
            Shared.Storage.Query("UPDATE liferp_config_revisions SET status = " .. Shared.Storage.Escape(Enums.ConfigRevisionStatus.ACTIVE) .. " WHERE revision = " .. revision)
            writeMeta("config.active_revision", tostring(revision))
            writeMeta("config.schema_version", tostring(Schema.version))
            if deleteDraftId then
                Shared.Storage.Query("DELETE FROM liferp_config_drafts WHERE id = " .. Shared.Storage.Escape(deleteDraftId))
            end
        end)
    end)

    if not commitOk then
        Core.Diagnostics.ReportCaptured("Config", "revision_commit_failed", commitCaptured,
            "config revision " .. tostring(revision) .. " commit raised: " .. Core.Diagnostics.ErrorText(commitCaptured.error), {
                revision = revision,
                expected = "revision transaction marks the new revision ACTIVE and supersedes the previous one",
                found = Core.Diagnostics.ErrorText(commitCaptured.error),
                error = commitCaptured.error,
            })
        setRevisionStatus(revision, Enums.ConfigRevisionStatus.FAILED)
        setLive(previousPayload, previousRevision)
        notifyListeners(previousPayload, normalized)
        return nil, U.Err("database_error", messages.commit)
    end

    broadcast()
    LifeRP.Admin.Audit(actor, auditAction, "revision:" .. tostring(revision), auditDetails)
    return revision
end

Shared.now = now
Shared.copy = copy
Shared.actorId = actorId
Shared.draftAuthor = draftAuthor
Shared.validatePayload = validatePayload
Shared.currentPublic = currentPublic
Shared.notifyListeners = notifyListeners
Shared.setLive = setLive
Shared.broadcast = broadcast
Shared.writeMeta = writeMeta
Shared.insertRevision = insertRevision
Shared.setRevisionStatus = setRevisionStatus
Shared.loadDraft = loadDraft
Shared.diff = diff
Shared.applyRevision = applyRevision
Shared.action = action
Shared.Get = get
Shared.GetAll = getAll
Shared.GetPublic = getPublic
Shared.GetRevision = getRevision
Shared.Validate = validate
Shared.OnChange = onChange
Shared.Sync = sync

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Config.RawApi("Get")
Config.Api("Get", get)
Config.RawApi("GetAll")
Config.Api("GetAll", getAll)
Config.RawApi("GetPublic")
Config.Api("GetPublic", getPublic)
Config.RawApi("GetRevision")
Config.Api("GetRevision", getRevision)
Config.Api("Validate", validate)
Config.RawApi("OnChange")
Config.Api("OnChange", onChange)
Config.RawApi("Sync")
Config.Api("Sync", sync)

Config.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Config.Health(function()
    return {
        revision = Shared.state.activeRevision,
        loaded = Shared.state.loaded,
        jobs = Shared.state.payload.jobs and #Shared.state.payload.jobs or 0,
        items = Shared.state.payload.items and #Shared.state.payload.items or 0,
        offers = Shared.state.payload.offers and #Shared.state.payload.offers or 0,
    }
end)

Config.Start(function()
    -- Unpublished drafts do not survive a restart (AGENTS.md §6.2); published
    -- revision history is permanent.
    local draftCount = tonumber(Shared.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_config_drafts")) or 0
    if draftCount > 0 then
        Shared.Storage.Query("DELETE FROM liferp_config_drafts")
        Core.Log("Config", "Discarded %d unpublished draft(s) on boot.", draftCount)
    end
    bootstrap()
    Core.Log("Config", "bootstrap revision=%s credit_shop.entries=%s jobs=%s credit_shop=%s",
        tostring(Shared.state.activeRevision),
        type(Shared.state.publicPayload.credit_shop and Shared.state.publicPayload.credit_shop.entries),
        type(Shared.state.publicPayload.jobs),
        type(Shared.state.publicPayload.credit_shop))

    Config.Hook("PlayerInitialSpawn", function(ply)
        Config.TimerSimple(1, function()
            if IsValid(ply) then sync(ply) end
        end)
    end)

    Config.Action("config.public", function(ply)
        return U.Ok({
            revision = Shared.state.activeRevision,
            payload = currentPublic(),
        })
    end, { rate = { max = 4, window = 10 } })
end)
