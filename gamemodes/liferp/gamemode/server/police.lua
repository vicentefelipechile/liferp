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


-- =========================================================================================================
-- Wanted, warrants, demotions and the weapon checker
-- =========================================================================================================

local function hasMayorPower(actor)
    if not IsValid(actor) then return false end
    return Core.Service("Players").HasCapability(actor, "mayor.manage") == true
end

local function hasChiefPower(actor)
    if not IsValid(actor) then return false end
    return Core.Service("Players").HasCapability(actor, "police.chief") == true
end

local function wantedRow(characterId)
    if not characterId then return nil end
    local row = Shared.Storage.Row("SELECT * FROM liferp_wanted WHERE character_id = " .. Shared.Storage.Escape(characterId))
    if row and tonumber(row.expires_at) <= now() then
        Shared.Storage.Query("DELETE FROM liferp_wanted WHERE character_id = " .. Shared.Storage.Escape(characterId))
        return nil
    end
    return row
end

local function setWanted(actor, targetPly, reason, duration, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not IsValid(targetPly) then return U.Err("invalid_target", "Invalid target.") end
    requestId = requestId or Shared.Storage.GenerateId("wanted")
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = requestResult(requestId, "police.wanted")
        if existing then return existing end
        if not LifeRP.Config.Get("police.enabled") then throw("police_disabled", "Police actions are disabled.") end
        if not hasPolicePower(actor) then throw("not_authorized", "You are not on police duty.") end
        local players = Core.Service("Players")
        local targetCharacter = players.GetCharacter(targetPly)
        if not targetCharacter then throw("target_no_character", "The target has no active character.") end
        if not targetPly:Alive() then throw("target_dead", "The target is not alive.") end
        if activeRecord(targetCharacter.id) then throw("already_arrested", "The target is already arrested.") end
        local safeReason = U.SanitizeChat(reason or "Wanted by police", 120) or "Wanted by police"
        local seconds = U.ToInt(duration, 10, 3600) or tonumber(LifeRP.Config.Get("police.wanted_duration")) or 120
        local expiresAt = now() + seconds
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("INSERT OR REPLACE INTO liferp_wanted(character_id, reason, actor_steamid, started_at, expires_at) VALUES("
                .. Shared.Storage.Escape(targetCharacter.id) .. ", " .. Shared.Storage.Escape(safeReason) .. ", "
                .. Shared.Storage.Escape(actorLabel(actor)) .. ", " .. now() .. ", " .. expiresAt .. ")")
            storeRequest(requestId, "police.wanted", actor, targetCharacter.id, { expiresAt = expiresAt, seconds = seconds })
        end)
        Core.Notify(targetPly, string.format("You are wanted: %s (%d seconds).", safeReason, seconds), "warning")
        Core.Notify(actor, string.format("%s is now wanted for %d seconds.", targetPly:Nick(), seconds), "success")
        sendState(targetPly)
        return U.Ok({ characterId = targetCharacter.id, expiresAt = expiresAt, seconds = seconds })
    end)
end

local function clearWanted(actor, targetPly, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not IsValid(targetPly) then return U.Err("invalid_target", "Invalid target.") end
    requestId = requestId or Shared.Storage.GenerateId("unwant")
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = requestResult(requestId, "police.unwant")
        if existing then return existing end
        if not hasPolicePower(actor) then throw("not_authorized", "You are not on police duty.") end
        local targetCharacter = Core.Service("Players").GetCharacter(targetPly)
        if not targetCharacter then throw("target_no_character", "The target has no active character.") end
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("DELETE FROM liferp_wanted WHERE character_id = " .. Shared.Storage.Escape(targetCharacter.id))
            storeRequest(requestId, "police.unwant", actor, targetCharacter.id, {})
        end)
        Core.Notify(targetPly, "You are no longer wanted.", "success")
        Core.Notify(actor, string.format("%s is no longer wanted.", targetPly:Nick()), "success")
        sendState(targetPly)
        return U.Ok({ characterId = targetCharacter.id })
    end)
end

