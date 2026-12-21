-- =========================================================================================================
-- LifeRP / entities/liferp_shipment/init.lua
-- Server supply crate. Remaining weapons live on the inventory row; this entity is the world representation.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local CRATE_MODEL = "models/items/item_item_crate.mdl"
local FALLBACK_CRATE_MODEL = "models/props_junk/cardboard_box004a.mdl"
local CRATE_HEALTH = 50

function ENT:Initialize()
    if util.IsValidModel(CRATE_MODEL) then
        self:SetModel(CRATE_MODEL)
    else
        self:SetModel(FALLBACK_CRATE_MODEL)
    end
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    self:SetMaxHealth(CRATE_HEALTH)
    self:SetHealth(self.LifeRPShipmentHealth or CRATE_HEALTH)
    self.LifeRPShipmentHealth = self:Health()

    local physics = self:GetPhysicsObject()
    if IsValid(physics) then
        physics:EnableMotion(false)
    end
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    if not self.LifeRPInstanceId then return false end
    local inventory = LifeRP and LifeRP.Core and LifeRP.Core.Service("Inventory")
    if inventory and inventory.TakeFromCrate then
        inventory.TakeFromCrate(activator, self.LifeRPInstanceId)
    end
    return true
end

function ENT:OnTakeDamage(damageInfo)
    local inventory = LifeRP and LifeRP.Core and LifeRP.Core.Service("Inventory")
    if inventory and inventory.ApplyCrateDamage then
        inventory.ApplyCrateDamage(self, damageInfo)
    end
end

function ENT:OnRemove()
    local inventory = LifeRP and LifeRP.Core and LifeRP.Core.Service("Inventory")
    if inventory and inventory.PersistCrate then
        inventory.PersistCrate(self)
    end
    if self._lrpRemoving then return end
    if inventory and inventory.OnWorldEntityRemoved and self.LifeRPInstanceId then
        inventory.OnWorldEntityRemoved(self.LifeRPInstanceId)
    end
end
