-- =========================================================================================================
-- LifeRP / server/protection/safety.lua
-- Freeze-on-drop, prop-kill protection, griefing guards and vehicle run-over damage policy.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Safety = LifeRP.Core.Extend("protection").To("safety")
local Shared = Safety.Category().Shared

local DROP_MEMORY_SECONDS = 4
local PROPKILL_SPEED = 250
local COLLISION_GROUP_PASSABLE = COLLISION_GROUP_PASSABLE_DOOR

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function physicsOf(ent)
    if not IsValid(ent) then return nil end
    local phys = ent:GetPhysicsObject()
    if not IsValid(phys) then return nil end
    return phys
end

local function freezeEntity(ent)
    local phys = physicsOf(ent)
    if not phys then return end
    phys:EnableMotion(false)
    phys:Sleep()
end

local function rememberDrop(ent, ply)
    Shared.recentDrops[ent] = { at = CurTime(), ply = ply }
    Shared.heldProps[ent] = nil
end

local function recentlyThrown(ent)
    local drop = Shared.recentDrops[ent]
    if not drop then return false end
    if CurTime() - drop.at > DROP_MEMORY_SECONDS then
        Shared.recentDrops[ent] = nil
        return false
    end
    local phys = physicsOf(ent)
    if not phys then return true end
    return phys:GetVelocity():Length() >= PROPKILL_SPEED
end

local function heldByPhysgun(ent)
    return Shared.heldProps[ent] ~= nil
end

local function isPlayerVictim(ent)
    return IsValid(ent) and ent:IsPlayer()
end

local function damageFromVehicle(damageInfo)
    local inflictor = damageInfo:GetInflictor()
    local attacker = damageInfo:GetAttacker()
    if Shared.vehicleInvolved(inflictor) or Shared.vehicleInvolved(attacker) then return true end
    return false
end

local function damageFromProp(damageInfo)
    local inflictor = damageInfo:GetInflictor()
    if not IsValid(inflictor) then return false end
    if Shared.vehicleInvolved(inflictor) then return false end
    local kind = Shared.kindOf(inflictor)
    return kind == "prop" or kind == "entity"
end

local function shouldBlockPlayerDamage(target, damageInfo)
    if not isPlayerVictim(target) then return false end
    -- Vehicle run-over stays lethal when the owner wants that DarkRP-style risk.
    if Shared.cfg("vehicle_runover") and damageFromVehicle(damageInfo) then
        return false
    end
    if not Shared.configEnabled() then return false end
    if not Shared.cfg("anti_propkill") then return false end
    if not damageFromProp(damageInfo) then return false end
    local inflictor = damageInfo:GetInflictor()
    if heldByPhysgun(inflictor) or recentlyThrown(inflictor) then return true end
    local phys = physicsOf(inflictor)
    if phys and phys:GetVelocity():Length() >= PROPKILL_SPEED then
        return true
    end
    return false
end

local function applyHeldCollision(ent, held)
    if not IsValid(ent) then return end
    if held then
        Shared.heldProps[ent] = Shared.heldProps[ent] or { group = ent:GetCollisionGroup() }
        -- Passable collision keeps a carried prop from crushing nearby players.
        ent:SetCollisionGroup(COLLISION_GROUP_PASSABLE)
        return
    end
    local previous = Shared.heldProps[ent]
    if previous then
        ent:SetCollisionGroup(previous.group)
    end
    Shared.heldProps[ent] = nil
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function handleDrop(ply, ent)
    if not IsValid(ent) then return end
    applyHeldCollision(ent, false)
    rememberDrop(ent, ply)
    if not Shared.configEnabled() then return end
    if not Shared.cfg("freeze_on_drop") then return end
    -- Freeze-on-drop is a prop rule only; entities and inventory items keep their physics.
    if Shared.kindOf(ent) ~= "prop" then return end
    -- A prop dropped onto a player must not freeze around them and trap them inside it.
    if Shared.overlapsPlayer(ent, ply) then return end
    freezeEntity(ent)
end

local function handlePickup(ply, ent)
    if not IsValid(ply) or not IsValid(ent) then return end
    if ent:IsPlayer() then return end
    if Shared.configEnabled() and not Shared.canAct(ply, ent, Shared.ACTION_MOVE) then return end
    Shared.heldProps[ent] = { ply = ply, group = ent:GetCollisionGroup() }
    Shared.recentDrops[ent] = nil
    if Shared.cfg("anti_propkill") and Shared.kindOf(ent) ~= "entity" then
        applyHeldCollision(ent, true)
    end
end

Shared.freezeEntity = freezeEntity
Shared.handleDrop = handleDrop
Shared.shouldBlockPlayerDamage = shouldBlockPlayerDamage

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Safety.Start(function()
    Safety.Hook("PhysgunPickup", function(ply, ent)
        handlePickup(ply, ent)
    end)

    Safety.Hook("PhysgunDrop", function(ply, ent)
        handleDrop(ply, ent)
    end)

    Safety.Hook("GravGunOnPickedUp", function(ply, ent)
        handlePickup(ply, ent)
    end)

    Safety.Hook("GravGunOnDropped", function(ply, ent)
        handleDrop(ply, ent)
    end)

    Safety.Hook("EntityTakeDamage", function(target, damageInfo)
        if shouldBlockPlayerDamage(target, damageInfo) then
            return true
        end
    end)

    Safety.Hook("ShouldCollide", function(a, b)
        if not Shared.cfg("anti_propkill") then return end
        local prop, other
        if heldByPhysgun(a) then prop, other = a, b end
        if heldByPhysgun(b) then prop, other = b, a end
        if not prop or Shared.kindOf(prop) ~= "prop" then return end
        if isPlayerVictim(other) then return false end
    end)

    Safety.Hook("EntityRemoved", function(ent)
        Shared.heldProps[ent] = nil
        Shared.recentDrops[ent] = nil
    end)
end)

Safety.Stop(function()
    for ent, held in pairs(Shared.heldProps) do
        if IsValid(ent) then
            ent:SetCollisionGroup(held.group)
        end
        Shared.heldProps[ent] = nil
    end
    for ent in pairs(Shared.recentDrops) do
        Shared.recentDrops[ent] = nil
    end
end)
