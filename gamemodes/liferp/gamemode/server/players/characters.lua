-- =========================================================================================================
-- LifeRP / server/players/characters.lua
-- Character creation and selection flow for the players category.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Characters = LifeRP.Core.Extend("players").To("characters")
local Shared = Characters.Category().Shared

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function sendDomainStates(ply)
    if not IsValid(ply) then return end
    for _, moduleId in ipairs({ "Jobs", "Economy", "Police" }) do
        local service = Core.Service(moduleId)
        if service and service.SendState then
            local ok, err = pcall(service.SendState, ply)
            if not ok then Core.Diagnostics.Report(moduleId, "send_state_failed", tostring(err)) end
        end
    end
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

    local cooldown = LifeRP.Config.Get("general.character_switch_cooldown") or 0
    if session.characterId and session.lastSwitch > 0 and Shared.now() - session.lastSwitch < cooldown then
        return U.Err("cooldown", "Wait before switching characters again.")
    end

    local inventory = Core.Service("Inventory")
    if inventory and inventory.SessionCleanup then inventory.SessionCleanup(ply) end
    ply:StripWeapons()

    local police = Core.Service("Police")
    local arrestRecord = nil
    if police and police.PrepareCharacter then
        local ok, record = pcall(police.PrepareCharacter, characterId)
        if ok then
            arrestRecord = record
        elseif police.GetActiveRecord then
            local fallbackOk, fallback = pcall(police.GetActiveRecord, characterId)
            if fallbackOk then arrestRecord = fallback end
        end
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
    if LifeRP.Config and LifeRP.Config.Sync then pcall(LifeRP.Config.Sync, ply) end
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

    local slots = LifeRP.Config.Get("general.character_slots") or 1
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

    local jobs = LifeRP.Config.Get("jobs") or {}
    local defaultJobId = LifeRP.Config.Get("general.default_job") or "citizen"
    if not Shared.jobById(jobs, defaultJobId) and jobs[1] then defaultJobId = jobs[1].id end
    if not Shared.jobById(jobs, defaultJobId) then
        return U.Err("no_jobs", "No valid job is configured; ask an administrator.")
    end

    local economy = Core.Service("Economy")
    local inventory = Core.Service("Inventory")
    if not economy or not economy.CreateCharacterAccount or not inventory or not inventory.CreateCharacterContainers then
        return U.Err("module_unavailable", "Character services are unavailable; try again later.")
    end

    local characterId = Shared.Storage.GenerateId("char")
    local started = Shared.now()
    local startingMoney = LifeRP.Config.Get("general.starting_money") or 0
    local bagCols = LifeRP.Config.Get("inventory.bag_cols") or 6
    local bagRows = LifeRP.Config.Get("inventory.bag_rows") or 4
    local confiscatedCols = LifeRP.Config.Get("inventory.confiscated_cols") or 8
    local confiscatedRows = LifeRP.Config.Get("inventory.confiscated_rows") or 8

    local ok, errorValue = pcall(function()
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
        Core.Diagnostics.Report("Players", "character_create_failed", tostring(errorValue))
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

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Characters.Api("ListCharacters", listCharacters)
Characters.Api("CreateCharacter", createCharacterApi)
Characters.Api("SelectCharacter", selectCharacterApi)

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
end)
