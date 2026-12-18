-- =========================================================================================================
-- LifeRP / server/properties/rentals.lua
-- Prepaid rentals and property warehouse storage API.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Internal = LifeRP.Modules.Folder("properties")
local PROPERTIES = LifeRP.Modules.Table("properties", "PROPERTIES")
local SERVICE = LifeRP.Modules.Table("properties", "SERVICE")

function PROPERTIES.Rent(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.rent"
        local existing = Internal.requestResult(requestId, kind)
        if existing then return existing end
        if not LifeRP.Config.Get("properties.enabled") then Internal.throw("properties_disabled", "Property rentals are disabled.") end
        local players = Core.Service("Players")
        local character = players and players.GetCharacter(actor)
        if not character then Internal.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Internal.throw("dead", "Wait until you respawn before renting property.") end
        local door, message = Internal.lookedDoor(actor)
        if not door then Internal.throw("no_door", message or "Look at a door.") end
        local map, key = Internal.propertyKeyFor(door)
        if not map or not key then Internal.throw("no_door", "That door cannot be registered.") end
        local keys = Internal.groupKeysFor(map, key)
        local price = Internal.rentalPrice()
        local duration = Internal.rentalDuration()
        local economy = Core.Service("Economy")
        if not economy or not economy.Debit then Internal.throw("module_unavailable", "Economy is unavailable.") end
        local steamid = Internal.steamidOf(actor)
        local expiresAt, balance, storageKey
        Internal.Storage.Transaction(function()
            for _, groupKey in ipairs(keys) do
                if Internal.propertyRow(map, groupKey) then Internal.throw("already_owned", "That door already has an owner or tenant.") end
            end
            local maxProperties = LifeRP.Config.Get("properties.max_per_account") or 0
            if maxProperties > 0 and Internal.propertyCount(steamid) + #keys > maxProperties then
                Internal.throw("property_limit", "This account would exceed the maximum number of properties.")
            end
            local timestamp = Internal.now()
            expiresAt = timestamp + duration
            for _, groupKey in ipairs(keys) do
                Internal.Storage.Query(string.format(
                    "INSERT INTO liferp_properties(map, entity_key, owner_steamid, owner_character_id, price, access, locked, purchased_at) "
                        .. "VALUES(%s, %s, %s, %s, %d, %s, 1, %d)",
                    Internal.Storage.Escape(map), Internal.Storage.Escape(groupKey), Internal.Storage.Escape(steamid), Internal.Storage.Escape(character.id),
                    price, Internal.Storage.Escape("[]"), timestamp
                ))
            end
            balance = economy.Debit(character.id, price, "Rent:" .. key, requestId, actor)
            storageKey = Internal.storageKeyFor(map, key)
            local rentals = Internal.loadRentals()
            rentals[Internal.rentalKey(map, storageKey)] = {
                map = map, storageKey = storageKey, keys = keys,
                ownerSteamid = steamid, ownerCharacterId = character.id,
                price = price, duration = duration, startedAt = timestamp, expiresAt = expiresAt,
            }
            Internal.saveRentals(rentals)
            local recipient = { steamid = steamid, characterId = character.id, name = character.name }
            Internal.storeRequest(requestId, kind, actor, character.id, {
                id = Internal.rentalKey(map, storageKey), map = map, entityKey = key, entityKeys = keys,
                doorCount = #keys, price = price, duration = duration, expiresAt = expiresAt,
                balance = balance, recipient = recipient,
            })
        end)
        for _, groupKey in ipairs(keys) do Internal.invalidateProperty(map, groupKey) end
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "properties.rent", key, {
                map = map, keys = keys, price = price, duration = duration, expiresAt = expiresAt,
                characterId = character.id,
            })
        end
        Internal.notifyList(actor)
        Core.Notify(actor, string.format("Rented %d door(s) for %s%d until %s.", #keys,
            LifeRP.Config.Get("economy.currency") or "$", price, os.date("%H:%M:%S", expiresAt)), "success")
        return U.Ok({
            id = Internal.rentalKey(map, storageKey), map = map, entityKey = key, entityKeys = keys,
            doorCount = #keys, price = price, duration = duration, expiresAt = expiresAt,
            balance = balance, recipient = { steamid = steamid, characterId = character.id, name = character.name },
        })
    end)
end

local function storageKeyForLookedDoor(actor)
    local door, message = Internal.lookedDoor(actor)
    if not door then return nil, nil, nil, message or "Look at a door." end
    local map, key = Internal.propertyKeyFor(door)
    if not map or not key then return nil, nil, nil, "That door cannot be registered." end
    local property = Internal.propertyRow(map, key)
    if not property then return nil, map, key, "That door has no owner or tenant." end
    return property, map, key, nil
end

