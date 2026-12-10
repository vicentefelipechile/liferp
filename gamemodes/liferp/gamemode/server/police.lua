-- =========================================================================================================
-- LifeRP / server/police.lua
-- Arrest records, jail state, confiscation restoration and expiry.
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

local POLICE = {}
local SERVICE = {}
local Storage

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function throw(code, message, fields)
    error(U.Thrown(code, message, fields), 0)
end

local function now()
    return os.time()
end

local function actorLabel(actor)
    if actor == Core.Console then return "console" end
    if IsValid(actor) then return tostring(actor:SteamID64()) end
    return "system"
end

local function activeRecord(characterId)
    return Storage.Row("SELECT * FROM liferp_police WHERE character_id = " .. Storage.Escape(characterId)
        .. " AND status = " .. Storage.Escape(Enums.PoliceStatus.ACTIVE) .. " ORDER BY id DESC LIMIT 1")
end

local function recordById(recordId)
    return Storage.Row("SELECT * FROM liferp_police WHERE id = " .. tonumber(recordId))
end

local function hasPolicePower(actor)
    if not IsValid(actor) then return false end
    local players = Core.Service("Players")
    if players and players.HasCapability and players.HasCapability(actor, "police.arrest") then return true end
    return A.Can(actor, Enums.Privilege.POLICE_MANAGE)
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

local function sendState(ply)
    if not IsValid(ply) then return false end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter(ply)
    if not character then
        Core.Push(ply, "police.state", { arrested = false })
        return true
    end
    local record = activeRecord(character.id)
    Core.Push(ply, "police.state", {
        arrested = record ~= nil,
        reason = record and record.reason or nil,
        expiresAt = record and tonumber(record.expires_at) or nil,
        remaining = record and math.max(0, tonumber(record.expires_at) - now()) or nil,
    })
    return true
end

local function stripArrestedTools(ply)
    if not IsValid(ply) then return end
    ply:StripWeapons()
    local inventory = Core.Service("Inventory")
    if inventory and inventory.SyncEquipment then pcall(inventory.SyncEquipment, ply) end
end

local function releasePosition(ply)
    local players = Core.Service("Players")
    if not players or not players.ApplyPosition then return false end
    if players.ApplyPosition(ply, "release") then return true end
    return players.ApplyPosition(ply, "spawn")
end

local function releaseRecord(record, actor, requestId, status, reason)
    if not record then return U.Err("record_not_found", "The arrest record does not exist.") end
    if record.status ~= Enums.PoliceStatus.ACTIVE then
        local existing = requestResult(requestId, "police.release")
        if existing then return existing end
        return U.Err("not_arrested", "That character is not arrested.")
    end

    local characterId = record.character_id
    local players = Core.Service("Players")
    local ply = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(characterId) or nil
    local inventory = Core.Service("Inventory")
    local restored = nil

    local ok, errorValue = pcall(function()
        Storage.Transaction(function()
            local live = recordById(record.id)
            if not live or live.status ~= Enums.PoliceStatus.ACTIVE then
                throw("not_arrested", "That character is no longer arrested.")
            end
            Storage.Query("UPDATE liferp_police SET status = " .. Storage.Escape(status)
                .. ", released_at = " .. now()
                .. ", release_actor = " .. Storage.Escape(actorLabel(actor))
                .. " WHERE id = " .. tonumber(record.id))

            if LifeRP.Config.Get("general.arrest_confiscate") and inventory and inventory.RestoreConfiscated then
                restored = inventory.RestoreConfiscated(characterId)
            end

            storeRequest(requestId, "police.release", actor, characterId, {
                recordId = tonumber(record.id),
                status = status,
                restored = restored and restored.data or nil,
            })
        end)
    end)

    if not ok then
        if U.IsThrown(errorValue) then return U.FromThrown(errorValue) end
        Core.Diagnostics.Report("Police", "release_failed", tostring(errorValue))
        return U.Err("database_error", "Could not release the character.")
    end

    if IsValid(ply) then
        players.SetArrested(ply, false)
        if not releasePosition(ply) then
            Core.Notify(ply, "You were released, but no release position is configured.", "warning")
        end
        if players.RefreshLoadout then players.RefreshLoadout(ply) end
        sendState(ply)
        Core.Notify(ply, status == Enums.PoliceStatus.EXPIRED and "Your sentence expired." or "You were released.", "success")
        if restored and restored.data and restored.data.remaining and restored.data.remaining > 0 then
            Core.Notify(ply, "Some items remain confiscated because your bag is full.", "warning")
        end
    end
    sendState(ply)
    return U.Ok({ recordId = tonumber(record.id), status = status, restored = restored and restored.data or nil })
