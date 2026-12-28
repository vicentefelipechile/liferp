-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_locker_lockpick/shared.lua
-- Locker lockpick (grey crowbar): hold primary on a weapon locker to breach it slowly.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Locker Lockpick"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = false
SWEP.AdminOnly = false

SWEP.Slot = 2
SWEP.SlotPos = 6
SWEP.ViewModel = "models/weapons/v_crowbar.mdl"
SWEP.WorldModel = "models/weapons/w_crowbar.mdl"
SWEP.UseHands = true
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = true

SWEP.Primary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = true,
    Ammo = "none",
    Delay = 0.3,
}

SWEP.Secondary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = "none",
    Delay = 0.3,
}

local LOCK_TIME = 15
local LOCK_RANGE = 120

function SWEP:Initialize()
    self:SetHoldType("normal")
end

function SWEP:Deploy()
    if CLIENT then
        local vm = self:GetOwner():GetViewModel()
        if IsValid(vm) then vm:SetColor(Color(165, 165, 165, 255)) end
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

function SWEP:LookLocker()
    local owner = self.Owner
    if not IsValid(owner) then return nil end
    local trace = util.TraceLine({
        start = owner:GetShootPos(),
        endpos = owner:GetShootPos() + owner:GetAimVector() * LOCK_RANGE,
        filter = owner,
        mask = MASK_SOLID,
    })
    local ent = trace.Entity
    if IsValid(ent) and ent:GetClass() == "liferp_weapon_locker" then return ent end
    return nil
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)
    if CLIENT then return end
    local owner = self.Owner
    if not IsValid(owner) or not owner:Alive() then return end

    local target = self:LookLocker()
    if not IsValid(target) then
        LifeRP.Core.Notify(owner, "This lockpick only works on weapon lockers.", "warning")
        return
    end
    if not target:CanLockpick(owner) then
        LifeRP.Core.Notify(owner, "Your job cannot lockpick this locker.", "warning")
        return
    end

    if not self._lockTarget or self._lockTarget ~= target then
        self._lockTarget = target
        self._lockFinish = CurTime() + LOCK_TIME
        self._lockSoundAt = 0
        owner:EmitSound("physics/metal/metal_computer_impact_soft2.wav", 70, 90, 0.6)
    end
end

function SWEP:Think()
    if CLIENT or not self._lockTarget then return end
    local owner = self.Owner
    if not IsValid(owner) or not owner:Alive() or not owner:KeyDown(IN_ATTACK) then
        self._lockTarget = nil
        return
    end
    if self:LookLocker() ~= self._lockTarget then
        self._lockTarget = nil
        return
    end
    if CurTime() >= (self._lockSoundAt or 0) then
        self._lockSoundAt = CurTime() + 0.5
        owner:EmitSound("physics/metal/metal_barrel_impact_soft1.wav", 60, 100, 0.5)
    end
    if CurTime() < self._lockFinish then return end

    local locker = self._lockTarget
    self._lockTarget = nil
    if IsValid(locker) and locker.BreachLocker then
        locker:BreachLocker()
        LifeRP.Core.Notify(owner, "Locker breached! Take what you can before police arrive.", "warning")
    end
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + self.Secondary.Delay)
end

if CLIENT then
    function SWEP:DrawHUD()
        local locker = self:LookLocker()
        if not IsValid(locker) then return end
        local owner = self:GetOwner()
        local cracking = IsValid(owner) and owner:KeyDown(IN_ATTACK)
        local text = cracking and "Lockpicking locker..." or "Hold primary attack to lockpick"
        local cx, cy = ScrW() * 0.5, ScrH() * 0.62
        draw.SimpleTextOutlined(text, "DermaDefaultBold", cx, cy, Color(255, 255, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 1, Color(0, 0, 0))

        local size, arm = 26, 10
        surface.SetDrawColor(255, 255, 255, 220)
        surface.DrawLine(cx - size - arm, cy - size, cx - size, cy - size)
        surface.DrawLine(cx - size, cy - size, cx - size, cy - size + arm)
        surface.DrawLine(cx + size, cy - size, cx + size + arm, cy - size)
        surface.DrawLine(cx + size, cy - size, cx + size, cy - size + arm)
        surface.DrawLine(cx - size - arm, cy + size, cx - size, cy + size)
        surface.DrawLine(cx - size, cy + size, cx - size, cy + size - arm)
        surface.DrawLine(cx + size, cy + size, cx + size + arm, cy + size)
        surface.DrawLine(cx + size, cy + size, cx + size, cy + size - arm)
    end
end
