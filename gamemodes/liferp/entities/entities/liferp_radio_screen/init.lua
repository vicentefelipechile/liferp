-- =========================================================================================================
-- LifeRP / entities/liferp_radio_screen/init.lua
-- Server city screen: frozen physics so staff can still move it.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local SCREEN_MODEL = "models/props_lab/monitor02.mdl"
local FALLBACK_MODEL = "models/props_c17/consolebox01a.mdl"

function ENT:Initialize()
    self:SetModel(util.IsValidModel(SCREEN_MODEL) and SCREEN_MODEL or FALLBACK_MODEL)
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    self:SetModelScale(2.4, 0)
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then
        physics:EnableMotion(false)
        physics:Wake()
    end
end
