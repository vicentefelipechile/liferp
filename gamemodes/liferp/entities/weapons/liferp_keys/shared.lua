-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_keys/shared.lua
-- Keys: lock or unlock your door, knock on doors you do not own, and open the gestures menu with reload.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Keys"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = false
SWEP.AdminOnly = false
SWEP.LifeRPUtility = true

SWEP.Purpose = "Door keys."
SWEP.Instructions = "Left click to lock or knock\nRight click to unlock or knock\nReload to open the door menu"

SWEP.Slot = 1
SWEP.SlotPos = 2
SWEP.HoldType = "normal"
SWEP.ViewModel = "models/weapons/rainchu/v_nothing.mdl"
SWEP.WorldModel = "models/weapons/rainchu/w_nothing.mdl"
SWEP.UseHands = false
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = true

SWEP.Primary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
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

local KEY_RANGE = 140
local KEY_RANGE_SQR = KEY_RANGE * KEY_RANGE
local GEAR_SOUND_COUNT = 6
local UNLOCK_SOUND_DELAY = 0.9
local KNOCK_SOUND = "physics/wood/wood_crate_impact_hard2.wav"
local KNOCK_SOUND_ALT = "physics/wood/wood_crate_impact_hard3.wav"
local UNLOCK_SOUND = "doors/door_latch3.wav"

local function playLockAnimation(owner)
    if not IsValid(owner) then return end
    owner:EmitSound("npc/metropolice/gear" .. tostring(math.random(GEAR_SOUND_COUNT)) .. ".wav")
    timer.Simple(UNLOCK_SOUND_DELAY, function()
        if IsValid(owner) then owner:EmitSound(UNLOCK_SOUND) end
    end)
    owner:AnimRestartGesture(GESTURE_SLOT_ATTACK_AND_RELOAD, ACT_GMOD_GESTURE_ITEM_PLACE, true)
end

local function playKnock(owner, door, sound)
    if not IsValid(owner) then return end
    local emitter = IsValid(door) and door or owner
    emitter:EmitSound(sound, 80, math.random(90, 110))
    owner:AnimRestartGesture(GESTURE_SLOT_ATTACK_AND_RELOAD, ACT_HL2MP_GESTURE_RANGE_ATTACK_FIST, true)
end

local function clearLatches(self, owner)
    if not owner:KeyDown(IN_ATTACK) then self._lifeRPKeysPrimaryHeld = false end
    if not owner:KeyDown(IN_ATTACK2) then self._lifeRPKeysSecondaryHeld = false end
    if not owner:KeyDown(IN_RELOAD) then self._lifeRPKeysReloadHeld = false end
end

function SWEP:Initialize()
    self:SetHoldType(self.HoldType)
    self.LifeRPUtility = true
end

function SWEP:Deploy()
    self._lifeRPKeysPrimaryHeld = false
    self._lifeRPKeysSecondaryHeld = false
    self._lifeRPKeysReloadHeld = false
    return true
end

function SWEP:Holster()
    self._lifeRPKeysPrimaryHeld = false
    self._lifeRPKeysSecondaryHeld = false
    self._lifeRPKeysReloadHeld = false
    return true
end

function SWEP:Think()
    local owner = self:GetOwner()
    if not IsValid(owner) then return end
    if CLIENT and not IsFirstTimePredicted() then return end
    clearLatches(self, owner)
end

function SWEP:UseKeys(wantLocked, knockSound)
    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:Alive() then return end

    local trace = owner:GetEyeTrace()
    local door = trace.Entity
    if not IsValid(door) then return end
    if owner:EyePos():DistToSqr(trace.HitPos) > KEY_RANGE_SQR then return end

    local doors = LifeRP.Core.Service("Doors")
    if not doors.IsDoor(door) then return end

    local storage = LifeRP.Core.Service("Storage")
    local result = doors.SetLocked(owner, wantLocked, storage.GenerateId("keys"))
    if result.ok then
        playLockAnimation(owner)
        return
    end

    local code = result.error.code
    if code == "not_owned" or code == "not_owner" then
        playKnock(owner, door, knockSound)
    end
end

function SWEP:PrimaryAttack()
    if CLIENT and not IsFirstTimePredicted() then return end
    local now = CurTime()
    if now < self:GetNextPrimaryFire() then return end
    if self._lifeRPKeysPrimaryHeld then return end
    self._lifeRPKeysPrimaryHeld = true
    self:SetNextPrimaryFire(now + self.Primary.Delay)
    if CLIENT then return end
    self:UseKeys(true, KNOCK_SOUND)
end

function SWEP:SecondaryAttack()
    if CLIENT and not IsFirstTimePredicted() then return end
    local now = CurTime()
    if now < self:GetNextSecondaryFire() then return end
    if self._lifeRPKeysSecondaryHeld then return end
    self._lifeRPKeysSecondaryHeld = true
    self:SetNextSecondaryFire(now + self.Secondary.Delay)
    if CLIENT then return end
    self:UseKeys(false, KNOCK_SOUND_ALT)
end

function SWEP:Reload()
    if CLIENT then
        if not IsFirstTimePredicted() then return true end
        if self._lifeRPKeysReloadHeld then return true end
        self._lifeRPKeysReloadHeld = true
        if not LifeRP.Core.Service("doors").ToggleMenu() then
            LifeRP.UI.Notify("Look at a door to manage it.", "info")
        end
    end
    return true
end

if CLIENT then
    SWEP.WepSelectIcon = surface.GetTextureID("weapons/empty_hands")
    SWEP.BounceWeaponIcon = false

    function SWEP:DrawWeaponSelection(x, y, wide, tall, alpha)
        surface.SetDrawColor(255, 255, 255, alpha)
        surface.SetTexture(self.WepSelectIcon)
        local fsin = self.BounceWeaponIcon and math.sin(CurTime() * 10) * 5 or 0
        y = y + 10
        x = x + 10
        wide = wide - 20
        surface.DrawTexturedRect(x + fsin, y - fsin, wide - fsin * 2, (wide / 2) + fsin)
        self:PrintWeaponInfo(x + wide + 20, y + tall * 0.95, alpha)
    end
end
