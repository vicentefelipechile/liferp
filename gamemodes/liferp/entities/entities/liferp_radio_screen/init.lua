-- =========================================================================================================
-- LifeRP / entities/liferp_radio_screen/init.lua
-- Server city screen: scaled model with matching frozen collision.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local SCREEN_MODEL = "models/props_lab/monitor02.mdl"
local FALLBACK_MODEL = "models/props_c17/consolebox01a.mdl"
local SCREEN_SCALE = 2.4

local function rebuildPhysics(ent)
    -- Scale must be applied before physics or the hull stays the size of the unscaled model.
    ent:SetModelScale(SCREEN_SCALE, 0)
    ent:PhysicsInit(SOLID_VPHYSICS)
    ent:SetMoveType(MOVETYPE_VPHYSICS)
    ent:SetSolid(SOLID_VPHYSICS)
    local physics = ent:GetPhysicsObject()
    if not IsValid(physics) then
        local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
        ent:PhysicsInitBox(mins, maxs)
        ent:SetCollisionBounds(mins, maxs)
        physics = ent:GetPhysicsObject()
    end
    if IsValid(physics) then
        physics:EnableMotion(false)
        physics:Wake()
    end
end

function ENT:Initialize()
    self:SetModel(util.IsValidModel(SCREEN_MODEL) and SCREEN_MODEL or FALLBACK_MODEL)
    self:SetUseType(SIMPLE_USE)
    rebuildPhysics(self)
end

function ENT:RebuildRadioPhysics()
    rebuildPhysics(self)
end
