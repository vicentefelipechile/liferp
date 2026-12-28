-- =========================================================================================================
-- LifeRP / entities/liferp_universal_ammo_crate/shared.lua
-- Universal ammo crate: 4 magazines of the held weapon, single use.
-- =========================================================================================================

ENT = ENT or {}
if (SERVER) then AddCSLuaFile() end

ENT.Type = "anim"
ENT.Base = "liferp_universal_ammo"
ENT.PrintName = "Universal Ammo Crate"
ENT.Category = "LifeRP"
ENT.Spawnable = false
ENT.AdminOnly = true
ENT.Model = Model("models/items/item_item_crate.mdl")
ENT.Mags = 4
ENT.MaxUses = 1
ENT.GiveSecondary = false
ENT.MaxReserveMags = 0
