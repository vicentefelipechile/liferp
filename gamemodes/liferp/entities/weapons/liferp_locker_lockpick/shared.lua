-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_locker_lockpick/shared.lua
-- Locker lockpick (yellow crowbar): hold primary attack on a weapon locker to breach it.
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Locker Lockpick"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = false
SWEP.AdminOnly = false

SWEP.Slot = 2
SWEP.SlotPos = 6
SWEP.ViewModel = "models/weapons/v_crowbar.mdl"
SWEP.WorldModel = "models/weapons/w_crowbar.mdl"
SWEP.UseHands = true
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = true

SWEP.Primary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = true,
    Ammo = "none",
    Delay = 0.2,
}

SWEP.Secondary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = "none",
    Delay = 0.3,
}

local MATERIAL_NAME = "!liferp/liferp_locker_lockpick"
local YELLOW = Color(255, 196, 0, 255)

if CLIENT then
    CreateMaterial("liferp/liferp_locker_lockpick", "VertexLitGeneric", {
        ["$basetexture"] = "models/debug/debugwhite",
        ["$surfaceprop"] = "metal",
        ["$envmap"] = "env_cubemap",
        ["$envmaptint"] = "[ .5 .5 .5 ]",
        ["$selfillum"] = "0",
        ["$model"] = "1",
    }):SetVector("$color2", YELLOW:ToVector())
end

local function lockTime()
    return math.max(1, tonumber(LifeRP.Config.Get("locker.lockpick_time")) or 15)
end

local function lockRange()
    return math.max(40, tonumber(LifeRP.Config.Get("locker.lockpick_range")) or 120)
end

function SWEP:Initialize()
    self:SetHoldType("normal")
end

function SWEP:Deploy()
    self._lockTarget = nil
    self._lockFinish = nil
    self._lastActive = 0
    if CLIENT then
        local owner = self:GetOwner()
        local vm = IsValid(owner) and owner:GetViewModel() or nil
        if IsValid(vm) then vm:SetColor(Color(255, 255, 255, 255)) end
    end
    if SERVER then
        self:SetMaterial(MATERIAL_NAME)
        self:SetColor(YELLOW)
    end
    return true
end

function SWEP:Holster()
    self._lockTarget = nil
    self._lockFinish = nil
    if CLIENT then
        local owner = self:GetOwner()
        local vm = IsValid(owner) and owner:GetViewModel() or nil
        if IsValid(vm) then
            vm:SetColor(Color(255, 255, 255, 255))
            vm:SetSubMaterial()
        end
    end
    if SERVER then
        self:SetMaterial()
        self:SetColor(Color(255, 255, 255, 255))
    end
    return true
end

function SWEP:PreDrawViewModel(vm)
    if not IsValid(vm) then return end
    local materials = vm:GetMaterials()
    local count = type(materials) == "table" and #materials or 0
    for i = 0, math.max(count - 1, 15) do
        vm:SetSubMaterial(i, MATERIAL_NAME)
    end
end

function SWEP:ViewModelDrawn(vm)
    if not IsValid(vm) then return end
    vm:SetSubMaterial()
end

function SWEP:LookLocker()
    local owner = self:GetOwner()
    if not IsValid(owner) then return nil end
    local startPos = owner:GetShootPos()
    local endPos = startPos + owner:GetAimVector() * lockRange()
    local trace = util.TraceLine({
        start = startPos,
        endpos = endPos,
        filter = owner,
        mask = MASK_SHOT,
    })
    local ent = trace and trace.Entity
    if IsValid(ent) and ent:GetClass() == "liferp_weapon_locker" then return ent end
    if owner.GetEyeTrace then
        local eye = owner:GetEyeTrace()
        if eye and IsValid(eye.Entity) and eye.Entity:GetClass() == "liferp_weapon_locker"
            and eye.HitPos:Distance(startPos) <= lockRange() then
            return eye.Entity
        end
    end
    return nil
end

