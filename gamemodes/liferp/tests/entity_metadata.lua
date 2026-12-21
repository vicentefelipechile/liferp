-- =========================================================================================================
-- LifeRP / tests/entity_metadata.lua
-- Isolated capture/restore checks for NetworkVar and SetNW* inventory metadata.
-- =========================================================================================================

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

if not Vector then
    function Vector(x, y, z) return { _kind = "vector", x = x, y = y, z = z } end
end
if not Angle then
    function Angle(p, y, r) return { _kind = "angle", p = p, y = y, r = r } end
end

local function loadIsolated(path, core, extra)
    local source = assert(file.Read("gamemodes/liferp/gamemode/" .. path, "GAME"))
    local chunk = CompileString(source, path, false)
    assert(type(chunk) == "function", tostring(chunk))
    local env = setmetatable({
        SERVER = true,
        CLIENT = false,
        LifeRP = {
            Core = core,
            Config = { Get = function() return nil end },
            Internal = {
                Util = {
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
                    ToInt = function(value) return tonumber(value) end,
                    ValidateRequestId = function() return true end,
                },
                Admin = {},
            },
            Enums = {
                Define = function() end,
                InventoryLocation = { WORLD = "world", GRID = "grid", TRANSIT = "transit", EQUIPMENT = "equipment", RECOVERY = "recovery" },
                OperationStatus = { PENDING = "pending", DONE = "done", FAILED = "failed" },
                OperationKind = { DROP = "drop", PICKUP = "pickup" },
                Privilege = { INVENTORY_REPAIR = "repair" },
            },
        },
        IsValid = function(value) return type(value) == "table" and value._valid ~= false end,
        isvector = function(value) return type(value) == "table" and value._kind == "vector" end,
        isangle = function(value) return type(value) == "table" and value._kind == "angle" end,
        isentity = function(value) return type(value) == "table" and value._kind == "entity" end,
        Vector = function(x, y, z) return { _kind = "vector", x = x, y = y, z = z } end,
        Angle = function(p, y, r) return { _kind = "angle", p = p, y = y, r = r } end,
        hook = { Run = function() end },
    }, { __index = _G })
    for key, value in pairs(extra or {}) do env[key] = value end
    setfenv(chunk, env)
    chunk()
    return env
end

local function fakeEntity(spec)
    local ent = {
        _valid = true,
        _class = spec.class,
        _model = spec.model,
        _skin = spec.skin or 0,
        _network = spec.network or {},
        _nw = spec.nw or {},
        _nw2 = spec.nw2 or {},
        restoredNetwork = nil,
        appliedNw = {},
        nw2Reads = 0,
        nw2Writes = 0,
    }
    function ent:GetClass() return self._class end
    function ent:GetModel() return self._model end
    function ent:GetSkin() return self._skin end
    function ent:SetModel(model) self._model = model end
    function ent:SetSkin(skin) self._skin = skin end
    function ent:GetNetworkVars() return self._network end
    function ent:GetNWVarTable() return self._nw end
    function ent:GetNW2VarTable()
        self.nw2Reads = self.nw2Reads + 1
        return self._nw2
    end
    function ent:RestoreNetworkVars(tab) self.restoredNetwork = tab end
    function ent:SetNWString(key, value) self.appliedNw[key] = value end
    function ent:SetNWFloat(key, value) self.appliedNw[key] = value end
    function ent:SetNWInt(key, value) self.appliedNw[key] = value end
    function ent:SetNWBool(key, value) self.appliedNw[key] = value end
    function ent:SetNWVector(key, value) self.appliedNw[key] = value end
    function ent:SetNWAngle(key, value) self.appliedNw[key] = value end
    function ent:SetNW2String(key, value)
        self.nw2Writes = self.nw2Writes + 1
        self._nw2[key] = value
    end
    function ent:IsWeapon() return false end
    function ent:IsPlayer() return false end
    return ent
end

-- =========================================================================================================
-- Checks
-- =========================================================================================================

