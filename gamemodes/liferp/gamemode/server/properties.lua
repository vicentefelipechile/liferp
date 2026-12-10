-- =========================================================================================================
-- LifeRP / server/properties.lua
-- Persistent door ownership, locks and account-based access lists.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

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

local PROPERTIES = {}
local SERVICE = {}
local Storage
local doorClasses = {
    ["prop_door_rotating"] = true,
    ["func_door"] = true,
    ["func_door_rotating"] = true,
}
local propertyCache = {}
local lastUseNotice = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function now()
    return os.time()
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
    local decoded = Storage.JsonDecode(value, {})
    if type(decoded) ~= "table" then return {} end
    local list = {}
    for _, steamid in ipairs(decoded) do
        if type(steamid) == "string" then list[#list + 1] = steamid end
    end
    return list
end

local function propertyRow(map, key)
    return Storage.Row("SELECT * FROM liferp_properties WHERE map = " .. Storage.Escape(map)
        .. " AND entity_key = " .. Storage.Escape(key))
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

local function accessAllowed(row, ply)
    if not IsValid(ply) then return false end
    local steamid = steamidOf(ply)
    if not steamid then return false end
    if row.owner_steamid == steamid then return true end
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
    return tonumber(Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_properties WHERE owner_steamid = "
        .. Storage.Escape(steamid))) or 0
end

local function requestResult(requestId, kind)
    local row = Storage.Row("SELECT kind, result FROM liferp_requests WHERE id = " .. Storage.Escape(requestId))
    if not row then return nil end
    if row.kind ~= kind then
        return U.Err("request_conflict", "That request id was already used for another operation.")
    end
    return U.Ok(Storage.JsonDecode(row.result, {}))
end

local function storeRequest(requestId, kind, actor, characterId, result)
    Storage.Query(string.format(
        "INSERT INTO liferp_requests(id, kind, actor, character_id, result, created_at) VALUES(%s, %s, %s, %s, %s, %d)",
        Storage.Escape(requestId), Storage.Escape(kind), Storage.Escape(actorLabel(actor)),
        Storage.Escape(characterId), Storage.Escape(Storage.JsonEncode(result)), now()
    ))
end

local function notifyList(ply)
    if not IsValid(ply) then return end
    local list = PROPERTIES.List(ply)
    if list.ok then Core.Push(ply, "properties.state", list.data) end
end

