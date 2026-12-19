-- =========================================================================================================
-- LifeRP / server/properties/rentals.lua
-- Prepaid property rentals and property warehouse storage for the properties category.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Rentals = LifeRP.Core.Extend("properties").To("rentals")
local Shared = Rentals.Category().Shared

local RENTALS_META_KEY = "property_rentals"
local STORAGE_META_KEY = "property_storage"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function loadRentals()
    return Shared.readZoneMeta(RENTALS_META_KEY) or {}
end

local function saveRentals(rentals)
    Shared.writeZoneMeta(RENTALS_META_KEY, rentals)
end

local function loadStorage()
    return Shared.readZoneMeta(STORAGE_META_KEY) or {}
end

local function saveStorage(storage)
    Shared.writeZoneMeta(STORAGE_META_KEY, storage)
end

local function rentalKey(map, storageKey)
    return tostring(map) .. "|" .. tostring(storageKey)
end

local function storageEntryKey(map, storageKey, instanceId)
    return tostring(map) .. "|" .. tostring(storageKey) .. "|" .. tostring(instanceId)
end

local function storageKeyFor(map, key)
    local zones = Shared.loadActiveZones(map)
    for _, zone in ipairs(zones) do
        if zone.kind == Enums.ZoneKind.PROPERTY and type(zone.doors) == "table" then
            for _, doorKey in ipairs(zone.doors) do
                if doorKey == key then return "zone:" .. tostring(zone.id) end
            end
        end
    end
    return "door:" .. tostring(key)
end

local function audit(actor, action, target, data)
    if not (LifeRP.Admin and LifeRP.Admin.Audit) then return end
    local ok, err = pcall(LifeRP.Admin.Audit, actor, action, target, data)
    if not ok then Core.Diagnostics.Report("properties.rentals", "audit_failed", tostring(err)) end
end

local function notifyReturnedItems(results)
    local inventory = Core.Service("Inventory")
    for _, result in ipairs(results or {}) do
        if result.returned and inventory and inventory.NotifyInventory then
            local ok, err = pcall(inventory.NotifyInventory, result.characterId)
            if not ok then Core.Diagnostics.Report("properties.rentals", "notify_inventory_failed", tostring(err)) end
        end
    end
end

local function storageKeyForLookedDoor(actor)
    local door, message = Shared.lookedDoor(actor)
    if not door then return nil, nil, nil, message or "Look at a door." end
    local map, key = Shared.propertyKeyFor(door)
    if not map or not key then return nil, nil, nil, "That door cannot be registered." end
    local property = Shared.propertyRow(map, key)
    if not property then return nil, map, key, "That door has no owner or tenant." end
    return property, map, key, nil
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function rentalForKeys(map, keys)
    if type(keys) ~= "table" or #keys == 0 then return nil end
    local storageKey = storageKeyFor(map, keys[1])
    local rental = loadRentals()[rentalKey(map, storageKey)]
    if type(rental) ~= "table" then return nil end
    rental.expired = (tonumber(rental.expiresAt) or 0) <= Shared.now()
    return rental
end

local function removeRentalForKeys(map, keys)
    if type(keys) ~= "table" or #keys == 0 then return false end
    local storageKey = storageKeyFor(map, keys[1])
    local rentals = loadRentals()
    local id = rentalKey(map, storageKey)
    if rentals[id] == nil then return false end
    rentals[id] = nil
    saveRentals(rentals)
    return true
end

local function releaseStorageForKeys(map, keys, reason)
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
        if #results > 0 then
            audit(nil, "properties.storageReturned", storageKey, {
                map = map, reason = reason or "occupancy_ended", count = #results, items = results,
            })
        end
    end
    return results
end

local function processExpiredRentals()
    local rentals = loadRentals()
    local timestamp = Shared.now()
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
            Shared.Storage.Transaction(function()
                for _, key in ipairs(keys) do
                    Shared.Storage.Query("DELETE FROM liferp_properties WHERE map = " .. Shared.Storage.Escape(map)
                        .. " AND entity_key = " .. Shared.Storage.Escape(key)
                        .. " AND owner_steamid = " .. Shared.Storage.Escape(tostring(rental.ownerSteamid or "")))
                    Shared.invalidateProperty(map, key)
                end
                storageResults = releaseStorageForKeys(map, keys, "rental_expired")
                current = loadRentals()
                current[id] = nil
                saveRentals(current)
            end)
            notifyReturnedItems(storageResults)
            audit(nil, "properties.rentalExpired", id, {
                map = map, keys = keys, ownerSteamid = rental.ownerSteamid,
                price = rental.price, expiredAt = rental.expiresAt,
                returned = #(storageResults or {}),
            })
            processed = processed + 1
        end
    end
    return processed
end

Shared.rentalForKeys = rentalForKeys
Shared.removeRentalForKeys = removeRentalForKeys
Shared.releaseStorageForKeys = releaseStorageForKeys
Shared.processExpiredRentals = processExpiredRentals
Shared.loadRentals = loadRentals
Shared.saveRentals = saveRentals
Shared.loadStorage = loadStorage
Shared.saveStorage = saveStorage
Shared.rentalKey = rentalKey
Shared.storageEntryKey = storageEntryKey
Shared.storageKeyFor = storageKeyFor

