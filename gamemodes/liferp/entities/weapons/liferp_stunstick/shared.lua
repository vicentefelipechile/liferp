-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_stunstick/shared.lua
-- Police stunstick: DarkRP-style swing/hit effects plus freeze stun on hit.
-- =========================================================================================================

SWEP.Base = "liferp_stick_base"
SWEP.PrintName = "Stunstick"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = true
SWEP.AdminOnly = true
SWEP.Slot = 2
SWEP.SlotPos = 4
SWEP.StickColor = Color(0, 0, 255)
SWEP.StunOnHit = true
SWEP.StickRange = 90

function SWEP:DoAttack(dmg)
    if CLIENT then return end
    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:Alive() then return end
    if not LifeRP.Config.Get("police.stun_enabled") then return end
    if not LifeRP.Core.Service("Players").HasCapability(owner, "police.arrest") then
        LifeRP.Core.Notify(owner, "Only police can use the stunstick.", "error")
        return
    end
    local target = self:FindTarget()
    if not IsValid(target) then return end
    self:ApplyStickEffect(target, dmg)
end
