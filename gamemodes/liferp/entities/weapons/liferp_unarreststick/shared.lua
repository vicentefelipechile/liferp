-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_unarreststick/shared.lua
-- Police release baton (green): DarkRP-style swing; hit an arrested player to release them.
-- Right click switches to the arrest baton when owned.
-- =========================================================================================================

SWEP.Base = "liferp_stick_base"
SWEP.PrintName = "Release Baton"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = true
SWEP.AdminOnly = true
SWEP.Slot = 2
SWEP.SlotPos = 6
SWEP.StickColor = Color(0, 255, 0)
SWEP.StickRange = 110

function SWEP:DoAttack()
    if CLIENT then return end
    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:Alive() then return end
    if not LifeRP.Config.Get("police.baton_enabled") then return end
    if not LifeRP.Core.Service("Players").HasCapability(owner, "police.arrest") then
        LifeRP.Core.Notify(owner, "Only police can use the release baton.", "error")
        return
    end
    local target = self:FindTarget()
    if not IsValid(target) or not target:IsPlayer() then return end
    local flesh = self.FleshHitSounds[math.random(#self.FleshHitSounds)]
    if flesh then owner:EmitSound(flesh, 75, 100, 0.85) end
    local police = LifeRP.Core.Service("Police")
    local storage = LifeRP.Core.Service("Storage")
    local result = police.Release(owner, target, "Released by police baton", storage.GenerateId("release"))
    if not result.ok then
        LifeRP.Core.Notify(owner, result.error.message, "error")
    end
end

function SWEP:SecondaryAttack()
    if CLIENT then return end
    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:Alive() then return end
    if owner:HasWeapon("liferp_arreststick") then
        owner:SelectWeapon("liferp_arreststick")
    else
        LifeRP.Core.Notify(owner, "You do not have the arrest baton.", "warning")
    end
end
