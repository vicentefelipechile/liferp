-- =========================================================================================================
-- LifeRP / server/players/gestures.lua
-- Player gestures (dance, agree, bow...): chat commands + the /gestures menu.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Gestures = LifeRP.Core.Extend("players").To("gestures")
local Shared = Gestures.Category().Shared

local GESTURES = {
    agree = ACT_GMOD_GESTURE_AGREE,
    becon = ACT_GMOD_GESTURE_BECON,
    bow = ACT_GMOD_GESTURE_BOW,
    disagree = ACT_GMOD_GESTURE_DISAGREE,
    wave = ACT_GMOD_GESTURE_WAVE,
    point = ACT_GMOD_GESTURE_POINT,
    dance = ACT_GMOD_TAUNT_DANCE,
}

local COOLDOWN = 2

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function playGesture(ply, name)
    if not IsValid(ply) then return U.Err("invalid_actor", "Invalid player.") end
    local act = GESTURES[string.lower(tostring(name or ""))]
    if not act then return U.Err("invalid_gesture", "Unknown gesture.") end
    if not ply:Alive() then return U.Err("dead", "You cannot gesture right now.") end
    local character = Core.Service("Players").GetCharacter(ply)
    if not character then return U.Err("no_character", "Select a character first.") end
    if character.arrested then return U.Err("arrested", "You cannot gesture while arrested.") end
    if ply.LifeRPGestureAt and CurTime() < ply.LifeRPGestureAt then
        return U.Err("cooldown", "Wait a moment before gesturing again.")
    end
    ply.LifeRPGestureAt = CurTime() + COOLDOWN
    ply:AnimRestartGesture(GESTURE_SLOT_CUSTOM, act, true)
    return U.Ok({ gesture = string.lower(tostring(name)) })
end

Shared.PlayGesture = playGesture
Gestures.Api("PlayGesture", playGesture)

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Gestures.Start(function()
    Gestures.Action("gestures.play", function(ply, data)
        return playGesture(ply, data and data.name)
    end, { rate = { max = 8, window = 10 } })

    Gestures.Command("gestures", "Open the gestures menu.", function(ply)
        Core.Push(ply, "gestures.open", {})
    end)

    for name in pairs(GESTURES) do
        Gestures.Command(name, "Play the " .. name .. " gesture.", function(ply)
            local result = playGesture(ply, name)
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)
    end
end)
