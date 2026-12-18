-- =========================================================================================================
-- LifeRP / server/properties/api.lua
-- Public API of the Properties module: door ownership, locks and access lists.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin
local Internal = LifeRP.Modules.Folder("properties")
local PROPERTIES = LifeRP.Modules.Table("properties", "PROPERTIES")
local SERVICE = LifeRP.Modules.Table("properties", "SERVICE")

local doorClasses = {
    ["prop_door_rotating"] = true,
    ["func_door"] = true,
    ["func_door_rotating"] = true,
}
local propertyCache = {}
local lastUseNotice = {}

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
    return IsValid(ent) and doorClasses[ent:GetClass()] == true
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
    local decoded = Internal.Internal.Storage.JsonDecode(value, {})
    if type(decoded) ~= "table" then return {} end
    local list = {}
    for _, steamid in ipairs(decoded) do
        if type(steamid) == "string" then list[#list + 1] = steamid end
    end
    return list
end

local function propertyRow(map, key)
    return Internal.Internal.Storage.Row("SELECT * FROM liferp_properties WHERE map = " .. Internal.Internal.Storage.Escape(map)
        .. " AND entity_key = " .. Internal.Internal.Storage.Escape(key))
end

local function propertyKeyFor(ent)
    local key = ensureDoor(ent)
    if not key then return nil end
    return game.GetMap(), key
end

local function getProperty(map, key)
    local cached = propertyCache[cacheKey(map, key)]
    if cached ~= nil then return cached ~= false and cached or nil end
    local row = propertyRow(map, key)
    if not row then
        propertyCache[cacheKey(map, key)] = false
        return nil
    end
    propertyCache[cacheKey(map, key)] = row
    return row
end

local function invalidateProperty(map, key)
    propertyCache[cacheKey(map, key)] = nil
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
    return tonumber(Internal.Internal.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_properties WHERE owner_steamid = "
        .. Internal.Internal.Storage.Escape(steamid))) or 0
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

local function groupKeysFor(map, key)
    if Internal.doorGroupKeys then
        local keys = Internal.doorGroupKeys(map, key)
        if type(keys) == "table" and #keys > 0 then return keys end
    end
    return { key }
end

