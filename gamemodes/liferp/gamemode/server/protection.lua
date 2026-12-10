-- =========================================================================================================
-- LifeRP / server/protection.lua
-- Runtime prop ownership, tool permissions, physgun and damage protection.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local PROTECTION = {}
local SERVICE = {}
local owned = {}
local allowedTools = {}
local lastNotice = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function configEnabled()
    return LifeRP.Config.Get("protection.enabled") == true
end

local function steamidOf(ply)
    return IsValid(ply) and ply:SteamID64() or nil
end

local function isBypass(ply)
    return IsValid(ply) and A.Can(ply, Enums.Privilege.PROTECTION_BYPASS)
end

local function canBuild(ply)
    local players = Core.Service("Players")
    return players and players.HasCapability and players.HasCapability(ply, "sandbox.build") or false
end

local function refreshTools()
    allowedTools = {}
    for _, tool in ipairs(LifeRP.Config.Get("protection.allowed_tools") or {}) do
        allowedTools[tool] = true
    end
end

local function ownerRecord(ent)
    return owned[ent]
end

local function ownedCount(steamid, characterId)
    local count = 0
    for ent, record in pairs(owned) do
        if not IsValid(ent) then
            owned[ent] = nil
        elseif record.steamid == steamid and (not characterId or record.characterId == characterId) then
            count = count + 1
        end
    end
    return count
end

local function notify(ply, message, kind)
    if not IsValid(ply) then return end
    local current = CurTime()
    if current - (lastNotice[ply] or 0) < 2 then return end
    lastNotice[ply] = current
    Core.Notify(ply, message, kind or "warning")
end

local function claim(ply, ent)
    if not IsValid(ply) or not IsValid(ent) then return false end
    if not configEnabled() then return true end
    if owned[ent] then return true end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter(ply)
    if not character then
        notify(ply, "Select a character before spawning props.", "error")
        return false
    end
    if not canBuild(ply) and not isBypass(ply) then
        notify(ply, "You do not have construction permissions.", "error")
        return false
    end

    local maxProps = LifeRP.Config.Get("protection.max_props") or 0
    if maxProps > 0 and ownedCount(steamidOf(ply), character.id) >= maxProps and not isBypass(ply) then
        notify(ply, string.format("You reached the prop limit (%d).", maxProps), "error")
        return false
    end

    owned[ent] = {
        steamid = steamidOf(ply),
        characterId = character.id,
        createdAt = os.time(),
    }
    return true
end

local function canInteract(ply, ent)
    if not configEnabled() then return true end
    if not IsValid(ply) or not IsValid(ent) then return false end
    local record = ownerRecord(ent)
    if not record then return true end
    if isBypass(ply) then return true end
    return record.steamid == steamidOf(ply)
end

local function shouldBlockTool(ply, tr, tool)
    if not configEnabled() then return false end
    if isBypass(ply) then return false end
    if not canBuild(ply) then return true end
    if not allowedTools[tool] then return true end
    if tr and IsValid(tr.Entity) then
        if not canInteract(ply, tr.Entity) then return true end
    end
    return false
end

-- =========================================================================================================
-- Public API
-- =========================================================================================================

function PROTECTION.CanInteract(actor, ent)
    return canInteract(actor, ent)
end

function PROTECTION.GetOwner(ent)
    local record = ownerRecord(ent)
    if not record then return nil end
    return { steamid = record.steamid, characterId = record.characterId, createdAt = record.createdAt }
end

function PROTECTION.Cleanup(actor, targetSteamID)
    if not isBypass(actor) then
        return U.Err("not_authorized", "You are not allowed to clean up protected props.")
    end
    local removed = 0
    for ent, record in pairs(owned) do
        if IsValid(ent) and (not targetSteamID or record.steamid == targetSteamID) then
            owned[ent] = nil
            ent:Remove()
            removed = removed + 1
        elseif not IsValid(ent) then
            owned[ent] = nil
        end
    end
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "protection.cleanup", targetSteamID, { removed = removed })
    end
    return U.Ok({ removed = removed })
end

function PROTECTION.SendState(ply)
    if not IsValid(ply) then return false end
    Core.Push(ply, "protection.state", {
        props = ownedCount(steamidOf(ply)),
        limit = LifeRP.Config.Get("protection.max_props") or 0,
    })
    return true
end

-- =========================================================================================================
-- Service
-- =========================================================================================================

SERVICE.CanInteract = function(ply, ent) return canInteract(ply, ent) end
SERVICE.GetOwner = function(ent) return PROTECTION.GetOwner(ent) end
SERVICE.Count = function(steamid) return ownedCount(steamid) end

