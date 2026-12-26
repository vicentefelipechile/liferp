-- =========================================================================================================
-- LifeRP / entities/liferp_radio_camera/shared.lua
-- Shared broadcast camera entity definition.
-- =========================================================================================================

ENT = ENT or {}
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Broadcast Camera"
ENT.Category = "LifeRP"
ENT.Spawnable = false
ENT.AdminOnly = true

function ENT:SetupDataTables()
    self:NetworkVar("String", 0, "RadioId")
    self:NetworkVar("String", 1, "OwnerName")
    self:NetworkVar("Bool", 0, "Powered")
end
