-- =========================================================================================================
-- LifeRP / server/protection/physgun_gestures.lua
-- Deny non-staff physgun pickup of players and play the target disagree gesture.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Gestures = LifeRP.Core.Extend("protection").To("physgun_gestures")
local Shared = Gestures.Category().Shared

local GESTURE_COOLDOWN = 2
local DISAGREE_SLOT = GESTURE_SLOT_CUSTOM
local DISAGREE_ACTIVITY = ACT_GMOD_GESTURE_DISAGREE
local DISAGREE_AUTOKILL = true

local lastGesture = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function isLivePlayer(ent)
    return IsValid(ent) and ent:IsPlayer() and ent:Alive()
end

local function sameDimension(ply, ent)
    local dimensions = Core.Service("Dimensions")
    if not dimensions or not dimensions.SameDimension then return true end
    return dimensions.SameDimension(ply, ent) == true
end

local function holderHasBypass(ply)
    return Shared.isBypass and Shared.isBypass(ply) == true
end

local function pruneGestureTimes()
    for target in pairs(lastGesture) do
        if not IsValid(target) then lastGesture[target] = nil end
    end
end

local function playDisagree(target)
    pruneGestureTimes()
    local now = CurTime()
    local previous = lastGesture[target]
    if previous and now - previous < GESTURE_COOLDOWN then return end
    lastGesture[target] = now
    -- Server AnimRestartGesture replicates the disagree pose to nearby clients.
    target:AnimRestartGesture(DISAGREE_SLOT, DISAGREE_ACTIVITY, DISAGREE_AUTOKILL)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function handlePhysgunPickup(ply, ent)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if not IsValid(ent) or not ent:IsPlayer() then return end
    if ent == ply then return end
    if not isLivePlayer(ent) then return end
    -- Leave cross-dimension pickup to the dimensions hook so that boundary stays intact.
    if not sameDimension(ply, ent) then return end
    if holderHasBypass(ply) then return end
    playDisagree(ent)
    return false
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Gestures.Start(function()
    -- hook.Call stops at the first non-nil return, so this must run before ownership or dimensions denials.
    Gestures.Hook("PhysgunPickup", handlePhysgunPickup, HOOK_HIGH)
    Gestures.Hook("PlayerDisconnected", function(ply)
        lastGesture[ply] = nil
    end)
end)

Gestures.Stop(function()
    for target in pairs(lastGesture) do lastGesture[target] = nil end
end)
