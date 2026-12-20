-- =========================================================================================================
-- LifeRP / tests/physgun_gestures.lua
-- Isolated physgun player-pickup checks: deny, gesture, bypass, cooldown and skipped targets.
-- =========================================================================================================

-- =========================================================================================================
-- Constants
-- =========================================================================================================

HOOK_HIGH = HOOK_HIGH or -1

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function loadIsolated(path, core, extra)
    local source = assert(file.Read("gamemodes/liferp/gamemode/" .. path, "GAME"))
    local chunk = CompileString(source, path, false)
    assert(type(chunk) == "function", tostring(chunk))
    local env = setmetatable({
        SERVER = true,
        CLIENT = false,
        LifeRP = { Core = core },
        IsValid = function(value) return value ~= nil and value ~= false and value._valid ~= false end,
        CurTime = extra.CurTime,
        GESTURE_SLOT_CUSTOM = 6,
        ACT_GMOD_GESTURE_DISAGREE = 1600,
        HOOK_HIGH = -1,
    }, { __index = _G })
    for key, value in pairs(extra) do env[key] = value end
    setfenv(chunk, env)
    chunk()
    return env
end

local function fakePlayer(alive)
    local ply = { _valid = true, _alive = alive ~= false, _player = true, gestures = 0 }
    function ply:IsPlayer() return self._player end
    function ply:Alive() return self._alive end
    function ply:AnimRestartGesture() self.gestures = self.gestures + 1 end
    return ply
end

-- =========================================================================================================
-- Checks
-- =========================================================================================================

local hooks = {}
local hookPriorities = {}
local stopFn
local shared = {}
local handle = { Shared = shared, Service = {} }
function handle.To() return handle end
function handle.Category() return handle end
function handle.Start(fn) handle._start = fn end
function handle.Stop(fn) stopFn = fn end
function handle.Hook(event, fn, priority)
    hooks[event] = fn
    hookPriorities[event] = priority
end

local now = 0
local holder = fakePlayer(true)
local target = fakePlayer(true)
local staff = fakePlayer(true)
local dead = fakePlayer(false)
local otherDim = fakePlayer(true)
local prop = { _valid = true, _player = false }
function prop:IsPlayer() return false end

shared.isBypass = function(ply) return ply == staff end

local dimensions = {
    SameDimension = function(a, b) return a ~= otherDim and b ~= otherDim end,
}

local core = {
    Extend = function() return handle end,
    Service = function(name)
        if name == "Dimensions" then return dimensions end
        return nil
    end,
}

loadIsolated("server/protection/physgun_gestures.lua", core, {
    CurTime = function() return now end,
})
handle._start()

assert(hookPriorities.PhysgunPickup == HOOK_HIGH, "gesture pickup must run before default PhysgunPickup hooks")
assert(hooks.PhysgunPickup(holder, prop) == nil, "props must stay untouched")
assert(hooks.PhysgunPickup(holder, holder) == nil, "self pickup must stay untouched")
assert(hooks.PhysgunPickup(holder, dead) == nil and dead.gestures == 0, "dead targets must be skipped")
assert(hooks.PhysgunPickup(holder, otherDim) == nil and otherDim.gestures == 0, "cross-dimension targets must be skipped")
assert(hooks.PhysgunPickup(staff, target) == nil and target.gestures == 0, "bypass staff must pick up without a gesture")

assert(hooks.PhysgunPickup(holder, target) == false, "non-staff player pickup must be denied")
assert(target.gestures == 1, "the target must play the disagree gesture")
assert(holder.gestures == 0, "the physgun holder must not play the gesture")

now = 1
assert(hooks.PhysgunPickup(holder, target) == false and target.gestures == 1, "cooldown must suppress repeat gestures")
now = 2
assert(hooks.PhysgunPickup(holder, target) == false and target.gestures == 2, "gesture must replay after the cooldown")

hooks.PlayerDisconnected(target)
now = 2.1
assert(hooks.PhysgunPickup(holder, target) == false and target.gestures == 3, "disconnect must clear the target cooldown")

stopFn()
now = 10
assert(hooks.PhysgunPickup(holder, target) == false and target.gestures == 4, "stop must clear stored cooldown state")

print("[LifeRP] Isolated physgun gesture checks passed.")
