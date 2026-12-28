-- =========================================================================================================
-- LifeRP / server/weapons.lua
-- Weapons category root: live tweak state, capability probe, application to weapon instances and settings.
-- Children own the admin actions (weapons.tweaks) and usage tracking (weapons.usage).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Weapons = LifeRP.Core.Extend("weapons")
local Shared = Weapons.Shared

Weapons.Requires("Storage", "Config", "Admin")

local SETTINGS_KEY = "weapons.settings"

Shared.enabled = Shared.enabled == true
Shared.tweaks = Shared.tweaks or {}
Shared.pendingUsage = Shared.pendingUsage or {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function copy(value) return U.Copy(value) end

-- Snapshot of the numeric/bool SWEP fields this module knows how to set, read from the class template.
-- Template tables come from GMod and third-party SWEPs, so presence per field is probed, never assumed.
local function probeWeapon(class)
    local probe = {
        installed = false,
        printName = class,
        base = {},
        capabilities = {
            damage = false, fireRate = false, spread = false, recoil = false,
            clip = false, reload = false, automatic = false,
            secondaryDamage = false, force = false, pellets = false,
            range = false, special = false, csoDamage = false,
            blastDamage = false, blastRadius = false, csoSecondary = false, specialCost = false,
            ammo = false, secondaryAmmo = false,
        },
    }
    local template = weapons.Get(class)
    if type(template) ~= "table" then return probe end
    probe.installed = true
    probe.capabilities.damage = true
    if type(template.PrintName) == "string" and template.PrintName ~= "" then
        probe.printName = template.PrintName
    end

    local inventoryItem = Shared.CSO_INVENTORY and Shared.CSO_INVENTORY[class]
    probe.capabilities.csoDamage = inventoryItem ~= nil and #inventoryItem.csoStats > 0
    probe.capabilities.blastDamage = inventoryItem ~= nil and #inventoryItem.blastStats > 0
    probe.capabilities.blastRadius = inventoryItem ~= nil and (#inventoryItem.projEntities > 0 or #inventoryItem.blastStats > 0)
    probe.capabilities.csoSecondary = inventoryItem ~= nil and #inventoryItem.secStats > 0
    probe.capabilities.specialCost = type(template.MaxSpecialAmmo) == "number" and template.MaxSpecialAmmo > 0

    local primary = template.Primary
    if type(primary) ~= "table" then return probe end
    local secondary = template.Secondary

    local function capture(key, value)
        if type(value) == "number" and U.IsFiniteNumber(value) then probe.base[key] = value end
    end

    capture("damage", primary.Damage)
    capture("rpm", primary.RPM)
    capture("rpmSemi", primary.RPM_Semi)
    capture("delay", primary.Delay)
    capture("spread", primary.Spread)
    capture("cone", primary.Cone)
    capture("recoil", primary.Recoil)
    capture("kickUp", primary.KickUp)
    capture("kickDown", primary.KickDown)
    capture("kickHorizontal", primary.KickHorizontal)
    capture("clipSize", primary.ClipSize)
    capture("reloadTime", primary.ReloadTime)
    capture("reload", primary.Reload)
    capture("secondaryDamage", secondary and secondary.Damage)
    capture("force", primary.Force)
    capture("numShots", primary.NumShots)
    capture("range", primary.Range)
    capture("maxSpecial", template.MaxSpecialAmmo)
    if type(primary.Automatic) == "boolean" then probe.base.automatic = primary.Automatic end

    if type(primary.Ammo) == "string" and primary.Ammo ~= "" then
        probe.base.ammo = primary.Ammo
        probe.capabilities.ammo = true
    end
    if type(secondary) == "table" and type(secondary.Ammo) == "string" and secondary.Ammo ~= "" then
        probe.base.secondaryAmmo = secondary.Ammo
        probe.capabilities.secondaryAmmo = true
    end

    local base = probe.base
    probe.capabilities.fireRate = base.rpm ~= nil or base.delay ~= nil
    probe.capabilities.spread = base.spread ~= nil or base.cone ~= nil
    probe.capabilities.recoil = base.recoil ~= nil or base.kickUp ~= nil or base.kickDown ~= nil or base.kickHorizontal ~= nil
    probe.capabilities.clip = base.clipSize ~= nil and base.clipSize > 0
    probe.capabilities.reload = base.reloadTime ~= nil or base.reload ~= nil
    probe.capabilities.automatic = true
    probe.capabilities.secondaryDamage = base.secondaryDamage ~= nil
    probe.capabilities.force = base.force ~= nil
    probe.capabilities.pellets = base.numShots ~= nil
    probe.capabilities.range = base.range ~= nil and base.range > 0
    probe.capabilities.special = base.maxSpecial ~= nil
    return probe
end

local function applyToInstance(weapon, base, tweak)
    local primary = weapon.Primary
    if type(primary) ~= "table" then return false end
    local applied = Shared.ComputeApplied(base, tweak)

    if applied.rpm ~= nil then primary.RPM = applied.rpm end
    if applied.rpmSemi ~= nil then primary.RPM_Semi = applied.rpmSemi end
    if applied.delay ~= nil then primary.Delay = applied.delay end
    if applied.spread ~= nil then primary.Spread = applied.spread end
    if applied.cone ~= nil then primary.Cone = applied.cone end
    if applied.recoil ~= nil then primary.Recoil = applied.recoil end
    if applied.kickUp ~= nil then primary.KickUp = applied.kickUp end
    if applied.kickDown ~= nil then primary.KickDown = applied.kickDown end
    if applied.kickHorizontal ~= nil then primary.KickHorizontal = applied.kickHorizontal end
    if applied.reloadTime ~= nil then primary.ReloadTime = applied.reloadTime end
    if applied.reload ~= nil then primary.Reload = applied.reload end
    if applied.automatic ~= nil then primary.Automatic = applied.automatic end
    if applied.ammo ~= nil then primary.Ammo = applied.ammo end
    if applied.secondaryAmmo ~= nil and type(weapon.Secondary) == "table" then weapon.Secondary.Ammo = applied.secondaryAmmo end
    if applied.damage ~= nil then primary.Damage = applied.damage end
    if applied.secondaryDamage ~= nil and type(weapon.Secondary) == "table" then weapon.Secondary.Damage = applied.secondaryDamage end
    if applied.force ~= nil then primary.Force = applied.force end
    if applied.numShots ~= nil then primary.NumShots = applied.numShots end
    if applied.range ~= nil then primary.Range = applied.range end
    if applied.maxSpecial ~= nil then weapon.MaxSpecialAmmo = applied.maxSpecial end
    if applied.clipSize ~= nil then
        primary.ClipSize = applied.clipSize
        if weapon:Clip1() > applied.clipSize then weapon:SetClip1(applied.clipSize) end
    end
    -- Exceptional case: TFA weapons serve stats through GetStat stat paths
    -- with a per-instance cache, so mirror the applied values through the TFA
    -- stat API and clear the cache for the next shot to recompute from them.
    if weapon.SetStatRawL then
        if applied.damage ~= nil then weapon:SetStatRawL("Primary.Damage", applied.damage) end
        if applied.rpm ~= nil then weapon:SetStatRawL("Primary.RPM", applied.rpm) end
        if applied.rpmSemi ~= nil then weapon:SetStatRawL("Primary.RPM_Semi", applied.rpmSemi) end
        if applied.delay ~= nil then weapon:SetStatRawL("Primary.Delay", applied.delay) end
        if applied.spread ~= nil then weapon:SetStatRawL("Primary.Spread", applied.spread) end
        if applied.cone ~= nil then weapon:SetStatRawL("Primary.Cone", applied.cone) end
        if applied.recoil ~= nil then weapon:SetStatRawL("Primary.KickUp", applied.recoil) end
        if applied.kickUp ~= nil then weapon:SetStatRawL("Primary.KickUp", applied.kickUp) end
        if applied.kickDown ~= nil then weapon:SetStatRawL("Primary.KickDown", applied.kickDown) end
        if applied.kickHorizontal ~= nil then weapon:SetStatRawL("Primary.KickHorizontal", applied.kickHorizontal) end
        if applied.reloadTime ~= nil then weapon:SetStatRawL("Primary.ReloadTime", applied.reloadTime) end
        if applied.reload ~= nil then weapon:SetStatRawL("Primary.Reload", applied.reload) end
        if applied.automatic ~= nil then weapon:SetStatRawL("Primary.Automatic", applied.automatic) end
        if applied.ammo ~= nil then weapon:SetStatRawL("Primary.Ammo", applied.ammo) end
        if applied.secondaryDamage ~= nil then weapon:SetStatRawL("Secondary.Damage", applied.secondaryDamage) end
        if applied.secondaryAmmo ~= nil then weapon:SetStatRawL("Secondary.Ammo", applied.secondaryAmmo) end
        if applied.force ~= nil then weapon:SetStatRawL("Primary.Force", applied.force) end
        if applied.numShots ~= nil then weapon:SetStatRawL("Primary.NumShots", applied.numShots) end
        if applied.range ~= nil then weapon:SetStatRawL("Primary.Range", applied.range) end
        if applied.maxSpecial ~= nil then weapon:SetStatRawL("MaxSpecialAmmo", applied.maxSpecial) end
        if applied.clipSize ~= nil then weapon:SetStatRawL("Primary.ClipSize", applied.clipSize) end
        weapon:ClearStatCache()
    end
    return true
end

-- Escalas para los wrappers del addon de contenido: stats CSO, radio de explosion y coste especial.
local function refreshCSOScales()
    local scales = {}
    local radiusScales = {}
    local costScales = {}
    if Shared.enabled then
        for class, row in pairs(Shared.tweaks) do
            local inventoryItem = Shared.CSO_INVENTORY and Shared.CSO_INVENTORY[class]
            local tweak = row.tweak or {}
            if inventoryItem then
                local baseMult = tweak.cso_damage_mult or 1
                local blastMult = tweak.blast_damage_mult or 1
                local secMult = tweak.cso_secondary_mult or 1
                for _, key in ipairs(inventoryItem.csoStats) do
                    local mult = baseMult
                    if blastMult ~= 1 and table.HasValue(inventoryItem.blastStats, key) then mult = mult * blastMult end
                    if secMult ~= 1 and string.find(key, "Secondary", 1, true) then mult = mult * secMult end
                    if mult ~= 1 then scales[key] = mult end
                end
                local radiusMult = tweak.blast_radius_mult or 1
                if radiusMult ~= 1 then
                    radiusScales[class] = radiusMult
                    for _, entClass in ipairs(inventoryItem.projEntities) do
                        radiusScales[entClass] = radiusMult
                    end
                end
            end
            local costMult = tweak.special_cost_mult or 1
            if costMult ~= 1 then costScales[class] = costMult end
        end
    end
    LifeRP_CSOStatScale = scales
    LifeRP_CSOBlastRadiusScale = radiusScales
    LifeRP_CSOSpecialCostScale = costScales
end

local function applyToClass(class)
    refreshCSOScales()
    local row = Shared.tweaks[class]
    local tweak = Shared.DEFAULT_TWEAK
    local base
    if row then
        base = row.base
        tweak = Shared.enabled and row.tweak or Shared.DEFAULT_TWEAK
    else
        base = probeWeapon(class).base
    end
    for _, ply in ipairs(player.GetAll()) do
        for _, weapon in ipairs(ply:GetWeapons()) do
            if weapon:GetClass() == class then applyToInstance(weapon, base, tweak) end
        end
    end
end

local function applyToWeapon(weapon)
    if not IsValid(weapon) then return false end
    local class = weapon:GetClass()
    local row = Shared.tweaks[class]
    if not row then return false end
    local tweak = Shared.enabled and row.tweak or Shared.DEFAULT_TWEAK
    return applyToInstance(weapon, row.base, tweak)
end

local function sweepAll()
    for class in pairs(Shared.tweaks) do
        applyToClass(class)
    end
end

-- Catalog items are the preferred names/order; installed SWEPs without a catalog entry still appear.
local function catalogWeapons()
    local byClass = {}
    local ordered = {}
    local items = LifeRP.Config.GetAll().items
    for _, item in ipairs(items) do
        local class = item.weapon_class
        if class ~= nil and class ~= "" and not Shared.EXCLUDED[class] and not byClass[class] then
            byClass[class] = item
            ordered[#ordered + 1] = class
        end
    end
    return byClass, ordered
end

local function allClasses()
    local byClass, ordered = catalogWeapons()
    local seen = {}
    for _, class in ipairs(ordered) do seen[class] = true end
    local installed = weapons.GetList()
    local extra = {}
    for _, entry in ipairs(installed) do
        local class = entry.ClassName
        if class ~= nil and class ~= "" and not seen[class] and not Shared.EXCLUDED[class] then
            seen[class] = true
            extra[#extra + 1] = class
        end
    end
    table.sort(extra)
    for _, class in ipairs(extra) do ordered[#ordered + 1] = class end
    return byClass, ordered
end

local function buildEntry(class, catalogItem)
    local probe = probeWeapon(class)
    local row = Shared.tweaks[class]
    local base = row and row.base or probe.base
    local tweak = row and row.tweak or Shared.DEFAULT_TWEAK
    return {
        class = class,
        name = catalogItem and catalogItem.name or probe.printName,
        itemId = catalogItem and catalogItem.id or "",
        inCatalog = catalogItem ~= nil,
        purchasable = not catalogItem or catalogItem.purchasable ~= false,
        installed = probe.installed,
        capabilities = probe.capabilities,
        base = copy(base),
        tweak = row and copy(row.tweak) or nil,
        applied = Shared.ComputeApplied(base, tweak),
        modified = row ~= nil and not Shared.IsDefaultTweak(row.tweak),
        specialDamage = Shared.CSO_INVENTORY and Shared.CSO_INVENTORY[class] and Shared.CSO_INVENTORY[class].special or nil,
        csoStatCount = Shared.CSO_INVENTORY and Shared.CSO_INVENTORY[class] and #Shared.CSO_INVENTORY[class].csoStats or 0,
    }
end

local function readSettings()
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(SETTINGS_KEY))
    if not row then return nil end
    return Shared.Storage.JsonDecode(row.value, nil)
end

local function writeSettings()
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(SETTINGS_KEY) .. ", "
        .. Shared.Storage.Escape(Shared.Storage.JsonEncode({ enabled = Shared.enabled })) .. ")")
end

local function loadTweaks()
    Shared.tweaks = {}
    local rows = Shared.Storage.Query("SELECT weapon_class, damage_mult, fire_rate_mult, spread_mult, recoil_mult, "
        .. "clip_mult, reload_mult, secondary_damage_mult, force_mult, pellets_mult, range_mult, special_mult, "
        .. "cso_damage_mult, blast_damage_mult, blast_radius_mult, cso_secondary_mult, special_cost_mult, "
        .. "automatic, ammo, secondary_ammo, base_json FROM liferp_weapon_tweaks")
    for _, row in ipairs(rows) do
        local decoded = Shared.Storage.JsonDecode(row.base_json, {})
        local base = {}
        if type(decoded) == "table" then base = decoded end
        Shared.tweaks[row.weapon_class] = {
            tweak = {
                damage_mult = tonumber(row.damage_mult) or 1,
                fire_rate_mult = tonumber(row.fire_rate_mult) or 1,
                spread_mult = tonumber(row.spread_mult) or 1,
                recoil_mult = tonumber(row.recoil_mult) or 1,
                clip_mult = tonumber(row.clip_mult) or 1,
                reload_mult = tonumber(row.reload_mult) or 1,
                secondary_damage_mult = tonumber(row.secondary_damage_mult) or 1,
                force_mult = tonumber(row.force_mult) or 1,
                pellets_mult = tonumber(row.pellets_mult) or 1,
                range_mult = tonumber(row.range_mult) or 1,
                special_mult = tonumber(row.special_mult) or 1,
                cso_damage_mult = tonumber(row.cso_damage_mult) or 1,
                blast_damage_mult = tonumber(row.blast_damage_mult) or 1,
                blast_radius_mult = tonumber(row.blast_radius_mult) or 1,
                cso_secondary_mult = tonumber(row.cso_secondary_mult) or 1,
                special_cost_mult = tonumber(row.special_cost_mult) or 1,
                automatic = tonumber(row.automatic) or Shared.AUTOMATIC_UNSET,
                ammo = row.ammo,
                secondary_ammo = row.secondary_ammo,
            },
            base = base,
        }
    end
end

local function setEnabled(value)
    local enabled = value
    if enabled == Shared.enabled then
        writeSettings()
        return
    end
    if not enabled then Shared.FlushUsage() end
    Shared.enabled = enabled
    writeSettings()
    sweepAll()
    Core.PushAll("weapons.changed", { enabled = Shared.enabled })
end

Shared.ProbeWeapon = probeWeapon
Shared.ApplyToInstance = applyToInstance
Shared.ApplyToClass = applyToClass
Shared.ApplyToWeapon = applyToWeapon
Shared.SweepAll = sweepAll
Shared.AllClasses = allClasses
Shared.BuildEntry = buildEntry
Shared.LoadTweaks = loadTweaks
Shared.SetEnabled = setEnabled

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function getTweak(class)
    local row = Shared.tweaks[class]
    if not row then return nil end
    return copy(row.tweak)
end

local function isEnabled()
    return Shared.enabled
end

Shared.GetTweak = getTweak
Shared.IsEnabled = isEnabled

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Weapons.RawApi("GetTweak")
Weapons.Api("GetTweak", getTweak)
Weapons.RawApi("ApplyToWeapon")
Weapons.Api("ApplyToWeapon", applyToWeapon)
Weapons.RawApi("IsEnabled")
Weapons.Api("IsEnabled", isEnabled)

Weapons.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Weapons.Health(function()
    local pending = 0
    for _ in pairs(Shared.pendingUsage) do pending = pending + 1 end
    return {
        enabled = Shared.enabled,
        tweaks = U.Count(Shared.tweaks),
        pendingBuckets = pending,
    }
end)

Weapons.Start(function(ctx)
    local settings = readSettings()
    if type(settings) == "table" and type(settings.enabled) == "boolean" then
        Shared.enabled = settings.enabled
    else
        Shared.enabled = LifeRP.Config.Get("weapons.enabled")
    end
    loadTweaks()
    if Shared.enabled then sweepAll() end

    local configService = Core.Service("Config")
    configService.OnChange("Weapons", function(payload)
        setEnabled(payload.weapons.enabled)
    end)
    ctx.OnCleanup(function()
        local live = Core.Service("Config")
        live.OnChange("Weapons", nil)
    end)
end)
