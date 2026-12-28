-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_pocket/shared.lua
-- DarkRP-style pocket tool (slot 2). The server owns every store/drop decision;
-- this file only forwards the attacks to the Inventory service.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Pocket"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = false
SWEP.AdminOnly = false

SWEP.Slot = 1
SWEP.SlotPos = 1
SWEP.ViewModel = "models/weapons/v_crowbar.mdl"
SWEP.WorldModel = "models/weapons/w_crowbar.mdl"
SWEP.UseHands = true
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = true

SWEP.Primary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = "none",
    Delay = 0.4,
}

SWEP.Secondary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = "none",
    Delay = 0.4,
}

function SWEP:Initialize()
    self:SetHoldType("normal")
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)
    if CLIENT then return end
    local inventory = LifeRP.Core.Service("Inventory")
    inventory.PocketStore(self.Owner)
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + self.Secondary.Delay)
    if CLIENT then return end
    local inventory = LifeRP.Core.Service("Inventory")
    inventory.PocketDrop(self.Owner)
end

function SWEP:Think()
    -- Reload() repeats every tick while +reload is held; clear the latch
    -- only on release so one hold = one inventory toggle.
    if CLIENT and IsFirstTimePredicted() and IsValid(self.Owner) and not self.Owner:KeyDown(IN_RELOAD) then
        self._lifeRPReloadHeld = false
    end
end

function SWEP:Reload()
    if CLIENT then
        if not IsFirstTimePredicted() then return end
        if self._lifeRPReloadHeld then return end
        self._lifeRPReloadHeld = true
        LifeRP.UI.InventoryKey()
    end
end
