-- =========================================================================================================
-- LifeRP / server/weapons/usage.lua
-- Damage scaling and per-weapon usage tracking. In-memory deltas are bucketed by hour and flushed in batch.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Usage = LifeRP.Core.Extend("weapons").To("usage")
local Shared = Usage.Category().Shared

Usage.Requires("Storage")

local SAMPLE_INTERVAL = 5
local FLUSH_INTERVAL = 60
local COUNTER_FIELDS = { "equip_seconds", "shots", "hits", "damage_players", "damage_world", "kills", "deaths" }

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function bucketNow()
    return os.date("%Y-%m-%d %H")
end

local function addUsage(class, field, amount)
    if not Shared.enabled then return end
    local pending = Shared.pendingUsage
    local bucket = bucketNow()
    local byClass = pending[bucket]
    if not byClass then
        byClass = {}
        pending[bucket] = byClass
    end
    local counters = byClass[class]
    if not counters then
        counters = {}
        byClass[class] = counters
    end
    counters[field] = (counters[field] or 0) + amount
end

-- The inflictor wins when it is a weapon entity; otherwise the attacker's active weapon is the attribution.
local function attributedClass(attacker, inflictor)
    if not IsValid(attacker) or not attacker:IsPlayer() then return nil end
    local class
    if IsValid(inflictor) and inflictor:IsWeapon() then class = inflictor:GetClass() end
    if not class then
        local weapon = attacker:GetActiveWeapon()
        if IsValid(weapon) then class = weapon:GetClass() end
    end
    if not class or Shared.EXCLUDED[class] then return nil end
    return class
end

local function flushUsage()
    local pending = Shared.pendingUsage
    if not next(pending) then return true end
    local storage = Shared.Storage
    local ok, err, captured = Core.Diagnostics.Capture(function()
        storage.Transaction(function()
            for bucket, byClass in pairs(pending) do
                for class, counters in pairs(byClass) do
                    storage.Query("INSERT OR IGNORE INTO liferp_weapon_usage_hourly(bucket, weapon_class) VALUES("
                        .. storage.Escape(bucket) .. ", " .. storage.Escape(class) .. ")")
                    local assignments = {}
                    for _, field in ipairs(COUNTER_FIELDS) do
                        local value = counters[field] or 0
                        if value ~= 0 then
                            assignments[#assignments + 1] = field .. " = " .. field .. " + " .. storage.Escape(value)
                        end
                    end
                    if #assignments > 0 then
                        storage.Query("UPDATE liferp_weapon_usage_hourly SET " .. table.concat(assignments, ", ")
                            .. " WHERE bucket = " .. storage.Escape(bucket)
                            .. " AND weapon_class = " .. storage.Escape(class))
                    end
                end
            end
        end)
    end)
    if not ok then
        Core.Diagnostics.ReportCaptured("Weapons", "usage_flush_failed", captured, "weapon usage flush raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "usage flush closure completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error })
        return false
    end
    Shared.pendingUsage = {}
    return true
end

Shared.FlushUsage = flushUsage

local function sampleEquipped()
    if not Shared.enabled then return end
    for _, ply in ipairs(player.GetAll()) do
        if ply:Alive() then
            local weapon = ply:GetActiveWeapon()
            if IsValid(weapon) then
                local class = weapon:GetClass()
                if not Shared.EXCLUDED[class] then
                    addUsage(class, "equip_seconds", SAMPLE_INTERVAL)
                end
            end
        end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Usage.Start(function()
    Usage.Hook("EntityTakeDamage", function(target, damageInfo)
        if not Shared.enabled then return end
        local class = attributedClass(damageInfo:GetAttacker(), damageInfo:GetInflictor())
        if not class then return end
        local row = Shared.tweaks[class]
        local multiplier = 1
        if row then multiplier = row.tweak.damage_mult end
        if multiplier ~= 1 then damageInfo:ScaleDamage(multiplier) end
        if not target:IsPlayer() then
            addUsage(class, "damage_world", math.max(0, damageInfo:GetDamage()))
        end
    end)

    Usage.Hook("PlayerHurt", function(ply, attacker, _, damageTaken)
        if not Shared.enabled then return end
        local class = attributedClass(attacker, nil)
        if not class then return end
        addUsage(class, "damage_players", math.max(0, tonumber(damageTaken) or 0))
        addUsage(class, "hits", 1)
    end)

    Usage.Hook("PlayerDeath", function(_, inflictor, attacker)
        if not Shared.enabled then return end
        local class = attributedClass(attacker, inflictor)
        if not class then return end
        addUsage(class, "kills", 1)
        addUsage(class, "deaths", 1)
    end)

    Usage.Hook("EntityFireBullets", function(attacker)
        if not Shared.enabled then return end
        local class = attributedClass(attacker, nil)
        if not class then return end
        addUsage(class, "shots", 1)
    end)

    Usage.Hook("PlayerSwitchWeapon", function(_, _, weapon)
        if not Shared.enabled then return end
        if IsValid(weapon) then Shared.ApplyToWeapon(weapon) end
    end)

    Usage.Hook("ShutDown", function()
        flushUsage()
    end)

    Usage.Timer(SAMPLE_INTERVAL, 0, sampleEquipped)
    Usage.Timer(FLUSH_INTERVAL, 0, flushUsage)
end)
