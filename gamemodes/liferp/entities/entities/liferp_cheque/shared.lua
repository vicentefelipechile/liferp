-- =========================================================================================================
-- LifeRP / entities/liferp_cheque/shared.lua
-- Shared named cheque entity definition.
-- =========================================================================================================

ENT = ENT or {}
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Cheque"
ENT.Category = "LifeRP"
ENT.Spawnable = false
ENT.AdminOnly = true

function ENT:SetupDataTables()
    self:NetworkVar("Int", 0, "Amount")
    self:NetworkVar("String", 0, "RecipientName")
    self:NetworkVar("String", 1, "WriterName")
end
