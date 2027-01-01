-- =========================================================================================================
-- LifeRP / server/doors.lua
-- Door ownership and management: buy, sell, lock, co-owners, title and forced unlock.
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

local Doors = LifeRP.Core.Extend("doors")
local Shared = Doors.Shared

Doors.Requires("Storage", "Config", "Players", "Economy")

local DOOR_CLASSES = {
    ["prop_door_rotating"] = true,
    ["func_door"] = true,
    ["func_door_rotating"] = true,
}

local CRIMINAL_JOBS = {
    criminal = true,
    hitman = true,
    gun_dealer = true,
}

local USE_RANGE = 250
local NOTICE_INTERVAL = 2
local MAX_TITLE_LENGTH = 48

Shared.lastUseNotice = Shared.lastUseNotice or {}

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
    if ent.LifeRPDoorKey then return ent.LifeRPDoorKey end
    local key = entityKey(ent)
    if key then ent.LifeRPDoorKey = key end
    return key
end

local function doorRow(map, key)
    return Shared.Storage.Row("SELECT * FROM liferp_doors WHERE map = " .. Shared.Storage.Escape(map)
        .. " AND entity_key = " .. Shared.Storage.Escape(key))
end

local function doorForEntity(ent)
    local key = ensureDoor(ent)
    if not key then return nil end
    return doorRow(game.GetMap(), key)
end

local function ownerDisplayName(row)
    local players = Core.Service("Players")
    local character = players.GetCharacterById(row.owner_character_id)
    if character then return character.name end
    return tostring(row.owner_steamid)
end

