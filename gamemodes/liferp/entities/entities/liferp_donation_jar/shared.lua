-- =========================================================================================================
-- LifeRP / entities/liferp_donation_jar/shared.lua
-- Shared donation jar entity definition.
-- =========================================================================================================

ENT = ENT or {}
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "LifeRP placeable"
ENT.Category = "LifeRP"
ENT.Spawnable = false
ENT.AdminOnly = true
ENT.IsLifeRPDonationJar = true

function ENT:SetupDataTables()
    self:NetworkVar("String", 0, "OwnerName")
    self:NetworkVar("String", 1, "JarId")
    self:NetworkVar("String", 2, "JarTitle")
end
