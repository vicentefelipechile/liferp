-- =========================================================================================================
-- LifeRP / server/config/module.lua
-- Module declaration and lifecycle of the Config module.
-- =========================================================================================================

local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Internal = LifeRP.Modules.Folder("config")
local Config = LifeRP.Modules.Table("config", "Config")
local Service = LifeRP.Modules.Table("config", "Service")
local state = LifeRP.Modules.Table("config", "state")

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
        Internal.Storage = ctx.Service("Storage")
        for _, name in ipairs({
            "Get", "GetAll", "GetPublic", "GetRevision", "Validate", "SaveDraft",
            "Publish", "Revert", "History", "GetDraft", "OnChange", "Sync",
        }) do
            ctx.Api[name] = Config[name]
        end
        ctx.SetService(Service)
    end,

    start = function(ctx)
        Internal.bootstrap()

        ctx.Hook("PlayerInitialSpawn", function(ply)
            timer.Simple(1, function()
                if IsValid(ply) then Service.Sync(ply) end
            end)
        end)

        ctx.Action("config.public", function(ply)
            return U.Ok({
                revision = state.activeRevision,
                payload = Internal.currentPublic(),
            })
        end, { rate = { max = 4, window = 10 } })

        ctx.Action("config.panel", Internal.action({
            privilege = Enums.Privilege.CONFIG_VIEW,
            denied = "You are not allowed to view configuration.",
            build = function(ply)
                return Service.Panel(ply)
            end,
        }), { rate = { max = 4, window = 10 } })

        ctx.Action("config.saveDraft", Internal.action({
            privilege = Enums.Privilege.CONFIG_EDIT,
            denied = "You are not allowed to edit configuration.",
            handler = function(ply, data)
                return Service.SaveDraft(ply, data.payload, data.baseRevision)
            end,
        }), { rate = { max = 6, window = 10 } })

        ctx.Action("config.capturePosition", Internal.action({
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

        ctx.Action("config.importDraft", Internal.action({
            privilege = Enums.Privilege.CONFIG_IMPORT,
            denied = "You are not allowed to import configuration.",
            handler = function(ply, data)
                return Service.SaveDraft(ply, data.payload, data.baseRevision, true)
            end,
        }), { rate = { max = 3, window = 30 } })

        ctx.Action("config.publish", Internal.action({
            privilege = Enums.Privilege.CONFIG_PUBLISH,
            denied = "You are not allowed to publish configuration.",
            handler = function(ply, data)
                return Service.Publish(ply, data.draftId, data.expectedRevision)
            end,
        }), { rate = { max = 3, window = 10 } })

        ctx.Action("config.discardDraft", Internal.action({
            privilege = Enums.Privilege.CONFIG_EDIT,
            denied = "You are not allowed to edit configuration.",
            handler = function(ply)
                return Service.DiscardDraft(ply)
            end,
        }), { rate = { max = 4, window = 10 } })

        ctx.Action("config.history", Internal.action({
            privilege = Enums.Privilege.CONFIG_VIEW,
            denied = "You are not allowed to view configuration history.",
            handler = function(ply, data)
                return Service.History(data.limit)
            end,
        }), { rate = { max = 4, window = 10 } })

        ctx.Action("config.revert", Internal.action({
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
