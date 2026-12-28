-- =========================================================================================================
-- LifeRP / server/properties/doors.lua
-- Door ownership, locks, access lists, quotes and resale for the properties category.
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

local Doors = LifeRP.Core.Extend("properties").To("doors")
local Shared = Doors.Category().Shared

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function groupRows(map, keys)
    local rows = {}
    for _, key in ipairs(keys) do
        local row = Shared.propertyRow(map, key)
        if row then rows[#rows + 1] = row end
    end
    return rows
end

local function resolveOwnedTarget(actor, data)
    local steamid = Shared.steamidOf(actor)
    local propertyId = data and U.ToInt(data.propertyId, 1, 1000000000) or nil
    local map, key, property
    if propertyId then
        property = Shared.Storage.Row("SELECT * FROM liferp_properties WHERE id = " .. propertyId)
        if not property then Shared.throw("property_not_found", "That property does not exist.") end
        map, key = property.map, property.entity_key
    else
        local door, message = Shared.lookedDoor(actor)
        if not door then Shared.throw("no_door", message or "Look at a door.") end
        map, key = Shared.propertyKeyFor(door)
        if not map or not key then Shared.throw("no_door", "That door cannot be registered.") end
        property = Shared.propertyRow(map, key)
    end
    if not property then Shared.throw("not_owned", "That door has no owner.") end
    if property.owner_steamid ~= steamid then Shared.throw("not_owner", "You do not own that door.") end
    return map, key, property
end

local DOOR_GROUPS = {
    cops = { police = true, police_chief = true, mayor = true },
    criminals = { criminal = true, hitman = true, gun_dealer = true },
    medics = { paramedic = true },
}

local function actorJobId(actor)
    local character = Core.Service("Players").GetCharacter(actor)
    return character and character.jobId or nil
end

local function canAccessProperty(actor, property)
    if not property then return false end
    local steamid = Shared.steamidOf(actor)
    if property.owner_steamid == steamid then return true end
    local access = Shared.decodeAccess(property.access)
    if type(access) == "table" then
        for _, entry in ipairs(access) do
            if entry == steamid then return true end
        end
    end
    local group = DOOR_GROUPS[property.door_group or ""]
    if group and group[actorJobId(actor)] then return true end
    return false
end

local function resolveAccessibleTarget(actor, data)
    local propertyId = data and U.ToInt(data.propertyId, 1, 1000000000) or nil
    local map, key, property
    if propertyId then
        property = Shared.Storage.Row("SELECT * FROM liferp_properties WHERE id = " .. propertyId)
        if not property then Shared.throw("property_not_found", "That property does not exist.") end
        map, key = property.map, property.entity_key
    else
        local door, message = Shared.lookedDoor(actor)
        if not door then Shared.throw("no_door", message or "Look at a door.") end
        map, key = Shared.propertyKeyFor(door)
        if not map or not key then Shared.throw("no_door", "That door cannot be registered.") end
        property = Shared.propertyRow(map, key)
    end
    if not property then Shared.throw("not_owned", "That door has no owner.") end
    if not canAccessProperty(actor, property) then Shared.throw("not_owner", "You do not have access to that door.") end
    return map, key, property
end


local function audit(actor, action, target, data)
    LifeRP.Admin.Audit(actor, action, target, data)
end

local function notifyInventory(characterId)
    local inventory = Core.Service("Inventory")
    inventory.NotifyInventory(characterId)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function purchase(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.buy"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end
        if not LifeRP.Config.Get("properties.enabled") then Shared.throw("properties_disabled", "Door purchases are disabled.") end

        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn before buying property.") end
        local door, message = Shared.lookedDoor(actor)
        if not door then Shared.throw("no_door", message or "Look at a door.") end
        local map, key = Shared.propertyKeyFor(door)
        if not map or not key then Shared.throw("no_door", "That door cannot be registered.") end

        local steamid = Shared.steamidOf(actor)
        local keys = Shared.groupKeysFor(map, key)
        local price = Shared.priceFor(map, key)
        local economy = Core.Service("Economy")

        local propertyId, balance, resale
        Shared.Storage.Transaction(function()
            for _, groupKey in ipairs(keys) do
                if Shared.propertyRow(map, groupKey) then Shared.throw("already_owned", "That door already has an owner.") end
            end
            local maxProperties = LifeRP.Config.Get("properties.max_per_account")
            if maxProperties > 0 and Shared.propertyCount(steamid) + #keys > maxProperties then
                Shared.throw("property_limit", "This account would exceed the maximum number of properties.")
            end
            local firstId
            for _, groupKey in ipairs(keys) do
                Shared.Storage.Query(string.format(
                    "INSERT INTO liferp_properties(map, entity_key, owner_steamid, owner_character_id, price, access, locked, purchased_at) "
                        .. "VALUES(%s, %s, %s, %s, %d, %s, 1, %d)",
                    Shared.Storage.Escape(map), Shared.Storage.Escape(groupKey), Shared.Storage.Escape(steamid), Shared.Storage.Escape(character.id),
                    price, Shared.Storage.Escape("[]"), Shared.now()
                ))
                local inserted = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))
                if not firstId then firstId = inserted end
            end
            propertyId = firstId
            balance = economy.Debit(character.id, price, "Property:" .. key, requestId, actor)
            resale = Shared.resaleValue(price)
            local recipient = { steamid = steamid, characterId = character.id, name = character.name }
            Shared.storeRequest(requestId, kind, actor, character.id, {
                id = propertyId, map = map, entityKey = key, entityKeys = keys, doorCount = #keys,
                price = price, resaleValue = resale, balance = balance, recipient = recipient,
            })
        end)

        for _, groupKey in ipairs(keys) do Shared.invalidateProperty(map, groupKey) end
        economy.SendState(actor)
        Shared.notifyList(actor)
        Core.Notify(actor, string.format("You bought %d door(s) for %s%d.", #keys,
            LifeRP.Config.Get("economy.currency"), price), "success")
        return U.Ok({
            id = propertyId, map = map, entityKey = key, entityKeys = keys, doorCount = #keys,
            price = price, resaleValue = resale, balance = balance,
            recipient = { steamid = steamid, characterId = character.id, name = character.name },
        })
    end)
