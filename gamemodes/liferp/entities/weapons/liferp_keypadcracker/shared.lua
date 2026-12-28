-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_keypadcracker/shared.lua
-- Keypad cracker: hold primary on a keypad to crack it; success grants access through the keypad itself.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Keypad Cracker"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = true
SWEP.AdminOnly = true
SWEP.Slot = 2
SWEP.SlotPos = 8
SWEP.ViewModel = "models/weapons/v_crowbar.mdl"
SWEP.WorldModel = "models/weapons/w_crowbar.mdl"
SWEP.UseHands = true
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = true

SWEP.Primary = { ClipSize = -1, DefaultClip = -1, Automatic = true, Ammo = "none", Delay = 0.3 }
SWEP.Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none", Delay = 0.3 }

local CRACK_RANGE = 120
local KEYPAD_CLASSES = { keypad = true, keypad_wire = true }

function SWEP:Initialize()
    self:SetHoldType("normal")
end

function SWEP:LookKeypad()
    local owner = self.Owner
    if not IsValid(owner) then return nil end
    local trace = util.TraceLine({
        start = owner:GetShootPos(),
        endpos = owner:GetShootPos() + owner:GetAimVector() * CRACK_RANGE,
        filter = owner,
        mask = MASK_SOLID,
    })
    local ent = trace.Entity
    if IsValid(ent) and KEYPAD_CLASSES[ent:GetClass()] then return ent end
    return nil
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)
    if CLIENT then return end
    local owner = self.Owner
    if not IsValid(owner) or not owner:Alive() then return end
    if not LifeRP.Config.Get("police.keypad_cracker_enabled") then return end

    local target = self:LookKeypad()
    if not IsValid(target) then
        LifeRP.Core.Notify(owner, "This cracker only works on keypads.", "warning")
        return
    end

    if not self._crackTarget or self._crackTarget ~= target then
        self._crackTarget = target
        self._crackFinish = CurTime() + LifeRP.Config.Get("police.keypad_crack_time")
        self._crackSoundAt = 0
        owner:EmitSound("physics/metal/metal_computer_impact_soft2.wav", 70, 90, 0.6)
    end
end

function SWEP:Think()
    if CLIENT or not self._crackTarget then return end
    local owner = self.Owner
    if not IsValid(owner) or not owner:Alive() or not owner:KeyDown(IN_ATTACK) then
        self._crackTarget = nil
        return
    end
    if self:LookKeypad() ~= self._crackTarget then
        self._crackTarget = nil
        return
    end
    if CurTime() < self._crackSoundAt then return end
    self._crackSoundAt = CurTime() + 0.5
    owner:EmitSound("physics/metal/metal_barrel_impact_soft1.wav", 60, 100, 0.5)
    if CurTime() < self._crackFinish then return end

    local keypad = self._crackTarget
    self._crackTarget = nil
    if not IsValid(keypad) then return end

    local granted = math.random(100) <= LifeRP.Config.Get("police.keypad_crack_chance")
    keypad:Process(granted)
    LifeRP.Core.Notify(owner, granted and "Keypad cracked: access granted." or "The crack failed: access denied.", granted and "success" or "error")

    local keypadOwner = keypad:GetKeypadOwner()
    if IsValid(keypadOwner) and keypadOwner ~= owner then
        LifeRP.Core.Notify(keypadOwner, granted and "Someone cracked your keypad!" or "Someone failed to crack your keypad.", "warning")
    end
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + self.Secondary.Delay)
end
