-- =========================================================================================================
-- LifeRP / server/protection.lua
-- Protection category root: shared ownership state, kind detection, permission and sharing helpers.
-- Children implement tracking, safety, DarkRP compatibility and physgun gestures via their own handles.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local A = LifeRP.Internal.Admin
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Protection = LifeRP.Core.Extend("protection")
local Shared = Protection.Shared

Protection.Requires("Storage", "Config", "Players", "Properties", "Dimensions")

local GRACE_MAX_SECONDS = 300
local DEFAULT_GRACE_SECONDS = 120
local DEFAULT_PROP_LIMIT = 40
local DEFAULT_GLOBAL_LIMIT = 200
local ACTION_MOVE = "move"
local ACTION_TOOL = "tool"
local ACTION_USE = "use"
local KIND_PROP = "prop"
local KIND_ENTITY = "entity"
local KIND_VEHICLE = "vehicle"
local KIND_CHAIR = "chair"
local SUPERADMIN_GROUP = "superadmin"
local BYPASS_PRIVILEGE = Enums.Privilege.PROTECTION_BYPASS

local CHAIR_CLASSES = {
    prop_vehicle_prisoner_pod = true,
    seat_airboat = true,
    seat_jeep = true,
    seat_jalopy = true,
}

local PROP_CLASSES = {
    prop_physics = true,
    prop_physics_multiplayer = true,
    prop_ragdoll = true,
    prop_physics_respawnable = true,
}

