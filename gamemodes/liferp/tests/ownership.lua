-- =========================================================================================================
-- LifeRP / tests/ownership.lua
-- Isolated ownership permission, sharing, grace, use, vehicle and compatibility checks.
-- =========================================================================================================

if LifeRP and LifeRP.ConfigSchema then
    local defaults = LifeRP.ConfigSchema.Defaults()
    assert(defaults.protection.disconnect_grace_seconds == 120, "default grace stays 120")
    assert(defaults.protection.freeze_on_drop == true, "freeze on drop is on by default")
    assert(defaults.protection.restrict_use == false, "entity use stays open by default")
    assert(defaults.protection.vehicle_runover == true, "vehicle run-over stays allowed by default")
    assert(defaults.protection.anti_propkill == true, "prop-kill protection is on by default")
    assert(defaults.protection.world_groups[1] == "superadmin", "world props default to superadmin")
    local old = LifeRP.ConfigSchema.Defaults()
    old.protection.disconnect_grace_seconds = 3600
    local normalized = LifeRP.ConfigSchema.Normalize(old)
    assert(normalized.protection.disconnect_grace_seconds == 300, "grace is capped at 300 seconds")
    local entry = LifeRP.ConfigSchema.GetEntry("protection.disconnect_grace_seconds")
    assert(entry.max == 300, "schema max grace is 300")
    return
end

local config = {
    ["protection.enabled"] = true,
    ["protection.max_props"] = 40,
    ["protection.max_props_global"] = 200,
    ["protection.disconnect_grace_seconds"] = 120,
    ["protection.allow_physgun"] = true,
    ["protection.allowed_tools"] = { "spawner", "paint", "colour", "material", "remover" },
    ["protection.own_props"] = true,
    ["protection.own_entities"] = true,
    ["protection.own_vehicles"] = true,
    ["protection.own_chairs"] = true,
    ["protection.protect_world"] = true,
    ["protection.superadmin_override"] = true,
    ["protection.cami_bypasses_others"] = true,
    ["protection.cami_bypasses_world"] = false,
    ["protection.world_privilege"] = "",
    ["protection.other_privilege"] = "liferp.protection.bypass",
    ["protection.world_groups"] = { "superadmin" },
    ["protection.other_groups"] = { "moderator" },
    ["protection.world_prop_groups"] = {},
    ["protection.world_entity_groups"] = {},
    ["protection.world_vehicle_groups"] = {},
    ["protection.world_chair_groups"] = {},
    ["protection.other_prop_groups"] = {},
    ["protection.other_entity_groups"] = {},
    ["protection.other_vehicle_groups"] = {},
    ["protection.other_chair_groups"] = {},
    ["protection.sharing_enabled"] = true,
    ["protection.share_friends"] = true,
    ["protection.share_objects"] = true,
    ["protection.restrict_use"] = false,
    ["protection.restrict_use_classes"] = {},
    ["protection.open_use_classes"] = {},
    ["protection.freeze_on_drop"] = true,
    ["protection.anti_propkill"] = true,
    ["protection.anti_grief"] = true,
    ["protection.vehicle_runover"] = true,
}

local function makeHandle(name, shared)
    local handle = { Name = name, Shared = shared or {}, Service = {} }
    function handle.To(child) return makeHandle(name .. "." .. child, handle.Shared) end
    function handle.Category() return handle end
    function handle.Parent() return handle end
    function handle.Requires() end
    function handle.Api() end
    function handle.RawApi() end
    function handle.Init() end
    function handle.Start() end
    function handle.Stop() end
    function handle.Health() end
    function handle.Action() end
    function handle.Hook() end
    function handle.Command() end
    function handle.Timer() end
    function handle.TimerSimple() end
    return handle
end

