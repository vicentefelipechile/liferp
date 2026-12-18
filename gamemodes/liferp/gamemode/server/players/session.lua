-- =========================================================================================================
-- LifeRP / server/players/session.lua
-- Character application and selection flow.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin
local Internal = LifeRP.Modules.Folder("players")
local PLAYERS = LifeRP.Modules.Table("players", "PLAYERS")
local SERVICE = LifeRP.Modules.Table("players", "SERVICE")
local sessions = LifeRP.Modules.Table("players", "sessions")

local IDLE_SCAN_INTERVAL = 20
local POSITION_CHANGE_DISTANCE = 48
local HEAL_RANGE = 150
local HEAL_AMOUNT = 25
local HEAL_COOLDOWN = 20

local function throw(code, message, fields)
    error(U.Thrown(code, message, fields), 0)
end

local function now()
    return os.time()
end

local function isPersistable(ply)
    if not IsValid(ply) then return false end
    -- Bots use their numeric engine SteamID64 too, so server-created bots can
    -- own characters/accounts for testing and debugging.
    local steamid = ply:SteamID64()
    return type(steamid) == "string" and steamid:match("^%d+$") ~= nil
end

local function getSession(ply)
    if not IsValid(ply) then return nil end
    return sessions[ply]
end

local function ensureSession(ply)
    if not isPersistable(ply) then return nil end
    local session = sessions[ply]
    if session then return session end

    session = {
        steamid = ply:SteamID64(),
        generation = 1,
        characterId = nil,
        characterName = nil,
        jobId = nil,
        arrested = false,
        lastActive = now(),
        lastPosition = ply:GetPos(),
        lastSwitch = 0,
        selectedAt = 0,
        healReadyAt = 0,
        deathHandled = false,
    }
    sessions[ply] = session
    return session
end

local function currentCharacterRow(characterId)
    return Internal.Storage.Row("SELECT id, steamid, name, job_id, created_at, last_seen FROM liferp_characters WHERE id = "
        .. Internal.Storage.Escape(characterId))
end

local function jobById(jobs, jobId)
    for _, job in ipairs(jobs or {}) do
        if job.id == jobId then return job end
    end
    return nil
end

local function jobName(jobId)
    local jobs = LifeRP.Config.Get("jobs")
    local job = jobById(jobs, jobId)
    return job and job.name or tostring(jobId or "Unemployed")
end

local function characterList(ply)
    local session = getSession(ply)
    if not session then return {} end
    local rows = Internal.Storage.Query("SELECT c.id, c.name, c.job_id, c.created_at, c.last_seen, a.balance "
        .. "FROM liferp_characters c LEFT JOIN liferp_accounts a ON a.character_id = c.id "
        .. "WHERE c.steamid = " .. Internal.Storage.Escape(session.steamid) .. " ORDER BY c.created_at ASC")
    local list = {}
    for _, row in ipairs(rows) do
        list[#list + 1] = {
            id = row.id,
            name = row.name,
            jobId = row.job_id,
            jobName = jobName(row.job_id),
            balance = tonumber(row.balance) or 0,
            createdAt = tonumber(row.created_at) or 0,
            lastSeen = tonumber(row.last_seen) or 0,
            active = session.characterId == row.id,
        }
    end
    return list
end

local function sendCharacters(ply, open)
    if not IsValid(ply) then return end
    Core.Push(ply, "players.characters", {
        characters = characterList(ply),
        activeCharacterId = getSession(ply) and getSession(ply).characterId or nil,
        slots = LifeRP.Config.Get("general.character_slots"),
        open = open == true,
    })
end

local function sendState(ply)
    if not IsValid(ply) then return end
    local session = getSession(ply)
    if not session or not session.characterId then
        Core.Push(ply, "players.state", { character = nil })
        return
    end
    Core.Push(ply, "players.state", {
        character = {
            id = session.characterId,
            name = session.characterName,
            jobId = session.jobId,
            jobName = jobName(session.jobId),
            arrested = session.arrested,
            idle = SERVICE.IsIdle and SERVICE.IsIdle(ply) or false,
        },
    })
end

