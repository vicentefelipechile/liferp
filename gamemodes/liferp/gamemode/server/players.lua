-- =========================================================================================================
-- LifeRP / server/players.lua
-- Players category root: shared session state and helpers, character queries and the internal service surface.
-- Children (players.characters, players.lifecycle) implement selection flow and spawn/death hooks via their own handles.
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

local Players = LifeRP.Core.Extend("players")
local Shared = Players.Shared

Players.Requires("Storage", "Config")

local IDLE_SCAN_INTERVAL = 20
local POSITION_CHANGE_DISTANCE = 48
local LOADOUT_META_PREFIX = "loadout_weapons:"

Shared.sessions = Shared.sessions or {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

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
    return Shared.sessions[ply]
end

local function ensureSession(ply)
    if not isPersistable(ply) then return nil end
    local session = Shared.sessions[ply]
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
    Shared.sessions[ply] = session
    return session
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

local function currentCharacterRow(characterId)
    return Shared.Storage.Row("SELECT id, steamid, name, created_at, last_seen FROM liferp_characters WHERE id = "
        .. Shared.Storage.Escape(characterId))
end

local function canGiveWeapon(class)
    return U.HasWeaponClass(class)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function characterList(ply)
    local session = getSession(ply)
    if not session then return {} end
    local rows = Shared.Storage.Query("SELECT c.id, c.name, c.created_at, c.last_seen, a.balance "
        .. "FROM liferp_characters c LEFT JOIN liferp_accounts a ON a.character_id = c.id "
        .. "WHERE c.steamid = " .. Shared.Storage.Escape(session.steamid) .. " ORDER BY c.created_at ASC")
    local list = {}
    for _, row in ipairs(rows) do
        local jobId = (row.id == session.characterId and session.jobId) or "citizen"
        list[#list + 1] = {
            id = row.id,
            name = row.name,
            jobId = jobId,
            jobName = jobName(jobId),
            balance = tonumber(row.balance) or 0,
            createdAt = tonumber(row.created_at) or 0,
            lastSeen = tonumber(row.last_seen) or 0,
            active = session.characterId == row.id,
        }
    end
    return list
end

local function isIdle(ply)
    local session = getSession(ply)
    if not session then return true end
    local threshold = LifeRP.Config.Get("players.idle_seconds")
    return now() - session.lastActive >= threshold
end

local function touch(ply)
    local session = getSession(ply)
    if session then session.lastActive = now() end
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
            title = Shared.GetJobTitle(session.characterId),
            license = Shared.GetGunLicense(session.characterId),
            arrested = session.arrested,
            idle = isIdle(ply),
        },
    })
end

local function setMapPosition(key, pos, ang)
    if type(key) ~= "string" or not string.match(key, "^[a-z0-9_]+$") or #key > 32 then return false end
    if not Shared.Storage or not pos or pos.x == nil then return false end
    local data = {
        pos = { x = pos.x, y = pos.y, z = pos.z },
        ang = ang and { p = ang.p, y = ang.y, r = ang.r } or nil,
    }
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape("mappos." .. game.GetMap() .. "." .. key) .. ", "
        .. Shared.Storage.Escape(Shared.Storage.JsonEncode(data)) .. ")")
    return true
end

local function mapPosition(key)
    local map = game.GetMap()
    if Shared.Storage then
        local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = "
            .. Shared.Storage.Escape("mappos." .. map .. "." .. key))
        if row then
            local decoded = Shared.Storage.JsonDecode(row.value, nil)
            if type(decoded) == "table" and type(decoded.pos) == "table" then
                local metaPos = Vector(decoded.pos.x, decoded.pos.y, decoded.pos.z)
                local metaAng = type(decoded.ang) == "table" and Angle(decoded.ang.p, decoded.ang.y, decoded.ang.r) or nil
                return metaPos, metaAng
            end
        end
    end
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

local function mapPositionInfo(key)
    if type(key) ~= "string" or key == "" then return nil, nil, false end
    local pos, ang = mapPosition(key)
    if not pos then return nil, nil, false end
    local isOverride = false
    if Shared.Storage then
        local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = "
            .. Shared.Storage.Escape("mappos." .. game.GetMap() .. "." .. key))
        isOverride = row ~= nil
    end
    return pos, ang, isOverride
end

local function clearMapPosition(key)
    if type(key) ~= "string" or not string.match(key, "^[a-z0-9_]+$") or #key > 32 then return false end
    if not Shared.Storage then return false end
    Shared.Storage.Query("DELETE FROM liferp_meta WHERE key = "
        .. Shared.Storage.Escape("mappos." .. game.GetMap() .. "." .. key))
    return true
