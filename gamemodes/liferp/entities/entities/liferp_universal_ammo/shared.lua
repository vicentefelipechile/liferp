-- =========================================================================================================
-- LifeRP / entities/liferp_universal_ammo/shared.lua
-- Shared definition of universal ammo resupply piles (2 magazines of the held weapon).
-- =========================================================================================================

ENT = ENT or {}
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Universal Ammo Pile"
ENT.Category = "LifeRP"
ENT.Spawnable = false
ENT.AdminOnly = true
ENT.Model = Model("models/items/boxsrounds.mdl")
ENT.Mags = 2
ENT.MaxUses = 1
ENT.GiveSecondary = false
ENT.MaxReserveMags = 0
