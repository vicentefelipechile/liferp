-- =========================================================================================================
-- LifeRP / server/properties.lua
-- Properties category root: shared door, property and zone persistence helpers.
-- Children (properties.doors, properties.rentals, properties.zones) implement features via their own handles.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Properties = LifeRP.Core.Extend("properties")
local Shared = Properties.Shared

Properties.Requires("Storage", "Config", "Players", "Economy")

local DOOR_CLASSES = {
    ["prop_door_rotating"] = true,
    ["func_door"] = true,
    ["func_door_rotating"] = true,
}

Shared.propertyCache = Shared.propertyCache or {}
Shared.lastUseNotice = Shared.lastUseNotice or {}
Shared.zonePreviewEnabled = Shared.zonePreviewEnabled or false
Shared.ZONE_LIMITS = Shared.ZONE_LIMITS or {
    maxZones = 200,
    minCoord = -16384,
    maxCoord = 16384,
    minSize = 16,
    maxSize = 8192,
    maxDoors = 64,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function now()
    return os.time()
end

local function throw(code, message, fields)
    error(U.Thrown(code, message, fields), 0)
end

local function actorLabel(actor)
    if actor == Core.Console then return "console" end
    if IsValid(actor) then return tostring(actor:SteamID64()) end
    return "system"
end

local function steamidOf(ply)
    return IsValid(ply) and ply:SteamID64() or nil
end

local function isDoor(ent)
    return IsValid(ent) and DOOR_CLASSES[ent:GetClass()] == true
end

local function entityKey(ent)
    if not isDoor(ent) then return nil end
    local position = ent:GetPos()
    local raw = string.format("%s|%s|%s|%.1f|%.1f|%.1f", game.GetMap(), ent:GetClass(), ent:GetModel() or "",
        position.x, position.y, position.z)
    local ok, hash = pcall(util.SHA1, raw)
    if not ok or type(hash) ~= "string" then return nil end
    return hash:sub(1, 24)
end

local function ensureDoor(ent)
    if not isDoor(ent) then return nil end
    if ent.LifeRPPropertyKey then return ent.LifeRPPropertyKey end
    local key = entityKey(ent)
    if key then ent.LifeRPPropertyKey = key end
    return key
end

local function cacheKey(map, key)
    return tostring(map) .. ":" .. tostring(key)
end

local function decodeAccess(value)
    local decoded = Shared.Storage.JsonDecode(value, {})
    if type(decoded) ~= "table" then return {} end
    local list = {}
    for _, steamid in ipairs(decoded) do
        if type(steamid) == "string" then list[#list + 1] = steamid end
    end
    return list
end

local function propertyRow(map, key)
    return Shared.Storage.Row("SELECT * FROM liferp_properties WHERE map = " .. Shared.Storage.Escape(map)
        .. " AND entity_key = " .. Shared.Storage.Escape(key))
end

local function propertyKeyFor(ent)
    local key = ensureDoor(ent)
    if not key then return nil end
    return game.GetMap(), key
end

local function getProperty(map, key)
    local cached = Shared.propertyCache[cacheKey(map, key)]
    if cached ~= nil then return cached ~= false and cached or nil end
    local row = propertyRow(map, key)
    if not row then
        Shared.propertyCache[cacheKey(map, key)] = false
        return nil
    end
    Shared.propertyCache[cacheKey(map, key)] = row
    return row
end

local function invalidateProperty(map, key)
    Shared.propertyCache[cacheKey(map, key)] = nil
end

local function propertyForEntity(ent)
    local map, key = propertyKeyFor(ent)
    if not map then return nil end
    return getProperty(map, key)
end

local function hasJobAccess(ply, row)
    if not IsValid(ply) or type(row) ~= "table" or row.map ~= game.GetMap() then return false end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter and players.GetCharacter(ply) or nil
    if not character then return false end
    for _, job in ipairs(LifeRP.Config.Get("jobs") or {}) do
        if job.id == character.jobId and type(job.accesses) == "table" then
            for _, key in ipairs(job.accesses) do
                if key == row.entity_key then return true end
            end
        end
    end
    return false
end

local function accessAllowed(row, ply)
    if not IsValid(ply) then return false end
    local steamid = steamidOf(ply)
    if not steamid then return false end
    if row.owner_steamid == steamid then return true end
    if hasJobAccess(ply, row) then return true end
    for _, value in ipairs(decodeAccess(row.access)) do
        if value == steamid then return true end
    end
    return false
end

local function findPlayer(actor, query)
    query = string.lower(U.Trim(query or ""))
    if query == "" then return nil, "Write a player name." end
    local exact, partial = {}, {}
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            local nick = string.lower(ply:Nick())
            local character = string.lower(ply:GetNWString("LifeRP.Character", ""))
            if nick == query or character == query then
                exact[#exact + 1] = ply
            elseif nick:find(query, 1, true) or character:find(query, 1, true) then
                partial[#partial + 1] = ply
            end
        end
    end
    if #exact == 1 then return exact[1] end
    if #exact > 1 then return nil, "That name is ambiguous." end
    if #partial == 1 then return partial[1] end
    if #partial > 1 then return nil, "That name is ambiguous." end
    return nil, "Player not found."
end

local function lookedDoor(ply)
    if not IsValid(ply) then return nil end
    local trace = ply:GetEyeTrace()
    local ent = trace.Entity
    if not isDoor(ent) then return nil, "Look at a door." end
    if ply:GetPos():Distance(ent:GetPos()) > 250 then return nil, "The door is too far away." end
    return ent
end

local function priceFor(map, key)
    local overrides = LifeRP.Config.Get("doors.overrides") or {}
    local mapOverrides = overrides[map]
    if type(mapOverrides) == "table" then
        local price = U.ToInt(mapOverrides[key], 0, 10000000)
        if price then return price end
    end
    return LifeRP.Config.Get("properties.default_price") or 300
end

local function propertyCount(steamid)
    return tonumber(Shared.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_properties WHERE owner_steamid = "
        .. Shared.Storage.Escape(steamid))) or 0
end

local function resalePercent()
    local value = tonumber(LifeRP.Config.Get("properties.resale_percent"))
    if value == nil then value = 60 end
    return math.max(0, math.min(100, value))
end

local function resaleValue(price)
    return math.floor((tonumber(price) or 0) * resalePercent() / 100)
end

local function rentalPrice()
    local value = tonumber(LifeRP.Config.Get("properties.rental_price"))
    if value == nil then value = 100 end
    return math.max(0, value)
end

local function rentalDuration()
    local value = tonumber(LifeRP.Config.Get("properties.rental_duration"))
    if value == nil then value = 3600 end
    return math.max(1, value)
end

local function zoneMetaKey(map)
    return "spatial_zones:" .. tostring(map)
end

local function zoneDraftMetaKey(map)
    return "spatial_zones_draft:" .. tostring(map)
end

local function readZoneMeta(key)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(key))
    if not row then return nil end
    local decoded = Shared.Storage.JsonDecode(row.value, {})
    if type(decoded) ~= "table" then return {} end
    return decoded
end

local function writeZoneMeta(key, value)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(key) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(value)) .. ")")
end

