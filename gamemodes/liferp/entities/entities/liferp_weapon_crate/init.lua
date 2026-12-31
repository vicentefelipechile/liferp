-- =========================================================================================================
-- LifeRP / entities/liferp_weapon_crate/init.lua
-- Server stolen weapon crate: police bring it back to its locker to unlock the package.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

function ENT:Initialize()
    local model = self.Model
    if not util.IsValidModel(model) then model = "models/props_junk/wood_crate001a.mdl" end
    self:SetModel(model)
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    self:SetNW2String("LifeRPPackageId", self.LifeRPPackageId or "")
    self:SetNW2String("LifeRPLockerId", self.LifeRPLockerId or "")
    self:SetNWString("LifeRP.WeaponModel", self.LifeRPWeaponModel or "")
    self:SetNWString("LifeRP.ItemName", self.LifeRPItemName or "Weapon crate")
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then physics:Wake() end
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    if not LifeRP.Core.ClaimUse(activator) then return false end

    local players = LifeRP.Core.Service("Players")
    local isPolice = players.HasCapability(activator, "police.arrest") == true
        or players.HasCapability(activator, "mayor.manage") == true
    if not isPolice then
        LifeRP.Core.Notify(activator, "Only police can return weapon crates.", "error")
        return false
    end

    local locker = nil
    for _, ent in ipairs(ents.FindByClass("liferp_weapon_locker")) do
        if IsValid(ent) and ent.LifeRPLockerId == self.LifeRPLockerId
            and ent:GetPos():Distance(activator:GetPos()) < 400 then
            locker = ent
            break
        end
    end
    if not IsValid(locker) then
        LifeRP.Core.Notify(activator, "No matching locker is nearby. Bring the crate to its locker.", "warning")
        return false
    end

    if locker.ReceiveCrate then locker:ReceiveCrate(self) end
    LifeRP.Core.Notify(activator, "Weapon crate returned. The locker slot is unlocked again.", "success")
    self:Remove()
    return true
end