end

-- =========================================================================================================
-- Public API
-- =========================================================================================================

function POLICE.Arrest(actor, targetPly, reason, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not IsValid(targetPly) then return U.Err("invalid_target", "Invalid target.") end
    requestId = requestId or Storage.GenerateId("arrest")
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end

    return U.Try(function()
        local existing = requestResult(requestId, "police.arrest")
        if existing then return existing end
        if not LifeRP.Config.Get("police.enabled") then throw("police_disabled", "Police actions are disabled.") end
        if not hasPolicePower(actor) then throw("not_authorized", "You are not on police duty.") end

        local players = Core.Service("Players")
        if not players then throw("module_unavailable", "Player state is unavailable.") end
        local actorCharacter = players.GetCharacter(actor)
        local targetCharacter = players.GetCharacter(targetPly)
        if not actorCharacter then throw("no_character", "Select a character first.") end
        if not targetCharacter then throw("target_no_character", "The target has no active character.") end
        if actorCharacter.arrested then throw("arrested", "You cannot arrest while arrested.") end
        if actorCharacter.id == targetCharacter.id then throw("self_arrest", "You cannot arrest yourself.") end
        if not targetPly:Alive() then throw("target_dead", "The target is not alive.") end
        if activeRecord(targetCharacter.id) then throw("already_arrested", "The target is already arrested.") end

        local range = LifeRP.Config.Get("police.arrest_range") or 120
        if actor:GetPos():Distance(targetPly:GetPos()) > range then
            throw("too_far", "The target is too far away.")
        end

        local jail = players.GetMapPosition and players.GetMapPosition("jail") or nil
        if not jail then throw("jail_not_configured", "No jail position is configured for this map.") end

        local safeReason = U.SanitizeChat(reason or "Arrested by police", 120) or "Arrested by police"
        local duration = LifeRP.Config.Get("police.arrest_duration") or 300
        local expiresAt = now() + duration
        local recordId
        local confiscated = nil

        local ok, errorValue = pcall(function()
            Storage.Transaction(function()
                Storage.Query(string.format(
                    "INSERT INTO liferp_police(character_id, reason, actor_steamid, actor_character_id, "
                        .. "started_at, expires_at, status) VALUES(%s, %s, %s, %s, %d, %d, %s)",
                    Storage.Escape(targetCharacter.id), Storage.Escape(safeReason),
                    Storage.Escape(actorLabel(actor)), Storage.Escape(actorCharacter.id),
                    now(), expiresAt, Storage.Escape(Enums.PoliceStatus.ACTIVE)
                ))
                recordId = tonumber(Storage.Scalar("SELECT last_insert_rowid() AS id"))

                if LifeRP.Config.Get("general.arrest_confiscate") then
                    local inventory = Core.Service("Inventory")
                    if not inventory or not inventory.ConfiscateAll then
                        throw("module_unavailable", "Inventory is unavailable.")
                    end
                    local result = inventory.ConfiscateAll(actor, targetCharacter.id)
                    if type(result) == "table" and result.ok then
                        confiscated = result.data
                    elseif type(result) == "table" and result.error then
                        throw(result.error.code or "confiscation_failed", result.error.message or "Confiscation failed.")
                    end
                end

                storeRequest(requestId, "police.arrest", actor, targetCharacter.id, {
                    recordId = recordId,
                    expiresAt = expiresAt,
                    confiscated = confiscated,
                })
            end)
        end)

        if not ok then
            if U.IsThrown(errorValue) then return U.FromThrown(errorValue) end
            Core.Diagnostics.Report("Police", "arrest_failed", tostring(errorValue))
            return U.Err("database_error", "Could not arrest the target.")
        end

        stripArrestedTools(targetPly)
        players.SetArrested(targetPly, true)
        if not players.TeleportTo(targetPly, "jail") then
            Core.Notify(actor, "The target was arrested, but the jail teleport failed.", "error")
        end
        sendState(targetPly)
        Core.Notify(actor, "Arrested " .. targetPly:Nick() .. ".", "success")
        Core.Notify(targetPly, "You were arrested: " .. safeReason, "warning")
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "police.arrest", targetCharacter.id, { recordId = recordId, reason = safeReason })
        end
        return U.Ok({ recordId = recordId, expiresAt = expiresAt, confiscated = confiscated })
    end)
