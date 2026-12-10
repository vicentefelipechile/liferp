-- =========================================================================================================
-- LifeRP / server/players.lua
-- Character identity, session state, spawns, death policy, idle detection and healing.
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

local PLAYERS = {}
local SERVICE = {}
local Storage
local sessions = {}
local IDLE_SCAN_INTERVAL = 20
local POSITION_CHANGE_DISTANCE = 48
local HEAL_RANGE = 150
local HEAL_AMOUNT = 25
local HEAL_COOLDOWN = 20

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function throw(code, message, fields)
    error(U.Thrown(code, message, fields), 0)
end

local function now()
    return os.time()
end

local function isPersistable(ply)
    if not IsValid(ply) or ply:IsBot() then return false end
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
    return Storage.Row("SELECT id, steamid, name, job_id, created_at, last_seen FROM liferp_characters WHERE id = "
        .. Storage.Escape(characterId))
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
    local rows = Storage.Query("SELECT c.id, c.name, c.job_id, c.created_at, c.last_seen, a.balance "
        .. "FROM liferp_characters c LEFT JOIN liferp_accounts a ON a.character_id = c.id "
        .. "WHERE c.steamid = " .. Storage.Escape(session.steamid) .. " ORDER BY c.created_at ASC")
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
    if hasJobCapability(ply, "sandbox.build") then return true end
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

local function updateLastSeen(characterId)
    if not characterId then return end
    pcall(function()
        Storage.Query("UPDATE liferp_characters SET last_seen = " .. now() .. " WHERE id = " .. Storage.Escape(characterId))
    end)
end

local function dropOnDeath(ply)
    local session = getSession(ply)
    if not session or not session.characterId or session.deathHandled then return end
    session.deathHandled = true
    if not LifeRP.Config.Get("general.death_drop") then return end

    local inventory = Core.Service("Inventory")
    if inventory and inventory.DropAll then
        local ok, result = pcall(inventory.DropAll, ply, "death")
        if not ok or (type(result) == "table" and result.ok == false) then
            Core.Diagnostics.Report("Players", "death_drop_failed", tostring(ok and result.error and result.error.message or result))
            Core.Notify(ply, "Your inventory could not be dropped; it remains stored.", "error")
        elseif type(result) == "table" and result.data and (result.data.failed or 0) > 0 then
            Core.Notify(ply, "Some items could not be dropped. They remain stored or pending reconciliation.", "warning")
        end
        if ok and type(result) == "table" and result.data and (result.data.recovered or 0) > 0 then
            Core.Notify(ply, "World item capacity was reached. Some items were moved to recovery; contact an administrator.", "warning")
        end
    end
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

function PLAYERS.Heal(actor, targetPly)
    if not IsValid(actor) or not IsValid(targetPly) then
        return U.Err("invalid_target", "Invalid target.")
    end
    local session = getSession(actor)
    if not session or not session.characterId then
        return U.Err("no_character", "Select a character first.")
    end
    if not hasJobCapability(actor, "players.heal") then
        return U.Err("not_authorized", "Only medical jobs can heal.")
    end
    if not targetPly:Alive() then
        return U.Err("target_dead", "The target is not alive.")
    end
    if actor:GetPos():Distance(targetPly:GetPos()) > HEAL_RANGE then
        return U.Err("too_far", "The target is too far away.")
    end
    if now() < session.healReadyAt then
        return U.Err("cooldown", "You are not ready to heal yet.")
    end
    if targetPly:Health() >= targetPly:GetMaxHealth() then
        return U.Err("full_health", "The target is already at full health.")
    end

    session.healReadyAt = now() + HEAL_COOLDOWN
    targetPly:SetHealth(math.min(targetPly:GetMaxHealth(), targetPly:Health() + HEAL_AMOUNT))
    Core.Notify(actor, "You healed " .. targetPly:Nick() .. ".", "success")
    Core.Notify(targetPly, actor:Nick() .. " healed you.", "success")
    return U.Ok(true)
end

-- =========================================================================================================
-- Service
-- =========================================================================================================

