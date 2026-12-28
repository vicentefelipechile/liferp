-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_stunstick/shared.lua
-- Police stunstick: one melee hit freezes the target for the configured stun duration.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Stunstick"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = true
SWEP.AdminOnly = true
SWEP.Slot = 2
SWEP.SlotPos = 4
SWEP.ViewModel = "models/weapons/v_stunstick.mdl"
SWEP.WorldModel = "models/weapons/w_stunstick.mdl"
SWEP.UseHands = true
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = true

SWEP.Primary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none", Delay = 0.8 }
SWEP.Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none", Delay = 0.3 }

local STUN_RANGE = 90

function SWEP:Initialize()
    self:SetHoldType("melee")
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)
    if CLIENT then
        local vm = self:GetOwner():GetViewModel()
        if IsValid(vm) and ACT_VM_SWINGMELEE then vm:SendViewModelMatchingSequence(ACT_VM_SWINGMELEE) end
        if file.Exists("weapons/stunstick/stunstick_swing1.wav", "GAME") then
            self:GetOwner():EmitSound("weapons/stunstick/stunstick_swing1.wav", 60, 100, 0.5)
        end
        return
    end
    local owner = self.Owner
    if not IsValid(owner) or not owner:Alive() then return end
    if not LifeRP.Config.Get("police.stun_enabled") then return end
    if not LifeRP.Core.Service("Players").HasCapability(owner, "police.arrest") then
        LifeRP.Core.Notify(owner, "Only police can use the stunstick.", "error")
        return
    end

    local trace = util.TraceLine({
        start = owner:GetShootPos(),
        endpos = owner:GetShootPos() + owner:GetAimVector() * STUN_RANGE,
        filter = owner,
        mask = MASK_SOLID,
    })
    local target = trace.Entity
    if not IsValid(target) or not target:IsPlayer() or target == owner or not target:Alive() then return end

    local duration = LifeRP.Config.Get("police.stun_duration")
    target:EmitSound("ambient/energy/zap1.wav", 80, 100, 0.7)
    target:Freeze(true)
    timer.Simple(duration, function()
        if IsValid(target) then target:Freeze(false) end
    end)
    LifeRP.Core.Notify(target, "You were stunned by police.", "warning")
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + self.Secondary.Delay)
end