local handles = {}
LifeRP = LifeRP or {}
LifeRP.Core = {
    Extend = function(name)
        handles[name] = handles[name] or makeHandle(name, {})
        return handles[name]
    end,
    Service = function(id)
        if id == "Dimensions" then
            return {
                GetEntity = function() return 0 end,
                GetPlayer = function() return 0 end,
                SetEntity = function() end,
            }
        end
        if id == "Players" then
            return { GetCharacter = function() return { id = 1, arrested = false } end }
        end
        if id == "Properties" then
            return { ZonesActive = function() return {} end }
        end
        if id == "Storage" then return {} end
        if id == "Config" then return { OnChange = function() end } end
        return {}
    end,
    Notify = function() end,
    Diagnostics = { Report = function() end },
}
LifeRP.Config = {
    Get = function(key) return config[key] end,
}
LifeRP.Internal = {
    Util = {
        Err = function(code, message) return { ok = false, error = { code = code, message = message } } end,
        Ok = function(data) return { ok = true, data = data } end,
        Trim = function(value) return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")) end,
        Count = function(value)
            local n = 0
            for _ in pairs(value or {}) do n = n + 1 end
            return n
        end,
    },
    Admin = {
        Can = function(ply, privilege)
            return ply and ply._bypass == true and privilege == "liferp.protection.bypass"
        end,
    },
}
LifeRP.Enums = {
    Privilege = { PROTECTION_BYPASS = "liferp.protection.bypass" },
    ZoneKind = { EXCLUSION = "exclusion" },
}
LifeRP.Admin = { Audit = function() end }

NULL = NULL or { _null = true }
player = player or {}
function player.GetBySteamID64(steamid)
    return player._bySteam and player._bySteam[steamid] or nil
end
function player.GetAll()
    return player._all or {}
end

local function fakePlayer(spec)
    local ply = {
        _valid = true,
        _steamid = spec.steamid,
        _group = spec.group or "user",
        _super = spec.superadmin == true,
        _admin = spec.admin == true,
        _bypass = spec.bypass == true,
        _nick = spec.nick or spec.steamid,
    }
    function ply:SteamID64() return self._steamid end
    function ply:GetUserGroup() return self._group end
    function ply:IsUserGroup(name) return string.lower(self._group) == string.lower(name) end
    function ply:IsSuperAdmin() return self._super end
    function ply:IsAdmin() return self._admin or self._super end
    function ply:IsPlayer() return true end
    function ply:GetClass() return "player" end
    function ply:GetParent() return nil end
    function ply:IsVehicle() return false end
    function ply:IsWorld() return false end
    function ply:Nick() return self._nick end
    function ply:GetNWString() return self._nick end
    function ply:Alive() return true end
    function ply:GetPos() return { x = 0, y = 0, z = 0 } end
    function ply:GetCollisionBounds() return { x = -16, y = -16, z = 0 }, { x = 16, y = 16, z = 72 } end
    return ply
end

local function fakeEntity(spec)
    local ent = {
        _valid = true,
        _class = spec.class or "prop_physics",
        _vehicle = spec.vehicle == true,
        LVS = spec.lvs,
        IsSimfphyscar = spec.simfphys,
        LifeRPAllowUse = spec.allowUse,
    }
    function ent:GetClass() return self._class end
    function ent:IsVehicle() return self._vehicle end
    function ent:IsWorld() return false end
    function ent:IsPlayer() return false end
    function ent:GetPos() return { x = 0, y = 0, z = 0 } end
    function ent:GetParent() return spec.parent end
    function ent:GetPhysicsObject() return spec.phys or { _valid = false } end
    function ent:WorldSpaceCollisionBounds() return { x = -8, y = -8, z = 0 }, { x = 8, y = 8, z = 16 } end
    function ent:GetCollisionGroup() return 0 end
    function ent:SetCollisionGroup() end
    function ent:GetCreator() return nil end
    return ent
end

IsValid = function(value)
    if value == nil or value == NULL then return false end
    if type(value) ~= "table" then return false end
    return value._valid ~= false
end

FindMetaTable = function()
    return {}
end

local function loadFile(path)
    local source = assert(file.Read("gamemodes/liferp/gamemode/" .. path, "GAME"))
    local chunk = CompileString(source, path, false)
    assert(type(chunk) == "function", tostring(chunk))
    chunk()
