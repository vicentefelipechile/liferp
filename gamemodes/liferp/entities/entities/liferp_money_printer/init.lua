-- =========================================================================================================
-- LifeRP / entities/liferp_money_printer/init.lua
-- Server money printer: prints cash piles, overheats and can be destroyed for a reward.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local PRINT_INTERVAL = 20
local PRINT_AMOUNT = 50
local HEAT_PER_PRINT = 16
local COOL_PER_SECOND = 0.6
local SPARK_HEAT = 70
local DESTROY_REWARD = 400
local HEALTH = 150

function ENT:Initialize()
    self:SetModel(util.IsValidModel(self.Model) and self.Model or "models/props_junk/wood_crate001a.mdl")
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    self:SetHealth(HEALTH)
    self.Heat = 0
    self.NextPrint = CurTime() + PRINT_INTERVAL
    self:SetNWFloat("LifeRP.PrinterHeat", 0)
    self:SetNWFloat("LifeRP.PrinterNext", PRINT_INTERVAL)
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then physics:Wake() end
    self:NextThink(CurTime() + 1)
end

function ENT:OwnerPly()
    if self.CPPIGetOwner then
        local owner = self:CPPIGetOwner()
        if IsValid(owner) then return owner end
    end
    return nil
end

function ENT:ExplodeOverheated()
    local pos = self:GetPos() + Vector(0, 0, 20)
    local effect = EffectData()
    effect:SetOrigin(pos)
    util.Effect("Explosion", effect)
    util.BlastDamage(self, self, pos, 220, 60)
    self:EmitSound("weapons/explode5.wav", 90, 100, 1)
    local owner = self:OwnerPly()
    if IsValid(owner) then
        LifeRP.Core.Notify(owner, "Your money printer overheated and exploded!", "warning")
    end
    self:Remove()
end

function ENT:Think()
    self.Heat = math.max(0, self.Heat - COOL_PER_SECOND)

    if self.Heat >= SPARK_HEAT then
        local effect = EffectData()
        effect:SetOrigin(self:GetPos() + Vector(0, 0, 30))
        util.Effect("Sparks", effect)
    end

    if CurTime() >= self.NextPrint then
        self.NextPrint = CurTime() + PRINT_INTERVAL
        self.Heat = self.Heat + HEAT_PER_PRINT
        local pile = ents.Create("liferp_money")
        if IsValid(pile) then
            pile:SetPos(self:GetPos() + Vector(math.random(-30, 30), math.random(-30, 30), 40))
            pile:SetAmount(PRINT_AMOUNT)
            pile:Spawn()
            self:EmitSound("buttons/button14.wav", 55, 100, 0.5)
        end
        if self.Heat >= 100 then
            self:ExplodeOverheated()
            return false
        end
    end

    self:SetNWFloat("LifeRP.PrinterHeat", self.Heat)
    self:SetNWFloat("LifeRP.PrinterNext", math.max(0, self.NextPrint - CurTime()))
    self:NextThink(CurTime() + 1)
    return true
end

function ENT:OnTakeDamage(dmginfo)
    if self:Health() <= 0 then return end
    self:SetHealth(self:Health() - dmginfo:GetDamage())
    if self:Health() > 0 then return end

    local attacker = dmginfo:GetAttacker()
    local owner = self:OwnerPly()
    if IsValid(attacker) and attacker:IsPlayer() and attacker ~= owner then
        local players = LifeRP.Core.Service("Players")
        local character = players.GetCharacter(attacker)
        if character then
            local economy = LifeRP.Core.Service("Economy")
            local storage = LifeRP.Core.Service("Storage")
            local ok = pcall(economy.Credit, character.id, DESTROY_REWARD, "Money printer destroyed",
                storage.GenerateId("printerreward"), attacker)
            if ok then
                LifeRP.Core.Notify(attacker, string.format("You destroyed a money printer and earned %d.", DESTROY_REWARD), "success")
            end
        end
    end
    if IsValid(owner) and owner ~= attacker then
        LifeRP.Core.Notify(owner, "Your money printer was destroyed!", "warning")
    end
    self:Remove()
end