Shared.owned = Shared.owned or {}
Shared.pickupOrigins = Shared.pickupOrigins or {}
Shared.pendingCleanup = Shared.pendingCleanup or {}
Shared.lastNotice = Shared.lastNotice or {}
Shared.allowedTools = Shared.allowedTools or {}
Shared.friendShares = Shared.friendShares or {}
Shared.objectShares = Shared.objectShares or {}
Shared.heldProps = Shared.heldProps or {}
Shared.recentDrops = Shared.recentDrops or {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function cfg(key, fallback)
    local value = LifeRP.Config.Get("protection." .. key)
    if value == nil then return fallback end
    return value
end

local function flag(key, fallback)
    local value = cfg(key, fallback)
    if value == nil then return fallback == true end
    return value == true
end

local function listHas(list, value)
    if type(list) ~= "table" or type(value) ~= "string" or value == "" then return false end
    local needle = string.lower(value)
    for _, item in ipairs(list) do
        if type(item) == "string" and string.lower(item) == needle then return true end
    end
    return false
end

local function configEnabled()
    return LifeRP.Config.Get("protection.enabled") == true
end

local function steamidOf(ply)
    return IsValid(ply) and ply:SteamID64() or nil
end

local function ownershipLimit()
    return tonumber(LifeRP.Config.Get("protection.max_props")) or DEFAULT_PROP_LIMIT
end

local function globalLimit()
    return tonumber(LifeRP.Config.Get("protection.max_props_global")) or DEFAULT_GLOBAL_LIMIT
end

local function graceSeconds()
    local value = tonumber(LifeRP.Config.Get("protection.disconnect_grace_seconds"))
    if value == nil then value = DEFAULT_GRACE_SECONDS end
    value = math.max(0, value)
    -- The issue caps reconnect grace at five minutes even if an old revision stored a larger value.
    return math.min(value, GRACE_MAX_SECONDS)
end

local function kindOf(ent)
    if not IsValid(ent) then return nil end
    -- Damage attackers are often players, which are never owned world objects.
    if ent.IsPlayer and ent:IsPlayer() then return nil end
    if not ent.GetClass then return nil end
    local class = string.lower(ent:GetClass() or "")
    if CHAIR_CLASSES[class] or string.sub(class, 1, 5) == "seat_" then
        return KIND_CHAIR
    end
    if ent.IsSimfphyscar == true or ent.LVS == true or ent.IsScar == true then
        return KIND_VEHICLE
    end
    if string.sub(class, 1, 4) == "lvs_" or string.find(class, "simfphys", 1, true) then
        return KIND_VEHICLE
    end
    if class == "gmod_sent_vehicle_fphysics_base" then
        return KIND_VEHICLE
    end
    if ent.IsVehicle and ent:IsVehicle() then
        return KIND_VEHICLE
    end
    if PROP_CLASSES[class] then
        return KIND_PROP
    end
    return KIND_ENTITY
end

local function kindEnabled(kind)
    if kind == KIND_PROP then return flag("own_props", true) end
    if kind == KIND_ENTITY then return flag("own_entities", true) end
    if kind == KIND_VEHICLE then return flag("own_vehicles", true) end
    if kind == KIND_CHAIR then return flag("own_chairs", true) end
    return true
end

local function isSitTarget(ent)
    local kind = kindOf(ent)
    return kind == KIND_VEHICLE or kind == KIND_CHAIR
end

local function playerGroup(ply)
    if not IsValid(ply) then return nil end
    if ply.GetUserGroup then
        local group = ply:GetUserGroup()
        if type(group) == "string" and group ~= "" then return string.lower(group) end
    end
    return nil
end

local function inGroupList(ply, list)
    local group = playerGroup(ply)
    if not group then return false end
    if listHas(list, group) then return true end
    if ply.IsUserGroup then
        for _, name in ipairs(type(list) == "table" and list or {}) do
            if type(name) == "string" and name ~= "" and ply:IsUserGroup(name) then return true end
        end
    end
    return false
end

local function camiAllows(ply, privilege)
    if type(privilege) ~= "string" or privilege == "" then return false end
    if not IsValid(ply) then return false end
    local cami = _G.CAMI
    -- CAMI is an optional external backend; missing CAMI must not invent access.
    if type(cami) == "table" and type(cami.PlayerHasAccess) == "function" then
        local ok, hasAccess = pcall(cami.PlayerHasAccess, ply, privilege)
        if ok and hasAccess == true then return true end
    end
    if privilege == BYPASS_PRIVILEGE then
        return A.Can(ply, BYPASS_PRIVILEGE) == true
    end
    return false
end

local function isSuperAdmin(ply)
    if not IsValid(ply) then return false end
    if ply.IsSuperAdmin and ply:IsSuperAdmin() then return true end
    return playerGroup(ply) == SUPERADMIN_GROUP
end

local function staffWorld(ply, kind)
    if flag("superadmin_override", true) and isSuperAdmin(ply) then return true end
    if flag("cami_bypasses_world", false) and camiAllows(ply, BYPASS_PRIVILEGE) then return true end
    local privilege = cfg("world_privilege", "")
    if camiAllows(ply, privilege) then return true end
    local kindKey = "world_" .. tostring(kind) .. "_groups"
    local kindGroups = cfg(kindKey, nil)
    if type(kindGroups) == "table" and #kindGroups > 0 then
        return inGroupList(ply, kindGroups)
    end
    return inGroupList(ply, cfg("world_groups", { SUPERADMIN_GROUP }))
end

local function staffOthers(ply, kind)
    if flag("superadmin_override", true) and isSuperAdmin(ply) then return true end
    if flag("cami_bypasses_others", true) and camiAllows(ply, BYPASS_PRIVILEGE) then return true end
    local privilege = cfg("other_privilege", BYPASS_PRIVILEGE)
    if camiAllows(ply, privilege) then return true end
    local kindKey = "other_" .. tostring(kind) .. "_groups"
    local kindGroups = cfg(kindKey, nil)
    if type(kindGroups) == "table" and #kindGroups > 0 then
        return inGroupList(ply, kindGroups)
    end
    return inGroupList(ply, cfg("other_groups", {}))
end

local function shareFlags(ownerSteam, friendSteam, ent)
    if not flag("sharing_enabled", true) then return nil end
    if flag("share_objects", true) and ent and Shared.objectShares[ent] then
        local objectFlags = Shared.objectShares[ent][friendSteam]
        if objectFlags then return objectFlags end
    end
    if flag("share_friends", true) and Shared.friendShares[ownerSteam] then
        return Shared.friendShares[ownerSteam][friendSteam]
    end
    return nil
end

local function shareAllows(flags, action)
    if type(flags) ~= "table" then return false end
    if flags.all == true then return true end
    if action == ACTION_MOVE then return flags.move == true end
    if action == ACTION_TOOL then return flags.tools == true or flags.tool == true end
    if action == ACTION_USE then return flags.use == true end
    return false
end

local function useRestricted(ent)
    if not IsValid(ent) then return false end
    if ent.LifeRPAllowUse == true then return false end
    if ent.LifeRPAllowUse == false then return true end
    local class = ent:GetClass()
    if listHas(cfg("open_use_classes", {}), class) then return false end
    if listHas(cfg("restrict_use_classes", {}), class) then return true end
    return flag("restrict_use", false)
end

local function sameDimension(ply, ent)
    local dimensions = Core.Service("Dimensions")
    local entDim = dimensions.GetEntity(ent)
    if entDim == nil then return false end
    return dimensions.GetPlayer(ply) == entDim
end

local function canAct(ply, ent, action)
    if not IsValid(ply) or not IsValid(ent) then return false end
    -- Sandbox tools and traces often hit worldspawn; that is map geometry, not a world prop.
    if ent.IsWorld and ent:IsWorld() then return true end
    -- Dimensions stay a hard boundary even for staff and when protection is off.
    if not sameDimension(ply, ent) then return false end
    action = action or ACTION_MOVE
    -- Sitting is owned by third-party addons; never deny use on chairs or vehicles.
    if action == ACTION_USE and isSitTarget(ent) then return true end
    if action == ACTION_USE and not useRestricted(ent) then return true end
    if not configEnabled() then return true end
    local kind = kindOf(ent)
    if not kindEnabled(kind) then return true end
    local record = Shared.owned[ent]
    if not record then
        if action == ACTION_USE then return true end
        if not flag("protect_world", true) then return true end
        return staffWorld(ply, kind)
    end
    local actorSteam = steamidOf(ply)
    if record.steamid == actorSteam then return true end
    if staffOthers(ply, kind) then return true end
    local flags = shareFlags(record.steamid, actorSteam, ent)
    return shareAllows(flags, action)
end

local function defaultShareFlags()
    return { move = true, tools = true, use = false, all = false }
end

local function parseShareFlags(token)
    local flags = defaultShareFlags()
    if type(token) ~= "string" or token == "" then return flags end
    local value = string.lower(token)
    if value == "all" then
        return { move = true, tools = true, use = true, all = true }
    end
    flags.move = false
    flags.tools = false
    flags.use = false
    if value == "move" or value == "physgun" then flags.move = true end
    if value == "tools" or value == "tool" then flags.tools = true end
    if value == "use" then flags.use = true end
    if not flags.move and not flags.tools and not flags.use then return defaultShareFlags() end
    return flags
end

local function vehicleInvolved(ent)
    if not IsValid(ent) then return false end
    if kindOf(ent) == KIND_VEHICLE then return true end
    local parent = ent.GetParent and ent:GetParent() or nil
    if IsValid(parent) and kindOf(parent) == KIND_VEHICLE then return true end
    return false
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Shared.configEnabled = configEnabled
Shared.steamidOf = steamidOf
Shared.ownershipLimit = ownershipLimit
Shared.OwnershipLimit = ownershipLimit
Shared.globalLimit = globalLimit
Shared.GlobalLimit = globalLimit
Shared.graceSeconds = graceSeconds
Shared.kindOf = kindOf
Shared.kindEnabled = kindEnabled
Shared.isSitTarget = isSitTarget
Shared.canAct = canAct
Shared.useRestricted = useRestricted
Shared.staffWorld = staffWorld
Shared.staffOthers = staffOthers
Shared.defaultShareFlags = defaultShareFlags
Shared.parseShareFlags = parseShareFlags
Shared.vehicleInvolved = vehicleInvolved
Shared.flag = flag
Shared.cfg = cfg
Shared.GRACE_MAX_SECONDS = GRACE_MAX_SECONDS
Shared.ACTION_MOVE = ACTION_MOVE
Shared.ACTION_TOOL = ACTION_TOOL
Shared.ACTION_USE = ACTION_USE

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Protection.RawApi("CanInteract")
Protection.RawApi("GetOwner")
Protection.RawApi("SendState")
Protection.RawApi("CanUse")
Protection.RawApi("KindOf")

Protection.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
    Shared.refreshTools()
    local configService = ctx.Service("Config")
    configService.OnChange("Protection", function()
        Shared.refreshTools()
    end)
    ctx.OnCleanup(function()
        local live = Core.Service("Config")
        live.OnChange("Protection", nil)
    end)
end)

Protection.Health(function()
    return { tracked = U.Count(Shared.owned) }
end)
