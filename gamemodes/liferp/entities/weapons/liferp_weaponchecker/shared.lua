-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_weaponchecker/shared.lua
-- Weapon checker (police): scans the looked-at player's weapons and license.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Weapon Checker"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = false
SWEP.AdminOnly = false

SWEP.Slot = 2
SWEP.SlotPos = 5
SWEP.ViewModel = "models/weapons/v_camera.mdl"
SWEP.WorldModel = "models/weapons/w_camera.mdl"
SWEP.UseHands = true
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = true

SWEP.Primary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = "none",
    Delay = 0.8,
}

SWEP.Secondary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = "none",
    Delay = 0.3,
}

function SWEP:Initialize()
    self:SetHoldType("normal")
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)
    if CLIENT then return end
    local owner = self.Owner
    if not IsValid(owner) or not owner:Alive() then return end

    local trace = owner:GetEyeTrace()
    local target = trace.Entity
    if not IsValid(target) or not target:IsPlayer() then
        LifeRP.Core.Notify(owner, "Look at a player to check their weapons.", "warning")
        return
    end
    if owner:GetPos():Distance(target:GetPos()) > 300 then
        LifeRP.Core.Notify(owner, "That player is too far away.", "warning")
        return
    end

    owner:EmitSound("ui/buttonclickrelease.wav", 65, 100, 0.6)
    local police = LifeRP.Core.Service("Police")
    if police and police.CheckWeapons then
        local result = police.CheckWeapons(owner, target)
        if result and not result.ok then
            LifeRP.Core.Notify(owner, result.error.message, "error")
        end
    end
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + self.Secondary.Delay)
end
