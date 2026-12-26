-- =========================================================================================================
-- LifeRP / entities/liferp_cheque/init.lua
-- Server cheque: physics and cash-in. Only the named recipient can collect it.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local CHEQUE_MODEL = "models/props_c17/paper01.mdl"
local CHEQUE_FALLBACK_MODEL = "models/props_lab/clipboard.mdl"

function ENT:Initialize()
    local model = util.IsValidModel(CHEQUE_MODEL) and CHEQUE_MODEL or CHEQUE_FALLBACK_MODEL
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
    local result = money.CashCheque(activator, self)
    if result.ok == false then
        LifeRP.Core.Notify(activator, result.error.message, "error")
    end
    return true
end

function ENT:OnRemove()
    if self.LifeRPCollected then return end
    LifeRP.Core.Service("economy.money_giver").OnChequeRemoved(self)
end