end

function POLICE.Release(actor, targetPly, reason, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not IsValid(targetPly) then return U.Err("invalid_target", "Invalid target.") end
    if not hasPolicePower(actor) then return U.Err("not_authorized", "You are not on police duty.") end

    local players = Core.Service("Players")
    local targetCharacter = players and players.GetCharacter(targetPly)
    if not targetCharacter then return U.Err("target_no_character", "The target has no active character.") end
    local record = activeRecord(targetCharacter.id)
    if not record then return U.Err("not_arrested", "That character is not arrested.") end

    requestId = requestId or Storage.GenerateId("release")
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return releaseRecord(record, actor, requestId, Enums.PoliceStatus.RELEASED, reason or "Released by police")
end

function POLICE.ReleaseCharacter(actor, characterId, reason, requestId)
    if actor ~= Core.Console and not hasPolicePower(actor) then
        return U.Err("not_authorized", "You are not allowed to release this character.")
    end
    return SERVICE.ForceReleaseCharacter(characterId, actor, reason, requestId)
end

SERVICE.ForceReleaseCharacter = function(characterId, actor, reason, requestId)
    local record = activeRecord(characterId)
    if not record then return U.Err("not_arrested", "That character is not arrested.") end
    requestId = requestId or Storage.GenerateId("release")
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return releaseRecord(record, actor, requestId, Enums.PoliceStatus.RELEASED, reason or "Released by administration")
end

function POLICE.GetActiveRecord(characterId)
    local record = activeRecord(characterId)
    if not record then return nil end
    return {
        id = tonumber(record.id),
        characterId = record.character_id,
        reason = record.reason,
        startedAt = tonumber(record.started_at),
        expiresAt = tonumber(record.expires_at),
        status = record.status,
    }
end

function POLICE.SendState(ply)
    return sendState(ply)
end

-- =========================================================================================================
-- Service
-- =========================================================================================================

SERVICE.GetActiveRecord = function(characterId) return POLICE.GetActiveRecord(characterId) end
SERVICE.SendState = function(ply) return sendState(ply) end

SERVICE.PrepareCharacter = function(characterId)
    local record = activeRecord(characterId)
    if not record then return nil end
    if tonumber(record.expires_at) <= now() then
        local result = releaseRecord(record, Core.Console, "expire_" .. record.id, Enums.PoliceStatus.EXPIRED, "Sentence expired")
        if result.ok then return nil end
        Core.Diagnostics.Report("Police", "prepare_release_failed", result.error and result.error.message or "unknown")
        return POLICE.GetActiveRecord(characterId)
    end
    return POLICE.GetActiveRecord(characterId)
end

SERVICE.ExpireAll = function()
    local expired = Storage.Query("SELECT * FROM liferp_police WHERE status = "
        .. Storage.Escape(Enums.PoliceStatus.ACTIVE) .. " AND expires_at <= " .. now() .. " ORDER BY id ASC LIMIT 50")
    for _, record in ipairs(expired) do
        local requestId = "expire_" .. record.id
        local existing = requestResult(requestId, "police.release")
        if not existing then
            local ok, err = pcall(releaseRecord, record, Core.Console, requestId, Enums.PoliceStatus.EXPIRED, "Sentence expired")
            if not ok then Core.Diagnostics.Report("Police", "expiry_failed", tostring(err)) end
        end
    end
end

-- =========================================================================================================
-- Module
-- =========================================================================================================

LifeRP.Core.Module("Police", {
    version = "0.2.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Storage", "Config", "Players", "Inventory" },
    api = {
        "Arrest", "Release", "ReleaseCharacter", "GetActiveRecord", "SendState",
    },
    rawApi = { "GetActiveRecord", "SendState" },
    reload = "server/police.lua",
    description = "Arrest records, jail state, confiscation and release.",

    init = function(ctx)
        Storage = ctx.Service("Storage")
        for _, name in ipairs({ "Arrest", "Release", "ReleaseCharacter", "GetActiveRecord", "SendState" }) do
            ctx.Api[name] = POLICE[name]
        end
        ctx.SetService(SERVICE)
    end,

    start = function(ctx)
        ctx.Timer(5, 0, function()
            SERVICE.ExpireAll()

            local players = Core.Service("Players")
            if not players then return end
            for _, ply in ipairs(player.GetAll()) do
                if IsValid(ply) and ply:Alive() then
                    local character = players.GetCharacter(ply)
                    local record = character and activeRecord(character.id)
                    if record then
                        local jail = players.GetMapPosition and players.GetMapPosition("jail") or nil
                        if jail and ply:GetPos():Distance(jail) > 500 then
                            players.TeleportTo(ply, "jail")
                            Core.Notify(ply, "You cannot leave the jail area while arrested.", "warning")
                        end
                    end
                end
            end
        end)

        ctx.Command("arrest", "Arrest a player (police only).", function(ply, args)
            local query = table.concat(args or {}, " ")
            local target, message = findPlayer(ply, query)
            if not target then
                Core.Notify(ply, message or "Player not found.", "error")
                return
            end
            local result = POLICE.Arrest(ply, target, nil, Storage.GenerateId("arrest"))
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Command("release", "Release an arrested player (police only).", function(ply, args)
            local query = table.concat(args or {}, " ")
            local target, message = findPlayer(ply, query)
            if not target then
                Core.Notify(ply, message or "Player not found.", "error")
                return
            end
            local result = POLICE.Release(ply, target, nil, Storage.GenerateId("release"))
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Command("police", "Show your arrest status.", function(ply)
            local players = Core.Service("Players")
            local character = players and players.GetCharacter(ply)
            local record = character and activeRecord(character.id)
            if record then
                Core.Notify(ply, string.format("Arrested: %s. Release in %d seconds.", record.reason,
                    math.max(0, tonumber(record.expires_at) - now())), "warning")
            else
                Core.Notify(ply, "You are not arrested.", "info")
            end
        end)

        ctx.Action("police.state", function(ply)
            local players = Core.Service("Players")
            local character = players and players.GetCharacter(ply)
            local record = character and activeRecord(character.id)
            return U.Ok({
                arrested = record ~= nil,
                reason = record and record.reason or nil,
                expiresAt = record and tonumber(record.expires_at) or nil,
            })
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("admin.policeRelease", function(ply, data)
            return function(done)
                A.Check(ply, Enums.Privilege.POLICE_MANAGE, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to release characters.")) return end
                    local requestId = data.requestId or Storage.GenerateId("release")
                    local ok, result = pcall(SERVICE.ForceReleaseCharacter, data.characterId, ply, data.reason, requestId)
                    if not ok then
                        result = U.IsThrown(result) and U.FromThrown(result) or U.Err("internal_error", tostring(result))
                    end
                    done(result)
                end)
            end
        end, { rate = { max = 4, window = 10 } })
    end,

    health = function()
        return {
            active = tonumber(Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_police WHERE status = '"
                .. Enums.PoliceStatus.ACTIVE .. "'")) or 0,
        }
    end,
})
