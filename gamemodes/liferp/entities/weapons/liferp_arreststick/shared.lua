-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_arreststick/shared.lua
-- Police arrest baton: DarkRP-style swing; hit an arrestable player to arrest them.
-- Right click switches to the release baton when owned.
-- =========================================================================================================

SWEP.Base = "liferp_stick_base"
SWEP.PrintName = "Arrest Baton"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = true
SWEP.AdminOnly = true
SWEP.Slot = 2
SWEP.SlotPos = 5
SWEP.StickColor = Color(255, 0, 0)
SWEP.StickRange = 110

function SWEP:DoAttack()
    if CLIENT then return end
    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:Alive() then return end
    if not LifeRP.Config.Get("police.baton_enabled") then return end
    if not LifeRP.Core.Service("Players").HasCapability(owner, "police.arrest") then
        LifeRP.Core.Notify(owner, "Only police can use the arrest baton.", "error")
        return
    end
    local target = self:FindTarget()
    if not IsValid(target) or not target:IsPlayer() then return end
    local flesh = self.FleshHitSounds[math.random(#self.FleshHitSounds)]
    if flesh then owner:EmitSound(flesh, 75, 100, 0.85) end
    local police = LifeRP.Core.Service("Police")
    local storage = LifeRP.Core.Service("Storage")
    local result = police.Arrest(owner, target, "Arrested by police baton", storage.GenerateId("arrest"))
    if not result.ok then
        LifeRP.Core.Notify(owner, result.error.message, "error")
    end
end

function SWEP:SecondaryAttack()
    if CLIENT then return end
    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:Alive() then return end
    if owner:HasWeapon("liferp_unarreststick") then
        owner:SelectWeapon("liferp_unarreststick")
    else
        LifeRP.Core.Notify(owner, "You do not have the release baton.", "warning")
    end
end