local function rent(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.rent"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end
        if not LifeRP.Config.Get("properties.enabled") then Shared.throw("properties_disabled", "Property rentals are disabled.") end
        local players = Core.Service("Players")
        local character = players and players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn before renting property.") end
        local door, message = Shared.lookedDoor(actor)
        if not door then Shared.throw("no_door", message or "Look at a door.") end
        local map, key = Shared.propertyKeyFor(door)
        if not map or not key then Shared.throw("no_door", "That door cannot be registered.") end
        local keys = Shared.groupKeysFor(map, key)
        local price = Shared.rentalPrice()
        local duration = Shared.rentalDuration()
        local economy = Core.Service("Economy")
        if not economy or not economy.Debit then Shared.throw("module_unavailable", "Economy is unavailable.") end
        local steamid = Shared.steamidOf(actor)
        local expiresAt, balance, storageKey
        Shared.Storage.Transaction(function()
            for _, groupKey in ipairs(keys) do
                if Shared.propertyRow(map, groupKey) then Shared.throw("already_owned", "That door already has an owner or tenant.") end
            end
            local maxProperties = LifeRP.Config.Get("properties.max_per_account") or 0
            if maxProperties > 0 and Shared.propertyCount(steamid) + #keys > maxProperties then
                Shared.throw("property_limit", "This account would exceed the maximum number of properties.")
            end
            local timestamp = Shared.now()
            expiresAt = timestamp + duration
            for _, groupKey in ipairs(keys) do
                Shared.Storage.Query(string.format(
                    "INSERT INTO liferp_properties(map, entity_key, owner_steamid, owner_character_id, price, access, locked, purchased_at) "
                        .. "VALUES(%s, %s, %s, %s, %d, %s, 1, %d)",
                    Shared.Storage.Escape(map), Shared.Storage.Escape(groupKey), Shared.Storage.Escape(steamid), Shared.Storage.Escape(character.id),
                    price, Shared.Storage.Escape("[]"), timestamp
                ))
            end
            balance = economy.Debit(character.id, price, "Rent:" .. key, requestId, actor)
            storageKey = storageKeyFor(map, key)
            local rentals = loadRentals()
            rentals[rentalKey(map, storageKey)] = {
                map = map, storageKey = storageKey, keys = keys,
                ownerSteamid = steamid, ownerCharacterId = character.id,
                price = price, duration = duration, startedAt = timestamp, expiresAt = expiresAt,
            }
            saveRentals(rentals)
            local recipient = { steamid = steamid, characterId = character.id, name = character.name }
            Shared.storeRequest(requestId, kind, actor, character.id, {
                id = rentalKey(map, storageKey), map = map, entityKey = key, entityKeys = keys,
                doorCount = #keys, price = price, duration = duration, expiresAt = expiresAt,
                balance = balance, recipient = recipient,
            })
        end)
        for _, groupKey in ipairs(keys) do Shared.invalidateProperty(map, groupKey) end
        audit(actor, "properties.rent", key, {
            map = map, keys = keys, price = price, duration = duration, expiresAt = expiresAt,
            characterId = character.id,
        })
        Shared.notifyList(actor)
        Core.Notify(actor, string.format("Rented %d door(s) for %s%d until %s.", #keys,
            LifeRP.Config.Get("economy.currency") or "$", price, os.date("%H:%M:%S", expiresAt)), "success")
        return U.Ok({
            id = rentalKey(map, storageKey), map = map, entityKey = key, entityKeys = keys,
            doorCount = #keys, price = price, duration = duration, expiresAt = expiresAt,
            balance = balance, recipient = { steamid = steamid, characterId = character.id, name = character.name },
        })
    end)
end