end

loadFile("server/protection.lua")
loadFile("server/protection/ownership.lua")
loadFile("server/protection/safety.lua")
loadFile("server/protection/compat.lua")

local Shared = LifeRP.Core.Extend("protection").Shared
assert(Shared.kindOf, "protection root must publish kindOf")
assert(Shared.canAct, "protection root must publish canAct")

local owner = fakePlayer({ steamid = "1", nick = "Owner" })
local friend = fakePlayer({ steamid = "2", nick = "Friend" })
local stranger = fakePlayer({ steamid = "3", nick = "Stranger" })
local moderator = fakePlayer({ steamid = "4", nick = "Mod", group = "moderator" })
local admin = fakePlayer({ steamid = "5", nick = "Admin", group = "admin", admin = true, bypass = true })
local superadmin = fakePlayer({ steamid = "6", nick = "Super", group = "superadmin", superadmin = true, admin = true, bypass = true })
player._bySteam = {
    ["1"] = owner, ["2"] = friend, ["3"] = stranger, ["4"] = moderator, ["5"] = admin, ["6"] = superadmin,
}

local prop = fakeEntity({ class = "prop_physics" })
local sent = fakeEntity({ class = "liferp_radio" })
local chair = fakeEntity({ class = "prop_vehicle_prisoner_pod", vehicle = true })
local jeep = fakeEntity({ class = "prop_vehicle_jeep", vehicle = true })
local lvs = fakeEntity({ class = "lvs_wheeldrive_coupe", lvs = true })
local simfphys = fakeEntity({ class = "gmod_sent_vehicle_fphysics_base", simfphys = true })
local worldProp = fakeEntity({ class = "prop_physics" })
local worldspawn = fakeEntity({ class = "worldspawn" })
function worldspawn:IsWorld() return true end

assert(Shared.kindOf(prop) == "prop", "physics props are props")
assert(Shared.kindOf(sent) == "entity", "scripted ents are entities")
assert(Shared.kindOf(chair) == "chair", "prisoner pods are chairs")
assert(Shared.kindOf(jeep) == "vehicle", "jeeps are vehicles")
assert(Shared.kindOf(lvs) == "vehicle", "LVS vehicles are vehicles")
assert(Shared.kindOf(simfphys) == "vehicle", "simfphys vehicles are vehicles")

Shared.owned[prop] = { steamid = "1", characterId = 1, createdAt = 1 }
Shared.owned[sent] = { steamid = "1", characterId = 1, createdAt = 1 }
Shared.owned[chair] = { steamid = "1", characterId = 1, createdAt = 1 }
Shared.owned[jeep] = { steamid = "1", characterId = 1, createdAt = 1 }
Shared.owned[lvs] = { steamid = "1", characterId = 1, createdAt = 1 }

assert(Shared.canAct(owner, prop, "move") == true, "owners can move their props")
assert(Shared.canAct(stranger, prop, "move") == false, "strangers cannot move owned props")
assert(Shared.canAct(moderator, prop, "move") == true, "configured groups can move other players' props")
assert(Shared.canAct(admin, prop, "move") == true, "CAMI bypass can move other players' props")
assert(Shared.canAct(stranger, worldProp, "move") == false, "world props stay protected")
assert(Shared.canAct(admin, worldProp, "move") == false, "admins cannot move world props by default")
assert(Shared.canAct(superadmin, worldProp, "move") == true, "superadmins can move world props")
assert(Shared.canAct(stranger, worldspawn, "tool") == true, "tools can still target worldspawn")
assert(Shared.canAct(stranger, worldspawn, "move") == true, "worldspawn is not a protected world prop")

