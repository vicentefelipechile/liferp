-- =========================================================================================================
-- LifeRP / server/config/drafts.lua
-- Draft lifecycle for the config category: panel state, save, publish and discard.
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

local Drafts = LifeRP.Core.Extend("config").To("drafts")
local Shared = Drafts.Category().Shared

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function validateOrErr(payload)
    local ok, normalized, warnings = pcall(Shared.validatePayload, payload, true)
    if not ok then
        local thrown = normalized
        if U.IsThrown(thrown) then return nil, U.Err(thrown.code, thrown.message, thrown.fields) end
        return nil, U.Err("invalid_config", tostring(thrown))
    end
    return normalized, warnings
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function panel(actor)
    local draft = Shared.loadDraft(Shared.draftAuthor(actor))
    return U.Ok({
        revision = Shared.state.activeRevision,
        payload = Shared.copy(Shared.state.payload),
        publicPayload = Shared.currentPublic(),
        draft = draft,
        schemaVersion = Schema.version,
        serverTime = Shared.now(),
    })
end

local function saveDraft(actor, payload, baseRevision, imported)
    local author = Shared.draftAuthor(actor)
    baseRevision = U.ToInt(baseRevision, 0, 1000000000)
    if baseRevision == nil then baseRevision = Shared.state.activeRevision end
    if baseRevision > Shared.state.activeRevision then
        return U.Err("invalid_base_revision", "The draft base revision is newer than the active revision.")
    end
    if type(payload) ~= "table" then
        return U.Err("invalid_payload", "Configuration draft must be a table.")
    end
    -- Imported files may be wrapped with the schema version. Raw payloads
    -- remain accepted for older saved exports.
    if imported and (payload.schemaVersion ~= nil or payload.payload ~= nil) then
        if payload.schemaVersion ~= Schema.version then
            return U.Err("invalid_version",
                "Unsupported configuration version " .. tostring(payload.schemaVersion)
                .. "; expected " .. tostring(Schema.version) .. ".")
        end
        if type(payload.payload) ~= "table" then
            return U.Err("invalid_payload", "Imported configuration has no payload table.")
        end
        payload = payload.payload
    end

    local normalized, warningsOrErr = validateOrErr(payload)
    if not normalized then return warningsOrErr end
    local warnings = warningsOrErr

    local draftId = Shared.Storage.GenerateId("draft")
    Shared.Storage.Transaction(function()
        Shared.Storage.Query("DELETE FROM liferp_config_drafts WHERE author = " .. Shared.Storage.Escape(author))
        Shared.Storage.Query(string.format(
            "INSERT INTO liferp_config_drafts(id, author, base_revision, payload, updated_at) VALUES(%s, %s, %d, %s, %d)",
            Shared.Storage.Escape(draftId), Shared.Storage.Escape(author), baseRevision,
            Shared.Storage.Escape(Shared.Storage.JsonEncode(normalized)), Shared.now()
        ))
    end)

    return U.Ok({
        draftId = draftId,
        baseRevision = baseRevision,
        revision = Shared.state.activeRevision,
        changes = Shared.diff(Shared.state.payload, normalized),
        warnings = warnings or {},
    })
end