SERVICE.GetSession = function(ply) return getSession(ply) end
SERVICE.GetCharacterId = function(ply)
    local session = getSession(ply)
    return session and session.characterId or nil
end
SERVICE.GetCharacter = function(ply)
    local session = getSession(ply)
    if not session or not session.characterId then return nil end
    return {
        id = session.characterId,
        name = session.characterName,
        jobId = session.jobId,
        arrested = session.arrested,
    }
end
SERVICE.GetCharacterById = function(characterId)
    local row = currentCharacterRow(characterId)
    if not row then return nil end
    return {
        id = row.id,
        steamid = row.steamid,
        name = row.name,
        jobId = row.job_id,
    }
end
SERVICE.GetPlayerByCharacterId = function(characterId)
    for ply, session in pairs(sessions) do
        if IsValid(ply) and session.characterId == characterId then return ply end
    end
    return nil
end
SERVICE.HasCapability = function(ply, capability) return PLAYERS.HasCapability(ply, capability) end
SERVICE.SendState = function(ply) sendState(ply) end
SERVICE.SendCharacters = function(ply, open) sendCharacters(ply, open) end
SERVICE.Touch = function(ply)
    local session = getSession(ply)
    if session then session.lastActive = now() end
end
SERVICE.IsIdle = function(ply)
    local session = getSession(ply)
    if not session then return true end
    local threshold = LifeRP.Config.Get("players.idle_seconds") or 900
    return now() - session.lastActive >= threshold
end
SERVICE.GetMapPosition = function(key) return mapPosition(key) end
SERVICE.TeleportTo = function(ply, key)
    if not IsValid(ply) then return false end
    return applyPosition(ply, key)
end
SERVICE.ApplyPosition = function(ply, key) return applyPosition(ply, key) end
SERVICE.RefreshJob = function(ply, jobId)
    local session = getSession(ply)
    if not session then return false end
    session.jobId = jobId
    ply:SetNWString("LifeRP.Job", jobId or "citizen")
    sendState(ply)
    return true
end
SERVICE.SetArrested = function(ply, arrested)
    local session = getSession(ply)
    if not session then return false end
    session.arrested = arrested == true
    sendState(ply)
    return true
end
SERVICE.GiveLoadout = function(ply) giveLoadout(ply) end
SERVICE.RefreshLoadout = function(ply)
    if not IsValid(ply) then return end
    for _, class in ipairs({ "gmod_tool", "weapon_physgun", "weapon_physcannon" }) do
        ply:StripWeapon(class)
    end
    giveLoadout(ply)
end
SERVICE.ApplyCharacter = function(ply) applyCharacter(ply) end
SERVICE.IsPersistable = function(ply) return isPersistable(ply) end

-- =========================================================================================================
-- Public API
-- =========================================================================================================

function PLAYERS.ListCharacters(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Ok(characterList(actor))
end

function PLAYERS.CreateCharacter(actor, name)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function() return createCharacter(actor, name) end)
end

function PLAYERS.SelectCharacter(actor, characterId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function() return selectCharacter(actor, characterId) end)
end

function PLAYERS.GetActiveCharacter(actor)
    local session = getSession(actor)
    return session and session.characterId or nil
end

function PLAYERS.GetMapPosition(key)
    return mapPosition(key)
end

function PLAYERS.HasCapability(actor, capability)
    if not IsValid(actor) or type(capability) ~= "string" then return false end
    local session = getSession(actor)
    if not session or not session.characterId then return false end
    if session.arrested and capability == "sandbox.build" then return false end
    if hasJobCapability(actor, capability) then return true end
    if capability == "sandbox.build" then
        return A.Can(actor, Enums.Privilege.SANDBOX_BUILD)
    end
    return false
end

function PLAYERS.SendState(actor)
    if not IsValid(actor) then return false end
    sendState(actor)
    return true
end

-- =========================================================================================================
-- Module
-- =========================================================================================================