local function decodeAccess(value)
    local decoded = Shared.Storage.JsonDecode(value, {})
    local list = {}
    for _, entry in ipairs(decoded) do
        if type(entry) == "table" and type(entry.steamid) == "string" and entry.steamid ~= "" then
            list[#list + 1] = { steamid = entry.steamid, name = tostring(entry.name or entry.steamid) }
        end
    end
    return list
end

local function hasAccess(row, ply)
    local steamid = steamidOf(ply)
    if not steamid then return false end
    if row.owner_steamid == steamid then return true end
    for _, entry in ipairs(decodeAccess(row.access)) do
        if entry.steamid == steamid then return true end
    end
    return false
end

local function isMasterOwner(row, ply)
    return row.owner_steamid == steamidOf(ply)
end

local function displayNameForPlayer(ply)
    local character = Core.Service("Players").GetCharacter(ply)
    if character then return character.name end
    return ply:Nick()
end

local function syncDoorOwner(ent, row)
    local ownership = Core.Service("ownership")
    ownership.SetDoorOwner(ent, row.owner_steamid, ownerDisplayName(row))
    ownership.SetDoorLocked(ent, tonumber(row.locked) == 1)
    ownership.SetDoorTitle(ent, row.title or "")
    ownership.SetDoorAccess(ent, decodeAccess(row.access))
    ownership.SetDoorPrice(ent, tonumber(row.price) or 0)
end

local function clearDoorState(ent)
    local ownership = Core.Service("ownership")
    ownership.SetDoorOwner(ent, "", "")
    ownership.SetDoorLocked(ent, false)
    ownership.SetDoorTitle(ent, "")
    ownership.SetDoorAccess(ent, {})
    ownership.SetDoorPrice(ent, 0)
end

local function syncDoorLock(ent, locked)
    Core.Service("ownership").SetDoorLocked(ent, locked)
end

local function syncDoorState(ent)
    if not isDoor(ent) then return end
    local key = ensureDoor(ent)
    if not key then return end
    local row = doorRow(game.GetMap(), key)
    if row then syncDoorOwner(ent, row) end
end

local function lookedDoor(ply)
    if not IsValid(ply) then return nil end
    local trace = ply:GetEyeTrace()
    local ent = trace.Entity
    if not isDoor(ent) then return nil, "Look at a door." end
    if ply:GetPos():Distance(ent:GetPos()) > USE_RANGE then return nil, "The door is too far away." end
    return ent
end

local function priceFor()
    return U.ToInt(LifeRP.Config.Get("doors.price"), 0, 10000000) or 0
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

local function actorJobId(actor)
    local character = Core.Service("Players").GetCharacter(actor)
    return character and character.jobId or nil
end

local function currentCharacter(actor)
    local players = Core.Service("Players")
    local character = players.GetCharacter(actor)
    if not character then throw("no_character", "Select a character first.") end
    if not actor:Alive() then throw("dead", "Wait until you respawn.") end
    return character
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function purchase(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "doors.buy"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        local character = currentCharacter(actor)
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end

        local map = game.GetMap()
        local key = ensureDoor(door)
        if not key then throw("no_door", "That door cannot be registered.") end
        local steamid = steamidOf(actor)
        local price = priceFor()
        local economy = Core.Service("Economy")
        local balance

        Shared.Storage.Transaction(function()
            if doorRow(map, key) then throw("already_owned", "That door already has an owner.") end
            Shared.Storage.Query(string.format(
                "INSERT INTO liferp_doors(map, entity_key, owner_steamid, owner_character_id, price, locked, purchased_at) "
                    .. "VALUES(%s, %s, %s, %s, %d, 1, %d)",
                Shared.Storage.Escape(map), Shared.Storage.Escape(key), Shared.Storage.Escape(steamid),
                Shared.Storage.Escape(character.id), price, now()
            ))
            balance = economy.Debit(character.id, price, "Door:" .. key, requestId, actor)
            storeRequest(requestId, kind, actor, character.id, {
                map = map, entityKey = key, price = price, balance = balance,
            })
        end)

        economy.SendState(actor)
        syncDoorState(door)
        Core.Notify(actor, string.format("You bought this door for %s%d.", LifeRP.Config.Get("economy.currency"), price), "success")
        return U.Ok({ map = map, entityKey = key, price = price, balance = balance })
    end)
end

local function sellDoor(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "doors.sell"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        local character = currentCharacter(actor)
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map = game.GetMap()
        local key = ensureDoor(door)
        local row = key and doorRow(map, key) or nil
        if not row then throw("not_owned", "That door has no owner.") end
        if not isMasterOwner(row, actor) then throw("not_owner", "You do not own that door.") end

        local price = tonumber(row.price) or 0
        local percent = LifeRP.Config.Get("doors.sell_percent")
        local refund = math.floor(price * percent / 100)
        local economy = Core.Service("Economy")
        local balance
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("DELETE FROM liferp_doors WHERE map = " .. Shared.Storage.Escape(map)
                .. " AND entity_key = " .. Shared.Storage.Escape(key))
            balance = economy.Credit(character.id, refund, "Door sale:" .. key, requestId, actor)
            storeRequest(requestId, kind, actor, character.id, {
                map = map, entityKey = key, refund = refund, balance = balance,
            })
        end)

        clearDoorState(door)
        economy.SendState(actor)
        Core.Notify(actor, string.format("You sold this door for %s%d.", LifeRP.Config.Get("economy.currency"), refund), "success")
        return U.Ok({ map = map, entityKey = key, refund = refund, balance = balance })
    end)
end