end

local function applyPosition(ply, key)
    local pos, ang = mapPosition(key)
    if not pos then return false end
    ply:SetPos(pos)
    if ang then ply:SetEyeAngles(ang) end
    return true
end

local function teleportTo(ply, key)
    if not IsValid(ply) then return false end
    return applyPosition(ply, key)
end

local function hasJobCapability(ply, capability)
    local session = getSession(ply)
    if not session or not session.characterId then return false end
    local jobs = LifeRP.Config.Get("jobs")
    local job = jobById(jobs, session.jobId)
    if not job then return false end
    if Core.Service("categories").IsAdminJob(job) then return true end
    if type(job.capabilities) ~= "table" then return false end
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

local function hasCapability(ply, capability)
    if not IsValid(ply) or type(capability) ~= "string" then return false end
    -- Sandbox construction follows the single common rule in canBuild, not per-job capabilities.
    if capability == "sandbox.build" then return canBuild(ply) end
    return hasJobCapability(ply, capability)
end

local function loadLoadoutWeapons(characterId)
    if type(characterId) ~= "string" or characterId == "" or not Shared.Storage then return {} end
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = "
        .. Shared.Storage.Escape(LOADOUT_META_PREFIX .. characterId))
    if not row or row.value == "" then return {} end
    local data = Shared.Storage.JsonDecode(row.value, {})
    if type(data) ~= "table" then return {} end
    local list, seen = {}, {}
    for _, class in ipairs(data) do
        if type(class) == "string" and class ~= "" and #class <= 128 and not seen[class] then
            seen[class] = true
            list[#list + 1] = class
        end
    end
    return list
end

local function writeLoadoutWeapons(characterId, list)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(LOADOUT_META_PREFIX .. characterId) .. ", "
        .. Shared.Storage.Escape(Shared.Storage.JsonEncode(list)) .. ")")
end

