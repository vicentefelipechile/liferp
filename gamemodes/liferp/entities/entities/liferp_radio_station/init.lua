-- =========================================================================================================
-- LifeRP / entities/liferp_radio_station/init.lua
-- Server radio station: physics and use.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local STATION_MODEL = "models/props_lab/reciever01b.mdl"
local FALLBACK_MODEL = "models/props_c17/consolebox01a.mdl"

local function rebuildPhysics(ent)
    ent:PhysicsInit(SOLID_VPHYSICS)
    ent:SetMoveType(MOVETYPE_VPHYSICS)
    ent:SetSolid(SOLID_VPHYSICS)
    local physics = ent:GetPhysicsObject()
    if IsValid(physics) then
        physics:Wake()
        physics:EnableMotion(true)
        return
    end
    local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
    ent:PhysicsInitBox(mins, maxs)
    ent:SetCollisionBounds(mins, maxs)
    physics = ent:GetPhysicsObject()
    if IsValid(physics) then physics:Wake() end
end

function ENT:Initialize()
    self:SetModel(util.IsValidModel(STATION_MODEL) and STATION_MODEL or FALLBACK_MODEL)
    self:SetUseType(SIMPLE_USE)
    rebuildPhysics(self)
end

function ENT:RebuildRadioPhysics()
    rebuildPhysics(self)
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    LifeRP.Core.Service("radio.station").OpenStation(activator, self)
    return true
end
