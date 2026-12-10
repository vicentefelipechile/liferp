-- LifeRP / server/config.lua
-- Operational configuration: typed drafts, validation, publication, revisions.
-- Configuration values are data. Imported JSON is never executed.

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Schema = LifeRP.ConfigSchema
local A = LifeRP.Internal.Admin

local Config = {}
local Service = {}
local Storage

local state = {
    payload = Schema.Defaults(),
    publicPayload = Schema.SanitizePublic(Schema.Defaults()),
    activeRevision = 0,
    loaded = false,
}

local listeners = {}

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
    local json = Storage.JsonEncode(payload)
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
    local row = Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Storage.Escape(key))
    return row and row.value or nil
end

local function writeMeta(key, value)
    Storage.Query(string.format(
        "INSERT OR REPLACE INTO liferp_meta(key, value) VALUES(%s, %s)",
        Storage.Escape(key), Storage.Escape(value)
    ))
end

local function insertRevision(status, author, baseRevision, payload, note)
    local json = Storage.JsonEncode(payload)
    return tonumber(Storage.Transaction(function()
        Storage.Query(string.format(
            "INSERT INTO liferp_config_revisions(status, author, created_at, base_revision, payload, checksum, note) "
                .. "VALUES(%s, %s, %d, %d, %s, %s, %s)",
            Storage.Escape(status), Storage.Escape(author), now(), tonumber(baseRevision) or 0,
            Storage.Escape(json), Storage.Escape(checksum(payload)), Storage.Escape(note or "")
        ))
        return Storage.Scalar("SELECT last_insert_rowid() AS id")
    end))
end

local function setRevisionStatus(revision, status)
    Storage.Query("UPDATE liferp_config_revisions SET status = " .. Storage.Escape(status)
        .. " WHERE revision = " .. tonumber(revision))
end

local function seedDefaults()
    local payload = Schema.Normalize(Schema.Defaults())
    local revision = insertRevision("active", "system", 0, payload, "Initial defaults")
    Storage.Transaction(function()
        Storage.Query("UPDATE liferp_config_revisions SET status = 'superseded' WHERE status = 'active' AND revision <> " .. tonumber(revision))
        writeMeta("config.active_revision", tostring(revision))
        writeMeta("config.schema_version", tostring(Schema.version))
    end)
    setLive(payload, revision)
    Core.Log("Config", "Seeded default configuration revision %d.", revision)
end

local function loadFromRevision(row)
    local payload = Storage.JsonDecode(row.payload, nil)
    if type(payload) ~= "table" then return nil, "invalid_json" end
    local schemaResult = Schema.Validate(payload, {})
    if not schemaResult.ok then return nil, "invalid_schema" end
    return schemaResult.payload
end

