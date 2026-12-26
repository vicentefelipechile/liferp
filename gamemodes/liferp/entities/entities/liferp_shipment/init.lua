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
    if not LifeRP.Core.ClaimUse(activator) then return false end
    LifeRP.Core.Service("Inventory").TakeFromCrate(activator, self.LifeRPInstanceId)
    return true
end

function ENT:OnTakeDamage(damageInfo)
    LifeRP.Core.Service("Inventory").ApplyCrateDamage(self, damageInfo)
end

function ENT:OnRemove()
    local inventory = LifeRP.Core.Service("Inventory")
    inventory.PersistCrate(self)
    if self._lrpRemoving then return end
    if self.LifeRPInstanceId then
        inventory.OnWorldEntityRemoved(self.LifeRPInstanceId)
    end
end
