-- =========================================================================================================
-- LifeRP / entities/liferp_money/init.lua
-- Server dropped cash: physics and pickup. Economy owns the balance change.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local MONEY_MODEL = "models/props/cs_assault/Money.mdl"
local MONEY_FALLBACK_MODEL = "models/props_lab/box01a.mdl"

function ENT:Initialize()
    local model = util.IsValidModel(MONEY_MODEL) and MONEY_MODEL or MONEY_FALLBACK_MODEL
    self:SetModel(model)
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then physics:Wake() end
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    if not LifeRP.Core.ClaimUse(activator) then return false end
    local money = LifeRP.Core.Service("economy.money_giver")
    local result = money.PickupMoney(activator, self)
    if result.ok == false then
        LifeRP.Core.Notify(activator, result.error.message, "error")
    end
    return true
end

function ENT:OnRemove()
    if self.LifeRPCollected then return end
    LifeRP.Core.Service("economy.money_giver").OnMoneyRemoved(self)
end