local function bootstrap()
    Storage.Query("UPDATE liferp_config_revisions SET status = 'orphaned' WHERE status = 'pending'")

    local stored = tonumber(readMeta("config.active_revision"))
    if stored then
        local row = Storage.Row("SELECT revision, status, payload FROM liferp_config_revisions WHERE revision = " .. stored)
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

    local candidates = Storage.Query([[
        SELECT revision, status, payload FROM liferp_config_revisions
        WHERE status IN ('active', 'superseded')
        ORDER BY revision DESC
    ]])
    for _, row in ipairs(candidates) do
        local payload = loadFromRevision(row)
        if payload then
            local revision = tonumber(row.revision)
            Storage.Transaction(function()
                Storage.Query("UPDATE liferp_config_revisions SET status = 'invalid' WHERE status = 'active' AND revision <> " .. revision)
                Storage.Query("UPDATE liferp_config_revisions SET status = 'active' WHERE revision = " .. revision)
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
    local row = Storage.Row("SELECT id, author, base_revision, payload, updated_at FROM liferp_config_drafts WHERE author = "
        .. Storage.Escape(author) .. " ORDER BY updated_at DESC LIMIT 1")
    if not row then return nil end
    local payload = Storage.JsonDecode(row.payload, nil)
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

function Service.Panel(actor)
    local draft = loadDraft(draftAuthor(actor))
    return U.Ok({
        revision = state.activeRevision,
        payload = copy(state.payload),
        publicPayload = currentPublic(),
        draft = draft,
        schemaVersion = Schema.version,
        serverTime = now(),
    })
end

function Service.SaveDraft(actor, payload, baseRevision)
    local author = draftAuthor(actor)
    baseRevision = U.ToInt(baseRevision, 0, 1000000000)
    if baseRevision == nil then baseRevision = state.activeRevision end
    if baseRevision > state.activeRevision then
        return U.Err("invalid_base_revision", "The draft base revision is newer than the active revision.")
    end
    if type(payload) ~= "table" then
        return U.Err("invalid_payload", "Configuration draft must be a table.")
    end

    local ok, normalized, warnings = pcall(validatePayload, payload, true)
    if not ok then
        local thrown = normalized
        if U.IsThrown(thrown) then
            return U.Err(thrown.code, thrown.message, thrown.fields)
        end
        return U.Err("invalid_config", tostring(thrown))
    end

    local draftId = Storage.GenerateId("draft")
    Storage.Transaction(function()
        Storage.Query("DELETE FROM liferp_config_drafts WHERE author = " .. Storage.Escape(author))
        Storage.Query(string.format(
            "INSERT INTO liferp_config_drafts(id, author, base_revision, payload, updated_at) VALUES(%s, %s, %d, %s, %d)",
            Storage.Escape(draftId), Storage.Escape(author), baseRevision,
            Storage.Escape(Storage.JsonEncode(normalized)), now()
        ))
    end)

    return U.Ok({
        draftId = draftId,
        baseRevision = baseRevision,
        revision = state.activeRevision,
        changes = diff(state.payload, normalized),
        warnings = warnings or {},
    })
end

function Service.Publish(actor, draftId, expectedRevision)
    expectedRevision = U.ToInt(expectedRevision, 0, 1000000000)
    if expectedRevision == nil then
        return U.Err("invalid_request", "Expected revision is required.")
    end
    if expectedRevision ~= state.activeRevision then
        return U.Err("revision_conflict", "Another administrator published a different revision.", {
            { key = "revision", message = "Active revision is now " .. state.activeRevision .. "." },
        })
    end

    local author = draftAuthor(actor)
    local draft
    if type(draftId) == "string" and draftId ~= "" then
        local row = Storage.Row("SELECT id, author, base_revision, payload FROM liferp_config_drafts WHERE id = "
            .. Storage.Escape(draftId))
        if not row then return U.Err("draft_not_found", "The draft no longer exists.") end
        if row.author ~= author then
            return U.Err("not_authorized", "This draft belongs to another administrator.")
        end
        draft = {
            id = row.id,
            baseRevision = tonumber(row.base_revision) or 0,
            payload = Storage.JsonDecode(row.payload, nil),
        }
    else
        draft = loadDraft(author)
    end
    if not draft or type(draft.payload) ~= "table" then
        return U.Err("draft_not_found", "There is no saved draft to publish.")
    end
    if draft.baseRevision ~= state.activeRevision then
        return U.Err("revision_conflict", "The draft was based on an older revision.", {
            { key = "revision", message = "Draft base " .. draft.baseRevision .. ", active " .. state.activeRevision .. "." },
        })
    end

    local ok, normalized, warnings = pcall(validatePayload, draft.payload, true)
    if not ok then
        local thrown = normalized
        if U.IsThrown(thrown) then return U.Err(thrown.code, thrown.message, thrown.fields) end
        return U.Err("invalid_config", tostring(thrown))
    end

    local previousPayload = state.payload
    local previousRevision = state.activeRevision
    local changes = diff(previousPayload, normalized)

    local revision = insertRevision("pending", author, state.activeRevision, normalized, "Publish")
    if not revision then
        return U.Err("database_error", "Could not create the configuration revision.")
    end

    local failures = notifyListeners(normalized, previousPayload)
    if #failures > 0 then
        setRevisionStatus(revision, "failed")
        pcall(notifyListeners, previousPayload, normalized)
        return U.Err("apply_failed", "A module rejected the configuration; the previous revision remains active.", failures)
    end

    setLive(normalized, revision)
    local commitOk = pcall(function()
        Storage.Transaction(function()
            Storage.Query("UPDATE liferp_config_revisions SET status = 'superseded' WHERE status = 'active'")
            Storage.Query("UPDATE liferp_config_revisions SET status = 'active' WHERE revision = " .. revision)
            writeMeta("config.active_revision", tostring(revision))
            writeMeta("config.schema_version", tostring(Schema.version))
            Storage.Query("DELETE FROM liferp_config_drafts WHERE id = " .. Storage.Escape(draft.id))
        end)
    end)

    if not commitOk then
        setRevisionStatus(revision, "failed")
        setLive(previousPayload, previousRevision)
        pcall(notifyListeners, previousPayload, normalized)
        return U.Err("database_error", "Could not activate the revision; the previous revision remains active.")
    end

    broadcast()
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "config.publish", "revision:" .. tostring(revision), {
            baseRevision = previousRevision,
            changes = changes,
        })
    end
    return U.Ok({
        revision = revision,
        changes = changes,
        warnings = warnings or {},
    })
end

function Service.DiscardDraft(actor)
    local author = draftAuthor(actor)
    Storage.Query("DELETE FROM liferp_config_drafts WHERE author = " .. Storage.Escape(author))
    return U.Ok(true)
end

