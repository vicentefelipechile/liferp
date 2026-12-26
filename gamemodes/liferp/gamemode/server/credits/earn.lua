-- =========================================================================================================
-- LifeRP / server/credits/earn.lua
-- Credit rewards: presence time, daily streak, job activities and kills.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Earn = LifeRP.Core.Extend("credits").To("earn")
local Shared = Earn.Category().Shared

Earn.Requires("Storage", "Config", "Players")

local PRESENCE_TICK_SECONDS = 15

local ACTIVITY_AMOUNT_KEYS = {
    salary = "credits.activity_salary",
    heal = "credits.activity_heal",
    arrest = "credits.activity_arrest",
    collect = "credits.activity_collect",
    sell = "credits.activity_sell",
    craft = "credits.activity_craft",
}

local sessions = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function dayStamp(timestamp)
    return os.date("%Y%m%d", timestamp)
end

local function claimDaily(ply)
    if not IsValid(ply) or not Shared.enabled() then return nil end
    local steamid = Shared.steamOf(ply)
    local today = dayStamp(Shared.now())
    local yesterday = dayStamp(Shared.now() - 86400)
    local result
    Shared.Storage.Transaction(function()
        local row = Shared.ensureAccountTx(steamid)
        if row.last_daily == today then
            result = {
                duplicate = true,
                amount = 0,
                balance = tonumber(row.balance),
                streak = tonumber(row.streak),
                lastDaily = today,
            }
            return
        end
        local streak = row.last_daily == yesterday and tonumber(row.streak) + 1 or 1
        local effectiveStreak = math.min(streak, LifeRP.Config.Get("credits.daily_streak_max_days"))
        local amount = LifeRP.Config.Get("credits.daily_amount")
            + LifeRP.Config.Get("credits.daily_streak_bonus") * (effectiveStreak - 1)
        local requestId = "credits_daily_" .. steamid .. "_" .. today
        local balance = tonumber(row.balance)
        if amount > 0 then
            local credited
            balance, credited = Shared.addCreditsTx(steamid, amount, "Daily reward", requestId, nil)
            amount = credited
        end
        Shared.Storage.Query("UPDATE liferp_credit_accounts SET last_daily = "
            .. Shared.Storage.Escape(today) .. ", streak = " .. streak
            .. ", revision = revision + 1, updated_at = " .. Shared.now()
            .. " WHERE steamid = " .. Shared.Storage.Escape(steamid))
        result = {
            duplicate = false,
            amount = amount,
            balance = balance,
            streak = streak,
            lastDaily = today,
        }
        Shared.storeRequest(requestId, "credits.daily", nil, result)
    end)

    if result and not result.duplicate then
        if result.amount > 0 then
            Core.Notify(ply, string.format("Daily reward: +%d credits (streak %d).", result.amount, result.streak), "success")
        end
        Shared.SendState(ply)
    end
    return result
end

local function earnActivity(ply, activity)
    if not IsValid(ply) or not Shared.enabled() then return U.Ok({ credited = 0, duplicate = true }) end
    local players = Core.Service("Players")
    local character = players.GetCharacter(ply)
    if not character then return U.Ok({ credited = 0, duplicate = true }) end
    local amountKey = ACTIVITY_AMOUNT_KEYS[activity]
    local amount = LifeRP.Config.Get(amountKey)
    if amount <= 0 then return U.Ok({ credited = 0, duplicate = true, balance = Shared.balanceOf(tostring(ply:SteamID64())) or 0 }) end

    local cooldown = LifeRP.Config.Get("credits.activity_cooldown")
    local requestId
    if cooldown > 0 then
        requestId = "credits_act_" .. tostring(ply:SteamID64()) .. "_" .. activity .. "_" .. math.floor(Shared.now() / cooldown)
    else
        requestId = Shared.Storage.GenerateId("credits_act")
    end
    return Shared.EarnSteam(tostring(ply:SteamID64()), amount, "Activity:" .. activity, requestId, ply, ply)
end

local function startSession(ply)
    if not IsValid(ply) then return nil end
    local players = Core.Service("Players")
    if not players.IsPersistable(ply) then return nil end
    local session = sessions[ply]
    if session then return session end
    session = {
        steamid = tostring(ply:SteamID64()),
        startedAt = Shared.now(),
        cycles = 0,
        lastDaily = dayStamp(Shared.now()),
    }
    sessions[ply] = session
    return session
end

local function presenceTick()
    if not Shared.enabled() then return end
    local interval = LifeRP.Config.Get("credits.time_interval")
    local amount = LifeRP.Config.Get("credits.time_amount")
    local today = dayStamp(Shared.now())
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            local session = startSession(ply)
            if session then
                if session.lastDaily ~= today then
                    session.lastDaily = today
                    claimDaily(ply)
                end
                local elapsed = Shared.now() - session.startedAt
                local due = math.floor(elapsed / interval)
                while session.cycles < due do
                    session.cycles = session.cycles + 1
                    if amount > 0 then
                        local cycleAt = session.startedAt + session.cycles * interval
                        local requestId = "credits_time_" .. session.steamid .. "_" .. cycleAt
                        local earned = Shared.EarnSteam(session.steamid, amount, "Time on server", requestId, nil, nil)
                        if earned.ok and earned.data.credited > 0 then Shared.SendState(ply) end
                    end
                end
            end
        end
    end
end

Shared.ClaimDaily = claimDaily
Shared.EarnActivity = earnActivity

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function onPlayerDeath(victim, inflictor, attacker)
    local victimSteam = Shared.steamOf(victim)
    if victimSteam then
        Shared.OnKillCosmetics(attacker, victim)
    end

    if not IsValid(attacker) or not attacker:IsPlayer() or attacker == victim then return end
    if not attacker:Alive() then return end
    local players = Core.Service("Players")
    local attackerCharacter = players.GetCharacter(attacker)
    local victimCharacter = players.GetCharacter(victim)
    if not attackerCharacter or not victimCharacter then return end

    local amount = LifeRP.Config.Get("credits.kill_amount")
    if amount <= 0 or not Shared.enabled() then return end
    local cooldown = LifeRP.Config.Get("credits.kill_cooldown")
    local bucket = cooldown > 0 and math.floor(Shared.now() / cooldown) or Shared.now()
    local requestId = "credits_kill_" .. tostring(attacker:SteamID64()) .. "_" .. bucket
    Shared.EarnSteam(tostring(attacker:SteamID64()), amount, "Kill", requestId, attacker, attacker)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Earn.Api("EarnActivity", earnActivity)
Earn.Api("ClaimDaily", claimDaily)

Earn.Start(function()
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            startSession(ply)
            claimDaily(ply)
        end
    end

    Earn.Timer(PRESENCE_TICK_SECONDS, 0, presenceTick)

    Earn.Hook("PlayerInitialSpawn", function(ply)
        if startSession(ply) then
            claimDaily(ply)
            Shared.SendState(ply)
        end
    end)

    Earn.Hook("PlayerDisconnected", function(ply)
        sessions[ply] = nil
    end)

    Earn.Hook("PlayerDeath", onPlayerDeath)
end)
