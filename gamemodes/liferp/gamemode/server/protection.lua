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

local function cfg(key)
    return LifeRP.Config.Get("protection." .. key)
end

local function listHas(list, value)
    if value == "" then return false end
    local needle = string.lower(value)
    for _, item in ipairs(list) do
        if string.lower(item) == needle then return true end
    end
    return false
end

local function configEnabled()
    return LifeRP.Config.Get("protection.enabled")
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
    if ent:IsPlayer() then return nil end
    local class = string.lower(ent:GetClass())
    if CHAIR_CLASSES[class] or string.sub(class, 1, 5) == "seat_" then
        return KIND_CHAIR
    end
    if ent.IsSimfphyscar or ent.LVS or ent.IsScar then
        return KIND_VEHICLE
    end
    if string.sub(class, 1, 4) == "lvs_" or string.find(class, "simfphys", 1, true) then
        return KIND_VEHICLE
    end
    if class == "gmod_sent_vehicle_fphysics_base" then
        return KIND_VEHICLE
    end
    if ent:IsVehicle() then
        return KIND_VEHICLE
    end
    if PROP_CLASSES[class] then
        return KIND_PROP
    end
    return KIND_ENTITY
end

local function kindEnabled(kind)
    if kind == KIND_PROP then return cfg("own_props") end
    if kind == KIND_ENTITY then return cfg("own_entities") end
    if kind == KIND_VEHICLE then return cfg("own_vehicles") end
    if kind == KIND_CHAIR then return cfg("own_chairs") end
    return true
end

local function isSitTarget(ent)
    local kind = kindOf(ent)
    return kind == KIND_VEHICLE or kind == KIND_CHAIR
end

local function playerGroup(ply)
    return string.lower(ply:GetUserGroup())
end

local function inGroupList(ply, list)
    local group = playerGroup(ply)
    if listHas(list, group) then return true end
    for _, name in ipairs(list) do
        if ply:IsUserGroup(name) then return true end
    end
    return false
end

local function camiAllows(ply, privilege)
    if privilege == "" then return false end
    local cami = _G.CAMI
    -- CAMI is an optional external backend; missing CAMI must not invent access.
    if type(cami) == "table" and type(cami.PlayerHasAccess) == "function" then
        local hasAccess = false
        local ok = pcall(cami.PlayerHasAccess, ply, privilege, function(result)
            hasAccess = result == true
        end)
        if ok and hasAccess then return true end
    end
    if privilege == BYPASS_PRIVILEGE then
        return A.Can(ply, BYPASS_PRIVILEGE)
    end
    return false
end

local function isSuperAdmin(ply)
    if ply:IsSuperAdmin() then return true end
    return playerGroup(ply) == SUPERADMIN_GROUP
end

local function staffWorld(ply, kind)
    if cfg("superadmin_override") and isSuperAdmin(ply) then return true end
    if cfg("cami_bypasses_world") and camiAllows(ply, BYPASS_PRIVILEGE) then return true end
    local privilege = cfg("world_privilege")
    if camiAllows(ply, privilege) then return true end
    local kindGroups = cfg("world_" .. kind .. "_groups")
    if #kindGroups > 0 then
        return inGroupList(ply, kindGroups)
    end
    return inGroupList(ply, cfg("world_groups"))
end

local function staffOthers(ply, kind)
    if cfg("superadmin_override") and isSuperAdmin(ply) then return true end
    if cfg("cami_bypasses_others") and camiAllows(ply, BYPASS_PRIVILEGE) then return true end
    local privilege = cfg("other_privilege")
    if camiAllows(ply, privilege) then return true end
    local kindGroups = cfg("other_" .. kind .. "_groups")
    if #kindGroups > 0 then
        return inGroupList(ply, kindGroups)
    end
    return inGroupList(ply, cfg("other_groups"))
end

local function shareFlags(ownerSteam, friendSteam, ent)
    if not cfg("sharing_enabled") then return nil end
    if cfg("share_objects") and Shared.objectShares[ent] then
        local objectFlags = Shared.objectShares[ent][friendSteam]
        if objectFlags then return objectFlags end
    end
    if cfg("share_friends") and Shared.friendShares[ownerSteam] then
        return Shared.friendShares[ownerSteam][friendSteam]
    end
    return nil
end

local function shareAllows(flags, action)
    if not flags then return false end
    if flags.all then return true end
    if action == ACTION_MOVE then return flags.move end
    if action == ACTION_TOOL then return flags.tools or flags.tool end
    if action == ACTION_USE then return flags.use end
    return false
end

local function useRestricted(ent)
    if not IsValid(ent) then return false end
    if ent.LifeRPAllowUse == true then return false end
    if ent.LifeRPAllowUse == false then return true end
    local class = ent:GetClass()
    if listHas(cfg("open_use_classes"), class) then return false end
    if listHas(cfg("restrict_use_classes"), class) then return true end
    return cfg("restrict_use")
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
    if ent:IsWorld() then return true end
    -- Players are not props: kindOf is nil for them and staff helpers must never see that nil.
    if ent:IsPlayer() then return true end
    -- Dimensions stay a hard boundary even for staff and when protection is off.
    if not sameDimension(ply, ent) then return false end
    -- Sitting is owned by third-party addons; never deny use on chairs or vehicles.
    if action == ACTION_USE and isSitTarget(ent) then return true end
    if action == ACTION_USE and not useRestricted(ent) then return true end
    -- Scripted entities are not props: they stay freely movable instead of owned like spawned props.
    if action == ACTION_MOVE and kindOf(ent) == KIND_ENTITY then return true end
    if not configEnabled() then return true end
    local kind = kindOf(ent)
    if not kindEnabled(kind) then return true end
    local record = Shared.owned[ent]
    if not record then
        if action == ACTION_USE then return true end
        if not cfg("protect_world") then return true end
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
    if not token or token == "" then return flags end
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
    local parent = ent:GetParent()
    if IsValid(parent) and kindOf(parent) == KIND_VEHICLE then return true end
    return false
end

-- True when the entity bounds already overlap a player hull, so a drop would trap them inside it.
local function overlapsPlayer(ent, exceptPly)
    if not IsValid(ent) or ent:IsPlayer() then return false end
    local mins, maxs = ent:WorldSpaceCollisionBounds()
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply ~= exceptPly and ply:Alive() then
            local pMins, pMaxs = ply:GetCollisionBounds()
            local pos = ply:GetPos()
            if pos.x + pMins.x <= maxs.x and pos.x + pMaxs.x >= mins.x
                and pos.y + pMins.y <= maxs.y and pos.y + pMaxs.y >= mins.y
                and pos.z + pMins.z <= maxs.z and pos.z + pMaxs.z >= mins.z then
                return true
            end
        end
    end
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
Shared.overlapsPlayer = overlapsPlayer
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