local function storageList(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local property, map, key, message = storageKeyForLookedDoor(actor)
    if not property then return U.Err("not_owned", message) end
    if not Shared.accessAllowed(property, actor) then return U.Err("not_allowed", "You do not have access to this property.") end
    local keys = Shared.groupKeysFor(map, key)
    local storageKey = storageKeyFor(map, key)
    local storage = loadStorage()
    local items = {}
    for _, entry in pairs(storage) do
        if type(entry) == "table" and entry.map == map and entry.storageKey == storageKey then
            local defName = entry.definitionId
            for _, item in ipairs(LifeRP.Config.Get("items") or {}) do
                if item.id == entry.definitionId then defName = item.name or item.id break end
            end
            items[#items + 1] = {
                instanceId = entry.snapshot and entry.snapshot.id or entry.instanceId,
                definitionId = entry.definitionId, itemName = defName,
                quantity = entry.snapshot and entry.snapshot.quantity or 1,
                depositorCharacterId = entry.depositorCharacterId, depositedAt = entry.depositedAt,
            }
        end
    end
    table.sort(items, function(a, b) return tostring(a.instanceId) < tostring(b.instanceId) end)
    return U.Ok({ map = map, entityKey = key, doorCount = #keys, storageKey = storageKey, items = items, count = #items })
end

local function storageDeposit(actor, instanceId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(instanceId) ~= "string" or instanceId == "" then return U.Err("invalid_item", "Invalid item.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.storeDeposit"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end
        local players = Core.Service("Players")
        local character = players and players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        local property, map, key, message = storageKeyForLookedDoor(actor)
        if not property then Shared.throw("not_owned", message) end
        if not Shared.accessAllowed(property, actor) then Shared.throw("not_allowed", "You do not have access to this property.") end
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.HoldItem then Shared.throw("module_unavailable", "Inventory is unavailable.") end
        local keys = Shared.groupKeysFor(map, key)
        local storageKey = storageKeyFor(map, key)
        local snapshot
        Shared.Storage.Transaction(function()
            snapshot = inventory.HoldItem(character.id, instanceId)
            local storage = loadStorage()
            local entryKey = storageEntryKey(map, storageKey, snapshot.id)
            storage[entryKey] = {
                map = map, storageKey = storageKey, instanceId = snapshot.id,
                definitionId = snapshot.definitionId, depositorCharacterId = character.id,
                depositorSteamid = Shared.steamidOf(actor), depositedAt = Shared.now(), snapshot = snapshot,
            }
            saveStorage(storage)
            Shared.storeRequest(requestId, kind, actor, character.id, {
                instanceId = snapshot.id, definitionId = snapshot.definitionId, quantity = snapshot.quantity,
                storageKey = storageKey, depositorCharacterId = character.id, map = map,
            })
        end)
        if inventory.NotifyInventory then
            local ok, err = pcall(inventory.NotifyInventory, character.id)
            if not ok then Core.Diagnostics.Report("properties.rentals", "notify_inventory_failed", tostring(err)) end
        end
        audit(actor, "properties.storageDeposit", snapshot.id, {
            map = map, storageKey = storageKey, depositor = character.id,
            definitionId = snapshot.definitionId, quantity = snapshot.quantity,
        })
        return U.Ok({
            instanceId = snapshot.id, definitionId = snapshot.definitionId, quantity = snapshot.quantity,
            storageKey = storageKey, depositorCharacterId = character.id, doorCount = #keys,
        })
    end)
end

local function storageWithdraw(actor, instanceId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(instanceId) ~= "string" or instanceId == "" then return U.Err("invalid_item", "Invalid item.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.storeWithdraw"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end
        local players = Core.Service("Players")
        local character = players and players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        local property, map, key, message = storageKeyForLookedDoor(actor)
        if not property then Shared.throw("not_owned", message) end
        if not Shared.accessAllowed(property, actor) then Shared.throw("not_allowed", "You do not have access to this property.") end
        local keys = Shared.groupKeysFor(map, key)
        local storageKey = storageKeyFor(map, key)
        local entry, returned
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.ReturnToRecovery then Shared.throw("module_unavailable", "Inventory is unavailable.") end
        Shared.Storage.Transaction(function()
            local storage = loadStorage()
            local entryKey = storageEntryKey(map, storageKey, instanceId)
            entry = storage[entryKey]
            if type(entry) ~= "table" then Shared.throw("not_stored", "That item is not in this property's storage.") end
            if entry.depositorCharacterId ~= character.id and property.owner_steamid ~= Shared.steamidOf(actor) then
                Shared.throw("not_allowed", "Only the depositor or the owner can withdraw this item.")
            end
            returned = inventory.ReturnToRecovery(entry.depositorCharacterId, entry.snapshot)
            storage[entryKey] = nil
            saveStorage(storage)
            Shared.storeRequest(requestId, kind, actor, character.id, {
                instanceId = instanceId, depositorCharacterId = entry.depositorCharacterId, returned = returned,
            })
        end)
        if inventory.NotifyInventory then
            local ok, err = pcall(inventory.NotifyInventory, entry.depositorCharacterId)
            if not ok then Core.Diagnostics.Report("properties.rentals", "notify_inventory_failed", tostring(err)) end
        end
        return U.Ok({
            instanceId = instanceId, depositorCharacterId = entry.depositorCharacterId,
            returned = returned, doorCount = #keys,
        })
    end)
end

Shared.Rent = rent
Shared.StorageList = storageList
Shared.StorageDeposit = storageDeposit
Shared.StorageWithdraw = storageWithdraw

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Rentals.Api("Rent", rent)
Rentals.Api("StorageList", storageList)
Rentals.Api("StorageDeposit", storageDeposit)
Rentals.Api("StorageWithdraw", storageWithdraw)

Rentals.Start(function()
    Rentals.Action("properties.rent", function(ply, data)
        return rent(ply, data and data.requestId)
    end, { rate = { max = 3, window = 10 } })

    Rentals.Action("properties.storageList", function(ply)
        return storageList(ply)
    end, { rate = { max = 8, window = 10 } })

    Rentals.Action("properties.storageDeposit", function(ply, data)
        return storageDeposit(ply, data and data.itemId, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Rentals.Action("properties.storageWithdraw", function(ply, data)
        return storageWithdraw(ply, data and data.itemId, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Rentals.Timer(1, 0, function()
        processExpiredRentals()
    end)
end)
