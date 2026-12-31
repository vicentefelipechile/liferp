-- =========================================================================================================
-- LifeRP / server/doors.lua
-- Simple door ownership: buy the aimed door, lock or unlock it, and force it open with tools.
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

        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then throw("no_character", "Select a character first.") end
        if not actor:Alive() then throw("dead", "Wait until you respawn before buying a door.") end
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
        Core.Notify(actor, string.format("You bought this door for %s%d.", LifeRP.Config.Get("economy.currency"), price), "success")
        return U.Ok({ map = map, entityKey = key, price = price, balance = balance })
    end)
end

local function toggleLock(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "doors.lock"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then throw("no_character", "Select a character first.") end
        local door, message = lookedDoor(actor)
        if not door then throw("no_door", message or "Look at a door.") end
        local map = game.GetMap()
        local key = ensureDoor(door)
        local doorData = key and doorRow(map, key) or nil
        if not doorData then throw("not_owned", "That door has no owner.") end
        if doorData.owner_steamid ~= steamidOf(actor) then throw("not_owner", "You do not own that door.") end

        local locked = tonumber(doorData.locked) == 1 and 0 or 1
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("UPDATE liferp_doors SET locked = " .. locked
                .. " WHERE map = " .. Shared.Storage.Escape(map) .. " AND entity_key = " .. Shared.Storage.Escape(key))
            storeRequest(requestId, kind, actor, character.id, { locked = locked == 1 })
        end)
        Core.Notify(actor, locked == 1 and "The door is locked." or "The door is unlocked.", "info")
        return U.Ok({ locked = locked == 1 })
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
Shared.ToggleLock = toggleLock

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Doors.Api("Purchase", purchase)
Doors.Api("ToggleLock", toggleLock)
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
            if IsValid(ent) then ensureDoor(ent) end
        end)
    end)

    local function scanDoors()
        for class in pairs(DOOR_CLASSES) do
            for _, ent in ipairs(ents.FindByClass(class)) do ensureDoor(ent) end
        end
    end

    Doors.Hook("InitPostEntity", function()
        Doors.TimerSimple(1, scanDoors)
    end)
    Doors.TimerSimple(1, scanDoors)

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
        if doorData.owner_steamid == steamidOf(ply) then return end
        if A.Can(ply, Enums.Privilege.PROTECTION_BYPASS) then return end

        local current = CurTime()
        if current - (Shared.lastUseNotice[ply] or 0) > NOTICE_INTERVAL then
            Shared.lastUseNotice[ply] = current
            Core.Notify(ply, "That door is locked.", "warning")
        end
        return false
    end)
end)