LifeRP.Core.Module("Players", {
    version = "0.2.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Storage", "Config" },
    api = {
        "ListCharacters", "CreateCharacter", "SelectCharacter", "GetActiveCharacter",
        "GetMapPosition", "HasCapability", "Heal", "SendState",
    },
    rawApi = { "GetActiveCharacter", "GetMapPosition", "HasCapability" },
    description = "Character identity, sessions, spawn, death and idle state.",

    init = function(ctx)
        Storage = ctx.Service("Storage")
        for _, name in ipairs({
            "ListCharacters", "CreateCharacter", "SelectCharacter", "GetActiveCharacter",
            "GetMapPosition", "HasCapability", "Heal", "SendState",
        }) do
            ctx.Api[name] = PLAYERS[name]
        end
        ctx.SetService(SERVICE)
    end,

    start = function(ctx)
        ctx.Hook("PlayerInitialSpawn", function(ply)
            if not isPersistable(ply) then
                Core.Notify(ply, "This server requires a valid Steam account.", "error")
                return
            end
            ensureSession(ply)
            timer.Simple(0.5, function()
                if IsValid(ply) then sendCharacters(ply, true) end
            end)
        end)

        ctx.Hook("PlayerSpawn", function(ply)
            local session = ensureSession(ply)
            if session then session.deathHandled = false end
            if not session or not session.characterId then
                ply:StripWeapons()
                timer.Simple(0.2, function()
                    if IsValid(ply) then
                        local live = getSession(ply)
                        if not live or not live.characterId then ply:StripWeapons() end
                    end
                end)
                return
            end
            applyCharacter(ply)
            sendState(ply)
        end)

        ctx.Hook("PlayerDeath", function(ply)
            local session = getSession(ply)
            if not session then return end
            dropOnDeath(ply)
            local characterId = session.characterId
            local generation = session.generation
            local delay = LifeRP.Config.Get("players.death_respawn_delay") or 5
            timer.Simple(delay, function()
                if not IsValid(ply) then return end
                local current = getSession(ply)
                if not current or current.generation ~= generation or current.characterId ~= characterId then return end
                if not ply:Alive() then ply:Spawn() end
            end)
        end)

        ctx.Hook("PlayerDisconnected", function(ply)
            local session = getSession(ply)
            if not session then return end
            updateLastSeen(session.characterId)
            local inventory = Core.Service("Inventory")
            if inventory and inventory.SessionCleanup then pcall(inventory.SessionCleanup, ply) end
            sessions[ply] = nil
        end)

        ctx.Hook("PlayerButtonDown", function(ply)
            SERVICE.Touch(ply)
        end)

        ctx.Timer(IDLE_SCAN_INTERVAL, 0, function()
            for ply, session in pairs(sessions) do
                if not IsValid(ply) then
                    sessions[ply] = nil
                else
                    local position = ply:GetPos()
                    if not session.lastPosition or position:Distance(session.lastPosition) >= POSITION_CHANGE_DISTANCE then
                        session.lastActive = now()
                        session.lastPosition = position
                    end
                end
            end
        end)

        ctx.Command("heal", "Heal a nearby player (medical jobs).", function(ply, args)
            local query = table.concat(args or {}, " ")
            local target, errorMessage = findPlayer(ply, query)
            if not target then
                Core.Notify(ply, errorMessage or "Player not found.", "error")
                return
            end
            local result = PLAYERS.Heal(ply, target)
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
        end)

        ctx.Command("character", "Open the character menu.", function(ply)
            Core.OpenMenu(ply, "characters")
        end)

        ctx.Action("players.characters", function(ply)
            return U.Ok({
                characters = characterList(ply),
                activeCharacterId = getSession(ply) and getSession(ply).characterId or nil,
                slots = LifeRP.Config.Get("general.character_slots"),
            })
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("players.create", function(ply, data)
            local result = PLAYERS.CreateCharacter(ply, data.name)
            if result.ok then
                result.data.characters = characterList(ply)
            end
            return result
        end, { rate = { max = 3, window = 30 } })

        ctx.Action("players.select", function(ply, data)
            local result = PLAYERS.SelectCharacter(ply, data.characterId)
            if result.ok and result.data then
                result.data.characters = characterList(ply)
            end
            return result
        end, { rate = { max = 6, window = 10 } })
    end,

    health = function()
        return {
            sessions = U.Count(sessions),
        }
    end,
})