local function addLoadoutWeapon(characterId, class)
    if type(characterId) ~= "string" or characterId == "" then return false end
    if type(class) ~= "string" or class == "" or #class > 128 then return false end
    local list = loadLoadoutWeapons(characterId)
    for _, existing in ipairs(list) do
        if existing == class then return false end
    end
    list[#list + 1] = class
    writeLoadoutWeapons(characterId, list)
    return true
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

    -- Job weapons are defined on the job itself; changing jobs swaps them here.
    local jobs = LifeRP.Config.Get("jobs")
    local job = jobById(jobs, session.jobId)
    local ownWeapons = {}
    if job then
        for _, class in ipairs(job.weapons) do ownWeapons[class] = true end
    end
    for _, anyJob in ipairs(jobs) do
        for _, class in ipairs(anyJob.weapons) do
            if not ownWeapons[class] then ply:StripWeapon(class) end
        end
    end
    if job then
        for _, class in ipairs(job.weapons) do
            if canGiveWeapon(class) and not ply:HasWeapon(class) then ply:Give(class) end
        end
    end

    local policeTools = {
        liferp_stunstick = LifeRP.Config.Get("police.stun_enabled"),
        liferp_arreststick = LifeRP.Config.Get("police.baton_enabled"),
        liferp_unarreststick = LifeRP.Config.Get("police.baton_enabled"),
    }
    for class, enabled in pairs(policeTools) do
        if enabled and hasCapability(ply, "police.arrest") then
            if canGiveWeapon(class) and not ply:HasWeapon(class) then ply:Give(class) end
        else
            ply:StripWeapon(class)
        end
    end
    if LifeRP.Config.Get("police.keypad_cracker_enabled") and hasCapability(ply, "heists.rob") then
        if canGiveWeapon("liferp_keypadcracker") and not ply:HasWeapon("liferp_keypadcracker") then ply:Give("liferp_keypadcracker") end
    else
        ply:StripWeapon("liferp_keypadcracker")
    end
    if A.Can(ply, Enums.Privilege.INVENTORY_INSPECT) then
        if canGiveWeapon("liferp_inventory_inspector") and not ply:HasWeapon("liferp_inventory_inspector") then
            ply:Give("liferp_inventory_inspector")
        end
    else
        ply:StripWeapon("liferp_inventory_inspector")
    end

    -- Account-wide permanent SWEPs bought in the credit shop. Entries that
    -- share an exclusive loadout group only contribute the equipped weapon.
    local creditsService = Core.Service("credits")
    local permanentClasses = creditsService.PermanentWeaponClasses(ply)
    local exclusiveGroups = creditsService.ExclusiveWeaponGroups()
    -- Default KPhone models also share the phone slot with the credit-shop
    -- permanent phones, even though the default phone itself is not sold there.
    local phoneGroup
    for class, group in pairs(exclusiveGroups) do
        if string.sub(class, 1, 14) == "weapon_kphone_" then phoneGroup = group break end
    end
    local function slotGroup(class)
        local group = exclusiveGroups[class]
        if group then return group end
        if phoneGroup and string.sub(class, 1, 14) == "weapon_kphone_" then return phoneGroup end
        return nil
    end
    local activeExclusive = {}
    for _, class in ipairs(permanentClasses) do
        local group = slotGroup(class)
        if group then activeExclusive[group] = class end
    end

    -- Default weapons come from server configuration and do not depend on the job;
    -- protection still gates tool usage per job.
    if canBuild(ply) then
        for _, class in ipairs(LifeRP.Config.Get("players.default_weapons")) do
            local group = slotGroup(class)
            if not (group and activeExclusive[group]) then
                if canGiveWeapon(class) and not ply:HasWeapon(class) then ply:Give(class) end
            end
        end
    end

    -- Keys are a core utility for every active character, like the money tool.
    if canGiveWeapon("liferp_keys") and not ply:HasWeapon("liferp_keys") then
        ply:Give("liferp_keys")
    end

    -- Persistent character loadout (weapons used from the inventory) plus
    -- account-wide permanent SWEPs bought in the credit shop.
    local wantedLoadout = {}
    for _, class in ipairs(loadLoadoutWeapons(session.characterId)) do wantedLoadout[class] = true end
    for _, class in ipairs(permanentClasses) do wantedLoadout[class] = true end
    for class in pairs(wantedLoadout) do
        local group = slotGroup(class)
        local active = group and activeExclusive[group]
        if active and class ~= active then wantedLoadout[class] = nil end
    end
    for _, weapon in ipairs(ply:GetWeapons()) do
        if IsValid(weapon) then
            local class = weapon:GetClass()
            local remove = weapon.LifeRPLoadoutWeapon and not wantedLoadout[class]
            local group = slotGroup(class)
            local active = group and activeExclusive[group]
            if active and class ~= active then remove = true end
            if remove then
                weapon.LifeRPLoadoutWeapon = nil
                ply:StripWeapon(class)
            end
        end
    end
    for class in pairs(wantedLoadout) do
        if canGiveWeapon(class) and not ply:HasWeapon(class) then
            local weapon = ply:Give(class)
            if IsValid(weapon) then weapon.LifeRPLoadoutWeapon = true end
        end
    end

    local inventory = Core.Service("Inventory")
    inventory.SyncEquipment(ply)
end

local function applyCharacter(ply)
    local session = getSession(ply)
    if not session or not session.characterId then
        ply:StripWeapons()
        return
    end

    ply:SetNWString("LifeRP.Character", session.characterName or "Unknown")
    ply:SetNWString("LifeRP.Job", session.jobId or "citizen")
    ply:SetNWString("LifeRP.JobTitle", Shared.GetJobTitle(session.characterId) or "")
    ply:SetMaxHealth(100)
    ply:SetHealth(100)
    ply:SetArmor(0)

    local credits = Core.Service("credits")
    credits.ApplyAppearance(ply)

    ply:StripWeapons()
    giveLoadout(ply)

    if session.arrested then
        applyPosition(ply, "jail")
    else
        local placed = false
        if session.jobId then placed = applyPosition(ply, "spawn_" .. session.jobId) end
        if not placed then applyPosition(ply, Enums.PositionKind.SPAWN) end
    end

    Players.TimerSimple(0.2, function()
        if IsValid(ply) and getSession(ply) == session and session.characterId then
            local liveCredits = Core.Service("credits")
            liveCredits.ApplyAppearance(ply)
            giveLoadout(ply)
        end
    end)
end

local function getCharacterId(ply)
    local session = getSession(ply)
    return session and session.characterId or nil
end

local function getCharacter(ply)
    local session = getSession(ply)
    if not session or not session.characterId then return nil end
    return {
        id = session.characterId,
        name = session.characterName,
        jobId = session.jobId,
        arrested = session.arrested,
    }
end

local function getCharacterById(characterId)
    local row = currentCharacterRow(characterId)
    if not row then return nil end
    local jobId = "citizen"
    for _, session in pairs(Shared.sessions or {}) do
        if session.characterId == characterId then jobId = session.jobId or "citizen" end
    end
    return {
        id = row.id,
        steamid = row.steamid,
        name = row.name,
        jobId = jobId,
    }
end

local function getPlayerByCharacterId(characterId)
    for ply, session in pairs(Shared.sessions) do
        if IsValid(ply) and session.characterId == characterId then return ply end
    end
    return nil
end

local function getActiveCharacter(ply)
    local session = getSession(ply)
    return session and session.characterId or nil
end

local function refreshJob(ply, jobId)
    local session = getSession(ply)
    if not session then return false end
    session.jobId = jobId
    ply:SetNWString("LifeRP.Job", jobId or "citizen")
    sendState(ply)
    local credits = Core.Service("credits")
    credits.ApplyAppearance(ply)
    return true
end

local function setArrested(ply, arrested)
    local session = getSession(ply)
    if not session then return false end
    session.arrested = arrested == true
    sendState(ply)
    return true
end

local function refreshLoadout(ply)
    if not IsValid(ply) then return end
    for _, class in ipairs(LifeRP.Config.Get("players.default_weapons")) do
        ply:StripWeapon(class)
    end
    giveLoadout(ply)
end

local function sendStateApi(ply)
    if not IsValid(ply) then return false end
    sendState(ply)
    return true
end

Shared.now = now
Shared.isPersistable = isPersistable
Shared.GetSession = getSession
Shared.getSession = getSession
Shared.ensureSession = ensureSession
Shared.currentCharacterRow = currentCharacterRow
Shared.jobById = jobById
Shared.jobName = jobName
Shared.characterList = characterList
Shared.sendCharacters = sendCharacters
Shared.sendState = sendState
Shared.isIdle = isIdle
Shared.touch = touch
Shared.mapPosition = mapPosition
Shared.applyPosition = applyPosition
Shared.hasJobCapability = hasJobCapability
Shared.canBuild = canBuild
Shared.giveLoadout = giveLoadout
Shared.applyCharacter = applyCharacter
Shared.GetCharacterId = getCharacterId
Shared.GetCharacter = getCharacter
Shared.GetCharacterById = getCharacterById
Shared.GetPlayerByCharacterId = getPlayerByCharacterId
Shared.HasCapability = hasCapability
Shared.GetMapPosition = mapPosition
Shared.SetMapPosition = setMapPosition
Shared.MapPositionInfo = mapPositionInfo
Shared.ClearMapPosition = clearMapPosition
Shared.TeleportTo = teleportTo
Shared.ApplyPosition = applyPosition
Shared.RefreshJob = refreshJob
Shared.SetArrested = setArrested
Shared.GiveLoadout = giveLoadout
Shared.RefreshLoadout = refreshLoadout
Shared.GetLoadoutWeapons = loadLoadoutWeapons
Shared.AddLoadoutWeapon = addLoadoutWeapon
Shared.ApplyCharacter = applyCharacter
Shared.IsPersistable = isPersistable
Shared.SendState = sendStateApi
Shared.SendCharacters = sendCharacters
Shared.IsIdle = isIdle
Shared.Touch = touch

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Players.RawApi("GetActiveCharacter")
Players.Api("GetActiveCharacter", getActiveCharacter)
Players.RawApi("GetMapPosition")
Players.Api("GetMapPosition", mapPosition)
Players.RawApi("SetMapPosition")
Players.Api("SetMapPosition", setMapPosition)
Players.RawApi("MapPositionInfo")
Players.Api("MapPositionInfo", mapPositionInfo)
Players.RawApi("ClearMapPosition")
Players.Api("ClearMapPosition", clearMapPosition)
Players.RawApi("HasCapability")
Players.Api("HasCapability", hasCapability)
Players.RawApi("SendState")
Players.Api("SendState", sendStateApi)
Players.RawApi("GetLoadoutWeapons")
Players.Api("GetLoadoutWeapons", loadLoadoutWeapons)
Players.RawApi("AddLoadoutWeapon")
Players.Api("AddLoadoutWeapon", addLoadoutWeapon)

Players.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Players.Health(function()
    return {
        sessions = U.Count(Shared.sessions),
    }
end)

Players.Start(function()
    Players.Timer(IDLE_SCAN_INTERVAL, 0, function()
        for ply, session in pairs(Shared.sessions) do
            if not IsValid(ply) then
                Shared.sessions[ply] = nil
            else
                local position = ply:GetPos()
                if not session.lastPosition or position:Distance(session.lastPosition) >= POSITION_CHANGE_DISTANCE then
                    session.lastActive = now()
                    session.lastPosition = position
                end
            end
        end
    end)

    Players.Hook("PlayerButtonDown", function(ply)
        touch(ply)
    end)
end)
