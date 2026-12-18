-- =========================================================================================================
-- LifeRP / server/config/public_api.lua
-- Public API of the Config module.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin
local Internal = LifeRP.Modules.Folder("config")
local Config = LifeRP.Modules.Table("config", "Config")
local Service = LifeRP.Modules.Table("config", "Service")
local state = LifeRP.Modules.Table("config", "state")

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
    return U.Try(function() return U.Ok(Internal.loadDraft(Internal.draftAuthor(actor))) end)
end

function Config.Sync(ply)
    return Service.Sync(ply)
end

function Service.Sync(ply)
    if not IsValid(ply) then return false end
    return Core.Push(ply, "config.sync", {
        revision = state.activeRevision,
        payload = Internal.currentPublic(),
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

LifeRP.Modules.Define("config", {
    action = action,
})

