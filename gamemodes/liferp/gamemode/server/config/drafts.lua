-- =========================================================================================================
-- LifeRP / server/config/drafts.lua
-- Draft lifecycle: panel state, save, publish and discard.
-- =========================================================================================================

local U = LifeRP.Internal.Util
local Schema = LifeRP.ConfigSchema
local Internal = LifeRP.Modules.Folder("config")
local Service = LifeRP.Modules.Table("config", "Service")
local state = LifeRP.Modules.Table("config", "state")

function Service.Panel(actor)
    local draft = Internal.loadDraft(Internal.draftAuthor(actor))
    return U.Ok({
        revision = state.activeRevision,
        payload = Internal.copy(state.payload),
        publicPayload = Internal.currentPublic(),
        draft = draft,
        schemaVersion = Schema.version,
        serverTime = Internal.now(),
    })
end

function Service.SaveDraft(actor, payload, baseRevision, imported)
    local author = Internal.draftAuthor(actor)
    baseRevision = U.ToInt(baseRevision, 0, 1000000000)
    if baseRevision == nil then baseRevision = state.activeRevision end
    if baseRevision > state.activeRevision then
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

    local ok, normalized, warnings = pcall(validatePayload, payload, true)
    if not ok then
        local thrown = normalized
        if U.IsThrown(thrown) then
            return U.Err(thrown.code, thrown.message, thrown.fields)
        end
        return U.Err("invalid_config", tostring(thrown))
    end

    local draftId = Internal.Storage.GenerateId("draft")
    Internal.Storage.Transaction(function()
        Internal.Storage.Query("DELETE FROM liferp_config_drafts WHERE author = " .. Internal.Storage.Escape(author))
        Internal.Storage.Query(string.format(
            "INSERT INTO liferp_config_drafts(id, author, base_revision, payload, updated_at) VALUES(%s, %s, %d, %s, %d)",
            Internal.Storage.Escape(draftId), Internal.Storage.Escape(author), baseRevision,
            Internal.Storage.Escape(Internal.Storage.JsonEncode(normalized)), Internal.now()
        ))
    end)

    return U.Ok({
        draftId = draftId,
        baseRevision = baseRevision,
        revision = state.activeRevision,
        changes = Internal.diff(state.payload, normalized),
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

    local author = Internal.draftAuthor(actor)
    local draft
    if type(draftId) == "string" and draftId ~= "" then
        local row = Internal.Storage.Row("SELECT id, author, base_revision, payload FROM liferp_config_drafts WHERE id = "
            .. Internal.Storage.Escape(draftId))
        if not row then return U.Err("draft_not_found", "The draft no longer exists.") end
        if row.author ~= author then
            return U.Err("not_authorized", "This draft belongs to another administrator.")
        end
        draft = {
            id = row.id,
            baseRevision = tonumber(row.base_revision) or 0,
            payload = Internal.Storage.JsonDecode(row.payload, nil),
        }
    else
        draft = Internal.loadDraft(author)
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
    local changes = Internal.diff(previousPayload, normalized)

    local revision = Internal.insertRevision("pending", author, state.activeRevision, normalized, "Publish")
    if not revision then
        return U.Err("database_error", "Could not create the configuration revision.")
    end

    local failures = Internal.notifyListeners(normalized, previousPayload)
    if #failures > 0 then
        Internal.setRevisionStatus(revision, "failed")
        pcall(notifyListeners, previousPayload, normalized)
        return U.Err("apply_failed", "A module rejected the configuration; the previous revision remains active.", failures)
    end

    Internal.setLive(normalized, revision)
    local commitOk = pcall(function()
        Internal.Storage.Transaction(function()
            Internal.Storage.Query("UPDATE liferp_config_revisions SET status = 'superseded' WHERE status = 'active'")
            Internal.Storage.Query("UPDATE liferp_config_revisions SET status = 'active' WHERE revision = " .. revision)
            Internal.writeMeta("config.active_revision", tostring(revision))
            Internal.writeMeta("config.schema_version", tostring(Schema.version))
            Internal.Storage.Query("DELETE FROM liferp_config_drafts WHERE id = " .. Internal.Storage.Escape(draft.id))
        end)
    end)

    if not commitOk then
        Internal.setRevisionStatus(revision, "failed")
        Internal.setLive(previousPayload, previousRevision)
        pcall(notifyListeners, previousPayload, normalized)
        return U.Err("database_error", "Could not activate the revision; the previous revision remains active.")
    end

    Internal.broadcast()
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
    local author = Internal.draftAuthor(actor)
    Internal.Storage.Query("DELETE FROM liferp_config_drafts WHERE author = " .. Internal.Storage.Escape(author))
    return U.Ok(true)
end