local function expireWanted()
    local rows = Shared.Storage.Query("SELECT * FROM liferp_wanted WHERE expires_at <= " .. now() .. " LIMIT " .. EXPIRY_BATCH)
    if not rows or #rows == 0 then return end
    local players = Core.Service("Players")
    for _, row in ipairs(rows) do
        Shared.Storage.Query("DELETE FROM liferp_wanted WHERE character_id = " .. Shared.Storage.Escape(row.character_id))
        local ply = players.GetPlayerByCharacterId(row.character_id)
        if IsValid(ply) then
            Core.Notify(ply, "Your wanted status expired.", "info")
            sendState(ply)
        end
    end
end

local function activeWarrantRow(targetCharacterId)
    if not targetCharacterId then return nil end
    return Shared.Storage.Row("SELECT * FROM liferp_warrants WHERE target_character_id = "
        .. Shared.Storage.Escape(targetCharacterId) .. " AND served = 0 AND expires_at > " .. now()
        .. " ORDER BY expires_at DESC LIMIT 1")
end

local function issueWarrant(actor, targetPly, reason, duration, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not IsValid(targetPly) then return U.Err("invalid_target", "Invalid target.") end
    requestId = requestId or Shared.Storage.GenerateId("warrant")
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = requestResult(requestId, "police.warrant")
        if existing then return existing end
        if not LifeRP.Config.Get("police.enabled") then throw("police_disabled", "Police actions are disabled.") end
        if not hasPolicePower(actor) and not hasMayorPower(actor) then throw("not_authorized", "You cannot issue warrants.") end
        local players = Core.Service("Players")
        local actorCharacter = players.GetCharacter(actor)
        local targetCharacter = players.GetCharacter(targetPly)
        if not targetCharacter then throw("target_no_character", "The target has no active character.") end
        local safeReason = U.SanitizeChat(reason or "Property search", 120) or "Property search"
        local seconds = U.ToInt(duration, 30, 3600) or tonumber(LifeRP.Config.Get("police.warrant_duration")) or 300
        local expiresAt = now() + seconds
        local warrantId
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("INSERT INTO liferp_warrants(target_character_id, reason, issuer_steamid, issuer_character_id, issued_at, expires_at, served) VALUES("
                .. Shared.Storage.Escape(targetCharacter.id) .. ", " .. Shared.Storage.Escape(safeReason) .. ", "
                .. Shared.Storage.Escape(actorLabel(actor)) .. ", " .. Shared.Storage.Escape(actorCharacter and actorCharacter.id or "") .. ", "
                .. now() .. ", " .. expiresAt .. ", 0)")
            warrantId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))
            storeRequest(requestId, "police.warrant", actor, targetCharacter.id, { warrantId = warrantId, expiresAt = expiresAt })
        end)
        Core.Notify(actor, string.format("Warrant issued for %s (%d seconds).", targetPly:Nick(), seconds), "success")
        Core.Notify(targetPly, "A search warrant was issued for your property.", "warning")
        return U.Ok({ warrantId = warrantId, characterId = targetCharacter.id, expiresAt = expiresAt })
    end)
end

local function hasActiveWarrant(actor, targetCharacterId)
    if not IsValid(actor) then return nil end
    if not hasPolicePower(actor) and not hasMayorPower(actor) then return nil end
    return activeWarrantRow(targetCharacterId)
end

local function serveWarrant(warrantId)
    warrantId = tonumber(warrantId)
    if not warrantId then return end
    Shared.Storage.Query("UPDATE liferp_warrants SET served = 1 WHERE id = " .. warrantId)
end

local DEMOTE_GROUPS = {
    cops = { police = true, police_chief = true, mayor = true },
    criminals = { criminal = true, hitman = true, gun_dealer = true },
}

local function demoteGroupForJob(jobId)
    for groupName, jobs in pairs(DEMOTE_GROUPS) do
        if jobs[jobId] then return groupName end
    end
    return nil
end

local function demoteInternal(actor, targetPly, reason)
    local players = Core.Service("Players")
    local targetCharacter = players.GetCharacter(targetPly)
    if not targetCharacter then return U.Err("no_character", "The target has no active character.") end
    local groupName = demoteGroupForJob(targetCharacter.jobId)
    local banSeconds = tonumber(LifeRP.Config.Get("police.demote_ban_time")) or 120
    local bansUntil = now() + banSeconds
    Shared.Storage.Transaction(function()
        if groupName then
            for jobId in pairs(DEMOTE_GROUPS[groupName]) do
                Shared.Storage.Query("INSERT OR REPLACE INTO liferp_job_bans(character_id, job_id, until) VALUES("
                    .. Shared.Storage.Escape(targetCharacter.id) .. ", " .. Shared.Storage.Escape(jobId) .. ", " .. bansUntil .. ")")
            end
        end
    end)
    players.RefreshJob(targetPly, "citizen")
    players.RefreshLoadout(targetPly)
    Core.Notify(targetPly, string.format("You were demoted to Citizen: %s", reason), "warning")
    return U.Ok({ characterId = targetCharacter.id, group = groupName, bansUntil = groupName and bansUntil or nil })