local function groupRows(map, keys)
    local rows = {}
    for _, key in ipairs(keys) do
        local row = propertyRow(map, key)
        if row then rows[#rows + 1] = row end
    end
    return rows
end

local function requestResult(requestId, kind)
    local row = Internal.Internal.Storage.Row("SELECT kind, result FROM liferp_requests WHERE id = " .. Internal.Internal.Storage.Escape(requestId))
    if not row then return nil end
    if row.kind ~= kind then
        return U.Err("request_conflict", "That request id was already used for another operation.")
    end
    return U.Ok(Internal.Internal.Storage.JsonDecode(row.result, {}))
end

local function storeRequest(requestId, kind, actor, characterId, result)
    Internal.Internal.Storage.Query(string.format(
        "INSERT INTO liferp_requests(id, kind, actor, character_id, result, created_at) VALUES(%s, %s, %s, %s, %s, %d)",
        Internal.Internal.Storage.Escape(requestId), Internal.Internal.Storage.Escape(kind), Internal.Internal.Storage.Escape(actorLabel(actor)),
        Internal.Internal.Storage.Escape(characterId), Internal.Internal.Storage.Escape(Internal.Internal.Storage.JsonEncode(result)), now()
    ))
end

local function notifyList(ply)
    if not IsValid(ply) then return end
    local list = PROPERTIES.List(ply)
    if list.ok then Core.Push(ply, "properties.state", list.data) end
end

function PROPERTIES.Purchase(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.buy"
        local existing = requestResult(requestId, kind)
        if existing then return existing end
        if not LifeRP.Config.Get("properties.enabled") then throw("properties_disabled", "Door purchases are disabled.") end

        local players = Core.Service("Players")
        local character = players and players.GetCharacter(actor)
        if not character then throw("no_character", "Select a character first.") end
        if not actor:Alive() then throw("dead", "Wait until you respawn before buying property.") end
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map, key = propertyKeyFor(door)
        if not map or not key then throw("no_door", "That door cannot be registered.") end

        local steamid = steamidOf(actor)
        local keys = groupKeysFor(map, key)
        local price = priceFor(map, key)
        local economy = Core.Service("Economy")
        if not economy or not economy.Debit then throw("module_unavailable", "Economy is unavailable.") end

        local propertyId, balance, resale
        Internal.Storage.Transaction(function()
            for _, groupKey in ipairs(keys) do
                if propertyRow(map, groupKey) then throw("already_owned", "That door already has an owner.") end
            end
            local maxProperties = LifeRP.Config.Get("properties.max_per_account") or 0
            if maxProperties > 0 and propertyCount(steamid) + #keys > maxProperties then
                throw("property_limit", "This account would exceed the maximum number of properties.")
            end
            local firstId
            for _, groupKey in ipairs(keys) do
                Internal.Storage.Query(string.format(
                    "INSERT INTO liferp_properties(map, entity_key, owner_steamid, owner_character_id, price, access, locked, purchased_at) "
                        .. "VALUES(%s, %s, %s, %s, %d, %s, 1, %d)",
                    Internal.Storage.Escape(map), Internal.Storage.Escape(groupKey), Internal.Storage.Escape(steamid), Internal.Storage.Escape(character.id),
                    price, Internal.Storage.Escape("[]"), now()
                ))
                local inserted = tonumber(Internal.Storage.Scalar("SELECT last_insert_rowid() AS id"))
                if not firstId then firstId = inserted end
            end
            propertyId = firstId
            balance = economy.Debit(character.id, price, "Property:" .. key, requestId, actor)
            resale = resaleValue(price)
            local recipient = { steamid = steamid, characterId = character.id, name = character.name }
            storeRequest(requestId, kind, actor, character.id, {
                id = propertyId, map = map, entityKey = key, entityKeys = keys, doorCount = #keys,
                price = price, resaleValue = resale, balance = balance, recipient = recipient,
            })
        end)

        for _, groupKey in ipairs(keys) do invalidateProperty(map, groupKey) end
        notifyList(actor)
        Core.Notify(actor, string.format("You bought %d door(s) for %s%d.", #keys,
            LifeRP.Config.Get("economy.currency") or "$", price), "success")
        return U.Ok({
            id = propertyId, map = map, entityKey = key, entityKeys = keys, doorCount = #keys,
            price = price, resaleValue = resale, balance = balance,
            recipient = { steamid = steamid, characterId = character.id, name = character.name },
        })
    end)
end

function PROPERTIES.Quote(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter(actor)
    local steamid = steamidOf(actor)
    local door, message = lookedDoor(actor)
    if not door then return U.Err("no_door", message or "Look at a door.") end
    local map, key = propertyKeyFor(door)
    if not map or not key then return U.Err("no_door", "That door cannot be registered.") end
    local keys = groupKeysFor(map, key)
    local rows = groupRows(map, keys)
    local property = rows[1]
    local price = property and tonumber(property.price) or priceFor(map, key)
    local percent = resalePercent()
    local resale = resaleValue(price)
    return U.Ok({
        map = map, entityKey = key, entityKeys = keys, doorCount = #keys,
        price = price, resaleValue = resale, resalePercent = percent,
        rentalPrice = rentalPrice(), rentalDuration = rentalDuration(),
        rental = rentalForKeys and Internal.rentalForKeys(map, keys) or nil,
        storageCount = 0,
        owned = property ~= nil,
        owner = property and (property.owner_steamid == steamid and "self" or "other") or nil,
        locked = property and tonumber(property.locked) == 1 or nil,
        accessCount = property and #decodeAccess(property.access) or 0,
        enabled = LifeRP.Config.Get("properties.enabled") == true,
        recipient = {
            steamid = steamid,
            characterId = character and character.id or nil,
            name = character and character.name or nil,
        },
    })
end

function PROPERTIES.Sell(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.sell"
        local existing = requestResult(requestId, kind)
        if existing then return existing end
        if not LifeRP.Config.Get("properties.enabled") then throw("properties_disabled", "Property sales are disabled.") end
        local players = Core.Service("Players")
        local character = players and players.GetCharacter(actor)
        if not character then throw("no_character", "Select a character first.") end
        if not actor:Alive() then throw("dead", "Wait until you respawn before selling property.") end
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map, key = propertyKeyFor(door)
        if not map or not key then throw("no_door", "That door cannot be registered.") end
        local keys = groupKeysFor(map, key)
        local rows = groupRows(map, keys)
        if #rows == 0 then throw("not_owned", "That door has no owner.") end
        local steamid = steamidOf(actor)
        for _, row in ipairs(rows) do
            if row.owner_steamid ~= steamid then throw("not_owner", "You do not own that property.") end
        end
        local price = tonumber(rows[1].price) or priceFor(map, key)
        local payout = resaleValue(price)
        local economy = Core.Service("Economy")
        if not economy or not economy.Credit then throw("module_unavailable", "Economy is unavailable.") end
        local balance, recipient, storageResults
        Internal.Storage.Transaction(function()
            for _, groupKey in ipairs(keys) do
                Internal.Storage.Query("DELETE FROM liferp_properties WHERE map = " .. Internal.Storage.Escape(map)
                    .. " AND entity_key = " .. Internal.Storage.Escape(groupKey))
            end
            storageResults = releaseStorageForKeys and Internal.releaseStorageForKeys(map, keys, "property_sold") or {}
            if removeRentalForKeys then Internal.removeRentalForKeys(map, keys) end
            balance = economy.Credit(character.id, payout, "Property resale:" .. key, requestId, actor)
            recipient = { steamid = steamid, characterId = character.id, name = character.name }
            storeRequest(requestId, kind, actor, character.id, {
                map = map, entityKey = key, entityKeys = keys, doorCount = #keys,
                price = price, resaleValue = payout, resalePercent = resalePercent(),
                balance = balance, recipient = recipient,
            })
        end)
        for _, groupKey in ipairs(keys) do invalidateProperty(map, groupKey) end
        if storageResults then
            local inventory = Core.Service("Inventory")
            for _, result in ipairs(storageResults) do
                if result.returned and inventory and inventory.NotifyInventory then
                    pcall(inventory.NotifyInventory, result.characterId)
                end
            end
        end
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "properties.sell", key, {
                map = map, keys = keys, price = price, resaleValue = payout, recipientCharacter = character.id,
            })
        end
        notifyList(actor)
        Core.Notify(actor, string.format("You sold the property for %s%d.",
            LifeRP.Config.Get("economy.currency") or "$", payout), "success")
        return U.Ok({
            map = map, entityKey = key, entityKeys = keys, doorCount = #keys,
            price = price, resaleValue = payout, resalePercent = resalePercent(),
            balance = balance, recipient = recipient,
        })
    end)
end

function PROPERTIES.ToggleLock(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.lock"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        local players = Core.Service("Players")
        local character = players and players.GetCharacter(actor)
        if not character then throw("no_character", "Select a character first.") end
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map, key = propertyKeyFor(door)
        local property = map and propertyRow(map, key)
        if not property then throw("not_owned", "That door has no owner.") end
        if property.owner_steamid ~= steamidOf(actor) then throw("not_owner", "You do not own that door.") end
        local keys = groupKeysFor(map, key)

        local locked = tonumber(property.locked) == 1 and 0 or 1
        Internal.Storage.Transaction(function()
            for _, groupKey in ipairs(keys) do
                Internal.Storage.Query("UPDATE liferp_properties SET locked = " .. locked
                    .. " WHERE map = " .. Internal.Storage.Escape(map) .. " AND entity_key = " .. Internal.Storage.Escape(groupKey))
            end
            storeRequest(requestId, kind, actor, character.id, { locked = locked == 1 })
        end)
        for _, groupKey in ipairs(keys) do invalidateProperty(map, groupKey) end
        notifyList(actor)
        Core.Notify(actor, locked == 1 and "The door is locked." or "The door is unlocked.", "info")
        return U.Ok({ locked = locked == 1, doorCount = #keys })
    end)
end

function PROPERTIES.GrantAccess(actor, targetPly, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not IsValid(targetPly) then return U.Err("invalid_target", "Invalid target.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.access"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        local players = Core.Service("Players")
        local character = players and players.GetCharacter(actor)
        if not character then throw("no_character", "Select a character first.") end
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map, key = propertyKeyFor(door)
        local property = map and propertyRow(map, key)
        if not property then throw("not_owned", "That door has no owner.") end
        if property.owner_steamid ~= steamidOf(actor) then throw("not_owner", "You do not own that door.") end

        local targetSteamID = steamidOf(targetPly)
        if not targetSteamID then throw("invalid_target", "The target has no valid Steam account.") end
        if targetSteamID == property.owner_steamid then throw("already_owner", "The owner already has access.") end
        local primaryAccess = decodeAccess(property.access)
        for _, value in ipairs(primaryAccess) do
            if value == targetSteamID then throw("already_allowed", "That account already has access.") end
        end
        local keys = groupKeysFor(map, key)
        local rows = groupRows(map, keys)
        local maxAccess = LifeRP.Config.Get("properties.max_access") or 10
        for _, row in ipairs(rows) do
            local access = decodeAccess(row.access)
            if (#access + 1) > maxAccess and maxAccess > 0 then
                throw("access_limit", "This door has the maximum number of access entries.")
            end
        end

        Internal.Storage.Transaction(function()
            for _, row in ipairs(rows) do
                local access = decodeAccess(row.access)
                local present = false
                for _, value in ipairs(access) do if value == targetSteamID then present = true break end end
                if not present then access[#access + 1] = targetSteamID end
                Internal.Storage.Query("UPDATE liferp_properties SET access = " .. Internal.Storage.Escape(Internal.Storage.JsonEncode(access))
                    .. " WHERE id = " .. tonumber(row.id))
            end
            storeRequest(requestId, kind, actor, character.id, { target = targetSteamID, doorCount = #rows })
        end)
        for _, groupKey in ipairs(keys) do invalidateProperty(map, groupKey) end
        notifyList(actor)
        Core.Notify(actor, "Access granted to " .. targetPly:Nick() .. ".", "success")
        Core.Notify(targetPly, "You received access to a door.", "info")
        return U.Ok({ target = targetSteamID, doorCount = #rows })
    end)
end

function PROPERTIES.RevokeAccess(actor, targetPly, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not IsValid(targetPly) then return U.Err("invalid_target", "Invalid target.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "properties.revoke"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        local players = Core.Service("Players")
        local character = players and players.GetCharacter(actor)
        if not character then throw("no_character", "Select a character first.") end
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map, key = propertyKeyFor(door)
        local property = map and propertyRow(map, key)
        if not property then throw("not_owned", "That door has no owner.") end
        if property.owner_steamid ~= steamidOf(actor) then throw("not_owner", "You do not own that door.") end

        local targetSteamID = steamidOf(targetPly)
        local keys = groupKeysFor(map, key)
        local rows = groupRows(map, keys)
        local removed, touched = false, {}
        for _, row in ipairs(rows) do
            local access = decodeAccess(row.access)
            local kept = {}
            for _, value in ipairs(access) do
                if value == targetSteamID then removed = true else kept[#kept + 1] = value end
            end
            touched[#touched + 1] = { row = row, access = kept }
        end
        if not removed then throw("not_allowed", "That account does not have access.") end

        Internal.Storage.Transaction(function()
            for _, entry in ipairs(touched) do
                Internal.Storage.Query("UPDATE liferp_properties SET access = " .. Internal.Storage.Escape(Internal.Storage.JsonEncode(entry.access))
                    .. " WHERE id = " .. tonumber(entry.row.id))
            end
            storeRequest(requestId, kind, actor, character.id, { target = targetSteamID, doorCount = #rows })
        end)
        for _, groupKey in ipairs(keys) do invalidateProperty(map, groupKey) end
        notifyList(actor)
        Core.Notify(actor, "Access revoked from " .. targetPly:Nick() .. ".", "info")
        return U.Ok({ target = targetSteamID, doorCount = #rows })
    end)
end

function PROPERTIES.List(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local steamid = steamidOf(actor)
    if not steamid then return U.Err("invalid_actor", "Invalid Steam account.") end
    local rows = Internal.Storage.Query("SELECT * FROM liferp_properties WHERE owner_steamid = " .. Internal.Storage.Escape(steamid)
        .. " ORDER BY id ASC")
    local result = {}
    for _, row in ipairs(rows) do
        result[#result + 1] = {
            id = tonumber(row.id),
            map = row.map,
            entityKey = row.entity_key,
            price = tonumber(row.price),
            locked = tonumber(row.locked) == 1,
            accessCount = #decodeAccess(row.access),
            purchasedAt = tonumber(row.purchased_at),
        }
    end
    return U.Ok(result)
end

function PROPERTIES.GetDoorInfo(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local door, message = lookedDoor(actor)
    if not door then return U.Err("no_door", message or "Look at a door.") end
    local map, key = propertyKeyFor(door)
    if not map then return U.Err("no_door", "That door cannot be registered.") end
    local property = propertyRow(map, key)
    local steamid = steamidOf(actor)
    return U.Ok({
        map = map,
        entityKey = key,
        price = priceFor(map, key),
        owned = property ~= nil,
        owner = property and (property.owner_steamid == steamid and "self" or "other") or nil,
        locked = property and tonumber(property.locked) == 1 or nil,
        accessCount = property and #decodeAccess(property.access) or 0,
        enabled = LifeRP.Config.Get("properties.enabled") == true,
    })
end

function PROPERTIES.Release(actor, propertyId)
    if not A.Can(actor, Enums.Privilege.PROPERTIES_MANAGE) then
        return U.Err("not_authorized", "You are not allowed to release properties.")
    end
    return U.Try(function() return SERVICE.ReleaseProperty(propertyId, actor) end)
end

SERVICE.ReleaseProperty = function(propertyId, actor)
    propertyId = U.ToInt(propertyId, 1, 1000000000)
    if not propertyId then throw("invalid_property", "Invalid property.") end
    local row = Internal.Storage.Row("SELECT * FROM liferp_properties WHERE id = " .. propertyId)
    if not row then throw("property_not_found", "The property does not exist.") end
    local keys = groupKeysFor(row.map, row.entity_key)
    local storageResults
    Internal.Storage.Transaction(function()
        Internal.Storage.Query("DELETE FROM liferp_properties WHERE map = " .. Internal.Storage.Escape(row.map)
            .. " AND entity_key = " .. Internal.Storage.Escape(row.entity_key))
        storageResults = releaseStorageForKeys and Internal.releaseStorageForKeys(row.map, keys, "property_released") or {}
        if removeRentalForKeys then Internal.removeRentalForKeys(row.map, keys) end
    end)
    for _, groupKey in ipairs(keys) do invalidateProperty(row.map, groupKey) end
    local inventory = Core.Service("Inventory")
    for _, result in ipairs(storageResults or {}) do
        if result.returned and inventory and inventory.NotifyInventory then
            pcall(inventory.NotifyInventory, result.characterId)
        end
    end
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "properties.release", tostring(propertyId), { map = row.map, key = row.entity_key })
    end
    return U.Ok({ id = propertyId })
end

function PROPERTIES.SendState(ply)
    notifyList(ply)
    return true
end

-- =========================================================================================================
-- Service
-- =========================================================================================================

SERVICE.GetPropertyForEntity = function(ent) return propertyForEntity(ent) end
SERVICE.AccessAllowed = function(ply, row) return accessAllowed(row, ply) end
SERVICE.IsDoor = function(ent) return isDoor(ent) end
SERVICE.GetDoorInfo = function(actor) return PROPERTIES.GetDoorInfo(actor) end
SERVICE.SendState = function(ply) return notifyList(ply) end

LifeRP.Modules.Define("properties", {
    now = now,
    throw = throw,
    actorLabel = actorLabel,
    steamidOf = steamidOf,
    isDoor = isDoor,
    entityKey = entityKey,
    ensureDoor = ensureDoor,
    decodeAccess = decodeAccess,
    propertyRow = propertyRow,
    propertyKeyFor = propertyKeyFor,
    invalidateProperty = invalidateProperty,
    propertyForEntity = propertyForEntity,
    accessAllowed = accessAllowed,
    findPlayer = findPlayer,
    lookedDoor = lookedDoor,
    priceFor = priceFor,
    propertyCount = propertyCount,
    rentalPrice = rentalPrice,
    rentalDuration = rentalDuration,
    groupKeysFor = groupKeysFor,
    requestResult = requestResult,
    storeRequest = storeRequest,
    notifyList = notifyList,
    lastUseNotice = lastUseNotice,
    doorClasses = doorClasses,
})

