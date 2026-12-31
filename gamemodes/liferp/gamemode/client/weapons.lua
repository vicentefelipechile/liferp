-- =========================================================================================================
-- LifeRP / client/weapons.lua
-- Weapons category root (client): cached module state shared by the balance panel children.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Weapons = LifeRP.Core.Extend("weapons")
local Shared = Weapons.Shared

Shared.clientState = Shared.clientState or {
    enabled = false,
    loaded = false,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local appliedByClass = {}

local function applyWeapon(wep)
    if not IsValid(wep) then return end
    local applied = appliedByClass[wep:GetClass()]
    if applied then Shared.ApplyValues(wep, applied) end
end

local function applyAllLocalWeapons()
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    for _, wep in ipairs(ply:GetWeapons()) do applyWeapon(wep) end
end

local function applyClass(class)
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    for _, wep in ipairs(ply:GetWeapons()) do
        if wep:GetClass() == class then applyWeapon(wep) end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Weapons.Init(function(ctx)
    ctx.SetService(Shared)
end)

Weapons.Start(function()
    Weapons.OnPush("weapons.applied", function(data)
        appliedByClass = (type(data) == "table" and type(data.entries) == "table") and data.entries or {}
        applyAllLocalWeapons()
    end)

    Weapons.OnPush("weapons.changed", function(data)
        if type(data) ~= "table" or type(data.entry) ~= "table" then return end
        local entry = data.entry
        if type(entry.class) ~= "string" or type(entry.applied) ~= "table" then return end
        appliedByClass[entry.class] = entry.applied
        applyClass(entry.class)
    end)

    Weapons.Hook("PlayerSwitchWeapon", function(_, _, newWeapon)
        if IsValid(newWeapon) then applyWeapon(newWeapon) end
    end)

    -- LifeRP has its own ammo HUD: hide TFA's floating 3D ammo counter that
    -- otherwise draws over world panels and the screen center.
    Weapons.Hook("HUDShouldDraw", function(name)
        if name == "TFA_HUDAmmo" or name == "TFA_HUDFallback" then return false end
    end)

    Weapons.Timer(2, 0, applyAllLocalWeapons)
end)
