-- =========================================================================================================
-- LifeRP / entities/liferp_donation_jar/init.lua
-- Server donation jar: physics, use and damage. Economy owns money and history.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local JAR_MODEL = "models/props_lab/jar01a.mdl"
local JAR_HEALTH = 100

function ENT:Initialize()
    self:SetModel(JAR_MODEL)
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    -- Engine damage dispatch needs entity health; the Lua counter alone is not enough.
    self:SetMaxHealth(JAR_HEALTH)
    self:SetHealth(self.LifeRPDonationJarHealth or JAR_HEALTH)
    self.LifeRPDonationJarHealth = self:Health()

    local physics = self:GetPhysicsObject()
    if IsValid(physics) then
        physics:Wake()
    end
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    local jars = LifeRP.Core.Service("economy.donation_jar")
    jars.Open(activator, self)
    return true
end

function ENT:OnTakeDamage(damageInfo)
    local jars = LifeRP.Core.Service("economy.donation_jar")
    jars.ApplyDamage(self, damageInfo)
end
