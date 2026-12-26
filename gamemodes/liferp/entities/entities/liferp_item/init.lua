-- =========================================================================================================
-- LifeRP / entities/liferp_item/init.lua
-- Server-side world item. The database row is authoritative; this entity is a temporary representation.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")

ENT = ENT or {}
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "LifeRP item"
ENT.Category = "LifeRP"
ENT.Spawnable = false
ENT.AdminOnly = true

function ENT:Initialize()
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)

    local physics = self:GetPhysicsObject()
    if IsValid(physics) then
        physics:EnableMotion(true)
        physics:Wake()
    end
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    if not self.LifeRPInstanceId then return false end
    if not LifeRP.Core.ClaimUse(activator) then return false end

    local inventory = LifeRP.Core.Service("Inventory")
    inventory.UseWorld(activator, self.LifeRPInstanceId)
    return true
end

function ENT:OnRemove()
    if self._lrpRemoving then return end
    if self.LifeRPInstanceId then
        LifeRP.Core.Service("Inventory").OnWorldEntityRemoved(self.LifeRPInstanceId)
    end
end

function ENT:OnTakeDamage()
    return 0
end
