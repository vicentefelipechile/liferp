-- =========================================================================================================
-- LifeRP / server/weapons/tweaks.lua
-- Admin actions for live weapon tweaks, settings and usage queries. Every action is CAMI-gated; audit on change.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Tweaks = LifeRP.Core.Extend("weapons").To("tweaks")
local Shared = Tweaks.Category().Shared

Tweaks.Requires("Storage", "Admin")

local Privilege = Enums.Privilege.WEAPONS_MANAGE
local HOUR_LABELS = 24

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

-- Same async CAMI gate shape as the config category actions.
local function adminAction(handler)
    return function(ply, data)
        return function(done)
            A.Check(ply, Privilege, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "You are not allowed to manage weapons."))
                    return
                end
                local ok, result, captured = Core.Diagnostics.Capture(handler, ply, data)
                if not ok then
                    if U.IsThrown(captured.error) then
                        done(U.FromThrown(captured.error))
                    else
                        Core.Diagnostics.ReportCaptured("Weapons", "admin_action_failed", captured,
                            "weapon tuning admin action raised: " .. Core.Diagnostics.ErrorText(captured.error), {
                                actor = tostring(ply:SteamID64() or ply:EntIndex()),
                                expected = "admin handler returns a result table",
                                found = Core.Diagnostics.ErrorText(captured.error),
                                error = captured.error,
                            })
                        done(U.Err("internal_error", "The weapon tuning admin action failed on the server."))
                    end
                    return
                end
                done(result)
            end)
        end
    end
end

local function actorId(actor)
    if actor == Core.Console then return "console" end
    if IsValid(actor) then return tostring(actor:SteamID64()) end
    return "system"
end

local function audit(actor, action, target, details)
    LifeRP.Admin.Audit(actor, action, target, details)
end

local function catalogItemFor(class)
    local byClass = Shared.AllClasses()
    return byClass[class]
end

local function broadcastEntry(class)
    Core.PushAll("weapons.changed", {
        weaponClass = class,
        entry = Shared.BuildEntry(class, catalogItemFor(class)),
    })
end

local function persistTweak(class, tweak, base, actor)
    local storage = Shared.Storage
    storage.Transaction(function()
        storage.Query("INSERT OR REPLACE INTO liferp_weapon_tweaks(weapon_class, damage_mult, fire_rate_mult, "
            .. "spread_mult, recoil_mult, clip_mult, reload_mult, secondary_damage_mult, force_mult, pellets_mult, "
            .. "range_mult, special_mult, cso_damage_mult, blast_damage_mult, blast_radius_mult, cso_secondary_mult, "
            .. "special_cost_mult, automatic, ammo, secondary_ammo, base_json, updated_by, updated_at) VALUES("
            .. storage.Escape(class) .. ", "
            .. storage.Escape(tweak.damage_mult) .. ", "
            .. storage.Escape(tweak.fire_rate_mult) .. ", "
            .. storage.Escape(tweak.spread_mult) .. ", "
            .. storage.Escape(tweak.recoil_mult) .. ", "
            .. storage.Escape(tweak.clip_mult) .. ", "
            .. storage.Escape(tweak.reload_mult) .. ", "
            .. storage.Escape(tweak.secondary_damage_mult) .. ", "
            .. storage.Escape(tweak.force_mult) .. ", "
            .. storage.Escape(tweak.pellets_mult) .. ", "
            .. storage.Escape(tweak.range_mult) .. ", "
            .. storage.Escape(tweak.special_mult) .. ", "
            .. storage.Escape(tweak.cso_damage_mult) .. ", "
            .. storage.Escape(tweak.blast_damage_mult) .. ", "
            .. storage.Escape(tweak.blast_radius_mult) .. ", "
            .. storage.Escape(tweak.cso_secondary_mult) .. ", "
            .. storage.Escape(tweak.special_cost_mult) .. ", "
            .. storage.Escape(tweak.automatic) .. ", "
            .. storage.Escape(tweak.ammo) .. ", "
            .. storage.Escape(tweak.secondary_ammo) .. ", "
            .. storage.Escape(storage.JsonEncode(base)) .. ", "
            .. storage.Escape(actorId(actor)) .. ", "
            .. storage.Escape(os.time()) .. ")")
    end)
end

local function deleteTweak(class)
    Shared.Storage.Transaction(function()
        Shared.Storage.Query("DELETE FROM liferp_weapon_tweaks WHERE weapon_class = "
            .. Shared.Storage.Escape(class))
    end)
    Shared.tweaks[class] = nil
end

local function entryFor(class)
    return Shared.BuildEntry(class, catalogItemFor(class))
end

local function dayLabel(timestamp)
    return os.date("%Y-%m-%d", timestamp)