-- =========================================================================================================
-- Public API
-- =========================================================================================================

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
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map, key = propertyKeyFor(door)
        if not map or not key then throw("no_door", "That door cannot be registered.") end
        if propertyRow(map, key) then throw("already_owned", "That door already has an owner.") end

        local steamid = steamidOf(actor)
        local maxProperties = LifeRP.Config.Get("properties.max_per_account") or 0
        if maxProperties > 0 and propertyCount(steamid) >= maxProperties then
            throw("property_limit", "This account owns the maximum number of properties.")
        end

        local price = priceFor(map, key)
        local economy = Core.Service("Economy")
        if not economy or not economy.Debit then throw("module_unavailable", "Economy is unavailable.") end

        local propertyId, balance
        Storage.Transaction(function()
            Storage.Query(string.format(
                "INSERT INTO liferp_properties(map, entity_key, owner_steamid, owner_character_id, price, access, locked, purchased_at) "
                    .. "VALUES(%s, %s, %s, %s, %d, %s, 1, %d)",
                Storage.Escape(map), Storage.Escape(key), Storage.Escape(steamid), Storage.Escape(character.id),
                price, Storage.Escape("[]"), now()
            ))
            propertyId = tonumber(Storage.Scalar("SELECT last_insert_rowid() AS id"))
            balance = economy.Debit(character.id, price, "Property:" .. key, requestId, actor)
            storeRequest(requestId, kind, actor, character.id, {
                id = propertyId, map = map, entityKey = key, price = price, balance = balance,
            })
        end)

        invalidateProperty(map, key)
        notifyList(actor)
        Core.Notify(actor, string.format("You bought the door for %s%d.", LifeRP.Config.Get("economy.currency") or "$", price), "success")
        return U.Ok({ id = propertyId, map = map, entityKey = key, price = price, balance = balance })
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

        local locked = tonumber(property.locked) == 1 and 0 or 1
        Storage.Transaction(function()
            Storage.Query("UPDATE liferp_properties SET locked = " .. locked
                .. " WHERE id = " .. tonumber(property.id))
            storeRequest(requestId, kind, actor, character.id, { locked = locked == 1 })
        end)
        invalidateProperty(map, key)
        notifyList(actor)
        Core.Notify(actor, locked == 1 and "The door is locked." or "The door is unlocked.", "info")
        return U.Ok({ locked = locked == 1 })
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
        local access = decodeAccess(property.access)
        for _, value in ipairs(access) do
            if value == targetSteamID then throw("already_allowed", "That account already has access.") end
        end
        local maxAccess = LifeRP.Config.Get("properties.max_access") or 10
        if maxAccess > 0 and #access >= maxAccess then throw("access_limit", "This door has the maximum number of access entries.") end
        access[#access + 1] = targetSteamID

        Storage.Transaction(function()
            Storage.Query("UPDATE liferp_properties SET access = " .. Storage.Escape(Storage.JsonEncode(access))
                .. " WHERE id = " .. tonumber(property.id))
            storeRequest(requestId, kind, actor, character.id, { target = targetSteamID })
        end)
        invalidateProperty(map, key)
        notifyList(actor)
        Core.Notify(actor, "Access granted to " .. targetPly:Nick() .. ".", "success")
        Core.Notify(targetPly, "You received access to a door.", "info")
        return U.Ok({ target = targetSteamID })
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
        local access = decodeAccess(property.access)
        local kept, removed = {}, false
        for _, value in ipairs(access) do
            if value == targetSteamID then removed = true else kept[#kept + 1] = value end
        end
        if not removed then throw("not_allowed", "That account does not have access.") end

        Storage.Transaction(function()
            Storage.Query("UPDATE liferp_properties SET access = " .. Storage.Escape(Storage.JsonEncode(kept))
                .. " WHERE id = " .. tonumber(property.id))
            storeRequest(requestId, kind, actor, character.id, { target = targetSteamID })
        end)
        invalidateProperty(map, key)
        notifyList(actor)
        Core.Notify(actor, "Access revoked from " .. targetPly:Nick() .. ".", "info")
        return U.Ok({ target = targetSteamID })
    end)
end

function PROPERTIES.List(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local steamid = steamidOf(actor)
    if not steamid then return U.Err("invalid_actor", "Invalid Steam account.") end
    local rows = Storage.Query("SELECT * FROM liferp_properties WHERE owner_steamid = " .. Storage.Escape(steamid)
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
    local row = Storage.Row("SELECT * FROM liferp_properties WHERE id = " .. propertyId)
    if not row then throw("property_not_found", "The property does not exist.") end
    Storage.Transaction(function()
        Storage.Query("DELETE FROM liferp_properties WHERE id = " .. propertyId)
    end)
    invalidateProperty(row.map, row.entity_key)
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
SERVICE.IsDoor = function(ent) return isDoor(ent) end
SERVICE.GetDoorInfo = function(actor) return PROPERTIES.GetDoorInfo(actor) end
SERVICE.SendState = function(ply) return notifyList(ply) end

-- =========================================================================================================
-- Module
-- =========================================================================================================

LifeRP.Core.Module("Properties", {
    version = "0.1.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Storage", "Config", "Players", "Economy" },
    api = {
        "Purchase", "ToggleLock", "GrantAccess", "RevokeAccess", "List",
        "GetDoorInfo", "Release", "SendState",
    },
    rawApi = { "SendState" },
    reload = "server/properties.lua",
    description = "Persistent door ownership, locks and access lists.",

    init = function(ctx)
        Storage = ctx.Service("Storage")
        for _, name in ipairs({
            "Purchase", "ToggleLock", "GrantAccess", "RevokeAccess", "List",
            "GetDoorInfo", "Release", "SendState",
        }) do
            ctx.Api[name] = PROPERTIES[name]
        end
        ctx.SetService(SERVICE)
    end,

    start = function(ctx)
        ctx.Hook("OnEntityCreated", function(ent)
            if not isDoor(ent) then return end
            timer.Simple(0, function()
                if IsValid(ent) then ensureDoor(ent) end
            end)
        end)

        local function scanDoors()
            for class in pairs(doorClasses) do
                for _, ent in ipairs(ents.FindByClass(class)) do ensureDoor(ent) end
            end
        end

        ctx.Hook("InitPostEntity", function()
            timer.Simple(1, scanDoors)
        end)
        timer.Simple(1, scanDoors)

        ctx.Hook("PlayerUse", function(ply, ent)
            if not isDoor(ent) then return end
            if not LifeRP.Config.Get("properties.enabled") then return end
            local property = propertyForEntity(ent)
            if not property then return end
            if tonumber(property.locked) ~= 1 then return end
            if accessAllowed(property, ply) then return end
            if A.Can(ply, Enums.Privilege.PROPERTIES_MANAGE) then return end

            local current = CurTime()
            if current - (lastUseNotice[ply] or 0) > 2 then
                lastUseNotice[ply] = current
                Core.Notify(ply, "That door is locked.", "warning")
            end
            return false
        end)

        ctx.Command("buy", "Buy the door you are looking at.", function(ply)
            local result = PROPERTIES.Purchase(ply, Storage.GenerateId("property"))
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Command("door", "Lock or unlock the door you own.", function(ply)
            local result = PROPERTIES.ToggleLock(ply, Storage.GenerateId("lock"))
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Command("access", "Grant door access: /access <player>.", function(ply, args)
            local target, message = findPlayer(ply, table.concat(args or {}, " "))
            if not target then Core.Notify(ply, message or "Player not found.", "error") return end
            local result = PROPERTIES.GrantAccess(ply, target, Storage.GenerateId("access"))
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Command("revokeaccess", "Revoke door access: /revokeaccess <player>.", function(ply, args)
            local target, message = findPlayer(ply, table.concat(args or {}, " "))
            if not target then Core.Notify(ply, message or "Player not found.", "error") return end
            local result = PROPERTIES.RevokeAccess(ply, target, Storage.GenerateId("revoke"))
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Command("properties", "List the doors owned by this account.", function(ply)
            local result = PROPERTIES.List(ply)
            if not result.ok then Core.Notify(ply, result.error.message, "error") return end
            if #result.data == 0 then Core.Notify(ply, "This account does not own any doors.", "info") return end
            Core.Notify(ply, string.format("This account owns %d door(s).", #result.data), "info")
            for _, property in ipairs(result.data) do
                Core.Notify(ply, string.format("  %s / %s | %s | %d access", property.map, property.entityKey,
                    property.locked and "locked" or "unlocked", property.accessCount), "info")
            end
        end)

        ctx.Command("doorinfo", "Show the stable key of the door you are looking at.", function(ply)
            local result = PROPERTIES.GetDoorInfo(ply)
            if not result.ok then Core.Notify(ply, result.error.message, "error") return end
            local data = result.data
            Core.Notify(ply, string.format("Door %s | price %d | owned %s", data.entityKey, data.price, tostring(data.owned)), "info")
        end)

        ctx.Action("properties.list", function(ply)
            return PROPERTIES.List(ply)
        end, { rate = { max = 4, window = 10 } })

        ctx.Action("properties.door", function(ply)
            return PROPERTIES.GetDoorInfo(ply)
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("properties.buy", function(ply, data)
            return PROPERTIES.Purchase(ply, data.requestId)
        end, { rate = { max = 3, window = 10 } })

        ctx.Action("properties.toggleLock", function(ply, data)
            return PROPERTIES.ToggleLock(ply, data.requestId)
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("admin.releaseProperty", function(ply, data)
            return function(done)
                A.Check(ply, Enums.Privilege.PROPERTIES_MANAGE, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to release properties.")) return end
                    local ok, result = pcall(SERVICE.ReleaseProperty, data.propertyId, ply)
                    if not ok then
                        result = U.IsThrown(result) and U.FromThrown(result) or U.Err("internal_error", tostring(result))
                    end
                    done(result)
                end)
            end
        end, { rate = { max = 3, window = 10 } })
    end,

    health = function()
        return {
            doors = U.Count(ents.FindByClass("prop_door_rotating"))
                + U.Count(ents.FindByClass("func_door"))
                + U.Count(ents.FindByClass("func_door_rotating")),
        }
    end,
})
