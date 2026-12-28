-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_arreststick/shared.lua
-- Police arrest baton: hit a player in range to arrest them through the Police service.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Arrest Baton"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = true
SWEP.AdminOnly = true
SWEP.Slot = 2
SWEP.SlotPos = 5
SWEP.ViewModel = "models/weapons/v_stunstick.mdl"
SWEP.WorldModel = "models/weapons/w_stunstick.mdl"
SWEP.UseHands = true
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = true

SWEP.Primary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none", Delay = 0.6 }
SWEP.Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none", Delay = 0.3 }

local ARREST_RANGE = 120

function SWEP:Initialize()
    self:SetHoldType("melee")
    self:SetColor(Color(255, 70, 60, 255))
end

function SWEP:Deploy()
    if CLIENT then
        local vm = self:GetOwner():GetViewModel()
        if IsValid(vm) then vm:SetColor(Color(255, 70, 60, 255)) end
    end
    return true
end

function SWEP:Holster()
    if CLIENT then
        local vm = self:GetOwner():GetViewModel()
        if IsValid(vm) then vm:SetColor(Color(255, 255, 255, 255)) end
    end
    return true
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
    if not LifeRP.Config.Get("police.baton_enabled") then return end

    local trace = util.TraceLine({
        start = owner:GetShootPos(),
        endpos = owner:GetShootPos() + owner:GetAimVector() * ARREST_RANGE,
        filter = owner,
        mask = MASK_SOLID,
    })
    local target = trace.Entity
    if not IsValid(target) or not target:IsPlayer() or target == owner then return end

    local police = LifeRP.Core.Service("Police")
    local storage = LifeRP.Core.Service("Storage")
    local result = police.Arrest(owner, target, "Arrested by police baton", storage.GenerateId("arrest"))
    if not result.ok then
        LifeRP.Core.Notify(owner, result.error.message, "error")
    end
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + self.Secondary.Delay)
end