end

local function nextDayLabel(label)
    local year, month, day = label:match("^(%d+)-(%d+)-(%d+)$")
    local base = os.time({ year = tonumber(year), month = tonumber(month), day = tonumber(day), hour = 12 })
    return dayLabel(base + 86400)
end

local function dayLabels(startDay, endDay)
    local labels = {}
    local current = startDay
    while current <= endDay do
        labels[#labels + 1] = current
        current = nextDayLabel(current)
    end
    return labels
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function ammoTypeNames()
    local names = {}
    for _, name in pairs(game.GetAmmoTypes()) do
        names[#names + 1] = name
    end
    table.sort(names)
    return names
end

local function snapshot()
    local byClass, ordered = Shared.AllClasses()
    local entries = {}
    for _, class in ipairs(ordered) do
        entries[#entries + 1] = Shared.BuildEntry(class, byClass[class])
    end
    return U.Ok({ enabled = Shared.enabled, weapons = entries, ammoTypes = ammoTypeNames() })
end

local function apply(ply, data)
    local class = data and data.weaponClass
    if type(class) ~= "string" or class == "" then
        return U.Err("invalid_weapon", "A weapon class is required.")
    end
    local probe = Shared.ProbeWeapon(class)
    if not probe.installed then
        return U.Err("unknown_weapon", "That weapon class is not installed.")
    end
    if not Shared.enabled then
        return U.Err("module_disabled", "The weapon balance module is disabled.")
    end
    local tweak, code = Shared.ValidateTweak(data)
    if not tweak then
        return U.Err(code, "Tweak values are outside the allowed range.")
    end

    if Shared.IsDefaultTweak(tweak) then
        deleteTweak(class)
        Shared.ApplyToClass(class)
        audit(ply, "weapons.reset", class, {})
        broadcastEntry(class)
        return U.Ok({ entry = entryFor(class) })
    end

    local existing = Shared.tweaks[class]
    local base = existing and existing.base or probe.base
    persistTweak(class, tweak, base, ply)
    Shared.tweaks[class] = { tweak = tweak, base = base }
    Shared.ApplyToClass(class)
    audit(ply, "weapons.apply", class, { tweak = tweak })
    broadcastEntry(class)
    return U.Ok({ entry = entryFor(class) })
end

local function reset(ply, data)
    local class = data and data.weaponClass
    if type(class) ~= "string" or class == "" then
        return U.Err("invalid_weapon", "A weapon class is required.")
    end
    if not Shared.enabled then
        return U.Err("module_disabled", "The weapon balance module is disabled.")
    end
    deleteTweak(class)
    Shared.ApplyToClass(class)
    audit(ply, "weapons.reset", class, {})
    broadcastEntry(class)
    return U.Ok({ entry = entryFor(class) })
end

local function recaptureBase(ply, data)
    local class = data and data.weaponClass
    if type(class) ~= "string" or class == "" then
        return U.Err("invalid_weapon", "A weapon class is required.")
    end
    local row = Shared.tweaks[class]
    if not row then
        return U.Err("no_tweak", "Apply a tweak before recapturing the original values.")
    end
    if not Shared.enabled then
        return U.Err("module_disabled", "The weapon balance module is disabled.")
    end
    local base = Shared.ProbeWeapon(class).base
    persistTweak(class, row.tweak, base, ply)
    row.base = base
    Shared.ApplyToClass(class)
    audit(ply, "weapons.recapture_base", class, {})
    broadcastEntry(class)
    return U.Ok({ entry = entryFor(class) })
end

local function settings(ply, data)
    if type(data) ~= "table" or type(data.enabled) ~= "boolean" then
        return U.Err("invalid_settings", "An enabled flag is required.")
    end
    Shared.SetEnabled(data.enabled)
    audit(ply, "weapons.set_enabled", "module", { enabled = Shared.enabled })
    Core.PushAll("weapons.changed", { enabled = Shared.enabled })
    return U.Ok({ enabled = Shared.enabled })
end

local function usage(data)
    local days = data and tonumber(data.days)
    if days ~= 1 and days ~= 7 and days ~= 30 and days ~= 0 then
        return U.Err("invalid_range", "Range must be today, 7 days, 30 days or all time.")
    end

    local storage = Shared.Storage
    local granularity = days == 1 and "hour" or "day"
    local today = dayLabel(os.time())
    local labels
    local whereClause
    if granularity == "hour" then
        labels = {}
        for hour = 0, HOUR_LABELS - 1 do
            labels[#labels + 1] = string.format("%02d:00", hour)
        end
        whereClause = "substr(bucket, 1, 10) = " .. storage.Escape(today)
    else
        local startDay
        if days == 0 then
            local row = storage.Row("SELECT MIN(bucket) AS bucket FROM liferp_weapon_usage_hourly")
            startDay = row and row.bucket and string.sub(row.bucket, 1, 10) or today
        else
            startDay = dayLabel(os.time() - (days - 1) * 86400)
        end
        labels = dayLabels(startDay, today)
        whereClause = "substr(bucket, 1, 10) >= " .. storage.Escape(startDay)
            .. " AND substr(bucket, 1, 10) <= " .. storage.Escape(today)
    end

    local labelIndex = {}
    for index, label in ipairs(labels) do labelIndex[label] = index end

    local function emptySeries()
        local points = {}
        for index = 1, #labels do points[index] = 0 end
        return points
    end

    local byClass, ordered = Shared.AllClasses()
    local weaponsByClass = {}
    local order = {}
    local function ensure(class)
        local entry = weaponsByClass[class]
        if entry then return entry end
        local item = byClass[class]
        entry = {
            class = class,
            name = item and item.name or class,
            totals = {
                equip_seconds = 0, shots = 0, hits = 0,
                damage_players = 0, damage_world = 0, damage = 0, kills = 0, deaths = 0,
            },
            series = {
                equip_seconds = emptySeries(),
                damage = emptySeries(),
                shots = emptySeries(),
                kills = emptySeries(),
            },
        }
        weaponsByClass[class] = entry
        order[#order + 1] = class
        return entry
    end
    for _, class in ipairs(ordered) do ensure(class) end

    local rows = storage.Query("SELECT bucket, weapon_class, equip_seconds, shots, hits, damage_players, "
        .. "damage_world, kills, deaths FROM liferp_weapon_usage_hourly WHERE " .. whereClause)
    for _, row in ipairs(rows) do
        local entry = ensure(row.weapon_class)
        local equipSeconds = tonumber(row.equip_seconds) or 0
        local shots = tonumber(row.shots) or 0
        local damagePlayers = tonumber(row.damage_players) or 0
        local damageWorld = tonumber(row.damage_world) or 0
        local kills = tonumber(row.kills) or 0
        entry.totals.equip_seconds = entry.totals.equip_seconds + equipSeconds
        entry.totals.shots = entry.totals.shots + shots
        entry.totals.hits = entry.totals.hits + (tonumber(row.hits) or 0)
        entry.totals.damage_players = entry.totals.damage_players + damagePlayers
        entry.totals.damage_world = entry.totals.damage_world + damageWorld
        entry.totals.damage = entry.totals.damage + damagePlayers + damageWorld
        entry.totals.kills = entry.totals.kills + kills
        entry.totals.deaths = entry.totals.deaths + (tonumber(row.deaths) or 0)

        local label = granularity == "hour" and string.sub(row.bucket, 12, 13) .. ":00" or string.sub(row.bucket, 1, 10)
        local index = labelIndex[label]
        if index then
            entry.series.equip_seconds[index] = entry.series.equip_seconds[index] + equipSeconds
            entry.series.damage[index] = entry.series.damage[index] + damagePlayers + damageWorld
            entry.series.shots[index] = entry.series.shots[index] + shots
            entry.series.kills[index] = entry.series.kills[index] + kills
        end
    end

    local weapons = {}
    for _, class in ipairs(order) do weapons[#weapons + 1] = weaponsByClass[class] end
    return U.Ok({ granularity = granularity, labels = labels, weapons = weapons })
end

local function resetUsage(ply)
    Shared.Storage.Transaction(function()
        Shared.Storage.Query("DELETE FROM liferp_weapon_usage_hourly")
    end)
    Shared.pendingUsage = {}
    audit(ply, "weapons.reset_usage", "usage", {})
    Core.PushAll("weapons.changed", { usageReset = true })
    return U.Ok({ reset = true })
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Tweaks.Start(function()
    Tweaks.Action("weapons.snapshot", adminAction(snapshot), { rate = { max = 6, window = 10 } })
    Tweaks.Action("weapons.apply", adminAction(apply), { rate = { max = 30, window = 10 } })
    Tweaks.Action("weapons.reset", adminAction(reset), { rate = { max = 10, window = 10 } })
    Tweaks.Action("weapons.recapture", adminAction(recaptureBase), { rate = { max = 10, window = 10 } })
    Tweaks.Action("weapons.settings", adminAction(settings), { rate = { max = 10, window = 10 } })
    Tweaks.Action("weapons.usage", adminAction(function(_, data) return usage(data) end), { rate = { max = 10, window = 10 } })
    Tweaks.Action("weapons.resetUsage", adminAction(resetUsage), { rate = { max = 4, window = 10 } })

end)
