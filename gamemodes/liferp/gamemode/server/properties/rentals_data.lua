-- =========================================================================================================
-- LifeRP / server/properties/rentals_data.lua
-- Prepaid property rentals and warehouse storage (persisted in liferp_meta).
-- =========================================================================================================

local Internal = LifeRP.Modules.Folder("properties")

local RENTALS_META_KEY = "property_rentals"
local STORAGE_META_KEY = "property_storage"

local function loadRentals()
    return Internal.readZoneMeta(RENTALS_META_KEY) or {}
end

local function saveRentals(rentals)
    Internal.writeZoneMeta(RENTALS_META_KEY, rentals)
end

local function loadStorage()
    return Internal.readZoneMeta(STORAGE_META_KEY) or {}
end

local function saveStorage(storage)
    Internal.writeZoneMeta(STORAGE_META_KEY, storage)
end

local function rentalKey(map, storageKey)
    return tostring(map) .. "|" .. tostring(storageKey)
end

local function storageEntryKey(map, storageKey, instanceId)
    return tostring(map) .. "|" .. tostring(storageKey) .. "|" .. tostring(instanceId)
end

local storageKeyFor = function(map, key)
    local zones = Internal.loadActiveZones(map)
    for _, zone in ipairs(zones) do
        if zone.kind == "property" and type(zone.doors) == "table" then
            for _, doorKey in ipairs(zone.doors) do
                if doorKey == key then return "zone:" .. tostring(zone.id) end
            end
        end
    end
    return "door:" .. tostring(key)
end

Internal.rentalForKeys = function(map, keys)
    if type(keys) ~= "table" or #keys == 0 then return nil end
    local storageKey = storageKeyFor(map, keys[1])
    local rental = loadRentals()[rentalKey(map, storageKey)]
    if type(rental) ~= "table" then return nil end
    rental.expired = (tonumber(rental.expiresAt) or 0) <= Internal.now()
    return rental
end

Internal.removeRentalForKeys = function(map, keys)
    if type(keys) ~= "table" or #keys == 0 then return false end
    local storageKey = storageKeyFor(map, keys[1])
    local rentals = loadRentals()
    local id = rentalKey(map, storageKey)
    if rentals[id] == nil then return false end
    rentals[id] = nil
    saveRentals(rentals)
    return true
end

Internal.releaseStorageForKeys = function(map, keys, reason)
    if type(keys) ~= "table" or #keys == 0 then return {} end
    local storageKey = storageKeyFor(map, keys[1])
    local storage = loadStorage()
    local inventory = Core.Service("Inventory")
    local results, changed = {}, false
    for entryKey, entry in pairs(storage) do
        if type(entry) == "table" and entry.map == map and entry.storageKey == storageKey then
            local returned = false
            if inventory and inventory.ReturnToRecovery and entry.snapshot then
                local ok, created = pcall(inventory.ReturnToRecovery, entry.depositorCharacterId, entry.snapshot)
                returned = ok and created == true
            end
            results[#results + 1] = {
                instanceId = entry.snapshot and entry.snapshot.id or entry.instanceId,
                characterId = entry.depositorCharacterId,
                returned = returned,
                definitionId = entry.snapshot and entry.snapshot.definitionId or entry.definitionId,
            }
            storage[entryKey] = nil
            changed = true
        end
    end
    if changed then
        saveStorage(storage)
        if LifeRP.Admin and LifeRP.Admin.Audit and #results > 0 then
            pcall(LifeRP.Admin.Audit, nil, "properties.storageReturned", storageKey, {
                map = map, reason = reason or "occupancy_ended", count = #results, items = results,
            })
        end
    end
    return results
end

local function notifyReturnedItems(results)
    local inventory = Core.Service("Inventory")
    for _, result in ipairs(results or {}) do
        if result.returned and inventory and inventory.NotifyInventory then
            pcall(inventory.NotifyInventory, result.characterId)
        end
    end
end

local function processExpiredRentals()
    local rentals = loadRentals()
    local timestamp = Internal.now()
    local expiredKeys = {}
    for id, rental in pairs(rentals) do
        if type(rental) == "table" and (tonumber(rental.expiresAt) or 0) <= timestamp then
            expiredKeys[#expiredKeys + 1] = id
        end
    end
    if #expiredKeys == 0 then return 0 end
    local processed = 0
    for _, id in ipairs(expiredKeys) do
        local current = loadRentals()
        local rental = current[id]
        if type(rental) == "table" and (tonumber(rental.expiresAt) or 0) <= timestamp then
            local map = rental.map
            local keys = type(rental.keys) == "table" and rental.keys or {}
            local storageResults
            Storage.Transaction(function()
                for _, key in ipairs(keys) do
                    Storage.Query("DELETE FROM liferp_properties WHERE map = " .. Storage.Escape(map)
                        .. " AND entity_key = " .. Storage.Escape(key)
                        .. " AND owner_steamid = " .. Storage.Escape(tostring(rental.ownerSteamid or "")))
                    Internal.invalidateProperty(map, key)
                end
                storageResults = Internal.releaseStorageForKeys(map, keys, "rental_expired")
                current = loadRentals()
                current[id] = nil
                saveRentals(current)
            end)
            notifyReturnedItems(storageResults)
            if LifeRP.Admin and LifeRP.Admin.Audit then
                pcall(LifeRP.Admin.Audit, nil, "properties.rentalExpired", id, {
                    map = map, keys = keys, ownerSteamid = rental.ownerSteamid,
                    price = rental.price, expiredAt = rental.expiresAt,
                    returned = #(storageResults or {}),
                })
            end
            processed = processed + 1
        end
    end
    return processed
end

LifeRP.Modules.Define("properties", {
    loadRentals = loadRentals,
    saveRentals = saveRentals,
    loadStorage = loadStorage,
    saveStorage = saveStorage,
    rentalKey = rentalKey,
    storageEntryKey = storageEntryKey,
    storageKeyFor = storageKeyFor,
    processExpiredRentals = processExpiredRentals,
})

