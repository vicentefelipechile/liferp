-- =========================================================================================================
-- LifeRP / server/properties/zone_data.lua
-- Spatial zone editor persistence (per map in liferp_meta; draft published atomically).
-- =========================================================================================================

local U = LifeRP.Internal.Util
local Internal = LifeRP.Modules.Folder("properties")

local ZONE_LIMITS = {
    maxZones = 200,
    minCoord = -16384,
    maxCoord = 16384,
    minSize = 16,
    maxSize = 8192,
    maxDoors = 64,
}
Internal.zonePreviewEnabled = false

local function zoneMetaKey(map)
    return "spatial_zones:" .. tostring(map)
end

local function zoneDraftMetaKey(map)
    return "spatial_zones_draft:" .. tostring(map)
end

local function readZoneMeta(key)
    local row = Internal.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Internal.Storage.Escape(key))
    if not row then return nil end
    local decoded = Internal.Storage.JsonDecode(row.value, {})
    if type(decoded) ~= "table" then return {} end
    return decoded
end

local function writeZoneMeta(key, value)
    Internal.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Internal.Storage.Escape(key) .. ", " .. Internal.Storage.Escape(Internal.Storage.JsonEncode(value)) .. ")")
end

local function deleteZoneMeta(key)
    Internal.Storage.Query("DELETE FROM liferp_meta WHERE key = " .. Internal.Storage.Escape(key))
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

Internal.doorGroupKeys = function(map, key)
    local zones = loadActiveZones(map)
    for _, zone in ipairs(zones) do
        if zone.kind == "property" and type(zone.doors) == "table" then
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

LifeRP.Modules.Define("properties", {
    ZONE_LIMITS = ZONE_LIMITS,
    zoneMetaKey = zoneMetaKey,
    zoneDraftMetaKey = zoneDraftMetaKey,
    readZoneMeta = readZoneMeta,
    writeZoneMeta = writeZoneMeta,
    deleteZoneMeta = deleteZoneMeta,
    copyZone = copyZone,
    copyZones = copyZones,
    loadActiveZones = loadActiveZones,
})

