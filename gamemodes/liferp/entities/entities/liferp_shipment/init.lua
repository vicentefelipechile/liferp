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
local EJECT_DELAY = 1
local EJECT_TIMER_PREFIX = "LifeRPShipmentEject."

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
    self.LifeRPShipmentNextUse = 0
    self._lrpShipmentBusy = false
    self._lrpSpawning = false
    self:SetNWBool("LifeRP.ShipmentSpawning", false)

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
    if self._lrpRemoving or self._lrpShipmentBusy then return false end
    if CurTime() < self.LifeRPShipmentNextUse then return false end

    self._lrpShipmentBusy = true
    self._lrpSpawning = true
    self.LifeRPShipmentNextUse = CurTime() + EJECT_DELAY
    self.LifeRPShipmentUser = activator
    self:SetNWBool("LifeRP.ShipmentSpawning", true)
    self:NextThink(CurTime())

    timer.Create(EJECT_TIMER_PREFIX .. self:EntIndex(), EJECT_DELAY, 1, function()
        if not IsValid(self) then return end
        local result = LifeRP.Core.Service("Inventory").EjectFromShipment(self.LifeRPInstanceId)
        self._lrpSpawning = false
        self._lrpShipmentBusy = false
        if IsValid(self) then self:SetNWBool("LifeRP.ShipmentSpawning", false) end
        if not result.ok then
            local user = self.LifeRPShipmentUser
            if IsValid(user) then LifeRP.Core.Notify(user, result.error.message, "error") end
        end
        self.LifeRPShipmentUser = nil
    end)
    return true
end

function ENT:Think()
    if not self._lrpSpawning then return false end
    local mins, maxs = self:OBBMins(), self:OBBMaxs()
    local origin = self:LocalToWorld((mins + maxs) * 0.5 + Vector(0, 0, (maxs.z - mins.z) * 0.5))
    local effect = EffectData()
    effect:SetOrigin(origin)
    effect:SetMagnitude(1)
    effect:SetScale(1)
    effect:SetRadius(2)
    util.Effect("Sparks", effect)
    self:NextThink(CurTime() + 0.05)
    return true
end

function ENT:StartTouch(entity)
    if not IsValid(entity) or entity:GetClass() ~= "liferp_shipment" then return end
    if entity == self or not self.LifeRPInstanceId then return end
    LifeRP.Core.Service("Inventory").MergeShipments(self, entity)
end

function ENT:OnTakeDamage(damageInfo)
    self:TakePhysicsDamage(damageInfo)
    LifeRP.Core.Service("Inventory").ApplyCrateDamage(self, damageInfo)
end

function ENT:OnRemove()
    timer.Remove(EJECT_TIMER_PREFIX .. self:EntIndex())
    local inventory = LifeRP.Core.Service("Inventory")
    if self._lrpRemoving then return end
    if self.LifeRPInstanceId then
        inventory.OnWorldEntityRemoved(self.LifeRPInstanceId)
    end
end
