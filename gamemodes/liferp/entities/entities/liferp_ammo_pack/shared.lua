-- =========================================================================================================
-- LifeRP / entities/liferp_ammo_pack/shared.lua
-- Tactical ammo pack: 5 uses of 1 magazine (plus secondary), reserve capped at 6 magazines.
-- =========================================================================================================

ENT = ENT or {}
if (SERVER) then AddCSLuaFile() end

ENT.Type = "anim"
ENT.Base = "liferp_universal_ammo"
ENT.PrintName = "Ammo Pack"
ENT.Category = "LifeRP"
ENT.Spawnable = false
ENT.AdminOnly = true
ENT.Model = Model("models/codbo6/other/ammobag.mdl")
ENT.Mags = 1
ENT.MaxUses = 5
ENT.GiveSecondary = true
ENT.MaxReserveMags = 6
