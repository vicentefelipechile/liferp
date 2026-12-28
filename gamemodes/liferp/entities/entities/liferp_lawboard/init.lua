-- =========================================================================================================
-- LifeRP / entities/liferp_lawboard/init.lua
-- Server law board: static board; the mayor module syncs the laws text (NW2).
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local FALLBACK_MODEL = "models/props_junk/wood_crate001a.mdl"

function ENT:Initialize()
    local model = util.IsValidModel("models/props_c17/woodenframe001a.mdl")
        and "models/props_c17/woodenframe001a.mdl" or FALLBACK_MODEL
    self:SetModel(model)
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then
        physics:EnableMotion(false)
        physics:Wake()
    end
end
