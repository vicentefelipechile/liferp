-- =========================================================================================================
-- LifeRP / server/players/survival.lua
-- Hunger drain/starvation and the sleep toggle for the players category.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Survival = LifeRP.Core.Extend("players").To("survival")
local Shared = Survival.Category().Shared

local MAX_HUNGER = 100
local TICK_SECONDS = 1
local WAKE_KEYS = {
    IN_FORWARD, IN_BACK, IN_MOVELEFT, IN_MOVERIGHT, IN_JUMP, IN_ATTACK, IN_ATTACK2, IN_USE,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function sessionOf(ply)
    return Shared.getSession(ply)
end

local function hungerOf(ply)
    local session = sessionOf(ply)
    if not session then return nil end
    if session.hunger == nil then session.hunger = MAX_HUNGER end
    return session.hunger
end

local function setHunger(ply, value)
    local session = sessionOf(ply)
    if not session then return end
    session.hunger = math.Clamp(math.floor(value), 0, MAX_HUNGER)
    ply:SetNWInt("LifeRP.Hunger", session.hunger)
end

local function wake(ply)
    local session = sessionOf(ply)
    if not session or not session.asleep then return end
    session.asleep = false
    ply:SetNWBool("LifeRPAsleep", false)
    ply:Freeze(false)
end

local function sleep(ply)
    local session = sessionOf(ply)
    if not session or not session.characterId or not ply:Alive() then return end
    if not LifeRP.Config.Get("survival.sleep_enabled") then
        Core.Notify(ply, "Sleep is disabled on this server.", "error")
        return
    end
    session.asleep = true
    ply:SetNWBool("LifeRPAsleep", true)
    ply:Freeze(true)
    Core.Notify(ply, "You fall asleep. Press movement, jump or attack keys (or /sleep again) to wake up.", "info")
end

local function addHunger(ply, amount)
    if not IsValid(ply) then return 0 end
    local current = hungerOf(ply)
    if current == nil then return 0 end
    setHunger(ply, current + math.max(0, math.floor(amount or 0)))
    return sessionOf(ply).hunger
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function tickPlayer(ply)
    local session = sessionOf(ply)
    if not session or not session.characterId then return end

    if session.asleep then
        for _, key in ipairs(WAKE_KEYS) do
            if ply:KeyDown(key) then wake(ply) break end
        end
    end

    if not LifeRP.Config.Get("survival.enabled") then
        ply:SetNWInt("LifeRP.Hunger", -1)
        return
    end
    if not ply:Alive() or session.arrested then return end

    local now = os.time()
    if not session.nextHungerAt then session.nextHungerAt = now + LifeRP.Config.Get("survival.loss_interval") end
    if now < session.nextHungerAt then return end
    session.nextHungerAt = now + LifeRP.Config.Get("survival.loss_interval")

    local hunger = hungerOf(ply)
    if hunger > 0 then
        setHunger(ply, hunger - 1)
    else
        local damage = LifeRP.Config.Get("survival.starve_damage")
        if damage > 0 then
            ply:TakeDamage(damage, ply, ply)
            Core.Notify(ply, "You are starving. Eat something.", "warning")
        end
    end
end

Shared.AddHunger = addHunger
Shared.WakePlayer = wake

Survival.RawApi("AddHunger")
Survival.Api("AddHunger", addHunger)

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Survival.Start(function()
    Survival.Timer(TICK_SECONDS, 0, function()
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) then tickPlayer(ply) end
        end
    end)

    Survival.Hook("PlayerSpawn", function(ply)
        local session = sessionOf(ply)
        if session and session.characterId then
            session.nextHungerAt = nil
            setHunger(ply, MAX_HUNGER)
        end
    end)

    Survival.Hook("EntityTakeDamage", function(target)
        if IsValid(target) and target:IsPlayer() then wake(target) end
    end)

    Survival.Hook("PlayerDisconnected", function(ply)
        wake(ply)
    end)

    Survival.Command("sleep", "Fall asleep or wake up.", function(ply)
        local session = sessionOf(ply)
        if not session or not session.characterId then
            Core.Notify(ply, "Select a character first.", "error")
            return
        end
        if session.asleep then wake(ply) else sleep(ply) end
    end)
end)