function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + (self.Primary.Delay or 0.2))
    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:Alive() then return end

    if CLIENT then
        if self:LookLocker() then
            if not self._clientStart then self._clientStart = CurTime() end
        else
            self._clientStart = nil
        end
        return
    end

    local target = self:LookLocker()
    if not IsValid(target) then
        self._lockTarget = nil
        LifeRP.Core.Notify(owner, "Apunta a un locker de armas con el lockpick.", "warning")
        return
    end
    if not target.CanLockpick or not target:CanLockpick(owner) then
        self._lockTarget = nil
        LifeRP.Core.Notify(owner, "Your job cannot lockpick this locker.", "warning")
        return
    end
    if target.IsBreached and target:IsBreached() then
        self._lockTarget = nil
        LifeRP.Core.Notify(owner, "Este locker ya está abierto para robo.", "info")
        return
    end
    if self._lockTarget ~= target then
        self._lockTarget = target
        self._lockFinish = CurTime() + lockTime()
        self._lockStart = CurTime()
        self._lockSoundAt = 0
        owner:EmitSound("physics/metal/metal_computer_impact_soft2.wav", 70, 90, 0.6)
    end
    self._lastActive = CurTime()
    if not self._warnedLockpick then
        self._warnedLockpick = CurTime() + 4
    end
    if CurTime() >= (self._warnedLockpick or 0) then
        self._warnedLockpick = CurTime() + 4
        LifeRP.Core.Notify(owner, string.format("Forzando locker... %ds", math.max(0, math.ceil(self._lockFinish - CurTime()))), "info")
    end
end

function SWEP:Think()
    local owner = self:GetOwner()
    if not IsValid(owner) then return end

    if CLIENT then
        if not owner:KeyDown(IN_ATTACK) or not self:LookLocker() then
            self._clientStart = nil
        elseif not self._clientStart then
            self._clientStart = CurTime()
        end
        return
    end

    if not self._lockTarget then return end
    local target = self._lockTarget
    if not IsValid(target) or not owner:Alive() or self:LookLocker() ~= target then
        self._lockTarget = nil
        return
    end
    if not owner:KeyDown(IN_ATTACK) and (CurTime() - (self._lastActive or 0)) > 0.4 then
        self._lockTarget = nil
        return
    end
    if not target.CanLockpick or not target:CanLockpick(owner) then
        self._lockTarget = nil
        LifeRP.Core.Notify(owner, "Your job cannot lockpick this locker.", "warning")
        return
    end

    if CurTime() >= (self._lockSoundAt or 0) then
        self._lockSoundAt = CurTime() + 0.5
        owner:EmitSound("physics/metal/metal_barrel_impact_soft1.wav", 60, 100, 0.5)
    end
    if CurTime() < (self._lockFinish or 0) then return end

    self._lockTarget = nil
    self._lockFinish = nil
    if IsValid(target) and target.BreachLocker then
        target:BreachLocker()
        LifeRP.Core.Notify(owner, "Locker breached! Take what you can before police arrive.", "warning")
    end
end

function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + (self.Secondary.Delay or 0.3))
end

if CLIENT then
    function SWEP:DrawHUD()
        local locker = self:LookLocker()
        if not IsValid(locker) then return end
        local owner = self:GetOwner()
        local cracking = IsValid(owner) and owner:KeyDown(IN_ATTACK) and self._clientStart ~= nil
        local duration = lockTime()
        local progress = cracking and math.Clamp((CurTime() - self._clientStart) / duration, 0, 1) or 0
        local cx, cy = ScrW() * 0.5, ScrH() * 0.62

        draw.RoundedBox(8, cx - 210, cy - 42, 420, 84, Color(12, 14, 18, 220))
        surface.SetDrawColor(255, 210, 60, 240)
        surface.DrawOutlinedRect(cx - 210, cy - 42, 420, 84, 2)
        local text = cracking and string.format("Forzando locker... %ds", math.max(0, math.ceil(duration * (1 - progress))))
            or "Mantén clic izquierdo para forzar el locker"
        draw.SimpleText(text, "LifeRP.Subtitle", cx, cy - 22, Color(255, 225, 130), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        draw.RoundedBox(4, cx - 170, cy + 6, 340, 14, Color(40, 44, 52, 255))
        if progress > 0 then
            draw.RoundedBox(4, cx - 170, cy + 6, math.max(4, 340 * progress), 14, Color(255, 190, 40, 255))
        end
    end
end