local handle = { Shared = {}, Service = {} }
function handle.To() return handle end
function handle.Category() return handle end
function handle.Requires() end
function handle.Api() end
function handle.Start() end
function handle.Hook() end
function handle.Action() end
function handle.TimerSimple() end

local core = {
    Extend = function() return handle end,
    Diagnostics = { Report = function() end },
}

loadIsolated("server/inventory/world.lua", core, {
    ents = {
        FindByClass = function() return {} end,
        GetAll = function() return {} end,
        Create = function() return nil end,
    },
    game = { GetMap = function() return "test" end },
})

local source = fakeEntity({
    class = "liferp_donation_jar",
    model = "models/props_lab/jar01a.mdl",
    skin = 2,
    network = {
        OwnerName = "Alex",
        JarId = "jar_123",
        JarTitle = "Donation Jar",
        Offset = Vector(1, 2, 3),
        Facing = Angle(4, 5, 6),
        Linked = { _kind = "entity" },
    },
    nw = {
        ["LifeRP.Buyer"] = "Corner",
        ["LifeRP.HeistCash"] = 40,
        Flag = true,
        Tint = Vector(7, 8, 9),
        ["LifeRP.ItemInstance"] = "should_skip",
    },
    nw2 = {
        Hidden = "nw2-secret",
    },
})

local snapshot = handle.Shared.CaptureEntityState(source)
assert(snapshot.class == "liferp_donation_jar", "class must be stored")
assert(snapshot.model == "models/props_lab/jar01a.mdl", "model must be stored")
assert(snapshot.skin == 2, "skin must be stored")
assert(snapshot.network.OwnerName.kind == "string" and snapshot.network.OwnerName.value == "Alex")
assert(snapshot.network.JarId.value == "jar_123")
assert(snapshot.network.Offset.kind == "vector" and snapshot.network.Offset.value.x == 1)
assert(snapshot.network.Facing.kind == "angle" and snapshot.network.Facing.value.p == 4)
assert(snapshot.network.Linked == nil, "Entity NetworkVars must be skipped")
assert(snapshot.nw["LifeRP.Buyer"].value == "Corner")
assert(snapshot.nw["LifeRP.HeistCash"].kind == "number" and snapshot.nw["LifeRP.HeistCash"].value == 40)
assert(snapshot.nw.Flag.kind == "bool" and snapshot.nw.Flag.value == true)
assert(snapshot.nw.Tint.kind == "vector" and snapshot.nw.Tint.value.z == 9)
assert(snapshot.nw["LifeRP.ItemInstance"] == nil, "inventory bookkeeping NW keys must not be stored")
assert(snapshot.nw.Hidden == nil, "SetNW2 values must not be stored")
assert(snapshot.nw2 == nil, "NW2 tables must not be stored")
assert(source.nw2Reads == 0, "GetNW2VarTable must not be read")

local restored = fakeEntity({
    class = "liferp_donation_jar",
    model = "models/error.mdl",
    skin = 0,
    network = {},
    nw = {},
    nw2 = {},
})
handle.Shared.ApplyEntityState(restored, snapshot)
assert(restored._model == "models/props_lab/jar01a.mdl")
assert(restored._skin == 2)
assert(restored.restoredNetwork.OwnerName == "Alex")
assert(restored.restoredNetwork.JarId == "jar_123")
assert(restored.restoredNetwork.JarTitle == "Donation Jar")
assert(restored.restoredNetwork.Offset._kind == "vector" and restored.restoredNetwork.Offset.y == 2)
assert(restored.restoredNetwork.Facing._kind == "angle" and restored.restoredNetwork.Facing.r == 6)
assert(restored.appliedNw["LifeRP.Buyer"] == "Corner")
assert(restored.appliedNw["LifeRP.HeistCash"] == 40)
assert(restored.appliedNw.Flag == true)
assert(restored.appliedNw.Tint._kind == "vector" and restored.appliedNw.Tint.x == 7)
assert(restored.appliedNw.Hidden == nil, "SetNW2 values must not be restored")
assert(restored.nw2Writes == 0, "SetNW2 must not be written")

print("[LifeRP] Isolated entity metadata checks passed.")