local function addAccess(actor, targetSteamID64, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(targetSteamID64) ~= "string" or targetSteamID64 == "" then return U.Err("invalid_target", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "doors.addAccess"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        local character = currentCharacter(actor)
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map = game.GetMap()
        local key = ensureDoor(door)
        local row = key and doorRow(map, key) or nil
        if not row then throw("not_owned", "That door has no owner.") end
        if not isMasterOwner(row, actor) then throw("not_owner", "You do not own that door.") end

        local target = player.GetBySteamID64(targetSteamID64)
        if not IsValid(target) then throw("target_offline", "That player is not online.") end
        if target == actor then throw("invalid_target", "You already own that door.") end
        if targetSteamID64 == row.owner_steamid then throw("invalid_target", "That player owns that door.") end

        local list = decodeAccess(row.access)
        for _, entry in ipairs(list) do
            if entry.steamid == targetSteamID64 then throw("already_access", "That player already has keys.") end
        end
        local maxAccess = LifeRP.Config.Get("doors.max_access")
        if #list >= maxAccess then throw("access_full", "That door's access list is full.") end

        local name = displayNameForPlayer(target)
        list[#list + 1] = { steamid = targetSteamID64, name = name }
        local encoded = Shared.Storage.JsonEncode(list)
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("UPDATE liferp_doors SET access = " .. Shared.Storage.Escape(encoded)
                .. " WHERE map = " .. Shared.Storage.Escape(map) .. " AND entity_key = " .. Shared.Storage.Escape(key))
            storeRequest(requestId, kind, actor, character.id, { access = list, target = targetSteamID64 })
        end)
        row.access = encoded
        syncDoorOwner(door, row)
        Core.Notify(actor, "You gave door keys to " .. name .. ".", "success")
        Core.Notify(target, "You received door keys.", "info")
        return U.Ok({ access = list, target = targetSteamID64 })
    end)
end

local function removeAccess(actor, targetSteamID64, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(targetSteamID64) ~= "string" or targetSteamID64 == "" then return U.Err("invalid_target", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "doors.removeAccess"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        local character = currentCharacter(actor)
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map = game.GetMap()
        local key = ensureDoor(door)
        local row = key and doorRow(map, key) or nil
        if not row then throw("not_owned", "That door has no owner.") end
        if not isMasterOwner(row, actor) then throw("not_owner", "You do not own that door.") end

        local list = decodeAccess(row.access)
        local removedIndex, removedName
        for index, entry in ipairs(list) do
            if entry.steamid == targetSteamID64 then
                removedIndex = index
                removedName = entry.name
                break
            end
        end
        if not removedIndex then throw("not_found", "That player does not have keys.") end
        table.remove(list, removedIndex)
        local encoded = Shared.Storage.JsonEncode(list)
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("UPDATE liferp_doors SET access = " .. Shared.Storage.Escape(encoded)
                .. " WHERE map = " .. Shared.Storage.Escape(map) .. " AND entity_key = " .. Shared.Storage.Escape(key))
            storeRequest(requestId, kind, actor, character.id, { access = list, target = targetSteamID64 })
        end)
        row.access = encoded
        syncDoorOwner(door, row)
        Core.Notify(actor, "You removed door keys from " .. removedName .. ".", "info")
        local target = player.GetBySteamID64(targetSteamID64)
        if IsValid(target) then Core.Notify(target, "Your door keys were removed.", "warning") end
        return U.Ok({ access = list, target = targetSteamID64 })
    end)
end

local function setDoorTitle(actor, title, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(title) ~= "string" then return U.Err("invalid_title", "Invalid title.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "doors.title"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        local character = currentCharacter(actor)
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map = game.GetMap()
        local key = ensureDoor(door)
        local row = key and doorRow(map, key) or nil
        if not row then throw("not_owned", "That door has no owner.") end
        if not isMasterOwner(row, actor) then throw("not_owner", "You do not own that door.") end

        local clean = string.gsub(title, "%c", " ")
        clean = U.Truncate(U.Trim(clean), MAX_TITLE_LENGTH)
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("UPDATE liferp_doors SET title = " .. Shared.Storage.Escape(clean)
                .. " WHERE map = " .. Shared.Storage.Escape(map) .. " AND entity_key = " .. Shared.Storage.Escape(key))
            storeRequest(requestId, kind, actor, character.id, { title = clean })
        end)
        row.title = clean
        syncDoorOwner(door, row)
        Core.Notify(actor, clean ~= "" and "Door title updated." or "Door title cleared.", "success")
        return U.Ok({ title = clean })
    end)
end

local function toggleLock(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "doors.lock"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        local character = currentCharacter(actor)
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map = game.GetMap()
        local key = ensureDoor(door)
        local doorData = key and doorRow(map, key) or nil
        if not doorData then throw("not_owned", "That door has no owner.") end
        if not hasAccess(doorData, actor) then throw("not_owner", "You do not have keys to that door.") end

        local locked = tonumber(doorData.locked) == 1 and 0 or 1
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("UPDATE liferp_doors SET locked = " .. locked
                .. " WHERE map = " .. Shared.Storage.Escape(map) .. " AND entity_key = " .. Shared.Storage.Escape(key))
            storeRequest(requestId, kind, actor, character.id, { locked = locked == 1 })
        end)
        syncDoorLock(door, locked == 1)
        Core.Notify(actor, locked == 1 and "The door is locked." or "The door is unlocked.", "info")
        return U.Ok({ locked = locked == 1 })
    end)
