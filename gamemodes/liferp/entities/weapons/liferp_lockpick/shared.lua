-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_lockpick/shared.lua
-- Lockpick tool: hold primary fire on a door to force it (server owns the decision).
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Lockpick"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = false
SWEP.AdminOnly = false

SWEP.Slot = 2
SWEP.SlotPos = 3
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

local LOCK_TIME = 3
local LOCK_RANGE = 100

function SWEP:Initialize()
    self:SetHoldType("normal")
end

function SWEP:LookDoor()
    local owner = self.Owner
    if not IsValid(owner) then return nil end
    local trace = util.TraceLine({
        start = owner:GetShootPos(),
        endpos = owner:GetShootPos() + owner:GetAimVector() * LOCK_RANGE,
        filter = owner,
        mask = MASK_SOLID,
    })
    return trace.Entity
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)
    if CLIENT then return end
    local owner = self.Owner
    if not IsValid(owner) or not owner:Alive() then return end

    local target = self:LookDoor()
    if not IsValid(target) then return end

    if not self._lockTarget or self._lockTarget ~= target then
        self._lockTarget = target
        self._lockFinish = CurTime() + LOCK_TIME
        self._lockSoundAt = 0
        owner:EmitSound("physics/metal/metal_computer_impact_soft2.wav", 70, 100, 0.6)
    end
end

function SWEP:Think()
    if CLIENT or not self._lockTarget then return end
    local owner = self.Owner
    if not IsValid(owner) or not owner:Alive() or not owner:KeyDown(IN_ATTACK) then
        self._lockTarget = nil
        return
    end
    if self:LookDoor() ~= self._lockTarget then
        self._lockTarget = nil
        return
    end
    if CurTime() >= (self._lockSoundAt or 0) then
        self._lockSoundAt = CurTime() + 0.45
        owner:EmitSound("physics/metal/metal_barrel_impact_soft1.wav", 60, 110, 0.5)
    end
    if CurTime() < self._lockFinish then return end

    self._lockTarget = nil
    local properties = LifeRP.Core.Service("Properties")
    local storage = LifeRP.Core.Service("Storage")
    if properties and properties.ForceUnlock then
        local result = properties.ForceUnlock(owner, "lockpick", storage.GenerateId("lockpick"))
        if result and not result.ok then
            LifeRP.Core.Notify(owner, result.error.message, "error")
        end
    end
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + self.Secondary.Delay)
end
