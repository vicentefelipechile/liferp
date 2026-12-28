-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_medkit/shared.lua
-- Medical medkit: primary heals the aimed player, secondary heals yourself, in small ticks.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Medkit"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = true
SWEP.AdminOnly = true
SWEP.Slot = 2
SWEP.SlotPos = 7
SWEP.ViewModel = "models/weapons/v_crowbar.mdl"
SWEP.WorldModel = "models/weapons/w_crowbar.mdl"
SWEP.UseHands = true
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = true

SWEP.Primary = { ClipSize = -1, DefaultClip = -1, Automatic = true, Ammo = "none", Delay = 0.5 }
SWEP.Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = true, Ammo = "none", Delay = 0.5 }

local HEAL_RANGE = 150
local HEAL_AMOUNT = 10

function SWEP:Initialize()
    self:SetHoldType("normal")
end

function SWEP:HealTarget(target)
    local owner = self.Owner
    if not IsValid(owner) or not owner:Alive() then return false end
    if not LifeRP.Config.Get("players.medkit_enabled") then return false end
    if not LifeRP.Core.Service("Players").HasCapability(owner, "players.heal") then
        LifeRP.Core.Notify(owner, "Only medical jobs can use the medkit.", "error")
        return false
    end
    if not IsValid(target) or not target:IsPlayer() or not target:Alive() then return false end
    if target:Health() >= target:GetMaxHealth() then
        if target ~= owner then
            LifeRP.Core.Notify(owner, string.format("%s is already at full health.", target:Nick()), "warning")
        end
        return false
    end
    target:SetHealth(math.min(target:GetMaxHealth(), target:Health() + HEAL_AMOUNT))
    target:EmitSound("items/battery_pickup.wav", 70, 120, 0.5)
    if target ~= owner then
        LifeRP.Core.Notify(target, string.format("%s healed you.", owner:Nick()), "success")
    end
    return true
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)
    if CLIENT then return end
    local owner = self.Owner
    if not IsValid(owner) or not owner:Alive() then return end

    local trace = util.TraceLine({
        start = owner:GetShootPos(),
        endpos = owner:GetShootPos() + owner:GetAimVector() * HEAL_RANGE,
        filter = owner,
        mask = MASK_SOLID,
    })
    self:HealTarget(trace.Entity)
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + self.Secondary.Delay)
    if CLIENT then return end
    self:HealTarget(self.Owner)
end
