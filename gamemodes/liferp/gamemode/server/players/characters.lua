-- =========================================================================================================
-- LifeRP / server/players/characters.lua
-- Character creation and selection flow for the players category.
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

local Characters = LifeRP.Core.Extend("players").To("characters")
local Shared = Characters.Category().Shared

local TITLE_MAX_LENGTH = 24
local TITLE_META_PREFIX = "job_title:"
local LICENSE_META_PREFIX = "gun_license:"
local VARIANT_META_PREFIX = "job_variant:"
local CITIZEN_JOB_ID = "citizen"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function sendDomainStates(ply)
    if not IsValid(ply) then return end
    for _, moduleId in ipairs({ "Jobs", "Economy", "Police" }) do
        local service = Core.Service(moduleId)
        local ok, err, captured = Core.Diagnostics.Capture(service.SendState, ply)
        if not ok then Core.Diagnostics.ReportCaptured(moduleId, "send_state_failed", captured, "SendState raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "service.SendState(ply) completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
    end
end

local function resetCharacterOnLeave(characterId)
    if not characterId then return end
    Shared.Storage.Transaction(function()
        Shared.Storage.Query("UPDATE liferp_characters SET job_id = " .. Shared.Storage.Escape(CITIZEN_JOB_ID)
            .. ", revision = revision + 1 WHERE id = " .. Shared.Storage.Escape(characterId))
        Shared.Storage.Query("DELETE FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(TITLE_META_PREFIX .. characterId))
        Shared.Storage.Query("DELETE FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(LICENSE_META_PREFIX .. characterId))
        Shared.Storage.Query("DELETE FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(VARIANT_META_PREFIX .. characterId))
    end)
    Core.Service("Jobs").ClearSessionVariants(characterId)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function listCharacters(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Ok(Shared.characterList(actor))
end

local function selectCharacter(ply, characterId)
    local session = Shared.ensureSession(ply)
    if not session then return U.Err("player_unavailable", "This player cannot use characters.") end
    if type(characterId) ~= "string" or characterId == "" or #characterId > 64 then
        return U.Err("invalid_character", "Invalid character.")
    end
    if not ply:Alive() then
        return U.Err("dead", "Wait until you respawn before switching characters.")
    end

    local row = Shared.currentCharacterRow(characterId)
    if not row or row.steamid ~= session.steamid then
        return U.Err("not_owner", "That character does not belong to this account.")
    end
    if session.characterId == characterId then
        Shared.sendState(ply)
        return U.Ok({ characterId = characterId })
    end
    if session.characterId and session.arrested then
        return U.Err("arrested", "You cannot change characters while arrested.")
    end

    local cooldown = LifeRP.Config.Get("general.character_switch_cooldown")
    if session.characterId and session.lastSwitch > 0 and Shared.now() - session.lastSwitch < cooldown then
        return U.Err("cooldown", "Wait before switching characters again.")
    end

    local previousCharacterId = session.characterId
    if previousCharacterId then resetCharacterOnLeave(previousCharacterId) end

    local inventory = Core.Service("Inventory")
    inventory.SessionCleanup(ply)
    ply:StripWeapons()

    local police = Core.Service("Police")
    local arrestRecord = nil
    local ok, record = pcall(police.PrepareCharacter, characterId)
    if ok then
        arrestRecord = record
    else
        local fallbackOk, fallback = pcall(police.GetActiveRecord, characterId)
        if fallbackOk then arrestRecord = fallback end
    end

    session.generation = session.generation + 1
    session.characterId = row.id
    session.characterName = row.name
    session.jobId = row.job_id
    session.arrested = arrestRecord ~= nil
    session.selectedAt = Shared.now()
    session.lastActive = Shared.now()
    session.lastPosition = ply:GetPos()
    session.deathHandled = false
    session.healReadyAt = 0
    if session.lastSwitch > 0 or session.selectedAt > 0 then
        session.lastSwitch = Shared.now()
    end

    Shared.Storage.Query("UPDATE liferp_characters SET last_seen = " .. Shared.now() .. " WHERE id = " .. Shared.Storage.Escape(row.id))

    ply:Spawn()
    Shared.applyCharacter(ply)
    Shared.sendCharacters(ply, false)
    Shared.sendState(ply)
    sendDomainStates(ply)
    LifeRP.Config.Sync(ply)
    if session.arrested then Core.Notify(ply, "You are in jail. Wait for release.", "warning") end

    Core.Log("Players", "%s selected character %s (%s).", ply:Nick(), row.name, row.id)
    return U.Ok({
        characterId = row.id,
        name = row.name,
        jobId = row.job_id,
        arrested = session.arrested,
    })
end

local function createCharacter(ply, name)
    local session = Shared.ensureSession(ply)
    if not session then return U.Err("player_unavailable", "This player cannot create characters.") end

    local validName, nameError = U.SanitizeName(name)
    if not validName then return U.Err("invalid_name", nameError) end

    local slots = LifeRP.Config.Get("general.character_slots")
    local count = tonumber(Shared.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_characters WHERE steamid = "
        .. Shared.Storage.Escape(session.steamid))) or 0
    if count >= slots then
        return U.Err("character_limit", "This account already has the maximum number of characters.")
    end

    local duplicate = Shared.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_characters WHERE steamid = "
        .. Shared.Storage.Escape(session.steamid) .. " AND lower(name) = " .. Shared.Storage.Escape(string.lower(validName)))
    if tonumber(duplicate) and tonumber(duplicate) > 0 then
        return U.Err("duplicate_name", "That character name already exists on this account.")
    end

    local jobs = LifeRP.Config.Get("jobs")
    local defaultJobId = LifeRP.Config.Get("general.default_job")
    if not Shared.jobById(jobs, defaultJobId) and jobs[1] then defaultJobId = jobs[1].id end
    if not Shared.jobById(jobs, defaultJobId) then
        return U.Err("no_jobs", "No valid job is configured; ask an administrator.")
    end

    local economy = Core.Service("Economy")
    local inventory = Core.Service("Inventory")

    local characterId = Shared.Storage.GenerateId("char")
    local started = Shared.now()
    local startingMoney = LifeRP.Config.Get("general.starting_money")
    local bagCols = LifeRP.Config.Get("inventory.bag_cols")
    local bagRows = LifeRP.Config.Get("inventory.bag_rows")
    local confiscatedCols = LifeRP.Config.Get("inventory.confiscated_cols")
    local confiscatedRows = LifeRP.Config.Get("inventory.confiscated_rows")

    local ok, errorValue, captured = Core.Diagnostics.Capture(function()
        Shared.Storage.Transaction(function()
            Shared.Storage.Query(string.format(
                "INSERT INTO liferp_characters(id, steamid, name, job_id, created_at, last_seen, revision) "
                    .. "VALUES(%s, %s, %s, %s, %d, %d, 0)",
                Shared.Storage.Escape(characterId), Shared.Storage.Escape(session.steamid), Shared.Storage.Escape(validName),
                Shared.Storage.Escape(defaultJobId), started, started
            ))
            economy.CreateCharacterAccount(characterId, startingMoney, "character.create")
            inventory.CreateCharacterContainers(characterId, bagCols, bagRows, confiscatedCols, confiscatedRows)
        end)
    end)

    if not ok then
        if U.IsThrown(errorValue) then return U.FromThrown(errorValue) end
        Core.Diagnostics.ReportCaptured("Players", "character_create_failed", captured, "character creation transaction raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "character creation transaction commits or throws a structured character error", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error })
        return U.Err("database_error", "Could not create the character.")
    end

    Shared.sendCharacters(ply, true)
    return U.Ok({
        characterId = characterId,
        name = validName,
        jobId = defaultJobId,
    })
end

local function createCharacterApi(actor, name)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function() return createCharacter(actor, name) end)
end

local function selectCharacterApi(actor, characterId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function() return selectCharacter(actor, characterId) end)
end

local function metaRow(key)
    return Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(key))
end

local function setMetaValue(key, value)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(key) .. ", " .. Shared.Storage.Escape(value) .. ")")
end

local function getJobTitle(characterId)
    if not characterId then return nil end
    local row = metaRow(TITLE_META_PREFIX .. characterId)
    if not row or row.value == "" then return nil end
    return row.value
end

local function licenseData(characterId)
    local row = metaRow(LICENSE_META_PREFIX .. characterId)
    if not row then return {} end
    local data = Shared.Storage.JsonDecode(row.value, {})
    if type(data) ~= "table" then data = {} end
    return data
end

local function getGunLicense(characterId)
    if not characterId then return nil end
    local status = licenseData(characterId).status
    if status == "requested" or status == "active" then return status end
    return nil
end

local function setGunLicense(characterId, status, actor)
    local data = licenseData(characterId)
    data.status = status
    data.by = actor == Core.Console and "console" or IsValid(actor) and tostring(actor:SteamID64()) or "system"
    data.ts = Shared.now()
    setMetaValue(LICENSE_META_PREFIX .. characterId, Shared.Storage.JsonEncode(data))
    local ply = Shared.GetPlayerByCharacterId(characterId)
    if IsValid(ply) then
        Shared.sendState(ply)
        if status == "active" then
            Core.Notify(ply, "Your gun license was approved.", "success")
        end
    end
    return U.Ok({ characterId = characterId, status = status })
end

local function renameCharacter(actor, name)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local session = Shared.ensureSession(actor)
        if not session or not session.characterId then Shared.throw("no_character", "Select a character first.") end
        local validName, nameError = U.SanitizeName(name)
        if not validName then Shared.throw("invalid_name", nameError) end
        local duplicate = Shared.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_characters WHERE steamid = "
            .. Shared.Storage.Escape(session.steamid) .. " AND lower(name) = "
            .. Shared.Storage.Escape(string.lower(validName)) .. " AND id <> "
            .. Shared.Storage.Escape(session.characterId))
        if tonumber(duplicate) and tonumber(duplicate) > 0 then
            Shared.throw("duplicate_name", "That character name already exists on this account.")
        end
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("UPDATE liferp_characters SET name = " .. Shared.Storage.Escape(validName)
                .. ", revision = revision + 1 WHERE id = " .. Shared.Storage.Escape(session.characterId))
        end)
        session.characterName = validName
        actor:SetNWString("LifeRP.Character", validName)
        Shared.sendState(actor)
        Shared.sendCharacters(actor, false)
        return U.Ok({ name = validName })
    end)
