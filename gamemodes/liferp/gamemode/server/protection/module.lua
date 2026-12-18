-- =========================================================================================================
-- LifeRP / server/protection/module.lua
-- Module declaration and lifecycle of the Protection module.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Internal = LifeRP.Modules.Folder("protection")
local PROTECTION = LifeRP.Modules.Table("protection", "PROTECTION")
local SERVICE = LifeRP.Modules.Table("protection", "SERVICE")
local owned = LifeRP.Modules.Table("protection", "owned")
local pickupOrigins = LifeRP.Modules.Table("protection", "pickupOrigins")

LifeRP.Core.Module("Protection", {
    version = "0.1.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Storage", "Config", "Players", "Properties" },
    api = { "CanInteract", "GetOwner", "Cleanup", "SendState" },
    rawApi = { "CanInteract", "GetOwner", "SendState" },
    reload = "server/protection",
    description = "Runtime prop ownership, tool permissions and damage protection.",

    init = function(ctx)
        Internal.refreshTools()
        local configService = Core.Service("Config")
        if configService and configService.OnChange then
            configService.OnChange("Protection", function()
                Internal.refreshTools()
            end)
            ctx.OnCleanup(function()
                local live = Core.Service("Config")
                if live and live.OnChange then live.OnChange("Protection", nil) end
            end)
        end

        for _, name in ipairs({ "CanInteract", "GetOwner", "Cleanup", "SendState" }) do
            ctx.Api[name] = PROTECTION[name]
        end
        ctx.SetService(SERVICE)
    end,

    exportState = function()
        return { owned = owned }
    end,

    importState = function(_, state)
        if type(state) == "table" and type(state.owned) == "table" then owned = state.owned end
    end,

    start = function(ctx)
        local function spawnAllowed(ply)
            if not Internal.canBuild(ply) then
                Internal.notify(ply, Internal.constructionMessage(not IsValid(ply) or not ply:Alive() and "dead" or "arrested"), "error")
                return false
            end
            local players = Core.Service("Players")
            local character = players and players.GetCharacter and players.GetCharacter(ply) or nil
            local maxProps = Internal.ownershipLimit()
            if character and maxProps > 0 and Internal.ownedCount(Internal.steamidOf(ply), character.id) >= maxProps then
                Internal.notify(ply, string.format("You reached the prop limit (%d).", maxProps), "error")
                return false
            end
            local maxGlobal = Internal.globalLimit()
            if maxGlobal > 0 and Internal.globalOwnedCount() >= maxGlobal then
                Internal.notify(ply, string.format("The server prop limit (%d) has been reached.", maxGlobal), "error")
                return false
            end
            if Internal.isBypass(ply) then return true end
            local trace = IsValid(ply) and ply:GetEyeTrace() or nil
            local position = trace and trace.HitPos or (ply:GetPos() + ply:GetAimVector() * 64)
            local allowed, reason = Internal.constructionCheck(ply, position)
            if not allowed then
                Internal.notify(ply, Internal.constructionMessage(reason), "error")
                return false
            end
            return true
        end
        ctx.Hook("PlayerSpawnProp", function(ply)
            if not spawnAllowed(ply) then return false end
        end)
        ctx.Hook("PlayerSpawnRagdoll", function(ply)
            if not spawnAllowed(ply) then return false end
        end)

        local function register(ply, ent)
            if not IsValid(ply) or not IsValid(ent) then return end
            if not Internal.claim(ply, ent) then
                ent:Remove()
            end
        end

        ctx.Hook("PlayerSpawnedProp", function(ply, model, ent) register(ply, ent) end)
        ctx.Hook("PlayerSpawnedRagdoll", function(ply, model, ent) register(ply, ent) end)
        ctx.Hook("PlayerSpawnedVehicle", function(ply, ent) register(ply, ent) end)
        ctx.Hook("PlayerSpawnedSENT", function(ply, ent) register(ply, ent) end)

        ctx.Hook("EntityRemoved", function(ent)
            owned[ent] = nil
            pickupOrigins[ent] = nil
        end)

        ctx.Hook("CanTool", function(ply, tr, tool)
            if Internal.shouldBlockTool(ply, tr, tool) then
                Internal.notify(ply, "You cannot use that tool here.", "warning")
                return false
            end
        end)

        ctx.Hook("PhysgunPickup", function(ply, ent)
            if not Internal.configEnabled() then return end
            if Internal.isBypass(ply) then return end
            if not Internal.canUsePhysgun(ply) then return false end
            if not LifeRP.Config.Get("protection.allow_physgun") then return false end
            if not Internal.canInteract(ply, ent) then
                Internal.notify(ply, "That prop belongs to another player.", "warning")
                return false
            end
            local allowed, reason = Internal.constructionCheck(ply, ent:GetPos())
            if not allowed then
                Internal.notify(ply, Internal.constructionMessage(reason), "warning")
                return false
            end
            pickupOrigins[ent] = { pos = ent:GetPos(), ply = ply }
        end)

        local function checkDropOrigin(ply, ent)
            local origin = pickupOrigins[ent]
            pickupOrigins[ent] = nil
            if not origin or origin.ply ~= ply then return end
            if Internal.isBypass(ply) then return end
            local allowed, reason = Internal.constructionCheck(ply, ent:GetPos())
            if not allowed then
                ent:SetPos(origin.pos)
                ent:SetVelocity(Vector(0, 0, 0))
                Internal.notify(ply, Internal.constructionMessage(reason), "warning")
                return false
            end
        end
        ctx.Hook("PhysgunDrop", checkDropOrigin)
        ctx.Hook("GravGunOnDropped", checkDropOrigin)

        ctx.Hook("GravGunPickupAllowed", function(ply, ent)
            if not Internal.configEnabled() then return end
            if Internal.isBypass(ply) then return end
            if not Internal.canBuild(ply) then return false end
            if not Internal.canInteract(ply, ent) then
                Internal.notify(ply, "That prop belongs to another player.", "warning")
                return false
            end
            local allowed, reason = Internal.constructionCheck(ply, ent:GetPos())
            if not allowed then
                Internal.notify(ply, Internal.constructionMessage(reason), "warning")
                return false
            end
            pickupOrigins[ent] = { pos = ent:GetPos(), ply = ply }
        end)

        ctx.Hook("GravGunPunt", function(ply, ent)
            if not Internal.configEnabled() then return end
            if Internal.isBypass(ply) then return end
            if not Internal.canBuild(ply) then return false end
            if not Internal.canInteract(ply, ent) then
                Internal.notify(ply, "That prop belongs to another player.", "warning")
                return false
            end
        end)

        ctx.Hook("AllowPlayerPickup", function(ply, ent)
            if not Internal.configEnabled() then return end
            if Internal.isBypass(ply) then return end
            if Internal.ownerRecord(ent) and not Internal.canInteract(ply, ent) then
                Internal.notify(ply, "That prop belongs to another player.", "warning")
                return false
            end
        end)

        ctx.Hook("PlayerUse", function(ply, ent)
            if not Internal.configEnabled() then return end
            if Internal.isBypass(ply) then return end
            if Internal.ownerRecord(ent) and not Internal.canInteract(ply, ent) then
                Internal.notify(ply, "That prop belongs to another player.", "warning")
                return false
            end
        end)

        ctx.Hook("EntityTakeDamage", function(target, damageInfo)
            if not Internal.configEnabled() then return end
            local attacker = damageInfo:GetAttacker()
            local attackerPly = IsValid(attacker) and attacker:IsPlayer() and attacker or nil
            if not Internal.ownerRecord(target) then
                -- Protected zones keep map and player props safe from unauthorized damage.
                if IsValid(target) and not (attackerPly and Internal.isBypass(attackerPly)) then
                    local zone = Internal.zoneAt(target:GetPos())
                    if zone then
                        if zone.kind == "exclusion" then return true end
                        if not attackerPly then return true end
                        local allowed = Internal.constructionCheck(attackerPly, target:GetPos())
                        if not allowed then return true end
                    end
                end
                return
            end
            if LifeRP.Config.Get("protection.allow_prop_damage") then return end
            if IsValid(attacker) and attacker:IsPlayer() then
                if Internal.isBypass(attacker) then return end
                if Internal.ownerRecord(target).steamid == Internal.steamidOf(attacker) then return end
            end
            return true
        end)

        ctx.Command("cleanupprops", "Remove your protected props.", function(ply)
            if not Internal.isBypass(ply) then
                local players = Core.Service("Players")
                local character = players and players.GetCharacter(ply)
                if not character then Core.Notify(ply, "Select a character first.", "error") return end
                local removed = 0
                for ent, record in pairs(owned) do
                    if IsValid(ent) and record.steamid == Internal.steamidOf(ply) then
                        owned[ent] = nil
                        pickupOrigins[ent] = nil
                        ent:Remove()
                        removed = removed + 1
                    elseif not IsValid(ent) then
                        owned[ent] = nil
                    end
                end
                Core.Notify(ply, string.format("Removed %d prop(s).", removed), "success")
                return
            end
            local result = PROTECTION.Cleanup(ply, nil)
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Action("protection.state", function(ply)
            local players = Core.Service("Players")
            local character = players and players.GetCharacter(ply)
            if not character then
                return U.Ok({ props = 0, limit = Internal.ownershipLimit(), globalProps = Internal.globalOwnedCount(),
                    globalLimit = Internal.globalLimit(), graceSeconds = Internal.graceSeconds() })
            end
            return U.Ok({
                props = Internal.ownedCount(Internal.steamidOf(ply), character.id),
                limit = Internal.ownershipLimit(),
                globalProps = Internal.globalOwnedCount(),
                globalLimit = Internal.globalLimit(),
                graceSeconds = Internal.graceSeconds(),
            })
        end, { rate = { max = 4, window = 10 } })

        ctx.Action("admin.protectionInspect", function(ply)
            return PROTECTION.Inspect(ply)
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("admin.protectionCleanup", function(ply, data)
            if not Internal.isBypass(ply) then return U.Err("not_authorized", "You are not allowed to clean up protected props.") end
            local target = data and type(data.steamid) == "string" and data.steamid ~= "" and data.steamid or nil
            return PROTECTION.Cleanup(ply, target)
        end, { rate = { max = 4, window = 10 } })

        ctx.Hook("PlayerDisconnected", function(ply)
            local steamid = Internal.steamidOf(ply)
            if steamid then Internal.schedulePendingCleanup(steamid) end
        end)

        ctx.Hook("PlayerInitialSpawn", function(ply)
            local steamid = Internal.steamidOf(ply)
            if steamid then Internal.cancelPendingCleanup(steamid) end
        end)
    end,

    health = function()
        return { tracked = U.Count(owned) }
    end,
})