-- =========================================================================================================
-- Module
-- =========================================================================================================

LifeRP.Core.Module("Protection", {
    version = "0.1.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Config", "Players" },
    api = { "CanInteract", "GetOwner", "Cleanup", "SendState" },
    rawApi = { "CanInteract", "GetOwner", "SendState" },
    reload = "server/protection.lua",
    description = "Runtime prop ownership, tool permissions and damage protection.",

    init = function(ctx)
        refreshTools()
        local configService = Core.Service("Config")
        if configService and configService.OnChange then
            configService.OnChange("Protection", function()
                refreshTools()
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
        ctx.Hook("PlayerSpawnProp", function(ply)
            if not canBuild(ply) then return false end
        end)
        ctx.Hook("PlayerSpawnRagdoll", function(ply)
            if not canBuild(ply) then return false end
        end)

        local function register(ply, ent)
            if not IsValid(ply) or not IsValid(ent) then return end
            if not claim(ply, ent) then
                ent:Remove()
            end
        end

        ctx.Hook("PlayerSpawnedProp", function(ply, model, ent) register(ply, ent) end)
        ctx.Hook("PlayerSpawnedRagdoll", function(ply, model, ent) register(ply, ent) end)
        ctx.Hook("PlayerSpawnedVehicle", function(ply, ent) register(ply, ent) end)
        ctx.Hook("PlayerSpawnedSENT", function(ply, ent) register(ply, ent) end)

        ctx.Hook("EntityRemoved", function(ent)
            owned[ent] = nil
        end)

        ctx.Hook("CanTool", function(ply, tr, tool)
            if shouldBlockTool(ply, tr, tool) then
                notify(ply, "You cannot use that tool here.", "warning")
                return false
            end
        end)

        ctx.Hook("PhysgunPickup", function(ply, ent)
            if not configEnabled() then return end
            if isBypass(ply) then return end
            if not canBuild(ply) then return false end
            if not LifeRP.Config.Get("protection.allow_physgun") then return false end
            if not canInteract(ply, ent) then
                notify(ply, "That prop belongs to another player.", "warning")
                return false
            end
        end)

        ctx.Hook("GravGunPickupAllowed", function(ply, ent)
            if not configEnabled() then return end
            if isBypass(ply) then return end
            if not canBuild(ply) then return false end
            if not canInteract(ply, ent) then
                notify(ply, "That prop belongs to another player.", "warning")
                return false
            end
        end)

        ctx.Hook("GravGunPunt", function(ply, ent)
            if not configEnabled() then return end
            if isBypass(ply) then return end
            if not canBuild(ply) then return false end
            if not canInteract(ply, ent) then
                notify(ply, "That prop belongs to another player.", "warning")
                return false
            end
        end)

        ctx.Hook("AllowPlayerPickup", function(ply, ent)
            if not configEnabled() then return end
            if isBypass(ply) then return end
            if ownerRecord(ent) and not canInteract(ply, ent) then
                notify(ply, "That prop belongs to another player.", "warning")
                return false
            end
        end)

        ctx.Hook("PlayerUse", function(ply, ent)
            if not configEnabled() then return end
            if isBypass(ply) then return end
            if ownerRecord(ent) and not canInteract(ply, ent) then
                notify(ply, "That prop belongs to another player.", "warning")
                return false
            end
        end)

        ctx.Hook("EntityTakeDamage", function(target, damageInfo)
            if not configEnabled() then return end
            if not ownerRecord(target) then return end
            if LifeRP.Config.Get("protection.allow_prop_damage") then return end
            local attacker = damageInfo:GetAttacker()
            if IsValid(attacker) and attacker:IsPlayer() then
                if isBypass(attacker) then return end
                if ownerRecord(target).steamid == steamidOf(attacker) then return end
            end
            return true
        end)

        ctx.Command("cleanupprops", "Remove your protected props.", function(ply)
            if not isBypass(ply) then
                local players = Core.Service("Players")
                local character = players and players.GetCharacter(ply)
                if not character then Core.Notify(ply, "Select a character first.", "error") return end
                local removed = 0
                for ent, record in pairs(owned) do
                    if IsValid(ent) and record.steamid == steamidOf(ply) then
                        owned[ent] = nil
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
            if not character then return U.Ok({ props = 0, limit = LifeRP.Config.Get("protection.max_props") or 0 }) end
            return U.Ok({
                props = ownedCount(steamidOf(ply), character.id),
                limit = LifeRP.Config.Get("protection.max_props") or 0,
            })
        end, { rate = { max = 4, window = 10 } })
    end,

    health = function()
        return { tracked = U.Count(owned) }
    end,
})
