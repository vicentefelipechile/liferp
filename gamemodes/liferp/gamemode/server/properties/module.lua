-- =========================================================================================================
-- LifeRP / server/properties/module.lua
-- Module declaration and lifecycle of the Properties module.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin
local Internal = LifeRP.Modules.Folder("properties")
local PROPERTIES = LifeRP.Modules.Table("properties", "PROPERTIES")
local SERVICE = LifeRP.Modules.Table("properties", "SERVICE")

LifeRP.Core.Module("Properties", {
    version = "0.1.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Storage", "Config", "Players", "Economy" },
    api = {
        "Purchase", "ToggleLock", "GrantAccess", "RevokeAccess", "List",
        "GetDoorInfo", "Release", "SendState", "Quote", "Sell", "Rent",
        "StorageList", "StorageDeposit", "StorageWithdraw",
    },
    rawApi = { "SendState" },
    reload = "server/properties",
    description = "Persistent door ownership, locks and access lists.",

    init = function(ctx)
        Internal.Storage = ctx.Service("Storage")
        for _, name in ipairs({
            "Purchase", "ToggleLock", "GrantAccess", "RevokeAccess", "List",
            "GetDoorInfo", "Release", "SendState", "Quote", "Sell", "Rent",
            "StorageList", "StorageDeposit", "StorageWithdraw",
        }) do
            ctx.Api[name] = PROPERTIES[name]
        end
        ctx.SetService(SERVICE)
    end,

    start = function(ctx)
        ctx.Hook("OnEntityCreated", function(ent)
            if not Internal.isDoor(ent) then return end
            timer.Simple(0, function()
                if IsValid(ent) then Internal.ensureDoor(ent) end
            end)
        end)

        local function scanDoors()
            for class in pairs(doorClasses) do
                for _, ent in ipairs(ents.FindByClass(class)) do Internal.ensureDoor(ent) end
            end
        end

        ctx.Hook("InitPostEntity", function()
            timer.Simple(1, scanDoors)
        end)
        timer.Simple(1, scanDoors)

        ctx.Hook("PlayerUse", function(ply, ent)
            if not Internal.isDoor(ent) then return end
            if not LifeRP.Config.Get("properties.enabled") then return end
            local property = Internal.propertyForEntity(ent)
            if not property then return end
            if tonumber(property.locked) ~= 1 then return end
            if Internal.accessAllowed(property, ply) then return end
            if A.Can(ply, Enums.Privilege.PROPERTIES_MANAGE) then return end

            local current = CurTime()
            if current - (Internal.lastUseNotice[ply] or 0) > 2 then
                Internal.lastUseNotice[ply] = current
                Core.Notify(ply, "That door is locked.", "warning")
            end
            return false
        end)

        ctx.Command("buy", "Buy the door you are looking at.", function(ply)
            local result = PROPERTIES.Purchase(ply, Storage.GenerateId("property"))
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Command("door", "Lock or unlock the door you own.", function(ply)
            local result = PROPERTIES.ToggleLock(ply, Storage.GenerateId("lock"))
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Command("access", "Grant door access: /access <player>.", function(ply, args)
            local target, message = Internal.findPlayer(ply, table.concat(args or {}, " "))
            if not target then Core.Notify(ply, message or "Player not found.", "error") return end
            local result = PROPERTIES.GrantAccess(ply, target, Storage.GenerateId("access"))
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Command("revokeaccess", "Revoke door access: /revokeaccess <player>.", function(ply, args)
            local target, message = Internal.findPlayer(ply, table.concat(args or {}, " "))
            if not target then Core.Notify(ply, message or "Player not found.", "error") return end
            local result = PROPERTIES.RevokeAccess(ply, target, Storage.GenerateId("revoke"))
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Command("properties", "List the doors owned by this account.", function(ply)
            local result = PROPERTIES.List(ply)
            if not result.ok then Core.Notify(ply, result.error.message, "error") return end
            if #result.data == 0 then Core.Notify(ply, "This account does not own any doors.", "info") return end
            Core.Notify(ply, string.format("This account owns %d door(s).", #result.data), "info")
            for _, property in ipairs(result.data) do
                Core.Notify(ply, string.format("  %s / %s | %s | %d access", property.map, property.entityKey,
                    property.locked and "locked" or "unlocked", property.accessCount), "info")
            end
        end)

        ctx.Command("doorinfo", "Show the stable key of the door you are looking at.", function(ply)
            local result = PROPERTIES.GetDoorInfo(ply)
            if not result.ok then Core.Notify(ply, result.error.message, "error") return end
            local data = result.data
            Core.Notify(ply, string.format("Door %s | price %d | owned %s", data.entityKey, data.price, tostring(data.owned)), "info")
        end)

        ctx.Action("properties.list", function(ply)
            return PROPERTIES.List(ply)
        end, { rate = { max = 4, window = 10 } })

        ctx.Action("properties.door", function(ply)
            return PROPERTIES.GetDoorInfo(ply)
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("properties.buy", function(ply, data)
            return PROPERTIES.Purchase(ply, data.requestId)
        end, { rate = { max = 3, window = 10 } })

        ctx.Action("properties.toggleLock", function(ply, data)
            return PROPERTIES.ToggleLock(ply, data.requestId)
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("properties.quote", function(ply)
            return PROPERTIES.Quote(ply)
        end, { rate = { max = 10, window = 10 } })

        ctx.Action("properties.sell", function(ply, data)
            return PROPERTIES.Sell(ply, data.requestId)
        end, { rate = { max = 3, window = 10 } })

        ctx.Action("properties.rent", function(ply, data)
            return PROPERTIES.Rent(ply, data and data.requestId)
        end, { rate = { max = 3, window = 10 } })

        ctx.Action("properties.storageList", function(ply)
            return PROPERTIES.StorageList(ply)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("properties.storageDeposit", function(ply, data)
            return PROPERTIES.StorageDeposit(ply, data and data.itemId, data and data.requestId)
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("properties.storageWithdraw", function(ply, data)
            return PROPERTIES.StorageWithdraw(ply, data and data.itemId, data and data.requestId)
        end, { rate = { max = 6, window = 10 } })

        local function onlineBySteam(steamid)
            for _, candidate in ipairs(player.GetAll()) do
                if IsValid(candidate) and Internal.steamidOf(candidate) == steamid then return candidate end
            end
            return nil
        end

        ctx.Action("properties.grantAccess", function(ply, data)
            local target = onlineBySteam(tostring(data and data.targetSteam or ""))
            return PROPERTIES.GrantAccess(ply, target, data and data.requestId)
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("properties.revokeAccess", function(ply, data)
            local target = onlineBySteam(tostring(data and data.targetSteam or ""))
            return PROPERTIES.RevokeAccess(ply, target, data and data.requestId)
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("admin.releaseProperty", function(ply, data)
            return function(done)
                A.Check(ply, Enums.Privilege.PROPERTIES_MANAGE, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to release properties.")) return end
                    local ok, result = pcall(SERVICE.ReleaseProperty, data.propertyId, ply)
                    if not ok then
                        result = U.IsThrown(result) and U.FromThrown(result) or U.Err("internal_error", tostring(result))
                    end
                    done(result)
                end)
            end
        end, { rate = { max = 3, window = 10 } })

        ctx.Action("zones.list", function(ply)
            return SERVICE.ZonesList(ply)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("zones.preview", function(ply)
            return SERVICE.ZonesPreview(ply)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("zones.draftAdd", function(ply, data)
            return SERVICE.ZonesDraftAdd(ply, data)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("zones.draftUpdate", function(ply, data)
            return SERVICE.ZonesDraftUpdate(ply, data and data.id, data)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("zones.draftRemove", function(ply, data)
            return SERVICE.ZonesDraftRemove(ply, data and data.id)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("zones.draftDiscard", function(ply)
            return SERVICE.ZonesDraftDiscard(ply)
        end, { rate = { max = 4, window = 10 } })

        ctx.Action("zones.setPreview", function(ply, data)
            return SERVICE.ZonesSetPreview(ply, data and data.enabled == true)
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("zones.publish", function(ply)
            return SERVICE.ZonesPublish(ply)
        end, { rate = { max = 3, window = 10 } })

        ctx.Timer(1, 0, function()
            Internal.processExpiredRentals()
        end)
    end,

    health = function()
        return {
            doors = U.Count(ents.FindByClass("prop_door_rotating"))
                + U.Count(ents.FindByClass("func_door"))
                + U.Count(ents.FindByClass("func_door_rotating")),
        }
    end,
})
