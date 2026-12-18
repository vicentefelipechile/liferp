-- =========================================================================================================
-- LifeRP / server/config/history.lua
-- Revision history and change descriptions.
-- =========================================================================================================

local U = LifeRP.Internal.Util
local Schema = LifeRP.ConfigSchema
local Internal = LifeRP.Modules.Folder("config")
local Service = LifeRP.Modules.Table("config", "Service")
local state = LifeRP.Modules.Table("config", "state")

local function describeChangeValue(value)
    if type(value) == "table" then
        local ok, encoded = pcall(Internal.Storage.JsonEncode, value)
        return ok and string.sub(encoded, 1, 200) or "table"
    end
    return tostring(value)
end

local function describeChanges(previous, current)
    local changes = {}
    for _, definition in ipairs(Schema.entries) do
        local before = U.GetPath(previous, definition.key)
        local after = U.GetPath(current, definition.key)
        if not U.DeepEqual(before, after) then
            changes[#changes + 1] = {
                key = definition.key,
                label = definition.label,
                category = definition.category,
                from = describeChangeValue(before),
                to = describeChangeValue(after),
                apply = definition.apply or "immediate",
            }
        end
    end
    return changes
end

function Service.History(limit)
    limit = U.ToInt(limit, 1, 100) or 30
    local rows = Internal.Storage.Query("SELECT revision, status, author, created_at, base_revision, payload, note FROM liferp_config_revisions ORDER BY revision DESC LIMIT " .. limit)
    local result = {}
    for index, row in ipairs(rows) do
        local payload = Internal.Storage.JsonDecode(row.payload, {})
        local older = rows[index + 1]
        local previous = older and Internal.Storage.JsonDecode(older.payload, {}) or Schema.Defaults()
        result[#result + 1] = {
            revision = tonumber(row.revision),
            status = row.status,
            author = row.author,
            timestamp = tonumber(row.created_at),
            baseRevision = tonumber(row.base_revision),
            note = row.note,
            changes = describeChanges(previous, payload or {}),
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

    local row = Internal.Storage.Row("SELECT revision, payload FROM liferp_config_revisions WHERE revision = " .. revisionId)
    if not row then return U.Err("revision_not_found", "The requested revision does not exist.") end
    local payload = Internal.Storage.JsonDecode(row.payload, nil)
    if type(payload) ~= "table" then return U.Err("invalid_revision", "The requested revision is unreadable.") end

    local ok, normalized = pcall(Internal.validatePayload, payload, true)
    if not ok then
        local thrown = normalized
        if U.IsThrown(thrown) then return U.Err(thrown.code, thrown.message, thrown.fields) end
        return U.Err("invalid_config", tostring(thrown))
    end
    local previousPayload, previousRevision = state.payload, state.activeRevision
    local author = Internal.draftAuthor(actor)

    local revision = Internal.insertRevision("pending", author, state.activeRevision, normalized, "Revert of revision " .. revisionId)
    if not revision then return U.Err("database_error", "Could not create the reverted revision.") end

    local failures = Internal.notifyListeners(normalized, previousPayload)
    if #failures > 0 then
        Internal.setRevisionStatus(revision, "failed")
        pcall(notifyListeners, previousPayload, normalized)
        return U.Err("apply_failed", "A module rejected the reverted configuration.", failures)
    end

    Internal.setLive(normalized, revision)
    local commitOk = pcall(function()
        Internal.Storage.Transaction(function()
            Internal.Storage.Query("UPDATE liferp_config_revisions SET status = 'superseded' WHERE status = 'active'")
            Internal.Storage.Query("UPDATE liferp_config_revisions SET status = 'active' WHERE revision = " .. revision)
            Internal.writeMeta("config.active_revision", tostring(revision))
            Internal.writeMeta("config.schema_version", tostring(Schema.version))
        end)
    end)
    if not commitOk then
        Internal.setRevisionStatus(revision, "failed")
        Internal.setLive(previousPayload, previousRevision)
        pcall(notifyListeners, previousPayload, normalized)
        return U.Err("database_error", "Could not revert the configuration.")
    end

    Internal.broadcast()
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "config.revert", "revision:" .. tostring(revision), {
            revertedFrom = revisionId,
        })
    end
    return U.Ok({ revision = revision, revertedFrom = revisionId })
end

