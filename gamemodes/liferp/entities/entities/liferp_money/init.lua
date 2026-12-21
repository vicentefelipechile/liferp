-- =========================================================================================================
-- LifeRP / entities/liferp_money/init.lua
-- Server dropped cash: physics and pickup. Economy owns the balance change.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local MONEY_MODEL = "models/props/cs_assault/money.mdl"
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
    local money = LifeRP and LifeRP.Core and LifeRP.Core.Service("economy.money_giver")
    if money and money.PickupMoney then
        local result = money.PickupMoney(activator, self)
        if type(result) == "table" and result.ok == false and LifeRP.Core.Notify then
            LifeRP.Core.Notify(activator, result.error and result.error.message or "Could not pick up the money.", "error")
        end
    end
    return true
end

function ENT:OnRemove()
    if self.LifeRPCollected then return end
    local money = LifeRP and LifeRP.Core and LifeRP.Core.Service("economy.money_giver")
    if money and money.OnMoneyRemoved then money.OnMoneyRemoved(self) end
end
