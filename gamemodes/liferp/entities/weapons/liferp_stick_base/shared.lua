-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_stick_base/shared.lua
-- Shared police baton base modeled after DarkRP's stick_base/stunstick:
-- swing animations, swing/hit sounds, colour material, knockback, flash and stun.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Police Baton Base"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = false
SWEP.AdminOnly = true

SWEP.Slot = 2
SWEP.SlotPos = 4
SWEP.ViewModel = "models/weapons/v_stunbaton.mdl"
SWEP.WorldModel = "models/weapons/w_stunbaton.mdl"
SWEP.ViewModelFOV = 62
SWEP.ViewModelFlip = false
SWEP.UseHands = false
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = false
SWEP.HoldType = "melee"
SWEP.StickColor = Color(255, 255, 255)
SWEP.StickRange = 90
SWEP.StunOnHit = false

SWEP.Primary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = "none",
    Delay = 0.51,
}
SWEP.Secondary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = "none",
    Delay = 0.51,
}

SWEP.SwingSounds = {
    "weapons/stunstick/stunstick_swing1.wav",
    "weapons/stunstick/stunstick_swing2.wav",
}
SWEP.ImpactSounds = {
    "weapons/stunstick/stunstick_impact1.wav",
    "weapons/stunstick/stunstick_impact2.wav",
}
SWEP.FleshHitSounds = {
    "weapons/stunstick/stunstick_fleshhit1.wav",
    "weapons/stunstick/stunstick_fleshhit2.wav",
}

local STICK_MATERIAL_COLORS = {
    liferp_stunstick = Color(25, 80, 255, 255),
    liferp_arreststick = Color(255, 20, 20, 255),
    liferp_unarreststick = Color(20, 255, 20, 255),
}

local function createStickMaterial(class, color)
    return CreateMaterial("liferp/" .. class, "VertexLitGeneric", {
        ["$basetexture"] = "models/debug/debugwhite",
        ["$surfaceprop"] = "metal",
        ["$envmap"] = "env_cubemap",
        ["$envmaptint"] = "[ .5 .5 .5 ]",
        ["$selfillum"] = "0",
        ["$halflambert"] = "1",
        ["$model"] = "1",
    }):SetVector("$color2", color:ToVector())
end

if CLIENT then
    for class, color in pairs(STICK_MATERIAL_COLORS) do
        createStickMaterial(class, color)
    end
end

local function ensureStickMaterial(class, color)
    color = STICK_MATERIAL_COLORS[class] or color
    local material = Material("liferp/" .. class)
    if material and not material:IsError() then
        material:SetVector("$color2", color:ToVector())
        return material
    end
    return createStickMaterial(class, color)
end