local function mapPosition(key)
    local map = game.GetMap()
    local positions = LifeRP.Config.Get("positions.maps")
    local mapData = positions and positions[map]
    local entry = mapData and mapData[key]
    if not entry or type(entry.pos) ~= "table" then return nil end
    local pos = Vector(entry.pos.x, entry.pos.y, entry.pos.z)
    local ang = nil
    if type(entry.ang) == "table" then
        ang = Angle(entry.ang.p, entry.ang.y, entry.ang.r)
    end
    return pos, ang
end

local function applyPosition(ply, key)
    local pos, ang = mapPosition(key)
    if not pos then return false end
    ply:SetPos(pos)
    if ang then ply:SetEyeAngles(ang) end
    return true
end

local function hasJobCapability(ply, capability)
    local session = getSession(ply)
    if not session or not session.characterId then return false end
    local jobs = LifeRP.Config.Get("jobs")
    local job = jobById(jobs, session.jobId)
    if not job or type(job.capabilities) ~= "table" then return false end
    for _, value in ipairs(job.capabilities) do
        if value == capability then return true end
    end
    return false
end

local function canBuild(ply)
    local session = getSession(ply)
    if session and session.arrested then return false end
    -- Basic construction is a common rule for active characters, not a job capability.
    if session and session.characterId and IsValid(ply) and ply:Alive() then return true end
    return A.Can(ply, Enums.Privilege.SANDBOX_BUILD)
end

local function canGiveWeapon(class)
    return U.HasWeaponClass(class)
end

local function giveLoadout(ply)
    if not IsValid(ply) or not ply:Alive() then return end
    local session = getSession(ply)
    if not session or not session.characterId then
        ply:StripWeapons()
        return
    end
    if session.arrested then
        ply:StripWeapons()
        return
    end

    if canBuild(ply) then
        for _, class in ipairs({ "gmod_tool", "weapon_physgun", "weapon_physcannon" }) do
            if canGiveWeapon(class) and not ply:HasWeapon(class) then ply:Give(class) end
        end
    else
        local jobs = LifeRP.Config.Get("jobs")
        local job = jobById(jobs, session.jobId)
        if job and type(job.tools) == "table" then
            local wantTool, wantPhysgun = false, false
            for _, tool in ipairs(job.tools) do
                if tool == "physgun" then wantPhysgun = true else wantTool = true end
            end
            if wantTool and canGiveWeapon("gmod_tool") and not ply:HasWeapon("gmod_tool") then ply:Give("gmod_tool") end
            if wantPhysgun and canGiveWeapon("weapon_physgun") and not ply:HasWeapon("weapon_physgun") then ply:Give("weapon_physgun") end
        end
    end

    local inventory = Core.Service("Inventory")
    if inventory and inventory.SyncEquipment then inventory.SyncEquipment(ply) end
end

local function applyCharacter(ply)
    local session = getSession(ply)
    if not session or not session.characterId then
        ply:StripWeapons()
        return
    end

    ply:SetNWString("LifeRP.Character", session.characterName or "Unknown")
    ply:SetNWString("LifeRP.Job", session.jobId or "citizen")
    ply:SetMaxHealth(100)
    ply:SetHealth(100)
    ply:SetArmor(0)

    ply:StripWeapons()
    giveLoadout(ply)

    if session.arrested then
        applyPosition(ply, "jail")
    else
        applyPosition(ply, "spawn")
    end

    timer.Simple(0.2, function()
        if IsValid(ply) and getSession(ply) == session and session.characterId then
            giveLoadout(ply)
        end
    end)
end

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