end

local function setLocked(actor, locked, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(locked) ~= "boolean" then return U.Err("invalid_lock", "Door lock state must be true or false.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "doors.lock"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        local character = currentCharacter(actor)
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map = game.GetMap()
        local key = ensureDoor(door)
        local doorData = key and doorRow(map, key) or nil
        if not doorData then throw("not_owned", "That door has no owner.") end
        if not hasAccess(doorData, actor) then throw("not_owner", "You do not have keys to that door.") end

        local wanted = locked and 1 or 0
        local changed = tonumber(doorData.locked) ~= wanted
        Shared.Storage.Transaction(function()
            if changed then
                Shared.Storage.Query("UPDATE liferp_doors SET locked = " .. wanted
                    .. " WHERE map = " .. Shared.Storage.Escape(map) .. " AND entity_key = " .. Shared.Storage.Escape(key))
            end
            storeRequest(requestId, kind, actor, character.id, { locked = locked, changed = changed })
        end)
        syncDoorLock(door, locked)
        if changed then
            Core.Notify(actor, locked and "The door is locked." or "The door is unlocked.", "info")
        end
        return U.Ok({ locked = locked, changed = changed })
    end)
end

local function forceUnlock(actor, tool, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    requestId = requestId or Shared.Storage.GenerateId("forceunlock")
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = requestResult(requestId, "doors.forceUnlock")
        if existing then return existing end

        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then throw("no_character", "Select a character first.") end
        if character.arrested then throw("arrested", "You cannot force doors while arrested.") end

        if tool == "ram" then
            if players.HasCapability(actor, "police.arrest") ~= true then throw("not_authorized", "Only police can ram doors.") end
        elseif tool == "lockpick" then
            local jobId = actorJobId(actor)
            if not (CRIMINAL_JOBS[jobId] or players.HasCapability(actor, "police.chief") == true) then
                throw("not_authorized", "Your job cannot pick locks.")
            end
        else
            throw("invalid_tool", "Unknown forcing tool.")
        end

        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map = game.GetMap()
        local key = ensureDoor(door)
        local doorData = key and doorRow(map, key) or nil

        if doorData then
            local police = Core.Service("Police")
            if police.HasActiveWarrant then
                local warrant = police.HasActiveWarrant(actor, doorData.owner_character_id)
                if warrant and police.ServeWarrant then police.ServeWarrant(warrant.id) end
            end
            Shared.Storage.Transaction(function()
                Shared.Storage.Query("UPDATE liferp_doors SET locked = 0 WHERE map = "
                    .. Shared.Storage.Escape(map) .. " AND entity_key = " .. Shared.Storage.Escape(key))
                storeRequest(requestId, "doors.forceUnlock", actor, character.id, { tool = tool })
            end)
            syncDoorLock(door, false)
            local ownerPly = players.GetPlayerByCharacterId(doorData.owner_character_id)
            if IsValid(ownerPly) and ownerPly ~= actor then
                Core.Notify(ownerPly, "Someone forced your door!", "warning")
            end
        else
            Shared.Storage.Transaction(function()
                storeRequest(requestId, "doors.forceUnlock", actor, character.id, { tool = tool })
            end)
            pcall(function() door:Fire("Unlock") end)
        end

        Core.Notify(actor, "Door forced open.", "success")
        return U.Ok({ tool = tool, owned = doorData ~= nil })
    end)
end

Shared.ForceUnlock = forceUnlock
Shared.Purchase = purchase
Shared.Sell = sellDoor
Shared.AddAccess = addAccess
Shared.RemoveAccess = removeAccess
Shared.SetTitle = setDoorTitle
Shared.ToggleLock = toggleLock
Shared.SetLocked = setLocked
Shared.IsDoor = isDoor

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Doors.Api("Purchase", purchase)
Doors.Api("Sell", sellDoor)
Doors.Api("AddAccess", addAccess)
Doors.Api("RemoveAccess", removeAccess)
Doors.Api("SetTitle", setDoorTitle)
Doors.Api("ToggleLock", toggleLock)
Doors.Api("SetLocked", setLocked)
Doors.Api("ForceUnlock", forceUnlock)

Doors.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Doors.Health(function()
    return {
        doors = U.Count(ents.FindByClass("prop_door_rotating"))
            + U.Count(ents.FindByClass("func_door"))
            + U.Count(ents.FindByClass("func_door_rotating")),
    }
end)

Doors.Start(function()
    Doors.Hook("OnEntityCreated", function(ent)
        if not isDoor(ent) then return end
        Doors.TimerSimple(0, function()
            if IsValid(ent) then syncDoorState(ent) end
        end)
    end)

    local function scanDoors()
        for class in pairs(DOOR_CLASSES) do
            for _, ent in ipairs(ents.FindByClass(class)) do syncDoorState(ent) end
        end
    end

    Doors.Hook("InitPostEntity", function()
        Doors.TimerSimple(1, scanDoors)
    end)
    Doors.TimerSimple(1, scanDoors)

    Doors.Action("doors.buy", function(ply)
        return purchase(ply, Shared.Storage.GenerateId("door"))
    end, { rate = { max = 4, window = 10 } })

    Doors.Action("doors.sell", function(ply)
        return sellDoor(ply, Shared.Storage.GenerateId("doorsell"))
    end, { rate = { max = 4, window = 10 } })

    Doors.Action("doors.lock", function(ply, data)
        if type(data) ~= "table" or type(data.locked) ~= "boolean" then
            return U.Err("invalid_lock", "Door lock state must be true or false.")
        end
        return setLocked(ply, data.locked, Shared.Storage.GenerateId("lock"))
    end, { rate = { max = 6, window = 10 } })

    Doors.Action("doors.addAccess", function(ply, data)
        if type(data) ~= "table" then return U.Err("invalid_target", "Invalid player.") end
        return addAccess(ply, data.target, Shared.Storage.GenerateId("dooraccess"))
    end, { rate = { max = 6, window = 10 } })

    Doors.Action("doors.removeAccess", function(ply, data)
        if type(data) ~= "table" then return U.Err("invalid_target", "Invalid player.") end
        return removeAccess(ply, data.target, Shared.Storage.GenerateId("dooraccess"))
    end, { rate = { max = 6, window = 10 } })

    Doors.Action("doors.setTitle", function(ply, data)
        if type(data) ~= "table" or type(data.title) ~= "string" then return U.Err("invalid_title", "Invalid title.") end
        return setDoorTitle(ply, data.title, Shared.Storage.GenerateId("doortitle"))
    end, { rate = { max = 6, window = 10 } })

    Doors.Command("buy", "Buy the door you are looking at.", function(ply)
        local result = purchase(ply, Shared.Storage.GenerateId("door"))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Doors.Command("door", "Lock or unlock the door you own.", function(ply)
        local result = toggleLock(ply, Shared.Storage.GenerateId("lock"))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Doors.Hook("PlayerUse", function(ply, ent)
        if not isDoor(ent) then return end
        local doorData = doorForEntity(ent)
        if not doorData then return end
        if tonumber(doorData.locked) ~= 1 then return end
        if hasAccess(doorData, ply) then return end
        if A.Can(ply, Enums.Privilege.PROTECTION_BYPASS) then return end

        local current = CurTime()
        if current - (Shared.lastUseNotice[ply] or 0) > NOTICE_INTERVAL then
            Shared.lastUseNotice[ply] = current
            Core.Notify(ply, "That door is locked.", "warning")
        end
        return false
    end)
end)