function Service.History(limit)
    limit = U.ToInt(limit, 1, 100) or 30
    local rows = Storage.Query("SELECT revision, status, author, created_at, base_revision, note FROM liferp_config_revisions ORDER BY revision DESC LIMIT " .. limit)
    local result = {}
    for _, row in ipairs(rows) do
        result[#result + 1] = {
            revision = tonumber(row.revision),
            status = row.status,
            author = row.author,
            timestamp = tonumber(row.created_at),
            baseRevision = tonumber(row.base_revision),
            note = row.note,
        }
    end
    return U.Ok(result)
end

function Service.Revert(actor, revisionId, expectedRevision)
    revisionId = U.ToInt(revisionId, 1, 1000000000)
    expectedRevision = U.ToInt(expectedRevision, 0, 1000000000)
    if revisionId == nil or expectedRevision == nil then
        return U.Err("invalid_request", "Revision and expected revision are required.")
    end
    if expectedRevision ~= state.activeRevision then
        return U.Err("revision_conflict", "Another administrator published a different revision.")
    end

    local row = Storage.Row("SELECT revision, payload FROM liferp_config_revisions WHERE revision = " .. revisionId)
    if not row then return U.Err("revision_not_found", "The requested revision does not exist.") end
    local payload = Storage.JsonDecode(row.payload, nil)
    if type(payload) ~= "table" then return U.Err("invalid_revision", "The requested revision is unreadable.") end

    local ok, normalized = pcall(validatePayload, payload, true)
    if not ok then
        local thrown = normalized
        if U.IsThrown(thrown) then return U.Err(thrown.code, thrown.message, thrown.fields) end
        return U.Err("invalid_config", tostring(thrown))
    end
    local previousPayload, previousRevision = state.payload, state.activeRevision
    local author = draftAuthor(actor)

    local revision = insertRevision("pending", author, state.activeRevision, normalized, "Revert of revision " .. revisionId)
    if not revision then return U.Err("database_error", "Could not create the reverted revision.") end

    local failures = notifyListeners(normalized, previousPayload)
    if #failures > 0 then
        setRevisionStatus(revision, "failed")
        pcall(notifyListeners, previousPayload, normalized)
        return U.Err("apply_failed", "A module rejected the reverted configuration.", failures)
    end

    setLive(normalized, revision)
    local commitOk = pcall(function()
        Storage.Transaction(function()
            Storage.Query("UPDATE liferp_config_revisions SET status = 'superseded' WHERE status = 'active'")
            Storage.Query("UPDATE liferp_config_revisions SET status = 'active' WHERE revision = " .. revision)
            writeMeta("config.active_revision", tostring(revision))
            writeMeta("config.schema_version", tostring(Schema.version))
        end)
    end)
    if not commitOk then
        setRevisionStatus(revision, "failed")
        setLive(previousPayload, previousRevision)
        pcall(notifyListeners, previousPayload, normalized)
        return U.Err("database_error", "Could not revert the configuration.")
    end

    broadcast()
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "config.revert", "revision:" .. tostring(revision), {
            revertedFrom = revisionId,
        })
    end
    return U.Ok({ revision = revision, revertedFrom = revisionId })
end

function Config.SaveDraft(actor, payload, baseRevision)
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to edit configuration.")
    end
    return U.Try(function() return Service.SaveDraft(actor, payload, baseRevision) end)
end

function Config.Publish(actor, draftId, expectedRevision)
    if not A.Can(actor, Enums.Privilege.CONFIG_PUBLISH) then
        return U.Err("not_authorized", "You are not allowed to publish configuration.")
    end
    return U.Try(function() return Service.Publish(actor, draftId, expectedRevision) end)
end

function Config.Revert(actor, revisionId, expectedRevision)
    if not A.Can(actor, Enums.Privilege.CONFIG_PUBLISH) then
        return U.Err("not_authorized", "You are not allowed to publish configuration.")
    end
    return U.Try(function() return Service.Revert(actor, revisionId, expectedRevision) end)
end

function Config.History(actor, limit)
    if not A.Can(actor, Enums.Privilege.CONFIG_VIEW) then
        return U.Err("not_authorized", "You are not allowed to read configuration history.")
    end
    return U.Try(function() return Service.History(limit) end)
end

function Config.GetDraft(actor)
    if not A.Can(actor, Enums.Privilege.CONFIG_VIEW) then
        return U.Err("not_authorized", "You are not allowed to read configuration drafts.")
    end
    return U.Try(function() return U.Ok(loadDraft(draftAuthor(actor))) end)
end

function Config.Sync(ply)
    return Service.Sync(ply)
end

function Service.Sync(ply)
    if not IsValid(ply) then return false end
    return Core.Push(ply, "config.sync", {
        revision = state.activeRevision,
        payload = currentPublic(),
    })
