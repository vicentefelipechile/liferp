-- =========================================================================================================
-- LifeRP / entities/liferp_radio_camera/init.lua
-- Server broadcast camera: physics so the host can carry it.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local CAMERA_MODEL = "models/dav0r/camera.mdl"
local FALLBACK_MODEL = "models/props_c17/consolebox01a.mdl"

function ENT:Initialize()
    self:SetModel(util.IsValidModel(CAMERA_MODEL) and CAMERA_MODEL or FALLBACK_MODEL)
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then physics:Wake() end
end
