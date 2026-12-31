-- =========================================================================================================
-- LifeRP / entities/weapons/liferp_inventory_inspector/shared.lua
-- Admin inventory inspector SWEP: opens a detailed target inventory viewer/manipulator.
-- Visuals reuse the empty-hands SWEP setup (invisible model, empty-hands icon).
-- =========================================================================================================

SWEP.Base = "weapon_base"
SWEP.PrintName = "Inventory Inspector"
SWEP.Author = "LifeRP"
SWEP.Category = "LifeRP Weapons"
SWEP.Spawnable = true
SWEP.AdminOnly = true

SWEP.Slot = 2
SWEP.SlotPos = 5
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
    Delay = 0.6,
}

SWEP.Secondary = {
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = "none",
    Delay = 0.3,
}

local NET_OPEN = "LifeRP.InventoryInspector.Open"
local NET_REFRESH = "LifeRP.InventoryInspector.Refresh"
local MAX_DISTANCE = 400

local function hasPrivilege(ply, privilege)
    if not IsValid(ply) then return false end
    local adminApi = LifeRP.Internal and LifeRP.Internal.Admin
    if adminApi and adminApi.Can and LifeRP.Enums and LifeRP.Enums.Privilege then
        local ok, allowed = pcall(adminApi.Can, ply, LifeRP.Enums.Privilege[privilege])
        if ok then return allowed == true end
    end
    if privilege == "INVENTORY_INSPECT" then return ply:IsAdmin() or ply:IsSuperAdmin() end
    return ply:IsSuperAdmin() == true
end

local function weaponLabel(class)
    local entries = list.Get("Weapon")
    local entry = entries and entries[class]
    if entry and entry.PrintName and entry.PrintName ~= "" then return entry.PrintName end
    return tostring(class or "")
end

local function notify(ply, message, kind)
    if IsValid(ply) and LifeRP.Core and LifeRP.Core.Notify then
        LifeRP.Core.Notify(ply, message, kind or "info")
    end
end

if SERVER then
    util.AddNetworkString(NET_OPEN)
    util.AddNetworkString(NET_REFRESH)

    local function buildPayload(ply, target)
        local players = LifeRP.Core.Service("Players")
        local character = players and players.GetCharacter(target)
        if not character then return nil, "The target has no active character." end
        local inventory = LifeRP.Core.Service("Inventory")
        if not inventory or not inventory.SnapshotCharacter then return nil, "Inventory service is unavailable." end
        local ok, snapshot = pcall(inventory.SnapshotCharacter, character.id)
        if not ok or type(snapshot) ~= "table" then return nil, "Could not read the target inventory." end
        local weapons = {}
        for _, wep in ipairs(target:GetWeapons()) do
            if IsValid(wep) then
                local class = wep:GetClass()
                weapons[#weapons + 1] = { class = class, name = weaponLabel(class) }
            end
        end
        return {
            name = character.name or target:Nick(),
            jobId = character.jobId,
            characterId = character.id,
            managerName = ply:Nick(),
            snapshot = snapshot,
            weapons = weapons,
            canInspect = hasPrivilege(ply, "INVENTORY_INSPECT"),
            canRepair = hasPrivilege(ply, "INVENTORY_REPAIR"),
        }
    end

    local function sendSnapshot(ply, target)
        if not IsValid(ply) or not IsValid(target) or not target:IsPlayer() then return end
        local payload, err = buildPayload(ply, target)
        if not payload then
            notify(ply, err or "Could not inspect that inventory.", "error")
            return
        end
        net.Start(NET_OPEN)
        net.WriteEntity(target)
        net.WriteString(util.TableToJSON(payload))
        net.Send(ply)
    end

    net.Receive(NET_REFRESH, function(_, ply)
        local target = net.ReadEntity()
        if not hasPrivilege(ply, "INVENTORY_INSPECT") then
            notify(ply, "You are not allowed to inspect inventories.", "error")
            return
        end
        if not IsValid(target) or not target:IsPlayer() then
            notify(ply, "The target player is no longer available.", "warning")
            return
        end
        sendSnapshot(ply, target)
    end)
end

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
    self:SetNextPrimaryFire(CurTime() + (self.Primary.Delay or 0.6))
    self:SetNextSecondaryFire(CurTime() + (self.Primary.Delay or 0.6))
    if CLIENT then return end
    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:Alive() then return end
    if not hasPrivilege(owner, "INVENTORY_INSPECT") then
        notify(owner, "You are not allowed to inspect player inventories.", "error")
        return
    end

    owner:LagCompensation(true)
    local startPos = owner:EyePos()
    local endPos = startPos + owner:GetAimVector() * MAX_DISTANCE
    local trace = util.TraceLine({ start = startPos, endpos = endPos, filter = { owner }, mask = MASK_SHOT })
    local target = trace.Entity
    if not IsValid(target) or not target:IsPlayer() then
        local hull = util.TraceHull({
            start = startPos, endpos = endPos,
            mins = Vector(-6, -6, -6), maxs = Vector(6, 6, 6),
            filter = { owner }, mask = MASK_SHOT,
        })
        if hull.Hit then target = hull.Entity end
    end
    owner:LagCompensation(false)

    if not IsValid(target) or not target:IsPlayer() or target == owner then
        notify(owner, "Apunta a un jugador cercano para abrir su inventario.", "warning")
        return
    end
    owner:EmitSound("ui/buttonclickrelease.wav", 60, 100, 0.6)
    sendSnapshot(owner, target)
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
