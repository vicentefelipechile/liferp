-- =========================================================================================================
-- LifeRP / server/protection/compat.lua
-- DarkRP and CPPI compatibility layer installed after the LifeRP ownership core is in place.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Compat = LifeRP.Core.Extend("protection").To("compat")
local Shared = Compat.Category().Shared

local ENTITY_META = FindMetaTable("Entity")

local previous = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function ownerPlayer(ent)
    local record = Shared.GetOwner(ent)
    if not record or not record.steamid then return NULL end
    local ply = player.GetBySteamID64(record.steamid)
    if IsValid(ply) then return ply end
    return NULL
end

local function wrap(name, fn)
    if not ENTITY_META then return end
    previous[name] = ENTITY_META[name]
    ENTITY_META[name] = fn
end

local function restore(name)
    if not ENTITY_META then return end
    ENTITY_META[name] = previous[name]
    previous[name] = nil
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function getOwningEnt(ent)
    return ownerPlayer(ent)
end

local function cppiGetOwner(ent)
    local ply = ownerPlayer(ent)
    if not IsValid(ply) then return nil end
    return ply
end

local function cppiCanPhysgun(ent, ply)
    return Shared.canAct(ply, ent, Shared.ACTION_MOVE) == true
end

local function cppiCanTool(ent, ply)
    return Shared.canAct(ply, ent, Shared.ACTION_TOOL) == true
end

local function cppiCanPickup(ent, ply)
    return Shared.canAct(ply, ent, Shared.ACTION_MOVE) == true
end

local function cppiCanPunt(ent, ply)
    return Shared.canAct(ply, ent, Shared.ACTION_MOVE) == true
end

local function cppiCanUse(ent, ply)
    return Shared.canAct(ply, ent, Shared.ACTION_USE) == true
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Compat.Start(function()
    wrap("Getowning_ent", getOwningEnt)
    wrap("CPPIGetOwner", cppiGetOwner)
    wrap("CPPICanPhysgun", cppiCanPhysgun)
    wrap("CPPICanTool", cppiCanTool)
    wrap("CPPICanPickup", cppiCanPickup)
    wrap("CPPICanPunt", cppiCanPunt)
    wrap("CPPICanUse", cppiCanUse)

    Compat.Hook("PlayerSpawnedProp", function(ply, _, ent)
        if IsValid(ent) and IsValid(ply) and ent.SetNWEntity then
            ent:SetNWEntity("owning_ent", ply)
        end
    end)
    Compat.Hook("PlayerSpawnedSENT", function(ply, ent)
        if IsValid(ent) and IsValid(ply) and ent.SetNWEntity then
            ent:SetNWEntity("owning_ent", ply)
        end
    end)
    Compat.Hook("PlayerSpawnedVehicle", function(ply, ent)
        if IsValid(ent) and IsValid(ply) and ent.SetNWEntity then
            ent:SetNWEntity("owning_ent", ply)
        end
    end)
    Compat.Hook("PlayerSpawnedRagdoll", function(ply, _, ent)
        if IsValid(ent) and IsValid(ply) and ent.SetNWEntity then
            ent:SetNWEntity("owning_ent", ply)
        end
    end)
end)

Compat.Stop(function()
    restore("Getowning_ent")
    restore("CPPIGetOwner")
    restore("CPPICanPhysgun")
    restore("CPPICanTool")
    restore("CPPICanPickup")
    restore("CPPICanPunt")
    restore("CPPICanUse")
end)