end

local function canDemote(actor)
    if not IsValid(actor) then return false end
    return hasMayorPower(actor) or hasChiefPower(actor)
end

local function demotePlayer(actor, targetPly, reason)
    if not IsValid(actor) or not IsValid(targetPly) then return U.Err("invalid_actor", "Invalid player.") end
    if not canDemote(actor) then return U.Err("not_authorized", "Only the mayor or police chief can demote.") end
    if actor == targetPly then return U.Err("self_demote", "You cannot demote yourself.") end
    return demoteInternal(actor, targetPly, U.SanitizeChat(reason or "Demoted", 120) or "Demoted")
end

local demoteVote = nil

local function startDemoteVote(actor, targetPly, reason)
    if not IsValid(actor) or not IsValid(targetPly) then return U.Err("invalid_actor", "Invalid player.") end
    if actor == targetPly then return U.Err("self_vote", "You cannot start a vote on yourself.") end
    if not LifeRP.Config.Get("police.demote_vote_open") then return U.Err("vote_disabled", "Demote votes are disabled on this server.") end
    if not Core.Service("Players").GetCharacter(actor) then return U.Err("no_character", "Select a character first.") end
    if demoteVote then return U.Err("vote_in_progress", "A demote vote is already in progress.") end
    local targetCharacter = Core.Service("Players").GetCharacter(targetPly)
    if not targetCharacter then return U.Err("no_character", "The target has no active character.") end
    demoteVote = {
        targetCharacterId = targetCharacter.id,
        reason = U.SanitizeChat(reason or "Demote vote", 120) or "Demote vote",
        endsAt = now() + 20,
        votes = {},
    }
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            Core.Notify(ply, string.format("Demote vote: %s? Type /vote yes or /vote no (20 seconds).", targetPly:Nick()), "warning")
        end
    end
    return U.Ok({ characterId = targetCharacter.id, endsAt = demoteVote.endsAt })
end

local function castDemoteVote(ply, choice)
    if not demoteVote then return U.Err("no_vote", "There is no demote vote in progress.") end
    local character = Core.Service("Players").GetCharacter(ply)
    if not character then return U.Err("no_character", "Select a character first.") end
    if character.id == demoteVote.targetCharacterId then return U.Err("self_vote", "You cannot vote on your own demotion.") end
    demoteVote.votes[character.id] = choice == "yes"
    Core.Notify(ply, "Vote recorded.", "success")
    return U.Ok({ vote = choice })
end

local function checkDemoteVote()
    if not demoteVote or now() < demoteVote.endsAt then return end
    local vote = demoteVote
    demoteVote = nil
    local yes, no = 0, 0
    for _, value in pairs(vote.votes) do
        if value then yes = yes + 1 else no = no + 1 end
    end
    local targetPly = Core.Service("Players").GetPlayerByCharacterId(vote.targetCharacterId)
    if yes > no and yes > 0 and IsValid(targetPly) then
        demoteInternal(Core.Console, targetPly, vote.reason)
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) then Core.Notify(ply, "The demote vote passed.", "warning") end
        end
    else
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) then Core.Notify(ply, "The demote vote failed.", "info") end
        end
    end
end

local CHECKER_LEGAL_WEAPONS = {
    gmod_tool = true, weapon_physgun = true, weapon_physcannon = true,
    gmod_camera = true, liferp_pocket = true, liferp_keys = true, weapon_empty_hands = true, fesi_moneygiver = true,
    liferp_weaponchecker = true, liferp_inventory_inspector = true,
}

local function jobWeaponSet(jobId)
    local set = {}
    for _, job in ipairs(LifeRP.Config.Get("jobs") or {}) do
        if type(job) == "table" and job.id == jobId and type(job.weapons) == "table" then
            for _, class in ipairs(job.weapons) do set[class] = true end
        end
    end
    return set
