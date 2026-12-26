-- =========================================================================================================
-- LifeRP / entities/liferp_radio_station/shared.lua
-- Shared radio station entity definition.
-- =========================================================================================================

ENT = ENT or {}
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Radio Station"
ENT.Category = "LifeRP"
ENT.Spawnable = false
ENT.AdminOnly = true

function ENT:SetupDataTables()
    self:NetworkVar("String", 0, "RadioId")
    self:NetworkVar("String", 1, "OwnerName")
    self:NetworkVar("Bool", 0, "Powered")
end