local function randomSound(list)
    if type(list) ~= "table" or #list == 0 then return nil end
    return list[math.random(#list)]
end

function SWEP:Initialize()
    self:SetHoldType("melee")
    if CLIENT then
        ensureStickMaterial(self:GetClass(), self.StickColor)
    end
end

function SWEP:Deploy()
    self._SwingUntil = nil
    self:SetHoldType("normal")
    if CLIENT then
        ensureStickMaterial(self:GetClass(), self.StickColor)
        local owner = self:GetOwner()
        local vm = IsValid(owner) and owner:GetViewModel() or nil
        if IsValid(vm) then
            local idle = vm:LookupSequence("idle01")
            if idle and idle >= 0 then vm:SendViewModelMatchingSequence(idle) end
        end
    end
    if SERVER then
        self:SetMaterial("!liferp/" .. self:GetClass())
    end
    return true
end

function SWEP:Holster()
    self._SwingUntil = nil
    self:SetHoldType("melee")
    if CLIENT then
        local owner = self:GetOwner()
        local vm = IsValid(owner) and owner:GetViewModel() or nil
        if IsValid(vm) then vm:SetSubMaterial() end
    end
    if SERVER then
        self:SetMaterial()
    end
    return true
end

function SWEP:OnRemove()
    if CLIENT then
        local owner = self:GetOwner()
        local vm = IsValid(owner) and owner:GetViewModel() or nil
        if IsValid(vm) then vm:SetSubMaterial() end
    end
    if SERVER then
        self:SetMaterial()
    end
end

function SWEP:PreDrawViewModel(vm)
    if not IsValid(vm) then return end
    local mat = "!liferp/" .. self:GetClass()
    local materials = vm:GetMaterials()
    local count = type(materials) == "table" and #materials or 0
    vm:SetColor(Color(255, 255, 255, 255))
    for i = 0, math.max(count - 1, 15) do
        vm:SetSubMaterial(i, mat)
    end
end

function SWEP:ViewModelDrawn(vm)
    if not IsValid(vm) then return end
    vm:SetSubMaterial()
end

function SWEP:Think()
    if self._SwingUntil and CurTime() >= self._SwingUntil then
        self._SwingUntil = nil
        if CLIENT then
            self:SendWeaponAnim(ACT_VM_IDLE)
        end
    end
end

function SWEP:StartSwing()
    local owner = self:GetOwner()
    if not IsValid(owner) then return false end
    local now = CurTime()
    local delay = (self.Primary and tonumber(self.Primary.Delay)) or 0.51
    if now < (self:GetNextPrimaryFire() or 0) then return false end

    self:SetHoldType("melee")
    self._SwingUntil = now + math.max(0.4, delay * 0.85)
    self:SetNextPrimaryFire(now + delay)
    self:SetNextSecondaryFire(now + delay)
    self:SendWeaponAnim(ACT_VM_HITCENTER)

    if SERVER then
        owner:SetAnimation(PLAYER_ATTACK1)
        local swing = randomSound(self.SwingSounds)
        if swing then self:EmitSound(swing, 75, 100, 0.85) end
    end
    return true
end

function SWEP:FindTarget()
    if CLIENT then return nil end
    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:Alive() then return nil end
    local startPos = owner:EyePos()
    local endPos = startPos + owner:GetAimVector() * (self.StickRange or 90)

    owner:LagCompensation(true)
    local trace = util.TraceLine({ start = startPos, endpos = endPos, filter = { owner }, mask = MASK_SHOT })
    local ent = trace.Entity
    if not IsValid(ent) or not (ent:IsPlayer() or ent:IsNPC() or (ent.IsVehicle and ent:IsVehicle())) then
        local hull = util.TraceHull({
            start = startPos, endpos = endPos,
            mins = Vector(-6, -6, -6), maxs = Vector(6, 6, 6),
            filter = { owner }, mask = MASK_SHOT,
        })
        if hull.Hit and IsValid(hull.Entity) then ent = hull.Entity end
    end
    owner:LagCompensation(false)
    if not IsValid(ent) or ent == owner then return nil end
    if ent:IsPlayer() and not ent:Alive() then return nil end
    if ent:IsPlayer() or ent:IsNPC() or (ent.IsVehicle and ent:IsVehicle()) then return ent end
    return nil
end

function SWEP:StunPlayer(target)
    if not IsValid(target) or not target:IsPlayer() or not target:Alive() then return end
    local duration = tonumber(LifeRP.Config.Get("police.stun_duration")) or 4
    target._LifeRPStunUntil = CurTime() + duration
    target:Freeze(true)
    target:ScreenFade(SCREENFADE.IN, color_white, 1.2, 0)
    if LifeRP.Core and LifeRP.Core.Notify then
        LifeRP.Core.Notify(target, "You were stunned by police.", "warning")
    end
    timer.Simple(duration, function()
        if not IsValid(target) then return end
        if target._LifeRPStunUntil and CurTime() < target._LifeRPStunUntil then return end
        target._LifeRPStunUntil = nil
        target:Freeze(false)
    end)
end

function SWEP:ApplyStickEffect(target, dmg)
    if CLIENT or not IsValid(target) then return end
    local owner = self:GetOwner()
    if not IsValid(owner) then return end

    if not (target.IsVehicle and target:IsVehicle()) and target:GetMoveType() ~= MOVETYPE_NOCLIP then
        target:SetVelocity((target:GetPos() - owner:GetPos()) * 7)
    end

    if target:IsPlayer() or target:IsNPC() or (target.IsVehicle and target:IsVehicle()) then
        local flesh = randomSound(self.FleshHitSounds)
        if flesh then owner:EmitSound(flesh, 75, 100, 0.85) end
        if target:IsPlayer() then
            target:ScreenFade(SCREENFADE.IN, color_white, 0.6, 0)
        end
    else
        local impact = randomSound(self.ImpactSounds)
        if impact then owner:EmitSound(impact, 75, 100, 0.85) end
    end

    if dmg and dmg > 0 then
        target:TakeDamage(dmg, owner, self)
    end
    if self.StunOnHit and target:IsPlayer() then
        self:StunPlayer(target)
    end
end

function SWEP:DoAttack(dmg)
    if CLIENT then return end
    local target = self:FindTarget()
    if not IsValid(target) then return end
    self:ApplyStickEffect(target, dmg)
end

function SWEP:PrimaryAttack()
    if not self:StartSwing() then return end
    if SERVER then self:DoAttack(0) end
end

function SWEP:SecondaryAttack()
    if not self:StartSwing() then return end
    if SERVER then self:DoAttack(10) end
end

function SWEP:Reload()
    local now = CurTime()
    if now < (self._NextSpark or 0) then return end
    self._NextSpark = now + 0.25
    self:SetHoldType("melee")
    self._SwingUntil = now + 0.25
    self:SetNextPrimaryFire(now + 0.25)
    self:SendWeaponAnim(ACT_VM_HITCENTER)
    if SERVER then
        self:EmitSound("weapons/stunstick/spark" .. math.random(1, 3) .. ".wav", 75, 100, 0.8)
    end
end