local function selectCharacter(ply, characterId)
    local session = ensureSession(ply)
    if not session then return U.Err("player_unavailable", "This player cannot use characters.") end
    if type(characterId) ~= "string" or characterId == "" or #characterId > 64 then
        return U.Err("invalid_character", "Invalid character.")
    end
    if not ply:Alive() then
        return U.Err("dead", "Wait until you respawn before switching characters.")
    end

    local row = currentCharacterRow(characterId)
    if not row or row.steamid ~= session.steamid then
        return U.Err("not_owner", "That character does not belong to this account.")
    end
    if session.characterId == characterId then
        sendState(ply)
        return U.Ok({ characterId = characterId })
    end
    if session.characterId and session.arrested then
        return U.Err("arrested", "You cannot change characters while arrested.")
    end

    local cooldown = LifeRP.Config.Get("general.character_switch_cooldown") or 0
    if session.characterId and session.lastSwitch > 0 and now() - session.lastSwitch < cooldown then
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
    session.selectedAt = now()
    session.lastActive = now()
    session.lastPosition = ply:GetPos()
    session.deathHandled = false
    session.healReadyAt = 0
    if session.lastSwitch > 0 or session.selectedAt > 0 then
        session.lastSwitch = now()
    end

    Storage.Query("UPDATE liferp_characters SET last_seen = " .. now() .. " WHERE id = " .. Storage.Escape(row.id))

    ply:Spawn()
    applyCharacter(ply)
    sendCharacters(ply, false)
    sendState(ply)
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
    local session = ensureSession(ply)
    if not session then return U.Err("player_unavailable", "This player cannot create characters.") end

    local validName, nameError = U.SanitizeName(name)
    if not validName then return U.Err("invalid_name", nameError) end

    local slots = LifeRP.Config.Get("general.character_slots") or 1
    local count = tonumber(Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_characters WHERE steamid = "
        .. Storage.Escape(session.steamid))) or 0
    if count >= slots then
        return U.Err("character_limit", "This account already has the maximum number of characters.")
    end

    local duplicate = Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_characters WHERE steamid = "
        .. Storage.Escape(session.steamid) .. " AND lower(name) = " .. Storage.Escape(string.lower(validName)))
    if tonumber(duplicate) and tonumber(duplicate) > 0 then
        return U.Err("duplicate_name", "That character name already exists on this account.")
    end

    local jobs = LifeRP.Config.Get("jobs") or {}
    local defaultJobId = LifeRP.Config.Get("general.default_job") or "citizen"
    if not jobById(jobs, defaultJobId) and jobs[1] then defaultJobId = jobs[1].id end
    if not jobById(jobs, defaultJobId) then
        return U.Err("no_jobs", "No valid job is configured; ask an administrator.")
    end

    local economy = Core.Service("Economy")
    local inventory = Core.Service("Inventory")
    if not economy or not economy.CreateCharacterAccount or not inventory or not inventory.CreateCharacterContainers then
        return U.Err("module_unavailable", "Character services are unavailable; try again later.")
    end

    local characterId = Storage.GenerateId("char")
    local started = now()
    local startingMoney = LifeRP.Config.Get("general.starting_money") or 0
    local bagCols = LifeRP.Config.Get("inventory.bag_cols") or 6
    local bagRows = LifeRP.Config.Get("inventory.bag_rows") or 4
    local confiscatedCols = LifeRP.Config.Get("inventory.confiscated_cols") or 8
    local confiscatedRows = LifeRP.Config.Get("inventory.confiscated_rows") or 8

    local ok, errorValue = pcall(function()
        Storage.Transaction(function()
            Storage.Query(string.format(
                "INSERT INTO liferp_characters(id, steamid, name, job_id, created_at, last_seen, revision) "
                    .. "VALUES(%s, %s, %s, %s, %d, %d, 0)",
                Storage.Escape(characterId), Storage.Escape(session.steamid), Storage.Escape(validName),
                Storage.Escape(defaultJobId), started, started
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

    sendCharacters(ply, true)
    return U.Ok({
        characterId = characterId,
        name = validName,
        jobId = defaultJobId,
    })
end

LifeRP.Modules.Define("players", {
    now = now,
    isPersistable = isPersistable,
    getSession = getSession,
    ensureSession = ensureSession,
    currentCharacterRow = currentCharacterRow,
    jobById = jobById,
    characterList = characterList,
    sendCharacters = sendCharacters,
    sendState = sendState,
    mapPosition = mapPosition,
    applyPosition = applyPosition,
    hasJobCapability = hasJobCapability,
    giveLoadout = giveLoadout,
    applyCharacter = applyCharacter,
    selectCharacter = selectCharacter,
    createCharacter = createCharacter,
    IDLE_SCAN_INTERVAL = IDLE_SCAN_INTERVAL,
    POSITION_CHANGE_DISTANCE = POSITION_CHANGE_DISTANCE,
    HEAL_RANGE = HEAL_RANGE,
    HEAL_AMOUNT = HEAL_AMOUNT,
    HEAL_COOLDOWN = HEAL_COOLDOWN,
})