function PROPERTIES.StorageList(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local property, map, key, message = storageKeyForLookedDoor(actor)
    if not property then return U.Err("not_owned", message) end
    if not Internal.accessAllowed(property, actor) then return U.Err("not_allowed", "You do not have access to this property.") end
    local keys = Internal.groupKeysFor(map, key)
    local storageKey = Internal.storageKeyFor(map, key)
    local storage = Internal.loadStorage()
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

function PROPERTIES.StorageDeposit(actor, instanceId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(instanceId) ~= "string" or instanceId == "" then return U.Err("invalid_item", "Invalid item.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.storeDeposit"
        local existing = Internal.requestResult(requestId, kind)
        if existing then return existing end
        local players = Core.Service("Players")
        local character = players and players.GetCharacter(actor)
        if not character then Internal.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Internal.throw("dead", "Wait until you respawn.") end
        local property, map, key, message = storageKeyForLookedDoor(actor)
        if not property then Internal.throw("not_owned", message) end
        if not Internal.accessAllowed(property, actor) then Internal.throw("not_allowed", "You do not have access to this property.") end
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.HoldItem then Internal.throw("module_unavailable", "Inventory is unavailable.") end
        local keys = Internal.groupKeysFor(map, key)
        local storageKey = Internal.storageKeyFor(map, key)
        local snapshot
        Internal.Storage.Transaction(function()
            snapshot = inventory.HoldItem(character.id, instanceId)
            local storage = Internal.loadStorage()
            local entryKey = Internal.storageEntryKey(map, storageKey, snapshot.id)
            storage[entryKey] = {
                map = map, storageKey = storageKey, instanceId = snapshot.id,
                definitionId = snapshot.definitionId, depositorCharacterId = character.id,
                depositorSteamid = Internal.steamidOf(actor), depositedAt = Internal.now(), snapshot = snapshot,
            }
            Internal.saveStorage(storage)
            Internal.storeRequest(requestId, kind, actor, character.id, {
                instanceId = snapshot.id, definitionId = snapshot.definitionId, quantity = snapshot.quantity,
                storageKey = storageKey, depositorCharacterId = character.id, map = map,
            })
        end)
        if inventory.NotifyInventory then pcall(inventory.NotifyInventory, character.id) end
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "properties.storageDeposit", snapshot.id, {
                map = map, storageKey = storageKey, depositor = character.id,
                definitionId = snapshot.definitionId, quantity = snapshot.quantity,
            })
        end
        return U.Ok({
            instanceId = snapshot.id, definitionId = snapshot.definitionId, quantity = snapshot.quantity,
            storageKey = storageKey, depositorCharacterId = character.id, doorCount = #keys,
        })
    end)
end

function PROPERTIES.StorageWithdraw(actor, instanceId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(instanceId) ~= "string" or instanceId == "" then return U.Err("invalid_item", "Invalid item.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.storeWithdraw"
        local existing = Internal.requestResult(requestId, kind)
        if existing then return existing end
        local players = Core.Service("Players")
        local character = players and players.GetCharacter(actor)
        if not character then Internal.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Internal.throw("dead", "Wait until you respawn.") end
        local property, map, key, message = storageKeyForLookedDoor(actor)
        if not property then Internal.throw("not_owned", message) end
        if not Internal.accessAllowed(property, actor) then Internal.throw("not_allowed", "You do not have access to this property.") end
        local keys = Internal.groupKeysFor(map, key)
        local storageKey = Internal.storageKeyFor(map, key)
        local entry, returned
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.ReturnToRecovery then Internal.throw("module_unavailable", "Inventory is unavailable.") end
        Internal.Storage.Transaction(function()
            local storage = Internal.loadStorage()
            local entryKey = Internal.storageEntryKey(map, storageKey, instanceId)
            entry = storage[entryKey]
            if type(entry) ~= "table" then Internal.throw("not_stored", "That item is not in this property's storage.") end
            if entry.depositorCharacterId ~= character.id and property.owner_steamid ~= Internal.steamidOf(actor) then
                Internal.throw("not_allowed", "Only the depositor or the owner can withdraw this item.")
            end
            returned = inventory.ReturnToRecovery(entry.depositorCharacterId, entry.snapshot)
            storage[entryKey] = nil
            Internal.saveStorage(storage)
            Internal.storeRequest(requestId, kind, actor, character.id, {
                instanceId = instanceId, depositorCharacterId = entry.depositorCharacterId, returned = returned,
            })
        end)
        if inventory.NotifyInventory then pcall(inventory.NotifyInventory, entry.depositorCharacterId) end
        return U.Ok({
            instanceId = instanceId, depositorCharacterId = entry.depositorCharacterId,
            returned = returned, doorCount = #keys,
        })
    end)
end

SERVICE.ZonesList = function(actor)
    local denied = Internal.requireZoneEditor(actor)
    if denied then return denied end
    return U.Ok(Internal.zoneStatePayload(game.GetMap(), true))
end

SERVICE.ZonesDraftAdd = function(actor, data)
    local denied = Internal.requireZoneEditor(actor)
    if denied then return denied end
    local map = game.GetMap()
    local zone, message = Internal.buildZone(data, actor, nil)
    if not zone then return U.Err("invalid_zone", message) end
    local draft = Internal.loadDraftZones(map) or Internal.loadActiveZones(map)
    repeat
        zone.id = "zone_" .. util.SHA1(string.format("%s|%s|%.2f|%.2f|%.2f|%d|%d", map, zone.name,
            zone.min.x, zone.min.y, zone.min.z, Internal.now(), math.random(1, 1000000000))):sub(1, 16)
    until true
    local exists = false
    for _, existing in ipairs(draft) do if existing.id == zone.id then exists = true end end
    if exists then zone.id = zone.id .. "_" .. tostring(#draft + 1) end
    draft[#draft + 1] = zone
    Internal.Storage.Transaction(function() Internal.writeZoneMeta(Internal.zoneDraftMetaKey(map), draft) end)
    Internal.broadcastZoneState()
    return U.Ok(Internal.zoneStatePayload(map, true))
end

SERVICE.ZonesDraftUpdate = function(actor, zoneId, data)
    local denied = Internal.requireZoneEditor(actor)
    if denied then return denied end
    if type(zoneId) ~= "string" or zoneId == "" then return U.Err("invalid_zone", "Zone id is required.") end
    local map = game.GetMap()
    local draft = Internal.loadDraftZones(map) or Internal.loadActiveZones(map)
    local targetIndex
    for index, existing in ipairs(draft) do if existing.id == zoneId then targetIndex = index break end end
    if not targetIndex then return U.Err("zone_not_found", "That zone is not in the draft.") end
    local zone, message = Internal.buildZone(data, actor, draft[targetIndex])
    if not zone then return U.Err("invalid_zone", message) end
    zone.id = zoneId
    draft[targetIndex] = zone
    Internal.Storage.Transaction(function() Internal.writeZoneMeta(Internal.zoneDraftMetaKey(map), draft) end)
    Internal.broadcastZoneState()
    return U.Ok(Internal.zoneStatePayload(map, true))
end

SERVICE.ZonesDraftRemove = function(actor, zoneId)
    local denied = Internal.requireZoneEditor(actor)
    if denied then return denied end
    if type(zoneId) ~= "string" or zoneId == "" then return U.Err("invalid_zone", "Zone id is required.") end
    local map = game.GetMap()
    local draft = Internal.loadDraftZones(map) or Internal.loadActiveZones(map)
    local found, kept = false, {}
    for _, existing in ipairs(draft) do
        if existing.id == zoneId then found = true else kept[#kept + 1] = existing end
    end
    if not found then return U.Err("zone_not_found", "That zone is not in the draft.") end
    Internal.Storage.Transaction(function() Internal.writeZoneMeta(Internal.zoneDraftMetaKey(map), kept) end)
    Internal.broadcastZoneState()
    return U.Ok(Internal.zoneStatePayload(map, true))
end

SERVICE.ZonesDraftDiscard = function(actor)
    local denied = Internal.requireZoneEditor(actor)
    if denied then return denied end
    local map = game.GetMap()
    Internal.Storage.Transaction(function() Internal.deleteZoneMeta(Internal.zoneDraftMetaKey(map)) end)
    Internal.broadcastZoneState()
    return U.Ok(Internal.zoneStatePayload(map, true))
end

SERVICE.ZonesPreview = function(actor)
    local denied = Internal.requireZoneEditor(actor)
    if denied then return denied end
    return U.Ok(Internal.zoneStatePayload(game.GetMap(), true))
end

SERVICE.ZonesSetPreview = function(actor, enabled)
    local denied = Internal.requireZoneEditor(actor)
    if denied then return denied end
    Internal.zonePreviewEnabled = enabled == true
    Internal.broadcastZoneState()
    return U.Ok(Internal.zoneStatePayload(game.GetMap(), true))
end

SERVICE.ZonesPublish = function(actor)
    local denied = Internal.requireZoneEditor(actor)
    if denied then return denied end
    local map = game.GetMap()
    local draft = Internal.loadDraftZones(map)
    if draft == nil then return U.Err("no_zone_draft", "There is no zone draft to publish.") end
    local errors, warnings, overlaps = Internal.validateZoneList(draft)
    if #errors > 0 then
        return U.Err("invalid_zones", "Zone draft is invalid; active zones were not replaced.", errors)
    end
    Internal.Storage.Transaction(function()
        Internal.writeZoneMeta(Internal.zoneMetaKey(map), draft)
        Internal.deleteZoneMeta(Internal.zoneDraftMetaKey(map))
    end)
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "zones.publish", map, {
            count = #draft, warnings = #warnings, overlaps = #overlaps,
        })
    end
    Internal.broadcastZoneState()
    return U.Ok({
        map = map, zones = draft, count = #draft, warnings = warnings, overlaps = overlaps,
        active = Internal.copyZones(draft),
    })
end

SERVICE.ZonesActive = function(map)
    return Internal.loadActiveZones(map or game.GetMap())
end

