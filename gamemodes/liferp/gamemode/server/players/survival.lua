-- =========================================================================================================
-- LifeRP / server/players/survival.lua
-- Sleep toggle for the players category (hunger system removed).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Survival = LifeRP.Core.Extend("players").To("survival")
local Shared = Survival.Category().Shared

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
end

Shared.WakePlayer = wake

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
        if session then session.asleep = false end
        if IsValid(ply) then ply:SetNWBool("LifeRPAsleep", false) end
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
