-- =========================================================================================================
-- LifeRP / entities/liferp_radio_station/init.lua
-- Server radio station: physics and use.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local STATION_MODEL = "models/props_lab/reciever01b.mdl"
local FALLBACK_MODEL = "models/props_c17/consolebox01a.mdl"

function ENT:Initialize()
    self:SetModel(util.IsValidModel(STATION_MODEL) and STATION_MODEL or FALLBACK_MODEL)
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then physics:Wake() end
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    LifeRP.Core.Service("radio.station").OpenStation(activator, self)
    return true
end