end

local function setJobTitle(actor, title)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local session = Shared.ensureSession(actor)
        if not session or not session.characterId then Shared.throw("no_character", "Select a character first.") end
        local clean = U.SanitizeChat(title or "", TITLE_MAX_LENGTH) or ""
        setMetaValue(TITLE_META_PREFIX .. session.characterId, clean)
        actor:SetNWString("LifeRP.JobTitle", clean)
        Shared.sendState(actor)
        return U.Ok({ title = clean == "" and nil or clean })
    end)
end

local function requestLicense(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local session = Shared.ensureSession(actor)
        if not session or not session.characterId then Shared.throw("no_character", "Select a character first.") end
        if getGunLicense(session.characterId) == "active" then
            return U.Ok({ status = "active" })
        end
        local data = licenseData(session.characterId)
        data.status = "requested"
        data.ts = Shared.now()
        setMetaValue(LICENSE_META_PREFIX .. session.characterId, Shared.Storage.JsonEncode(data))
        local auditOk, auditError = pcall(LifeRP.Admin.Audit, actor, "players.licenseRequest", session.characterId, {})
        if not auditOk then Core.Diagnostics.Report("Players", "audit_failed", tostring(auditError)) end
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) and ply ~= actor
                and (Shared.HasCapability(ply, "police.arrest") or A.Can(ply, Enums.Privilege.PLAYERS_MANAGE)) then
                Core.Notify(ply, string.format("%s requested a gun license.", session.characterName or actor:Nick()), "warning")
            end
        end
        Shared.sendState(actor)
        return U.Ok({ status = "requested" })
    end)
