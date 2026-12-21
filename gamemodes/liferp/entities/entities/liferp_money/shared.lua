-- =========================================================================================================
-- LifeRP / entities/liferp_money/shared.lua
-- Shared dropped-cash entity definition.
-- =========================================================================================================

ENT = ENT or {}
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Money"
ENT.Category = "LifeRP"
ENT.Spawnable = false
ENT.AdminOnly = true

function ENT:SetupDataTables()
    self:NetworkVar("Int", 0, "Amount")
end
