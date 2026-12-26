-- =========================================================================================================
-- LifeRP / shared/weapons.lua
-- Weapons category root: tweakable field catalogue, utility exclusions and the pure tweak math both realms share.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Weapons = LifeRP.Core.Extend("weapons")
local Shared = Weapons.Shared

local DEFAULT_MULT = 1
local AUTOMATIC_UNSET = -1

Shared.FIELD_DEFS = {
    { key = "damage_mult", label = "Damage", min = 0.1, max = 5, step = 0.05, decimals = 2 },
    { key = "fire_rate_mult", label = "Fire rate", min = 0.1, max = 4, step = 0.05, decimals = 2 },
    { key = "spread_mult", label = "Spread", min = 0, max = 3, step = 0.05, decimals = 2 },
    { key = "recoil_mult", label = "Recoil", min = 0, max = 3, step = 0.05, decimals = 2 },
    { key = "clip_mult", label = "Magazine size", min = 0.1, max = 4, step = 0.05, decimals = 2 },
    { key = "reload_mult", label = "Reload speed", min = 0.1, max = 3, step = 0.05, decimals = 2 },
}

Shared.FIELD_BY_KEY = {}
for _, definition in ipairs(Shared.FIELD_DEFS) do
    Shared.FIELD_BY_KEY[definition.key] = definition
end

-- Client payload names differ from storage names; this map is the only place that knows both.
Shared.FIELD_CLIENT_KEYS = {
    { client = "damageMult", key = "damage_mult" },
    { client = "fireRateMult", key = "fire_rate_mult" },
    { client = "spreadMult", key = "spread_mult" },
    { client = "recoilMult", key = "recoil_mult" },
    { client = "clipMult", key = "clip_mult" },
    { client = "reloadMult", key = "reload_mult" },
}

Shared.DEFAULT_TWEAK = {
    damage_mult = DEFAULT_MULT,
    fire_rate_mult = DEFAULT_MULT,
    spread_mult = DEFAULT_MULT,
    recoil_mult = DEFAULT_MULT,
    clip_mult = DEFAULT_MULT,
    reload_mult = DEFAULT_MULT,
    automatic = AUTOMATIC_UNSET,
}

Shared.AUTOMATIC_UNSET = AUTOMATIC_UNSET

-- Tools that are never combat weapons: excluded from tuning and from usage tracking.
Shared.EXCLUDED = {
    liferp_pocket = true,
    liferp_money_giver = true,
    gmod_tool = true,
    weapon_physgun = true,
    weapon_physcannon = true,
    weapon_camera = true,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

-- Effective SWEP values for a tweak, always derived from the captured originals so repeated
-- applies cannot compound. Base keys are only present when the probe found them on the weapon.
local function computeApplied(base, tweak)
    local applied = {}
    if base == nil then return applied end
    local values = tweak or Shared.DEFAULT_TWEAK

    local fireRate = values.fire_rate_mult
    if base.rpm ~= nil and base.rpm > 0 then
        applied.rpm = base.rpm * fireRate
        if base.delay ~= nil then applied.delay = 60 / applied.rpm end
    elseif base.delay ~= nil and base.delay > 0 then
        applied.delay = base.delay / fireRate
    end

    if base.spread ~= nil then applied.spread = base.spread * values.spread_mult end
    if base.cone ~= nil then applied.cone = base.cone * values.spread_mult end
    if base.recoil ~= nil then applied.recoil = base.recoil * values.recoil_mult end
    if base.kickUp ~= nil then applied.kickUp = base.kickUp * values.recoil_mult end
    if base.kickDown ~= nil then applied.kickDown = base.kickDown * values.recoil_mult end
    if base.kickHorizontal ~= nil then applied.kickHorizontal = base.kickHorizontal * values.recoil_mult end

    if base.clipSize ~= nil and base.clipSize > 0 then
        applied.clipSize = math.max(1, math.floor(base.clipSize * values.clip_mult + 0.5))
    end

    if base.reloadTime ~= nil and base.reloadTime > 0 then
        applied.reloadTime = base.reloadTime / values.reload_mult
    end
    if base.reload ~= nil and base.reload > 0 then
        applied.reload = base.reload / values.reload_mult
    end

    if values.automatic ~= nil and values.automatic >= 0 then
        applied.automatic = values.automatic == 1
    end

    return applied
end

local function isDefaultTweak(tweak)
    if tweak == nil then return true end
    for _, definition in ipairs(Shared.FIELD_DEFS) do
        if tweak[definition.key] ~= DEFAULT_MULT then return false end
    end
    return tweak.automatic == nil or tweak.automatic == AUTOMATIC_UNSET
end

-- Validates a client apply payload at the network border; returns a storage-shaped tweak or nil plus a code.
local function validateTweak(data)
    if type(data) ~= "table" then return nil, "invalid_tweak" end
    local tweak = {}
    for _, mapping in ipairs(Shared.FIELD_CLIENT_KEYS) do
        local definition = Shared.FIELD_BY_KEY[mapping.key]
        local value = data[mapping.client]
        if not U.IsFiniteNumber(value) or value < definition.min or value > definition.max then
            return nil, "invalid_tweak"
        end
        tweak[mapping.key] = value
    end
    local automatic = data.automatic
    if automatic == nil then automatic = AUTOMATIC_UNSET end
    if automatic ~= AUTOMATIC_UNSET and automatic ~= 0 and automatic ~= 1 then
        return nil, "invalid_tweak"
    end
    tweak.automatic = automatic
    return tweak
end

Shared.ComputeApplied = computeApplied
Shared.IsDefaultTweak = isDefaultTweak
Shared.ValidateTweak = validateTweak

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Weapons.Init(function(ctx)
    ctx.SetService(Shared)
end)