end

Shared.GetJobTitle = getJobTitle
Shared.GetGunLicense = getGunLicense
Shared.SetGunLicense = setGunLicense
Shared.ResetCharacterOnLeave = resetCharacterOnLeave

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Characters.Api("ListCharacters", listCharacters)
Characters.Api("CreateCharacter", createCharacterApi)
Characters.Api("SelectCharacter", selectCharacterApi)
Characters.Api("GetGunLicense", function(characterId)
    if type(characterId) ~= "string" or characterId == "" then return nil end
    return getGunLicense(characterId)
end)
Characters.RawApi("GetGunLicense")

Characters.Start(function()
    Characters.Action("players.characters", function(ply)
        return U.Ok({
            characters = Shared.characterList(ply),
            activeCharacterId = Shared.getSession(ply) and Shared.getSession(ply).characterId or nil,
            slots = LifeRP.Config.Get("general.character_slots"),
        })
    end, { rate = { max = 8, window = 10 } })

    Characters.Action("players.create", function(ply, data)
        local result = createCharacterApi(ply, data and data.name)
        if result.ok then
            result.data.characters = Shared.characterList(ply)
        end
        return result
    end, { rate = { max = 3, window = 30 } })

    Characters.Action("players.select", function(ply, data)
        local result = selectCharacterApi(ply, data and data.characterId)
        if result.ok and result.data then
            result.data.characters = Shared.characterList(ply)
        end
        return result
    end, { rate = { max = 6, window = 10 } })

    Characters.Action("players.rename", function(ply, data)
        return renameCharacter(ply, data and data.name)
    end, { rate = { max = 4, window = 10 } })

    Characters.Action("players.setJobTitle", function(ply, data)
        return setJobTitle(ply, data and data.title)
    end, { rate = { max = 4, window = 10 } })

    Characters.Action("players.requestLicense", function(ply)
        return requestLicense(ply)
    end, { rate = { max = 2, window = 60 } })
end)
