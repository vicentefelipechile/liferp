-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_weaponchecker/shared.lua
-- Weapon checker (police): checks ONLY the holder's own inventory for illegal weapons.
-- Visuals reuse the empty-hands SWEP setup (invisible model, empty-hands icon).
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Weapon Checker"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = false
SWEP.AdminOnly = false

SWEP.Slot = 2
SWEP.SlotPos = 4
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
    self:SetHoldType(self.HoldType or "normal")
end

function SWEP:Deploy()
    return true
end

function SWEP:Holster()
    return true
end

function SWEP:Reload()
    return false
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + (self.Primary.Delay or 0.8))
    self:SetNextSecondaryFire(CurTime() + (self.Primary.Delay or 0.8))
    if CLIENT then return end
    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:Alive() then return end

    owner:EmitSound("ui/buttonclickrelease.wav", 60, 100, 0.6)
    local police = LifeRP.Core.Service("Police")
    if not police or not police.CheckWeapons then
        LifeRP.Core.Notify(owner, "The weapon checker is unavailable right now.", "error")
        return
    end
    local result = police.CheckWeapons(owner, owner)
    local message
    local kind = "success"
    if not result or not result.ok then
        message = result and result.error and result.error.message or "Could not check your inventory."
        kind = "error"
    else
        local data = result.data or {}
        message = data.message or "No tienes armas catalogadas como ilegales."
        if data.hasIllegal then kind = "warning" end
    end
    if type(message) == "string" and message ~= "" then
        LifeRP.Core.Notify(owner, message, kind)
        owner:PrintMessage(HUD_PRINTCENTER, message)
    end
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + (self.Secondary.Delay or 0.3))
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