end

local function legalWeaponSet(jobId)
    local set = {}
    for class in pairs(CHECKER_LEGAL_WEAPONS) do set[class] = true end
    for _, class in ipairs(LifeRP.Config.Get("players.default_weapons") or {}) do set[class] = true end
    for class in pairs(jobWeaponSet(jobId)) do set[class] = true end
    return set
end

local function weaponDisplayName(class)
    local entries = list.Get("Weapon")
    local entry = entries and entries[class]
    if entry and entry.PrintName and entry.PrintName ~= "" then return entry.PrintName end
    return tostring(class)
end

-- Weapon checker: only checks the user's own carried weapons and inventory for
-- weapons outside the legal catalog. It never scans or modifies other players.
local function checkWeapons(actor, targetPly)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if targetPly ~= nil and targetPly ~= actor then
        return U.Err("not_allowed", "The weapon checker only checks your own inventory.")
    end
    if not hasPolicePower(actor) then return U.Err("not_authorized", "Only police can use the weapon checker.") end
    local players = Core.Service("Players")
    local character = players.GetCharacter(actor)
    if not character then return U.Err("no_character", "Select a character first.") end

    local legal = legalWeaponSet(character.jobId)
    local found, seen = {}, {}
    local function checkClass(class)
        if type(class) ~= "string" or class == "" or legal[class] or seen[class] then return end
        seen[class] = true
        found[#found + 1] = { class = class, name = weaponDisplayName(class) }
    end

    for _, wep in ipairs(actor:GetWeapons()) do
        if IsValid(wep) then checkClass(wep:GetClass()) end
    end

    local inventory = Core.Service("Inventory")
    if inventory and inventory.SnapshotCharacter then
        local ok, snapshot = pcall(inventory.SnapshotCharacter, character.id)
        if ok and type(snapshot) == "table" then
            for _, bucket in ipairs({ snapshot.equipment or {}, snapshot.items or {}, snapshot.recovery or {} }) do
                for _, item in ipairs(bucket) do
                    if type(item) == "table" and type(item.weaponClass) == "string" and item.weaponClass ~= "" then
                        checkClass(item.weaponClass)
                    end
                end
            end
        end
    end

    local names = {}
    for _, entry in ipairs(found) do names[#names + 1] = entry.name end
    local hasIllegal = #found > 0
    local message = hasIllegal
        and string.format("Tienes %d arma(s) catalogada(s) como ilegal(es): %s", #found, table.concat(names, ", "))
        or "No tienes armas catalogadas como ilegales."
    return U.Ok({ hasIllegal = hasIllegal, illegal = found, message = message })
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
    local wanted = wantedRow(character.id)
    Core.Push(ply, "police.state", {
        wanted = wanted ~= nil,
        wantedReason = wanted and wanted.reason or nil,
        wantedExpiresAt = wanted and tonumber(wanted.expires_at) or nil,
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
            Core.Notify(ply, "Some confiscated items did not fit in your bag and were moved to recovery.", "warning")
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
        if LifeRP.Config.Get("police.need_wanted_for_arrest") and not wantedRow(targetCharacter.id) then
            throw("not_wanted", "The target is not wanted.")
        end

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
                Shared.Storage.Query("DELETE FROM liferp_wanted WHERE character_id = " .. Shared.Storage.Escape(targetCharacter.id))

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
    Shared.Storage.Query("DELETE FROM liferp_warrants WHERE target_character_id = " .. Shared.Storage.Escape(characterId) .. " AND served = 0")
    local record = activeRecord(characterId)
    if not record then return nil end
    local expired = tonumber(record.expires_at) <= now()
    local result = releaseRecord(record, Core.Console, (expired and "expire_" or "leave_") .. record.id,
        expired and Enums.PoliceStatus.EXPIRED or Enums.PoliceStatus.RELEASED,
        expired and "Sentence expired" or "Released on reconnect")
    if result.ok then return nil end
    Core.Diagnostics.Report("Police", "prepare_release_failed", result.error and result.error.message or "unknown")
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
Shared.SetWanted = setWanted
Shared.ClearWanted = clearWanted
Shared.WantedRow = wantedRow
Shared.IssueWarrant = issueWarrant
Shared.HasActiveWarrant = hasActiveWarrant
Shared.ServeWarrant = serveWarrant
Shared.CheckWeapons = checkWeapons
Shared.CastDemoteVote = castDemoteVote

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Police.Api("Arrest", arrest)
Police.Api("Release", release)
Police.Api("ReleaseCharacter", releaseCharacter)
Police.Api("SetWanted", setWanted)
Police.Api("ClearWanted", clearWanted)
Police.Api("IssueWarrant", issueWarrant)
Police.RawApi("HasActiveWarrant")
Police.Api("HasActiveWarrant", hasActiveWarrant)
Police.Api("ServeWarrant", serveWarrant)
Police.Api("CheckWeapons", checkWeapons)
Police.Api("CastDemoteVote", castDemoteVote)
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
        expireWanted()
        checkDemoteVote()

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

    Police.Command("wanted", "Mark a player wanted (police only). Usage: /wanted <name> [seconds] <reason>", function(ply, args)
        local seconds = U.ToInt(args[2], 10, 3600)
        local reason = seconds and table.concat(args or {}, " ", 3) or table.concat(args or {}, " ", 2)
        local target, message = findPlayer(ply, args[1])
        if not target then Core.Notify(ply, message or "Player not found.", "error") return end
        local result = setWanted(ply, target, reason ~= "" and reason or nil, seconds, Shared.Storage.GenerateId("wanted"))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Police.Command("unwant", "Clear a player's wanted status (police only).", function(ply, args)
        local target, message = findPlayer(ply, table.concat(args or {}, " "))
        if not target then Core.Notify(ply, message or "Player not found.", "error") return end
        local result = clearWanted(ply, target, Shared.Storage.GenerateId("unwant"))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Police.Command("warrant", "Issue a search warrant (police/mayor only). Usage: /warrant <name> <reason>", function(ply, args)
        local target, message = findPlayer(ply, args[1])
        if not target then Core.Notify(ply, message or "Player not found.", "error") return end
        local reason = table.concat(args or {}, " ", 2)
        local result = issueWarrant(ply, target, reason ~= "" and reason or nil, nil, Shared.Storage.GenerateId("warrant"))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Police.Command("demote", "Demote a player to Citizen (mayor/police chief: direct; anyone else: starts a vote). Usage: /demote <name> <reason>", function(ply, args)
        local target, message = findPlayer(ply, args[1])
        if not target then Core.Notify(ply, message or "Player not found.", "error") return end
        local reason = table.concat(args or {}, " ", 2)
        local result = canDemote(ply)
            and demotePlayer(ply, target, reason ~= "" and reason or nil)
            or startDemoteVote(ply, target, reason ~= "" and reason or nil)
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Police.Command("demotevote", "Start a demote vote. Usage: /demotevote <name> <reason>", function(ply, args)
        local target, message = findPlayer(ply, args[1])
        if not target then Core.Notify(ply, message or "Player not found.", "error") return end
        local reason = table.concat(args or {}, " ", 2)
        local result = startDemoteVote(ply, target, reason ~= "" and reason or nil)
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Police.Command("vote", "Vote yes/no in the current demote vote.", function(ply, args)
        local choice = string.lower(args[1] or "")
        if choice ~= "yes" and choice ~= "no" then
            Core.Notify(ply, "Usage: /vote yes|no", "warning")
            return
        end
        local result = castDemoteVote(ply, choice)
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Police.Command("checkweapons", "Check your own inventory for illegal weapons (police only).", function(ply)
        local result = checkWeapons(ply, ply)
        if not result.ok then
            Core.Notify(ply, result.error.message, "error")
        else
            Core.Notify(ply, result.data.message, result.data.hasIllegal and "warning" or "success")
        end
    end)

    hook.Add("CanPlayerSuicide", "LifeRP_PoliceWantedSuicide", function(ply)
        local character = Core.Service("Players").GetCharacter(ply)
        if character and wantedRow(character.id) then return false end
    end)

    hook.Add("PlayerSpawn", "LifeRP_PoliceWantedClear", function(ply)
        local character = Core.Service("Players").GetCharacter(ply)
        if character and wantedRow(character.id) then
            Shared.Storage.Query("DELETE FROM liferp_wanted WHERE character_id = " .. Shared.Storage.Escape(character.id))
            sendState(ply)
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
