-- =========================================================================================================
-- LifeRP / server/config/history.lua
-- Revision history and revert for the config category.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local U = LifeRP.Internal.Util
local Schema = LifeRP.ConfigSchema
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local History = LifeRP.Core.Extend("config").To("history")
local Shared = History.Category().Shared

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function describeChangeValue(value)
    if type(value) == "table" then
        local ok, encoded = pcall(Shared.Storage.JsonEncode, value)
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

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function history(limit)
    limit = U.ToInt(limit, 1, 100) or 30
    local rows = Shared.Storage.Query("SELECT revision, status, author, created_at, base_revision, payload, note FROM liferp_config_revisions ORDER BY revision DESC LIMIT " .. limit)
    local result = {}
    for index, row in ipairs(rows) do
        local payload = Shared.Storage.JsonDecode(row.payload, {})
        local older = rows[index + 1]
        local previous = older and Shared.Storage.JsonDecode(older.payload, {}) or Schema.Defaults()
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

local function revert(actor, revisionId, expectedRevision)
    revisionId = U.ToInt(revisionId, 1, 1000000000)
    expectedRevision = U.ToInt(expectedRevision, 0, 1000000000)
    if revisionId == nil or expectedRevision == nil then
        return U.Err("invalid_request", "Revision and expected revision are required.")
    end
    if expectedRevision ~= Shared.state.activeRevision then
        return U.Err("revision_conflict", "Another administrator published a different revision.")
    end

    local row = Shared.Storage.Row("SELECT revision, payload FROM liferp_config_revisions WHERE revision = " .. revisionId)
    if not row then return U.Err("revision_not_found", "The requested revision does not exist.") end
    local payload = Shared.Storage.JsonDecode(row.payload, nil)
    if type(payload) ~= "table" then return U.Err("invalid_revision", "The requested revision is unreadable.") end

    local ok, normalized = pcall(Shared.validatePayload, payload, true)
    if not ok then
        local thrown = normalized
        if U.IsThrown(thrown) then return U.Err(thrown.code, thrown.message, thrown.fields) end
        return U.Err("invalid_config", tostring(thrown))
    end

    local revision, errResult = Shared.applyRevision(actor, normalized, "Revert of revision " .. revisionId, "config.revert", {
        revertedFrom = revisionId,
    }, nil, {
        insert = "Could not create the reverted revision.",
        apply = "A module rejected the reverted configuration.",
        commit = "Could not revert the configuration.",
    })
    if not revision then return errResult end

    return U.Ok({ revision = revision, revertedFrom = revisionId })
end

local function historyApi(actor, limit)
    if not A.Can(actor, Enums.Privilege.CONFIG_VIEW) then
        return U.Err("not_authorized", "You are not allowed to read configuration history.")
    end
    return U.Try(function() return history(limit) end)
end

local function revertApi(actor, revisionId, expectedRevision)
    if not A.Can(actor, Enums.Privilege.CONFIG_PUBLISH) then
        return U.Err("not_authorized", "You are not allowed to publish configuration.")
    end
    return U.Try(function() return revert(actor, revisionId, expectedRevision) end)
end

History.Service.History = history
History.Service.Revert = revert

-- =========================================================================================================
-- Registration
-- =========================================================================================================

History.Api("History", historyApi)
History.Api("Revert", revertApi)

History.Start(function()
    History.Action("config.history", Shared.action({
        privilege = Enums.Privilege.CONFIG_VIEW,
        denied = "You are not allowed to view configuration history.",
        handler = function(ply, data)
            return history(data.limit)
        end,
    }), { rate = { max = 4, window = 10 } })

    History.Action("config.revert", Shared.action({
        privilege = Enums.Privilege.CONFIG_PUBLISH,
        denied = "You are not allowed to revert configuration.",
        handler = function(ply, data)
            return revert(ply, data.revision, data.expectedRevision)
        end,
    }), { rate = { max = 2, window = 30 } })
end)