local function deleteZoneMeta(key)
    Shared.Storage.Query("DELETE FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(key))
end

local function copyZone(zone)
    return {
        id = zone.id, name = zone.name, kind = zone.kind, role = zone.role,
        min = { x = zone.min.x, y = zone.min.y, z = zone.min.z },
        max = { x = zone.max.x, y = zone.max.y, z = zone.max.z },
        doors = U.Copy(zone.doors or {}),
        updatedAt = zone.updatedAt,
    }
end

local function copyZones(zones)
    local result = {}
    for index, zone in ipairs(zones or {}) do
        if type(zone) == "table" and type(zone.min) == "table" and type(zone.max) == "table" then
            result[index] = copyZone(zone)
        end
    end
    return result
end

local function loadActiveZones(map)
    local value = readZoneMeta(zoneMetaKey(map))
    return type(value) == "table" and copyZones(value) or {}
end

local function doorGroupKeys(map, key)
    local zones = loadActiveZones(map)
    for _, zone in ipairs(zones) do
        if zone.kind == Enums.ZoneKind.PROPERTY and type(zone.doors) == "table" then
            local matched = false
            for _, doorKey in ipairs(zone.doors) do
                if doorKey == key then matched = true; break end
            end
            if matched then
                local keys, seen = {}, {}
                for _, doorKey in ipairs(zone.doors) do
                    if not seen[doorKey] then seen[doorKey] = true; keys[#keys + 1] = doorKey end
                end
                if #keys > 0 then return keys end
                return { key }
            end
        end
    end
    return { key }
end

local function groupKeysFor(map, key)
    local keys = doorGroupKeys(map, key)
    if type(keys) == "table" and #keys > 0 then return keys end
    return { key }
end

local function requestResult(requestId, kind)
    local row = Shared.Storage.Row("SELECT kind, result FROM liferp_requests WHERE id = " .. Shared.Storage.Escape(requestId))
    if not row then return nil end
    if row.kind ~= kind then
        return U.Err("request_conflict", "That request id was already used for another operation.")
    end
    return U.Ok(Shared.Storage.JsonDecode(row.result, {}))
end

local function storeRequest(requestId, kind, actor, characterId, result)
    Shared.Storage.Query(string.format(
        "INSERT INTO liferp_requests(id, kind, actor, character_id, result, created_at) VALUES(%s, %s, %s, %s, %s, %d)",
        Shared.Storage.Escape(requestId), Shared.Storage.Escape(kind), Shared.Storage.Escape(actorLabel(actor)),
        Shared.Storage.Escape(characterId), Shared.Storage.Escape(Shared.Storage.JsonEncode(result)), now()
    ))
end

-- List is owned by properties.doors and published on Shared at load; resolve it at call time.
local function notifyList(ply)
    if not IsValid(ply) then return end
    if not Shared.List then return end
    local list = Shared.List(ply)
    if list.ok then Core.Push(ply, "properties.state", list.data) end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Shared.now = now
Shared.throw = throw
Shared.actorLabel = actorLabel
Shared.steamidOf = steamidOf
Shared.isDoor = isDoor
Shared.entityKey = entityKey
Shared.ensureDoor = ensureDoor
Shared.cacheKey = cacheKey
Shared.decodeAccess = decodeAccess
Shared.propertyRow = propertyRow
Shared.propertyKeyFor = propertyKeyFor
Shared.getProperty = getProperty
Shared.invalidateProperty = invalidateProperty
Shared.propertyForEntity = propertyForEntity
Shared.GetPropertyForEntity = propertyForEntity
Shared.hasJobAccess = hasJobAccess
Shared.accessAllowed = accessAllowed
Shared.AccessAllowed = accessAllowed
Shared.IsDoor = isDoor
Shared.findPlayer = findPlayer
Shared.lookedDoor = lookedDoor
Shared.priceFor = priceFor
Shared.propertyCount = propertyCount
Shared.resalePercent = resalePercent
Shared.resaleValue = resaleValue
Shared.rentalPrice = rentalPrice
Shared.rentalDuration = rentalDuration
Shared.zoneMetaKey = zoneMetaKey
Shared.zoneDraftMetaKey = zoneDraftMetaKey
Shared.readZoneMeta = readZoneMeta
Shared.writeZoneMeta = writeZoneMeta
Shared.deleteZoneMeta = deleteZoneMeta
Shared.copyZone = copyZone
Shared.copyZones = copyZones
Shared.loadActiveZones = loadActiveZones
Shared.doorGroupKeys = doorGroupKeys
Shared.groupKeysFor = groupKeysFor
Shared.requestResult = requestResult
Shared.storeRequest = storeRequest
Shared.notifyList = notifyList

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Properties.RawApi("SendState")

Properties.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Properties.Health(function()
    return {
        doors = U.Count(ents.FindByClass("prop_door_rotating"))
            + U.Count(ents.FindByClass("func_door"))
            + U.Count(ents.FindByClass("func_door_rotating")),
    }
end)

Properties.Start(function()
    Properties.Hook("OnEntityCreated", function(ent)
        if not isDoor(ent) then return end
        Properties.TimerSimple(0, function()
            if IsValid(ent) then ensureDoor(ent) end
        end)
    end)

    local function scanDoors()
        for class in pairs(DOOR_CLASSES) do
            for _, ent in ipairs(ents.FindByClass(class)) do ensureDoor(ent) end
        end
    end

    Properties.Hook("InitPostEntity", function()
        Properties.TimerSimple(1, scanDoors)
    end)
    Properties.TimerSimple(1, scanDoors)

    Properties.Hook("PlayerUse", function(ply, ent)
        if not isDoor(ent) then return end
        if not LifeRP.Config.Get("properties.enabled") then return end
        local property = propertyForEntity(ent)
        if not property then return end
        if tonumber(property.locked) ~= 1 then return end
        if accessAllowed(property, ply) then return end
        if A.Can(ply, Enums.Privilege.PROPERTIES_MANAGE) then return end

        local current = CurTime()
        if current - (Shared.lastUseNotice[ply] or 0) > 2 then
            Shared.lastUseNotice[ply] = current
            Core.Notify(ply, "That door is locked.", "warning")
        end
        return false
    end)
end)