end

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
                local ok, result = pcall(run)
                if not ok then
                    if U.IsThrown(result) then
                        done(U.FromThrown(result))
                    else
                        Core.Diagnostics.Report("Config", "action_failed", tostring(result))
                        done(U.Err("internal_error", "The configuration action failed."))
                    end
                    return
                end
                done(result)
            end)
        end
    end
end

LifeRP.Core.Module("Config", {
    version = "0.1.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Storage" },
    protected = true,
    api = {
        "Get", "GetAll", "GetPublic", "GetRevision", "Validate", "SaveDraft",
        "Publish", "Revert", "History", "GetDraft", "OnChange", "Sync",
    },
    rawApi = { "Get", "GetAll", "GetPublic", "GetRevision", "OnChange", "Sync" },
    description = "Typed operational configuration and revision publication.",

    init = function(ctx)
        Storage = ctx.Service("Storage")
        for _, name in ipairs({
            "Get", "GetAll", "GetPublic", "GetRevision", "Validate", "SaveDraft",
            "Publish", "Revert", "History", "GetDraft", "OnChange", "Sync",
        }) do
            ctx.Api[name] = Config[name]
        end
        ctx.SetService(Service)
    end,

    start = function(ctx)
        bootstrap()

        ctx.Hook("PlayerInitialSpawn", function(ply)
            timer.Simple(1, function()
                if IsValid(ply) then Service.Sync(ply) end
            end)
        end)

        ctx.Action("config.public", function(ply)
            return U.Ok({
                revision = state.activeRevision,
                payload = currentPublic(),
            })
        end, { rate = { max = 4, window = 10 } })

        ctx.Action("config.panel", action({
            privilege = Enums.Privilege.CONFIG_VIEW,
            denied = "You are not allowed to view configuration.",
            build = function(ply)
                return Service.Panel(ply)
            end,
        }), { rate = { max = 4, window = 10 } })

        ctx.Action("config.saveDraft", action({
            privilege = Enums.Privilege.CONFIG_EDIT,
            denied = "You are not allowed to edit configuration.",
            handler = function(ply, data)
                return Service.SaveDraft(ply, data.payload, data.baseRevision)
            end,
        }), { rate = { max = 6, window = 10 } })

        ctx.Action("config.capturePosition", action({
            privilege = Enums.Privilege.CONFIG_EDIT,
            handler = function(ply)
                if not IsValid(ply) or not ply:Alive() then
                    return U.Err("invalid_actor", "A living player is required to capture a position.")
                end
                local pos, ang = ply:GetPos(), ply:EyeAngles()
                return U.Ok({
                    map = game.GetMap(),
                    position = {
                        pos = { x = pos.x, y = pos.y, z = pos.z },
                        ang = { p = 0, y = ang.y, r = 0 },
                    },
                })
            end,
        }), { rate = { max = 6, window = 10 } })

        ctx.Action("config.importDraft", action({
            privilege = Enums.Privilege.CONFIG_IMPORT,
            denied = "You are not allowed to import configuration.",
            handler = function(ply, data)
                return Service.SaveDraft(ply, data.payload, data.baseRevision, true)
            end,
        }), { rate = { max = 3, window = 30 } })

        ctx.Action("config.publish", action({
            privilege = Enums.Privilege.CONFIG_PUBLISH,
            denied = "You are not allowed to publish configuration.",
            handler = function(ply, data)
                return Service.Publish(ply, data.draftId, data.expectedRevision)
            end,
        }), { rate = { max = 3, window = 10 } })

        ctx.Action("config.discardDraft", action({
            privilege = Enums.Privilege.CONFIG_EDIT,
            denied = "You are not allowed to edit configuration.",
            handler = function(ply)
                return Service.DiscardDraft(ply)
            end,
        }), { rate = { max = 4, window = 10 } })

        ctx.Action("config.history", action({
            privilege = Enums.Privilege.CONFIG_VIEW,
            denied = "You are not allowed to view configuration history.",
            handler = function(ply, data)
                return Service.History(data.limit)
            end,
        }), { rate = { max = 4, window = 10 } })

        ctx.Action("config.revert", action({
            privilege = Enums.Privilege.CONFIG_PUBLISH,
            denied = "You are not allowed to revert configuration.",
            handler = function(ply, data)
                return Service.Revert(ply, data.revision, data.expectedRevision)
            end,
        }), { rate = { max = 2, window = 30 } })
    end,

    health = function()
        return {
            revision = state.activeRevision,
            loaded = state.loaded,
            jobs = state.payload.jobs and #state.payload.jobs or 0,
            items = state.payload.items and #state.payload.items or 0,
            offers = state.payload.offers and #state.payload.offers or 0,
        }
    end,
})
