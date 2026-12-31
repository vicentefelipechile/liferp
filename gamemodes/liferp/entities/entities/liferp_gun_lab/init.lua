-- =========================================================================================================
-- LifeRP / entities/liferp_gun_lab/init.lua
-- Server gun lab: anyone pays the lab cost and receives an assembled weapon;
-- the price is credited to the lab owner.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local GUN_COST = 100
local GUN_CLASS = "tfa_cso_pp2000"
local USE_COOLDOWN = 5
local HEALTH = 200

function ENT:Initialize()
    self:SetModel(util.IsValidModel(self.Model) and self.Model or "models/props_c17/lockers001a.mdl")
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    self:SetHealth(HEALTH)
    self.NextUse = 0
    self:SetNWFloat("LifeRP.GunLabCooldown", 0)
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then physics:Wake() end
    self:NextThink(CurTime() + 1)
end

function ENT:Think()
    self:SetNWFloat("LifeRP.GunLabCooldown", math.max(0, (self.NextUse or 0) - CurTime()))
    self:NextThink(CurTime() + 1)
    return true
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    if not LifeRP.Core.ClaimUse(activator) then return false end
    if CurTime() < self.NextUse then return false end

    local players = LifeRP.Core.Service("Players")
    local character = players.GetCharacter(activator)
    if not character then
        LifeRP.Core.Notify(activator, "Select a character first.", "error")
        return false
    end
    if character.arrested then
        LifeRP.Core.Notify(activator, "You cannot use the gun lab while arrested.", "error")
        return false
    end

    local economy = LifeRP.Core.Service("Economy")
    local storage = LifeRP.Core.Service("Storage")
    local ok = pcall(economy.Debit, character.id, GUN_COST, "Gun lab purchase", storage.GenerateId("gunlab"), activator)
    if not ok then
        LifeRP.Core.Notify(activator, string.format("You need %d to assemble a weapon here.", GUN_COST), "error")
        return false
    end
    self.NextUse = CurTime() + USE_COOLDOWN

    local wep = ents.Create(GUN_CLASS)
    if not IsValid(wep) then
        pcall(economy.Credit, character.id, GUN_COST, "Gun lab refund", storage.GenerateId("gunlabrefund"), Core.Console)
        LifeRP.Core.Notify(activator, "The lab failed to assemble a weapon. Refunded.", "error")
        return false
    end
    wep:SetPos(self:GetPos() + Vector(0, 0, 45))
    wep:SetAngles(Angle(0, activator:EyeAngles().y, 0))
    wep:Spawn()
    wep:Activate()

    if self.LifeRPCharacterId and self.LifeRPCharacterId ~= character.id then
        pcall(economy.Credit, self.LifeRPCharacterId, GUN_COST, "Gun lab sale", storage.GenerateId("gunlabsale"), Core.Console)
    end

    self:EmitSound("weapons/357/357_spin1.wav", 65, 100, 0.7)
    LifeRP.Core.Notify(activator, "Assembled a PP-2000. Paid $" .. GUN_COST .. ".", "success")
    return true
end

function ENT:OnTakeDamage(dmginfo)
    if self:Health() <= 0 then return end
    self:SetHealth(self:Health() - dmginfo:GetDamage())
    if self:Health() <= 0 then self:Remove() end
end
