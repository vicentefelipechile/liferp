-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_ram/shared.lua
-- Door ram (police): instant forced entry on the door being looked at.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Door Ram"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = false
SWEP.AdminOnly = false

SWEP.Slot = 2
SWEP.SlotPos = 4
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
    Delay = 1.2,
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
    if not IsValid(trace.Entity) or owner:GetPos():Distance(trace.HitPos) > 120 then
        LifeRP.Core.Notify(owner, "Look at a door within reach.", "warning")
        return
    end

    owner:EmitSound("physics/metal/metal_barrel_impact_hard1.wav", 80, 90, 0.8)
    local properties = LifeRP.Core.Service("Properties")
    local storage = LifeRP.Core.Service("Storage")
    if properties and properties.ForceUnlock then
        local result = properties.ForceUnlock(owner, "ram", storage.GenerateId("ram"))
        if result and not result.ok then
            LifeRP.Core.Notify(owner, result.error.message, "error")
        end
    end
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + self.Secondary.Delay)
end
