-- =========================================================================================================
-- LifeRP / tests/dimensions.lua
-- Isolated dimension registry checks: persistence, isolation and destroy-to-main moves.
-- =========================================================================================================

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
        LifeRP = {
            Core = core,
            Config = { Get = function(key)
                if key == "dimensions.enabled" then return true end
                if key == "dimensions.max_dimensions" then return 64 end
                return nil
            end },
            Internal = { Util = {
                Err = function(code, message) return { ok = false, error = { code = code, message = message } } end,
                Ok = function(data) return { ok = true, data = data } end,
                Try = function(fn)
                    local ok, result = pcall(fn)
                    if ok then
                        if type(result) == "table" and result.ok ~= nil then return result end
                        return { ok = true, data = result }
                    end
                    return { ok = false, error = { code = "internal_error", message = tostring(result) } }
                end,
                Trim = function(value) return tostring(value):match("^%s*(.-)%s*$") end,
                HasControlCharacters = function(value) return tostring(value):find("%c") ~= nil end,
            } },
        },
        IsValid = function(value) return value ~= nil and value ~= false end,
    }, { __index = _G })
    for key, value in pairs(extra) do env[key] = value end
    setfenv(chunk, env)
    chunk()
    return env
end

-- =========================================================================================================
-- Checks
-- =========================================================================================================

local api, hooks = {}, {}
local handle = { Shared = {}, Service = {} }
function handle.Requires() end
function handle.Api(name, fn) api[name] = fn end
function handle.RawApi() end
function handle.Init(fn) handle._init = fn end
function handle.Start(fn) handle._start = fn end
function handle.Health(fn) handle._health = fn end
function handle.Hook(event, fn) hooks[event] = fn end
function handle.Timer() end

local world = { _isPlayer = false }
local function fakeEntity(isPlayer, weapons)
    local ent = { _isPlayer = isPlayer, _weapons = weapons or {}, prevented = {} }
    function ent:IsPlayer() return self._isPlayer end
    function ent:SetPreventTransmit(viewer, hidden) self.prevented[viewer] = hidden end
    function ent:GetWeapons() return self._weapons end
    return ent
end

local playerA = fakeEntity(true)
local weaponB = fakeEntity(false)
local playerB = fakeEntity(true, { weaponB })
local prop = fakeEntity(false)
local players = { playerA, playerB }

local stored
local storage = {
    Row = function() return stored and { value = stored } or nil end,
    Query = function() end,
    Escape = function(value) return type(value) == "table" and "x" or tostring(value) end,
    JsonEncode = function(value) stored = value; return value end,
    JsonDecode = function(value) return value end,
    Transaction = function(fn) return fn() end,
}

local core = {
    Extend = function() return handle end,
    Service = function() return storage end,
}

loadIsolated("server/dimensions.lua", core, {
    player = { GetAll = function() return players end },
    ents = { FindByClass = function() return {} end },
    game = { GetWorld = function() return world end },
})
local context = { SetService = function() end, Service = function() return storage end }
handle._init(context)
handle._start(context)

assert(#api.List() == 1 and api.List()[1].id == 0)
local created = api.Create("Garage")
assert(created.ok and created.data == 1, "Create must allocate id 1")
assert(not api.Create(string.rep("x", 49)).ok)
assert(not api.SetPlayer(playerB, 99).ok)

assert(api.SetPlayer(playerB, 1).ok)
assert(api.GetPlayer(playerB) == 1 and api.GetPlayer(playerA) == 0)
assert(api.SameDimension(playerA, playerB) == false and api.SameDimension(playerB, playerB) == true)

assert(api.SetEntity(prop, 1).ok)
assert(api.GetEntity(prop) == 1)
assert(prop.prevented[playerA] == true and prop.prevented[playerB] == false)
assert(playerB.prevented[playerA] == true and playerA.prevented[playerB] == true)
assert(weaponB.prevented[playerA] == true)
assert(#api.PlayersIn(1) == 1 and api.PlayersIn(1)[1] == playerB)
assert(#api.EntitiesIn(1) == 1 and api.EntitiesIn(1)[1] == prop and #api.EntitiesIn(0) == 0)

assert(hooks.ShouldCollide(prop, playerA) == false)
assert(hooks.ShouldCollide(prop, playerB) == nil)
assert(hooks.ShouldCollide(world, playerB) == nil)
local damageByA = { _attacker = playerA }
function damageByA:GetAttacker() return self._attacker end
assert(hooks.EntityTakeDamage(playerB, damageByA) == true)
assert(hooks.PlayerCanHearPlayersVoice(playerA, playerB) == false)
assert(hooks.PlayerCanHearPlayersVoice(playerB, playerB) == nil)
assert(not api.SetEntity(world, 1).ok)

-- Definitions survive a restart (Start reloads them from Storage); assignments are runtime-only.
handle._start(context)
assert(#api.List() == 2 and api.List()[2].id == 1)

assert(api.Destroy(1).ok)
assert(api.GetPlayer(playerB) == 0 and api.GetEntity(prop) == 0)
assert(prop.prevented[playerA] == false)
assert(#api.List() == 1)
assert(api.Destroy(0).error.code == "main_dimension")

print("[LifeRP] Isolated dimension checks passed.")
