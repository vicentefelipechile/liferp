-- =========================================================================================================
-- LifeRP / server/police.lua
-- Arrest records, jail state, confiscation restoration and expiry for the police category.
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

local Police = LifeRP.Core.Extend("police")
local Shared = Police.Shared

Police.Requires("Storage", "Config", "Players", "Inventory")

local EXPIRY_TICK = 5
local JAIL_RADIUS = 500
local EXPIRY_BATCH = 50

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
    return Shared.Storage.Row("SELECT * FROM liferp_police WHERE character_id = " .. Shared.Storage.Escape(characterId)
        .. " AND status = " .. Shared.Storage.Escape(Enums.PoliceStatus.ACTIVE) .. " ORDER BY id DESC LIMIT 1")
end

local function recordById(recordId)
    return Shared.Storage.Row("SELECT * FROM liferp_police WHERE id = " .. tonumber(recordId))
end

local function hasPolicePower(actor)
    if not IsValid(actor) then return false end
    local players = Core.Service("Players")
    if players.HasCapability(actor, "police.arrest") then return true end
    return A.Can(actor, Enums.Privilege.POLICE_MANAGE)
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
    local character = players.GetCharacter(ply)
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
    local ok, err, captured = Core.Diagnostics.Capture(inventory.SyncEquipment, ply)
    if not ok then Core.Diagnostics.ReportCaptured("Police", "sync_equipment_failed", captured, "SyncEquipment for " .. tostring(ply) .. " raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "inventory.SyncEquipment(ply) completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
end

local function releasePosition(ply)
    local players = Core.Service("Players")
    if players.ApplyPosition(ply, "release") then return true end
    return players.ApplyPosition(ply, Enums.PositionKind.SPAWN)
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
    local ply = players.GetPlayerByCharacterId(characterId)
    local inventory = Core.Service("Inventory")
    local restored = nil

    local ok, errorValue, captured = Core.Diagnostics.Capture(function()
        Shared.Storage.Transaction(function()
            local live = recordById(record.id)
            if not live or live.status ~= Enums.PoliceStatus.ACTIVE then
                throw("not_arrested", "That character is no longer arrested.")
            end
            Shared.Storage.Query("UPDATE liferp_police SET status = " .. Shared.Storage.Escape(status)
                .. ", released_at = " .. now()
                .. ", release_actor = " .. Shared.Storage.Escape(actorLabel(actor))
                .. " WHERE id = " .. tonumber(record.id))

            if LifeRP.Config.Get("general.arrest_confiscate") then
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
        Core.Diagnostics.ReportCaptured("Police", "release_failed", captured, "police release transaction raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "release transaction commits or throws a structured police error", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error })
        return U.Err("database_error", "Could not release the character.")
    end

    if IsValid(ply) then
        players.SetArrested(ply, false)
        if not releasePosition(ply) then
            Core.Notify(ply, "You were released, but no release position is configured.", "warning")
        end
        players.RefreshLoadout(ply)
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
-- Main logic
-- =========================================================================================================

local function arrest(actor, targetPly, reason, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not IsValid(targetPly) then return U.Err("invalid_target", "Invalid target.") end
    requestId = requestId or Shared.Storage.GenerateId("arrest")
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end

    return U.Try(function()
        local existing = requestResult(requestId, "police.arrest")
        if existing then return existing end
        if not LifeRP.Config.Get("police.enabled") then throw("police_disabled", "Police actions are disabled.") end
        if not hasPolicePower(actor) then throw("not_authorized", "You are not on police duty.") end

        local players = Core.Service("Players")
        local actorCharacter = players.GetCharacter(actor)
        local targetCharacter = players.GetCharacter(targetPly)
        if not actorCharacter then throw("no_character", "Select a character first.") end
        if not targetCharacter then throw("target_no_character", "The target has no active character.") end
        if actorCharacter.arrested then throw("arrested", "You cannot arrest while arrested.") end
        if actorCharacter.id == targetCharacter.id then throw("self_arrest", "You cannot arrest yourself.") end
        if not targetPly:Alive() then throw("target_dead", "The target is not alive.") end
        if activeRecord(targetCharacter.id) then throw("already_arrested", "The target is already arrested.") end

        local range = LifeRP.Config.Get("police.arrest_range")
        if actor:GetPos():Distance(targetPly:GetPos()) > range then
            throw("too_far", "The target is too far away.")
        end

        local jail = players.GetMapPosition("jail")
        if not jail then throw("jail_not_configured", "No jail position is configured for this map.") end

        local safeReason = U.SanitizeChat(reason or "Arrested by police", 120) or "Arrested by police"
        local duration = LifeRP.Config.Get("police.arrest_duration")
        local expiresAt = now() + duration
        local recordId
        local confiscated = nil

        local ok, errorValue, captured = Core.Diagnostics.Capture(function()
            Shared.Storage.Transaction(function()
                Shared.Storage.Query(string.format(
                    "INSERT INTO liferp_police(character_id, reason, actor_steamid, actor_character_id, "
                        .. "started_at, expires_at, status) VALUES(%s, %s, %s, %s, %d, %d, %s)",
                    Shared.Storage.Escape(targetCharacter.id), Shared.Storage.Escape(safeReason),
                    Shared.Storage.Escape(actorLabel(actor)), Shared.Storage.Escape(actorCharacter.id),
                    now(), expiresAt, Shared.Storage.Escape(Enums.PoliceStatus.ACTIVE)
                ))
                recordId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))

                if LifeRP.Config.Get("general.arrest_confiscate") then
                    local inventory = Core.Service("Inventory")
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
            Core.Diagnostics.ReportCaptured("Police", "arrest_failed", captured, "police arrest transaction raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "arrest transaction commits or throws a structured police error", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error })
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
        LifeRP.Admin.Audit(actor, "police.arrest", targetCharacter.id, { recordId = recordId, reason = safeReason })
        Core.Service("credits").EarnActivity(actor, "arrest")
        return U.Ok({ recordId = recordId, expiresAt = expiresAt, confiscated = confiscated })
    end)
end

local function release(actor, targetPly, reason, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not IsValid(targetPly) then return U.Err("invalid_target", "Invalid target.") end
    if not hasPolicePower(actor) then return U.Err("not_authorized", "You are not on police duty.") end

    local players = Core.Service("Players")
    local targetCharacter = players.GetCharacter(targetPly)
    if not targetCharacter then return U.Err("target_no_character", "The target has no active character.") end
    local record = activeRecord(targetCharacter.id)
    if not record then return U.Err("not_arrested", "That character is not arrested.") end

    requestId = requestId or Shared.Storage.GenerateId("release")
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return releaseRecord(record, actor, requestId, Enums.PoliceStatus.RELEASED, reason or "Released by police")
end

local function forceReleaseCharacter(characterId, actor, reason, requestId)
    local record = activeRecord(characterId)
    if not record then return U.Err("not_arrested", "That character is not arrested.") end
    requestId = requestId or Shared.Storage.GenerateId("release")
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return releaseRecord(record, actor, requestId, Enums.PoliceStatus.RELEASED, reason or "Released by administration")
end

local function releaseCharacter(actor, characterId, reason, requestId)
    if actor ~= Core.Console and not hasPolicePower(actor) then
        return U.Err("not_authorized", "You are not allowed to release this character.")
    end
    return forceReleaseCharacter(characterId, actor, reason, requestId)
end

local function getActiveRecord(characterId)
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

local function prepareCharacter(characterId)
    local record = activeRecord(characterId)
    if not record then return nil end
    if tonumber(record.expires_at) <= now() then
        local result = releaseRecord(record, Core.Console, "expire_" .. record.id, Enums.PoliceStatus.EXPIRED, "Sentence expired")
        if result.ok then return nil end
        Core.Diagnostics.Report("Police", "prepare_release_failed", result.error and result.error.message or "unknown")
        return getActiveRecord(characterId)
    end
    return getActiveRecord(characterId)
end

local function expireAll()
    local expired = Shared.Storage.Query("SELECT * FROM liferp_police WHERE status = "
        .. Shared.Storage.Escape(Enums.PoliceStatus.ACTIVE) .. " AND expires_at <= " .. now() .. " ORDER BY id ASC LIMIT " .. EXPIRY_BATCH)
    for _, record in ipairs(expired) do
        local requestId = "expire_" .. record.id
        local existing = requestResult(requestId, "police.release")
        if not existing then
            local ok, err, captured = Core.Diagnostics.Capture(releaseRecord, record, Core.Console, requestId, Enums.PoliceStatus.EXPIRED, "Sentence expired")
            if not ok then Core.Diagnostics.ReportCaptured("Police", "expiry_failed", captured, "expiry releaseRecord raised: " .. Core.Diagnostics.ErrorText(captured.error), { requestId = requestId, expected = "releaseRecord completes the expiry release", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
        end
    end
end

Shared.Arrest = arrest
Shared.Release = release
Shared.ReleaseCharacter = releaseCharacter
Shared.ForceReleaseCharacter = forceReleaseCharacter
Shared.GetActiveRecord = getActiveRecord
Shared.SendState = sendState
Shared.PrepareCharacter = prepareCharacter
Shared.ExpireAll = expireAll

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Police.Api("Arrest", arrest)
Police.Api("Release", release)
Police.Api("ReleaseCharacter", releaseCharacter)
Police.RawApi("GetActiveRecord")
Police.Api("GetActiveRecord", getActiveRecord)
Police.RawApi("SendState")
Police.Api("SendState", sendState)

Police.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Police.Health(function()
    return {
        active = (Shared.Storage and tonumber(Shared.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_police WHERE status = '"
            .. Enums.PoliceStatus.ACTIVE .. "'"))) or 0,
    }
end)

Police.Start(function()
    Police.Timer(EXPIRY_TICK, 0, function()
        expireAll()

        local players = Core.Service("Players")
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) and ply:Alive() then
                local character = players.GetCharacter(ply)
                local record = character and activeRecord(character.id)
                if record then
                    local jail = players.GetMapPosition("jail")
                    if jail and ply:GetPos():Distance(jail) > JAIL_RADIUS then
                        players.TeleportTo(ply, "jail")
                        Core.Notify(ply, "You cannot leave the jail area while arrested.", "warning")
                    end
                end
            end
        end
    end)

    Police.Command("arrest", "Arrest a player (police only).", function(ply, args)
        local query = table.concat(args or {}, " ")
        local target, message = findPlayer(ply, query)
        if not target then
            Core.Notify(ply, message or "Player not found.", "error")
            return
        end
        local result = arrest(ply, target, nil, Shared.Storage.GenerateId("arrest"))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Police.Command("release", "Release an arrested player (police only).", function(ply, args)
        local query = table.concat(args or {}, " ")
        local target, message = findPlayer(ply, query)
        if not target then
            Core.Notify(ply, message or "Player not found.", "error")
            return
        end
        local result = release(ply, target, nil, Shared.Storage.GenerateId("release"))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Police.Command("police", "Show your arrest status.", function(ply)
        local players = Core.Service("Players")
        local character = players.GetCharacter(ply)
        local record = character and activeRecord(character.id)
        if record then
            Core.Notify(ply, string.format("Arrested: %s. Release in %d seconds.", record.reason,
                math.max(0, tonumber(record.expires_at) - now())), "warning")
        else
            Core.Notify(ply, "You are not arrested.", "info")
        end
    end)

    Police.Action("police.state", function(ply)
        local players = Core.Service("Players")
        local character = players.GetCharacter(ply)
        local record = character and activeRecord(character.id)
        return U.Ok({
            arrested = record ~= nil,
            reason = record and record.reason or nil,
            expiresAt = record and tonumber(record.expires_at) or nil,
        })
    end, { rate = { max = 8, window = 10 } })

    Police.Action("admin.policeRelease", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.POLICE_MANAGE, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to release characters.")) return end
                local requestId = data.requestId or Shared.Storage.GenerateId("release")
                local ok, result, captured = Core.Diagnostics.Capture(forceReleaseCharacter, data.characterId, ply, data.reason, requestId)
                if not ok then
                    if U.IsThrown(captured.error) then
                        result = U.FromThrown(captured.error)
                    else
                        Core.Diagnostics.ReportCaptured("Police", "release_internal_error", captured,
                            "police force release for character " .. tostring(data.characterId) .. " raised: "
                                .. Core.Diagnostics.ErrorText(captured.error), {
                                characterId = data.characterId,
                                requestId = requestId,
                                expected = "forceReleaseCharacter completes the release transaction",
                                found = Core.Diagnostics.ErrorText(captured.error),
                                error = captured.error,
                            })
                        result = U.Err("internal_error", "The police release failed on the server.")
                    end
                end
                done(result)
            end)
        end
    end, { rate = { max = 4, window = 10 } })
end)