end

local function quote(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local players = Core.Service("Players")
    local character = players.GetCharacter(actor)
    local steamid = Shared.steamidOf(actor)
    local door, message = Shared.lookedDoor(actor)
    if not door then return U.Err("no_door", message or "Look at a door.") end
    local map, key = Shared.propertyKeyFor(door)
    if not map or not key then return U.Err("no_door", "That door cannot be registered.") end
    local keys = Shared.groupKeysFor(map, key)
    local rows = groupRows(map, keys)
    local property = rows[1]
    local price = property and tonumber(property.price) or Shared.priceFor(map, key)
    local percent = Shared.resalePercent()
    local resale = Shared.resaleValue(price)
    return U.Ok({
        map = map, entityKey = key, entityKeys = keys, doorCount = #keys,
        price = price, resaleValue = resale, resalePercent = percent,
        rentalPrice = Shared.rentalPrice(), rentalDuration = Shared.rentalDuration(),
        rental = Shared.rentalForKeys(map, keys) or nil,
        storageCount = 0,
        owned = property ~= nil,
        owner = property and (property.owner_steamid == steamid and "self" or "other") or nil,
        locked = property and tonumber(property.locked) == 1 or nil,
        accessCount = property and #Shared.decodeAccess(property.access) or 0,
        enabled = LifeRP.Config.Get("properties.enabled"),
        recipient = {
            steamid = steamid,
            characterId = character and character.id or nil,
            name = character and character.name or nil,
        },
    })
end

local function sell(actor, requestId, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.sell"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end
        if not LifeRP.Config.Get("properties.enabled") then Shared.throw("properties_disabled", "Property sales are disabled.") end
        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn before selling property.") end
        local map, key = resolveOwnedTarget(actor, data)
        local keys = Shared.groupKeysFor(map, key)
        local rows = groupRows(map, keys)
        if #rows == 0 then Shared.throw("not_owned", "That door has no owner.") end
        local steamid = Shared.steamidOf(actor)
        for _, row in ipairs(rows) do
            if row.owner_steamid ~= steamid then Shared.throw("not_owner", "You do not own that property.") end
        end
        local price = tonumber(rows[1].price) or Shared.priceFor(map, key)
        local payout = Shared.resaleValue(price)
        local economy = Core.Service("Economy")
        local balance, recipient, storageResults
        Shared.Storage.Transaction(function()
            for _, groupKey in ipairs(keys) do
                Shared.Storage.Query("DELETE FROM liferp_properties WHERE map = " .. Shared.Storage.Escape(map)
                    .. " AND entity_key = " .. Shared.Storage.Escape(groupKey))
            end
            storageResults = Shared.releaseStorageForKeys(map, keys, "property_sold") or {}
            Shared.removeRentalForKeys(map, keys)
            balance = economy.Credit(character.id, payout, "Property resale:" .. key, requestId, actor)
            recipient = { steamid = steamid, characterId = character.id, name = character.name }
            Shared.storeRequest(requestId, kind, actor, character.id, {
                map = map, entityKey = key, entityKeys = keys, doorCount = #keys,
                price = price, resaleValue = payout, resalePercent = Shared.resalePercent(),
                balance = balance, recipient = recipient,
            })
        end)
        for _, groupKey in ipairs(keys) do Shared.invalidateProperty(map, groupKey) end
        economy.SendState(actor)
        if storageResults then
            for _, result in ipairs(storageResults) do
                if result.returned then notifyInventory(result.characterId) end
            end
        end
        audit(actor, "properties.sell", key, {
            map = map, keys = keys, price = price, resaleValue = payout, recipientCharacter = character.id,
        })
        Shared.notifyList(actor)
        Core.Notify(actor, string.format("You sold the property for %s%d.",
            LifeRP.Config.Get("economy.currency"), payout), "success")
        return U.Ok({
            map = map, entityKey = key, entityKeys = keys, doorCount = #keys,
            price = price, resaleValue = payout, resalePercent = Shared.resalePercent(),
            balance = balance, recipient = recipient,
        })
    end)
end

local function sellAll(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.sellAll"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end
        if not LifeRP.Config.Get("properties.enabled") then Shared.throw("properties_disabled", "Property sales are disabled.") end
        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn before selling property.") end

        local map = game.GetMap()
        local ownedRows = Shared.Storage.Query("SELECT entity_key, price FROM liferp_properties WHERE map = "
            .. Shared.Storage.Escape(map) .. " AND owner_character_id = " .. Shared.Storage.Escape(character.id))
        if #ownedRows == 0 then Shared.throw("not_owned", "You do not own any property on this map.") end

        local groups = {}
        local seenGroup = {}
        for _, row in ipairs(ownedRows) do
            local keys = Shared.groupKeysFor(map, row.entity_key)
            local groupId = keys[1] or row.entity_key
            if not seenGroup[groupId] then
                seenGroup[groupId] = true
                local price = tonumber(row.price) or Shared.priceFor(map, row.entity_key)
                groups[#groups + 1] = { keys = keys, payout = Shared.resaleValue(price) }
            end
        end

        local total = 0
        local doorCount = 0
        for _, group in ipairs(groups) do
            total = total + group.payout
            doorCount = doorCount + #group.keys
        end

        local economy = Core.Service("Economy")
        local balance, storageResults = nil, {}
        Shared.Storage.Transaction(function()
            for _, group in ipairs(groups) do
                for _, groupKey in ipairs(group.keys) do
                    Shared.Storage.Query("DELETE FROM liferp_properties WHERE map = " .. Shared.Storage.Escape(map)
                        .. " AND entity_key = " .. Shared.Storage.Escape(groupKey))
                end
                local released = Shared.releaseStorageForKeys(map, group.keys, "property_sold") or {}
                for _, result in ipairs(released) do storageResults[#storageResults + 1] = result end
                Shared.removeRentalForKeys(map, group.keys)
            end
            balance = economy.Credit(character.id, total, "Property resale:all", requestId, actor)
            Shared.storeRequest(requestId, kind, actor, character.id, {
                map = map, groups = #groups, doorCount = doorCount, resaleValue = total, balance = balance,
            })
        end)
        for _, group in ipairs(groups) do
            for _, groupKey in ipairs(group.keys) do Shared.invalidateProperty(map, groupKey) end
        end
        economy.SendState(actor)
        for _, result in ipairs(storageResults) do
            if result.returned then notifyInventory(result.characterId) end
        end
        audit(actor, "properties.sellAll", map, {
            groups = #groups, doorCount = doorCount, resaleValue = total, recipientCharacter = character.id,
        })
        Shared.notifyList(actor)
        Core.Notify(actor, string.format("You sold %d propert%s for %s%d.", #groups,
            #groups == 1 and "y" or "ies", LifeRP.Config.Get("economy.currency"), total), "success")
        return U.Ok({ map = map, groups = #groups, doorCount = doorCount, resaleValue = total, balance = balance })
    end)
end

local function toggleLock(actor, requestId, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.lock"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end

        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        local map, key, property = resolveAccessibleTarget(actor, data)
        local keys = Shared.groupKeysFor(map, key)

        local locked = tonumber(property.locked) == 1 and 0 or 1
        Shared.Storage.Transaction(function()
            for _, groupKey in ipairs(keys) do
                Shared.Storage.Query("UPDATE liferp_properties SET locked = " .. locked
                    .. " WHERE map = " .. Shared.Storage.Escape(map) .. " AND entity_key = " .. Shared.Storage.Escape(groupKey))
            end
            Shared.storeRequest(requestId, kind, actor, character.id, { locked = locked == 1 })
        end)
        for _, groupKey in ipairs(keys) do Shared.invalidateProperty(map, groupKey) end
        Shared.notifyList(actor)
        Core.Notify(actor, locked == 1 and "The door is locked." or "The door is unlocked.", "info")
        return U.Ok({ locked = locked == 1, doorCount = #keys })
    end)
end

local function grantAccess(actor, targetPly, requestId, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not IsValid(targetPly) then return U.Err("invalid_target", "Invalid target.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.access"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end

        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        local map, key, property = resolveOwnedTarget(actor, data)

        local targetSteamID = Shared.steamidOf(targetPly)
        if not targetSteamID then Shared.throw("invalid_target", "The target has no valid Steam account.") end
        if targetSteamID == property.owner_steamid then Shared.throw("already_owner", "The owner already has access.") end
        local primaryAccess = Shared.decodeAccess(property.access)
        for _, value in ipairs(primaryAccess) do
            if value == targetSteamID then Shared.throw("already_allowed", "That account already has access.") end
        end
        local keys = Shared.groupKeysFor(map, key)
        local rows = groupRows(map, keys)
        local maxAccess = LifeRP.Config.Get("properties.max_access")
        for _, row in ipairs(rows) do
            local access = Shared.decodeAccess(row.access)
            if (#access + 1) > maxAccess and maxAccess > 0 then
                Shared.throw("access_limit", "This door has the maximum number of access entries.")
            end
        end

        Shared.Storage.Transaction(function()
            for _, row in ipairs(rows) do
                local access = Shared.decodeAccess(row.access)
                local present = false
                for _, value in ipairs(access) do if value == targetSteamID then present = true break end end
                if not present then access[#access + 1] = targetSteamID end
                Shared.Storage.Query("UPDATE liferp_properties SET access = " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(access))
                    .. " WHERE id = " .. tonumber(row.id))
            end
            Shared.storeRequest(requestId, kind, actor, character.id, { target = targetSteamID, doorCount = #rows })
        end)
        for _, groupKey in ipairs(keys) do Shared.invalidateProperty(map, groupKey) end
        Shared.notifyList(actor)
        Core.Notify(actor, "Access granted to " .. targetPly:Nick() .. ".", "success")
        Core.Notify(targetPly, "You received access to a door.", "info")
        return U.Ok({ target = targetSteamID, doorCount = #rows })
    end)
end

local function revokeAccess(actor, targetPly, requestId, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not IsValid(targetPly) then return U.Err("invalid_target", "Invalid target.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.revoke"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end

        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        local map, key, property = resolveOwnedTarget(actor, data)

        local targetSteamID = Shared.steamidOf(targetPly)
        local keys = Shared.groupKeysFor(map, key)
        local rows = groupRows(map, keys)
        local removed, touched = false, {}
        for _, row in ipairs(rows) do
            local access = Shared.decodeAccess(row.access)
            local kept = {}
            for _, value in ipairs(access) do
                if value == targetSteamID then removed = true else kept[#kept + 1] = value end
            end
            touched[#touched + 1] = { row = row, access = kept }
        end
        if not removed then Shared.throw("not_allowed", "That account does not have access.") end

        Shared.Storage.Transaction(function()
            for _, entry in ipairs(touched) do
                Shared.Storage.Query("UPDATE liferp_properties SET access = " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(entry.access))
                    .. " WHERE id = " .. tonumber(entry.row.id))
            end
            Shared.storeRequest(requestId, kind, actor, character.id, { target = targetSteamID, doorCount = #rows })
        end)
        for _, groupKey in ipairs(keys) do Shared.invalidateProperty(map, groupKey) end
        Shared.notifyList(actor)
        Core.Notify(actor, "Access revoked from " .. targetPly:Nick() .. ".", "info")
        return U.Ok({ target = targetSteamID, doorCount = #rows })
    end)
end

local function listProperties(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local steamid = Shared.steamidOf(actor)
    if not steamid then return U.Err("invalid_actor", "Invalid Steam account.") end
    local rows = Shared.Storage.Query("SELECT * FROM liferp_properties WHERE owner_steamid = " .. Shared.Storage.Escape(steamid)
        .. " ORDER BY id ASC")
    local result = {}
    local seen = {}
    for _, row in ipairs(rows) do
        local keys = Shared.groupKeysFor(row.map, row.entity_key) or { row.entity_key }
        local stamp = tostring(row.map) .. "|" .. table.concat(keys, ",")
        if not seen[stamp] then
            seen[stamp] = true
            result[#result + 1] = {
                id = tonumber(row.id),
                map = row.map,
                entityKey = row.entity_key,
                price = tonumber(row.price),
                locked = tonumber(row.locked) == 1,
                accessCount = #Shared.decodeAccess(row.access),
                purchasedAt = tonumber(row.purchased_at),
                doorCount = #keys,
            }
        end
    end
    return U.Ok(result)
end

local function getDoorInfo(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local door, message = Shared.lookedDoor(actor)
    if not door then return U.Err("no_door", message or "Look at a door.") end
    local map, key = Shared.propertyKeyFor(door)
    if not map then return U.Err("no_door", "That door cannot be registered.") end
    local property = Shared.propertyRow(map, key)
    local steamid = Shared.steamidOf(actor)
    return U.Ok({
        map = map,
        entityKey = key,
        price = Shared.priceFor(map, key),
        owned = property ~= nil,
        owner = property and (property.owner_steamid == steamid and "self" or "other") or nil,
        locked = property and tonumber(property.locked) == 1 or nil,
        accessCount = property and #Shared.decodeAccess(property.access) or 0,
        enabled = LifeRP.Config.Get("properties.enabled"),
    })
end

local function releaseProperty(propertyId, actor)
    propertyId = U.ToInt(propertyId, 1, 1000000000)
    if not propertyId then Shared.throw("invalid_property", "Invalid property.") end
    local row = Shared.Storage.Row("SELECT * FROM liferp_properties WHERE id = " .. propertyId)
    if not row then Shared.throw("property_not_found", "The property does not exist.") end
    local keys = Shared.groupKeysFor(row.map, row.entity_key)
    local storageResults
    Shared.Storage.Transaction(function()
        Shared.Storage.Query("DELETE FROM liferp_properties WHERE map = " .. Shared.Storage.Escape(row.map)
            .. " AND entity_key = " .. Shared.Storage.Escape(row.entity_key))
        storageResults = Shared.releaseStorageForKeys(row.map, keys, "property_released") or {}
        Shared.removeRentalForKeys(row.map, keys)
    end)
    for _, groupKey in ipairs(keys) do Shared.invalidateProperty(row.map, groupKey) end
    for _, result in ipairs(storageResults or {}) do
        if result.returned then notifyInventory(result.characterId) end
    end
    audit(actor, "properties.release", tostring(propertyId), { map = row.map, key = row.entity_key })
    return U.Ok({ id = propertyId })
end

local function release(actor, propertyId)
    if not A.Can(actor, Enums.Privilege.PROPERTIES_MANAGE) then
        return U.Err("not_authorized", "You are not allowed to release properties.")
    end
    return U.Try(function() return releaseProperty(propertyId, actor) end)
end

local function sendState(ply)
    Shared.notifyList(ply)
    return true
end

Shared.Purchase = purchase
Shared.Quote = quote
Shared.Sell = sell
local function setDoorGroup(actor, group, requestId, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "properties.doorGroup")
        if existing then return existing end
        if group ~= "" and not DOOR_GROUPS[group] then throw("invalid_group", "Unknown door group.") end
        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then throw("no_character", "Select a character first.") end
        local isMayor = players.HasCapability(actor, "mayor.manage") == true
        local map, key, property
        if not isMayor then
            map, key, property = resolveOwnedTarget(actor, data)
        else
            local door, message = Shared.lookedDoor(actor)
            if not door then throw("no_door", message or "Look at a door.") end
            map, key = Shared.propertyKeyFor(door)
            if not map or not key then throw("no_door", "That door cannot be registered.") end
            property = Shared.propertyRow(map, key)
            if not property then throw("not_owned", "That door has no owner.") end
        end
        local keys = Shared.groupKeysFor(map, key)
        Shared.Storage.Transaction(function()
            for _, groupKey in ipairs(keys) do
                Shared.Storage.Query("UPDATE liferp_properties SET door_group = " .. Shared.Storage.Escape(group)
                    .. " WHERE map = " .. Shared.Storage.Escape(map) .. " AND entity_key = " .. Shared.Storage.Escape(groupKey))
            end
            Shared.storeRequest(requestId, "properties.doorGroup", actor, character.id, { group = group })
        end)
        Core.Notify(actor, group == "" and "Door group cleared." or string.format("Door group set to %s.", group), "success")
        return U.Ok({ group = group, doorCount = #keys })
    end)
end

local function forceUnlock(actor, tool, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    requestId = requestId or Shared.Storage.GenerateId("forceunlock")
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "properties.forceUnlock")
        if existing then return existing end
        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then throw("no_character", "Select a character first.") end
        if character.arrested then throw("arrested", "You cannot force doors while arrested.") end

        if tool == "ram" then
            if players.HasCapability(actor, "police.arrest") ~= true then throw("not_authorized", "Only police can ram doors.") end
        elseif tool == "lockpick" then
            local jobId = actorJobId(actor)
            if not (DOOR_GROUPS.criminals[jobId] or players.HasCapability(actor, "police.chief") == true) then
                throw("not_authorized", "Your job cannot pick locks.")
            end
        else
            throw("invalid_tool", "Unknown forcing tool.")
        end

        local door, message = Shared.lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map, key = Shared.propertyKeyFor(door)
        local property = map and key and Shared.propertyRow(map, key) or nil

        if property then
            local police = Core.Service("Police")
            if police and police.HasActiveWarrant then
                local warrant = police.HasActiveWarrant(actor, property.owner_character_id)
                if warrant and police.ServeWarrant then police.ServeWarrant(warrant.id) end
            end
            local keys = Shared.groupKeysFor(map, key)
            Shared.Storage.Transaction(function()
                for _, groupKey in ipairs(keys) do
                    Shared.Storage.Query("UPDATE liferp_properties SET locked = 0 WHERE map = "
                        .. Shared.Storage.Escape(map) .. " AND entity_key = " .. Shared.Storage.Escape(groupKey))
                end
                Shared.storeRequest(requestId, "properties.forceUnlock", actor, character.id, { tool = tool })
            end)
            for _, groupKey in ipairs(keys) do Shared.invalidateProperty(map, groupKey) end
            local ownerPly = players.GetPlayerByCharacterId(property.owner_character_id)
            if IsValid(ownerPly) and ownerPly ~= actor then
                Core.Notify(ownerPly, "Someone forced your door!", "warning")
            end
        else
            if LifeRP.Config.Get("properties.can_force_unowned_doors") == false then
                throw("force_disabled", "Unowned doors cannot be forced.")
            end
            pcall(function() door:Fire("Unlock") end)
        end

        Core.Notify(actor, "Door forced open.", "success")
        return U.Ok({ tool = tool, owned = property ~= nil })
    end)
end

Shared.SetDoorGroup = setDoorGroup
Shared.ForceUnlock = forceUnlock
Shared.ToggleLock = toggleLock
Shared.GrantAccess = grantAccess
Shared.RevokeAccess = revokeAccess
Shared.List = listProperties
Shared.GetDoorInfo = getDoorInfo
Shared.ReleaseProperty = releaseProperty
Shared.Release = release
Shared.SendState = sendState

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Doors.Api("Purchase", purchase)
Doors.Api("Quote", quote)
Doors.Api("Sell", sell)
Doors.Api("ToggleLock", toggleLock)
Doors.Api("SetDoorGroup", setDoorGroup)
Doors.Api("ForceUnlock", forceUnlock)
Doors.Api("GrantAccess", grantAccess)
Doors.Api("RevokeAccess", revokeAccess)
Doors.Api("List", listProperties)
Doors.Api("GetDoorInfo", getDoorInfo)
Doors.Api("Release", release)
Doors.Api("SendState", sendState)

Doors.Start(function()
    if LifeRP.Config.Get("properties.unlock_on_start") ~= false then
        local lockedRows = Shared.Storage.Query("SELECT map, entity_key FROM liferp_properties WHERE locked = 1")
        Shared.Storage.Query("UPDATE liferp_properties SET locked = 0 WHERE locked = 1")
        if lockedRows then
            for _, row in ipairs(lockedRows) do
                for _, groupKey in ipairs(Shared.groupKeysFor(row.map, row.entity_key)) do
                    Shared.invalidateProperty(row.map, groupKey)
                end
            end
        end
    end

    Doors.Command("buy", "Buy the door you are looking at.", function(ply)
        local result = purchase(ply, Shared.Storage.GenerateId("property"))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Doors.Command("door", "Lock or unlock the door you own.", function(ply)
        local result = toggleLock(ply, Shared.Storage.GenerateId("lock"))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Doors.Command("access", "Grant door access: /access <player>.", function(ply, args)
        local target, message = Shared.findPlayer(ply, table.concat(args or {}, " "))
        if not target then Core.Notify(ply, message or "Player not found.", "error") return end
        local result = grantAccess(ply, target, Shared.Storage.GenerateId("access"))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Doors.Command("revokeaccess", "Revoke door access: /revokeaccess <player>.", function(ply, args)
        local target, message = Shared.findPlayer(ply, table.concat(args or {}, " "))
        if not target then Core.Notify(ply, message or "Player not found.", "error") return end
        local result = revokeAccess(ply, target, Shared.Storage.GenerateId("revoke"))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Doors.Command("properties", "List the doors owned by this account.", function(ply)
        local result = listProperties(ply)
        if not result.ok then Core.Notify(ply, result.error.message, "error") return end
        if #result.data == 0 then Core.Notify(ply, "This account does not own any doors.", "info") return end
        Core.Notify(ply, string.format("This account owns %d door(s).", #result.data), "info")
        for _, property in ipairs(result.data) do
            Core.Notify(ply, string.format("  %s / %s | %s | %d access", property.map, property.entityKey,
                property.locked and "locked" or "unlocked", property.accessCount), "info")
        end
    end)

    Doors.Command("doorinfo", "Show the stable key of the door you are looking at.", function(ply)
        local result = getDoorInfo(ply)
        if not result.ok then Core.Notify(ply, result.error.message, "error") return end
        local data = result.data
        Core.Notify(ply, string.format("Door %s | price %d | owned %s", data.entityKey, data.price, tostring(data.owned)), "info")
    end)

    Doors.Action("properties.setDoorGroup", function(ply, data)
        return setDoorGroup(ply, data and data.group or "", data and data.requestId, data)
    end, { rate = { max = 6, window = 10 } })

    Doors.Action("properties.list", function(ply)
        return listProperties(ply)
    end, { rate = { max = 12, window = 10 } })

    Doors.Action("properties.door", function(ply)
        return getDoorInfo(ply)
    end, { rate = { max = 6, window = 10 } })

    Doors.Action("properties.buy", function(ply, data)
        return purchase(ply, data.requestId)
    end, { rate = { max = 3, window = 10 } })

    Doors.Action("properties.toggleLock", function(ply, data)
        return toggleLock(ply, data.requestId, data)
    end, { rate = { max = 6, window = 10 } })

    Doors.Action("properties.quote", function(ply)
        return quote(ply)
    end, { rate = { max = 10, window = 10 } })

    Doors.Action("properties.sell", function(ply, data)
        return sell(ply, data.requestId, data)
    end, { rate = { max = 3, window = 10 } })

    Doors.Action("properties.sellAll", function(ply, data)
        return sellAll(ply, data and data.requestId)
    end, { rate = { max = 3, window = 10 } })

    local function onlineBySteam(steamid)
        for _, candidate in ipairs(player.GetAll()) do
            if IsValid(candidate) and Shared.steamidOf(candidate) == steamid then return candidate end
        end
        return nil
    end

    Doors.Action("properties.grantAccess", function(ply, data)
        local target = onlineBySteam(tostring(data and data.targetSteam or ""))
        return grantAccess(ply, target, data and data.requestId, data)
    end, { rate = { max = 6, window = 10 } })

    Doors.Action("properties.revokeAccess", function(ply, data)
        local target = onlineBySteam(tostring(data and data.targetSteam or ""))
        return revokeAccess(ply, target, data and data.requestId, data)
    end, { rate = { max = 6, window = 10 } })

    Doors.Action("admin.releaseProperty", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.PROPERTIES_MANAGE, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to release properties.")) return end
                local ok, result, captured = Core.Diagnostics.Capture(releaseProperty, data.propertyId, ply)
                if not ok then
                    if U.IsThrown(captured.error) then
                        result = U.FromThrown(captured.error)
                    else
                        Core.Diagnostics.ReportCaptured("Properties", "release_internal_error", captured,
                            "property release for " .. tostring(data.propertyId) .. " raised: "
                                .. Core.Diagnostics.ErrorText(captured.error), {
                                propertyId = data.propertyId,
                                expected = "releaseProperty completes the release transaction",
                                found = Core.Diagnostics.ErrorText(captured.error),
                                error = captured.error,
                            })
                        result = U.Err("internal_error", "The property release failed on the server.")
                    end
                end
                done(result)
            end)
        end
    end, { rate = { max = 3, window = 10 } })
end)
