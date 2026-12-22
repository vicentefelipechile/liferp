-- =========================================================================================================
-- LifeRP / entities/liferp_radio_camera/init.lua
-- Server broadcast camera: physics so the host can carry it.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local CAMERA_MODEL = "models/dav0r/camera.mdl"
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
    self:SetModel(util.IsValidModel(CAMERA_MODEL) and CAMERA_MODEL or FALLBACK_MODEL)
    self:SetUseType(SIMPLE_USE)
    rebuildPhysics(self)
end

function ENT:RebuildRadioPhysics()
    rebuildPhysics(self)
end