local function publish(actor, draftId, expectedRevision)
    expectedRevision = U.ToInt(expectedRevision, 0, 1000000000)
    if expectedRevision == nil then
        return U.Err("invalid_request", "Expected revision is required.")
    end
    if expectedRevision ~= Shared.state.activeRevision then
        return U.Err("revision_conflict", "Another administrator published a different revision.", {
            { key = "revision", message = "Active revision is now " .. Shared.state.activeRevision .. "." },
        })
    end

    local author = Shared.draftAuthor(actor)
    local draft
    if type(draftId) == "string" and draftId ~= "" then
        local row = Shared.Storage.Row("SELECT id, author, base_revision, payload FROM liferp_config_drafts WHERE id = "
            .. Shared.Storage.Escape(draftId))
        if not row then return U.Err("draft_not_found", "The draft no longer exists.") end
        if row.author ~= author then
            return U.Err("not_authorized", "This draft belongs to another administrator.")
        end
        draft = {
            id = row.id,
            baseRevision = tonumber(row.base_revision) or 0,
            payload = Shared.Storage.JsonDecode(row.payload, nil),
        }
    else
        draft = Shared.loadDraft(author)
    end
    if not draft or type(draft.payload) ~= "table" then
        return U.Err("draft_not_found", "There is no saved draft to publish.")
    end
    if draft.baseRevision ~= Shared.state.activeRevision then
        return U.Err("revision_conflict", "The draft was based on an older revision.", {
            { key = "revision", message = "Draft base " .. draft.baseRevision .. ", active " .. Shared.state.activeRevision .. "." },
        })
    end

    local normalized, warningsOrErr = validateOrErr(draft.payload)
    if not normalized then return warningsOrErr end
    local warnings = warningsOrErr

    local previousRevision = Shared.state.activeRevision
    local changes = Shared.diff(Shared.state.payload, normalized)

    local revision, errResult = Shared.applyRevision(actor, normalized, "Publish", "config.publish", {
        baseRevision = previousRevision,
        changes = changes,
    }, draft.id, {
        insert = "Could not create the configuration revision.",
        apply = "A module rejected the configuration; the previous revision remains active.",
        commit = "Could not activate the revision; the previous revision remains active.",
    })
    if not revision then return errResult end

    return U.Ok({
        revision = revision,
        changes = changes,
        warnings = warnings or {},
    })
end

local function discardDraft(actor)
    local author = Shared.draftAuthor(actor)
    Shared.Storage.Query("DELETE FROM liferp_config_drafts WHERE author = " .. Shared.Storage.Escape(author))
    return U.Ok(true)
end

local function saveDraftApi(actor, payload, baseRevision)
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to edit configuration.")
    end
    return U.Try(function() return saveDraft(actor, payload, baseRevision) end)
end

local function publishApi(actor, draftId, expectedRevision)
    if not A.Can(actor, Enums.Privilege.CONFIG_PUBLISH) then
        return U.Err("not_authorized", "You are not allowed to publish configuration.")
    end
    return U.Try(function() return publish(actor, draftId, expectedRevision) end)
end

local function getDraftApi(actor)
    if not A.Can(actor, Enums.Privilege.CONFIG_VIEW) then
        return U.Err("not_authorized", "You are not allowed to read configuration drafts.")
    end
    return U.Try(function() return U.Ok(Shared.loadDraft(Shared.draftAuthor(actor))) end)
end

Drafts.Service.Panel = panel
Drafts.Service.SaveDraft = saveDraft
Drafts.Service.Publish = publish
Drafts.Service.DiscardDraft = discardDraft

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Drafts.Api("SaveDraft", saveDraftApi)
Drafts.Api("Publish", publishApi)
Drafts.Api("GetDraft", getDraftApi)

Drafts.Start(function()
    Drafts.Action("config.panel", Shared.action({
        privilege = Enums.Privilege.CONFIG_VIEW,
        denied = "You are not allowed to view configuration.",
        build = function(ply)
            return panel(ply)
        end,
    }), { rate = { max = 4, window = 10 } })

    Drafts.Action("config.saveDraft", Shared.action({
        privilege = Enums.Privilege.CONFIG_EDIT,
        denied = "You are not allowed to edit configuration.",
        handler = function(ply, data)
            return saveDraft(ply, data.payload, data.baseRevision)
        end,
    }), { rate = { max = 30, window = 10 } })

    Drafts.Action("config.capturePosition", Shared.action({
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

    Drafts.Action("config.importDraft", Shared.action({
        privilege = Enums.Privilege.CONFIG_IMPORT,
        denied = "You are not allowed to import configuration.",
        handler = function(ply, data)
            return saveDraft(ply, data.payload, data.baseRevision, true)
        end,
    }), { rate = { max = 3, window = 30 } })

    Drafts.Action("config.publish", Shared.action({
        privilege = Enums.Privilege.CONFIG_PUBLISH,
        denied = "You are not allowed to publish configuration.",
        handler = function(ply, data)
            return publish(ply, data.draftId, data.expectedRevision)
        end,
    }), { rate = { max = 3, window = 10 } })

    Drafts.Action("config.discardDraft", Shared.action({
        privilege = Enums.Privilege.CONFIG_EDIT,
        denied = "You are not allowed to edit configuration.",
        handler = function(ply)
            return discardDraft(ply)
        end,
    }), { rate = { max = 4, window = 10 } })
end)