assert(Shared.canAct(stranger, sent, "use") == true, "entities stay usable by default")
assert(Shared.canAct(stranger, chair, "use") == true, "sitting on chairs is not blocked")
assert(Shared.canAct(stranger, jeep, "use") == true, "entering vehicles is not blocked")
config["protection.restrict_use"] = true
assert(Shared.canAct(stranger, sent, "use") == false, "restricted use blocks strangers")
assert(Shared.canAct(owner, sent, "use") == true, "owners can still use restricted entities")
config["protection.restrict_use"] = false
config["protection.restrict_use_classes"] = { "liferp_radio" }
assert(Shared.canAct(stranger, sent, "use") == false, "listed classes can require permission to use")
config["protection.restrict_use_classes"] = {}

Shared.friendShares["1"] = { ["2"] = { move = true, tools = true, use = false } }
assert(Shared.canAct(friend, prop, "move") == true, "friend share allows moving")
assert(Shared.canAct(friend, prop, "tool") == true, "friend share allows tools")
Shared.objectShares[sent] = { ["3"] = { move = true, tools = false, use = true } }
assert(Shared.canAct(stranger, sent, "move") == true, "object share allows moving that object")
assert(Shared.canAct(stranger, prop, "move") == false, "object share does not leak to other props")

config["protection.own_vehicles"] = false
assert(Shared.canAct(stranger, jeep, "move") == true, "vehicle protection can be turned off")
config["protection.own_vehicles"] = true

config["protection.disconnect_grace_seconds"] = 900
assert(Shared.graceSeconds() == 300, "runtime grace never exceeds 300 seconds")
config["protection.disconnect_grace_seconds"] = 0
assert(Shared.graceSeconds() == 0, "zero grace removes immediately")
config["protection.disconnect_grace_seconds"] = 120

assert(Shared.cfg("freeze_on_drop"), "freeze on drop defaults on")
assert(Shared.vehicleInvolved(lvs) == true, "LVS counts as a vehicle for run-over")
assert(Shared.vehicleInvolved(prop) == false, "props are not vehicles")

local damage = {
    _inflictor = jeep,
    _attacker = jeep,
}
function damage:GetInflictor() return self._inflictor end
function damage:GetAttacker() return self._attacker end
assert(Shared.shouldBlockPlayerDamage(stranger, damage) == false, "vehicle run-over is not blocked")

local thrown = fakeEntity({ class = "prop_physics" })
Shared.recentDrops[thrown] = { at = 0, ply = owner }
CurTime = function() return 1 end
assert(Shared.shouldBlockPlayerDamage(stranger, {
    GetInflictor = function() return thrown end,
    GetAttacker = function() return owner end,
}) == true, "thrown props cannot kill players")

assert(Shared.canAct(owner, stranger, "move") == true, "players are not props and never crash the kind checks")
assert(Shared.canAct(stranger, sent, "move") == true, "entities stay movable even without a share")
assert(Shared.overlapsPlayer(sent, owner) == false, "no players nearby means no overlap")
player._all = { stranger }
assert(Shared.overlapsPlayer(sent, owner) == true, "entity bounds overlapping a player are detected")
assert(Shared.overlapsPlayer(sent, stranger) == false, "the excepted player does not count as overlap")

local function physRecorder()
    local phys = { _valid = true, frozen = nil }
    function phys:EnableMotion(enabled) self.frozen = enabled == false end
    function phys:Sleep() end
    return phys
end
player._all = {}
local droppedProp = fakeEntity({ class = "prop_physics", phys = physRecorder() })
Shared.handleDrop(owner, droppedProp)
assert(droppedProp:GetPhysicsObject().frozen == true, "dropped props still freeze on drop")
local droppedSent = fakeEntity({ class = "liferp_radio", phys = physRecorder() })
Shared.handleDrop(owner, droppedSent)
assert(droppedSent:GetPhysicsObject().frozen == nil, "dropped entities do not freeze")
player._all = { stranger }
local trappedProp = fakeEntity({ class = "prop_physics", phys = physRecorder() })
Shared.handleDrop(owner, trappedProp)
assert(trappedProp:GetPhysicsObject().frozen == nil, "props dropped on a player do not freeze around them")
player._all = {}

assert(Shared.GetOwner(prop).steamid == "1", "GetOwner returns the runtime record")
