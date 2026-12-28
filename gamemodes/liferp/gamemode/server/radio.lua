-- =========================================================================================================
-- LifeRP / server/radio.lua
-- Radio category root: persisted world props, host checks, money holds and shared broadcast state.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Radio = LifeRP.Core.Extend("radio")
local Shared = Radio.Shared

Radio.Requires("Storage", "Config", "Players", "Economy", "Inventory", "Jobs", "Admin", "Protection", "Dimensions")

local HOST_CAPABILITY = "radio.host"
local HOST_JOB = "radio_host"
local WORLD_PREFIX = "radio_world:"
local STATE_KEY = "radio_state"
local ADS_KEY = "radio_ads"
local SAVE_INTERVAL = 20
local USE_RANGE = 150
local PLACE_DISTANCE = 56
local PLACE_HEIGHT = 16
local DEFAULT_RADIO_PRICE = 75
local DEFAULT_AD_FEE = 50
local DEFAULT_LISTEN_RANGE = 180
local MAX_RADIOS = 32
local MAX_SCREENS = 12
local MAX_KIOSKS = 4
local AD_ROTATE_SECONDS = 12
local CONTEST_HOST_PERCENT = 30
local STATION_CLASS = "liferp_radio_station"
local RADIO_CLASS = "liferp_radio"
local CAMERA_CLASS = "liferp_radio_camera"
local SCREEN_CLASS = "liferp_radio_screen"
local SCREEN_SCALES = { [1] = 0.6, [2] = 1, [3] = 1.8 }
local KIOSK_CLASS = "liferp_radio_kiosk"
local STATION_MODEL = "models/props_lab/reciever01b.mdl"
local RADIO_MODEL = "models/props_lab/citizenradio.mdl"
local CAMERA_MODEL = "models/dav0r/camera.mdl"
local SCREEN_MODEL = "models/props_lab/monitor02.mdl"
local KIOSK_MODEL = "models/props_lab/monitor01b.mdl"
local FALLBACK_MODEL = "models/props_c17/consolebox01a.mdl"
local RADIO_ITEM = "portable_radio"

Shared.micOn = Shared.micOn == true
Shared.live = Shared.live == true
Shared.radioPrice = Shared.radioPrice or DEFAULT_RADIO_PRICE
Shared.adFee = Shared.adFee or DEFAULT_AD_FEE
Shared.contest = Shared.contest or nil
Shared.ads = Shared.ads or { pending = {}, approved = {} }
Shared.adIndex = Shared.adIndex or 1

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function throw(code, message, fields)
    error(U.Thrown(code, message, fields), 0)
end

local function now()
    return os.time()
end

local function cfg(key, fallback)
    local value = LifeRP.Config.Get("radio." .. key)
    if value == nil then return fallback end
    return value
end

local function enabled()
    return cfg("enabled", true) ~= false
end

local function validModel(path, fallback)
    if type(path) == "string" and path ~= "" and util.IsValidModel(path) then return path end
    if type(fallback) == "string" and fallback ~= "" and util.IsValidModel(fallback) then return fallback end
    return FALLBACK_MODEL
end

local function classModel(className)
    if className == STATION_CLASS then return validModel(cfg("station_model", STATION_MODEL), STATION_MODEL) end
    if className == RADIO_CLASS then return validModel(cfg("radio_model", RADIO_MODEL), RADIO_MODEL) end
    if className == CAMERA_CLASS then return validModel(cfg("camera_model", CAMERA_MODEL), CAMERA_MODEL) end
    if className == SCREEN_CLASS then return validModel(cfg("screen_model", SCREEN_MODEL), SCREEN_MODEL) end
    if className == KIOSK_CLASS then return validModel(cfg("kiosk_model", KIOSK_MODEL), KIOSK_MODEL) end
    return FALLBACK_MODEL
end

local function worldKey(map)
    return WORLD_PREFIX .. tostring(map or game.GetMap())
end

local function loadJson(key, fallback)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(key))
    local value = row and Shared.Storage.JsonDecode(row.value, fallback) or fallback
    if type(value) ~= "table" then return fallback end
    return value
end

local function saveJson(key, value)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(key) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(value)) .. ")")
end

local function emptyWorld()
    return { station = nil, camera = nil, radios = {}, screens = {}, kiosks = {} }
end

-- Only staff screens are durable server points. Station, camera, player
-- radios and kiosks are session-only records kept in memory (AGENTS.md §6.2).
local liveWorld = nil

local function loadWorld(map)
    if liveWorld then return liveWorld end
    local world = loadJson(worldKey(map), emptyWorld())
    world.station = nil
    world.camera = nil
    world.radios = {}
    world.kiosks = {}
    world.screens = type(world.screens) == "table" and world.screens or {}
    liveWorld = world
    return world
end

local function saveWorld(map, world)
    saveJson(worldKey(map), { screens = world.screens })
end

-- Broadcast state and ads are session-only (AGENTS.md §6.2): defaults at boot,
-- nothing is written to or read from Storage.
local function loadState()
    Shared.micOn = false
    Shared.live = false
    Shared.radioPrice = DEFAULT_RADIO_PRICE
    Shared.adFee = DEFAULT_AD_FEE
    Shared.contest = nil
end

local function saveState()
end

local function loadAds()
    Shared.ads = { pending = {}, approved = {} }
    return Shared.ads
end

local function saveAds()
end

local function currentCharacter(actor)
    local players = Core.Service("Players")
    local characterId = players.GetCharacterId(actor)
    if not characterId then throw("no_character", "Select a character first.") end
    return characterId
end

local function characterOf(actor)
    return Core.Service("Players").GetCharacter(actor)
end

local function isHost(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return false end
    local players = Core.Service("Players")
    return players.HasCapability(ply, HOST_CAPABILITY) == true
        or players.HasCapability(ply, "mayor.manage") == true
        or players.HasCapability(ply, "police.chief") == true
end

local function requireHost(ply)
    if not enabled() then throw("radio_disabled", "The radio station is closed.") end
    if not IsValid(ply) or not ply:Alive() then throw("dead", "Wait until you respawn.") end
    local character = characterOf(ply)
    if not character then throw("no_character", "Select a character first.") end
    if character.arrested then throw("arrested", "You cannot run the station while arrested.") end
    if not isHost(ply) then throw("not_host", "Only the radio host can do that.") end
    return character
end

local function hostPlayer()
    for _, ply in ipairs(player.GetAll()) do
        if isHost(ply) then return ply end
    end
    return nil
end

local function hostCharacterId()
    local ply = hostPlayer()
    if not ply then return nil end
    return Core.Service("Players").GetCharacterId(ply)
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
        Shared.Storage.Escape(requestId), Shared.Storage.Escape(kind),
        Shared.Storage.Escape(IsValid(actor) and actor:SteamID64() or "system"),
        Shared.Storage.Escape(characterId), Shared.Storage.Escape(Shared.Storage.JsonEncode(result)), now()
    ))
end

local function findById(className, recordId)
    for _, ent in ipairs(ents.FindByClass(className)) do
        if IsValid(ent) and ent.LifeRPRadioId == recordId then return ent end
    end
    return nil
end

local function applyRecordPose(record, ent)
    if not record or not IsValid(ent) then return record end
    local pos = ent:GetPos()
    local ang = ent:GetAngles()
    record.x, record.y, record.z = pos.x, pos.y, pos.z
    record.pitch, record.yaw, record.roll = ang.p, ang.y, ang.r
    return record
end

local function sameDimension(ply, ent)
    return Core.Service("Dimensions").SameDimension(ply, ent) == true
end

local function spawnRecord(record, ply)
    if type(record) ~= "table" or type(record.id) ~= "string" or type(record.className) ~= "string" then
        return nil
    end
    local existing = findById(record.className, record.id)
    if IsValid(existing) then return existing end
    local ent = ents.Create(record.className)
    if not IsValid(ent) then
        Core.Diagnostics.Report("Radio", "entity_create_failed", tostring(record.className) .. " is not registered")
        return nil
    end
    ent:SetPos(Vector(tonumber(record.x) or 0, tonumber(record.y) or 0, tonumber(record.z) or 0))
    ent:SetAngles(Angle(tonumber(record.pitch) or 0, tonumber(record.yaw) or 0, tonumber(record.roll) or 0))
    ent:Spawn()
    ent:Activate()
    ent.LifeRPRadioId = record.id
    ent.LifeRPOwnerCharacterId = record.characterId
    ent:SetModel(classModel(record.className))
    ent:RebuildRadioPhysics()
    if record.className == SCREEN_CLASS then
        local physics = ent:GetPhysicsObject()
        if IsValid(physics) then physics:EnableMotion(false) end
    end
    ent:SetRadioId(record.id)
    ent:SetOwnerName(record.ownerName or "")
    ent:SetPowered(record.powered ~= false)
    if record.className == SCREEN_CLASS and record.size then
        ent:SetModelScale(SCREEN_SCALES[record.size] or 1, 0)
    end
    if IsValid(ply) then
        local dimensions = Core.Service("Dimensions")
        dimensions.SetEntity(ent, dimensions.GetPlayer(ply))
    end
    return ent
end

local function removeClass(className)
    for _, ent in ipairs(ents.FindByClass(className)) do
        if IsValid(ent) then ent:Remove() end
    end
end

local function refreshWorld()
    removeClass(STATION_CLASS)
    removeClass(RADIO_CLASS)
    removeClass(CAMERA_CLASS)
    removeClass(SCREEN_CLASS)
    removeClass(KIOSK_CLASS)
    local world = loadWorld()
    if world.station then spawnRecord(world.station) end
    if world.camera then spawnRecord(world.camera) end
    for _, record in pairs(world.radios) do spawnRecord(record) end
    for _, record in pairs(world.screens) do spawnRecord(record) end
    for _, record in pairs(world.kiosks) do spawnRecord(record) end
end

local function saveLivePositions()
    local map = game.GetMap()
    local world = loadWorld(map)
    local dirty = false
    local function touch(record)
        if type(record) ~= "table" then return end
        local ent = findById(record.className, record.id)
        if IsValid(ent) then
            applyRecordPose(record, ent)
            dirty = true
        end
    end
    touch(world.station)
    touch(world.camera)
    for _, record in pairs(world.radios) do touch(record) end
    for _, record in pairs(world.screens) do touch(record) end
    for _, record in pairs(world.kiosks) do touch(record) end
    if dirty then saveWorld(map, world) end
end

local function placePosition(ply)
    local eye = ply:GetEyeTrace()
    if eye.Hit and eye.HitPos:Distance(ply:GetPos()) <= USE_RANGE then
        return eye.HitPos + Vector(0, 0, 8)
    end
    return ply:GetPos() + ply:GetAimVector() * PLACE_DISTANCE + Vector(0, 0, PLACE_HEIGHT)
end

local function ensurePlaceAllowed(ply, position)
    local protection = Core.Service("protection")
    local allowed, reason = protection.constructionCheck(ply, position)
    if allowed then return end
    throw("placement_blocked", protection.constructionMessage(reason) or "You cannot place that here.")
end

local function newRecord(className, ply, character, extra)
    local position = placePosition(ply)
    ensurePlaceAllowed(ply, position)
    local record = {
        id = Shared.Storage.GenerateId("radio"),
        className = className,
        characterId = character.id,
        ownerName = character.name or "Unknown",
        x = position.x, y = position.y, z = position.z,
        pitch = 0, yaw = ply:EyeAngles().y, roll = 0,
        powered = true,
    }
    if type(extra) == "table" then
        for key, value in pairs(extra) do record[key] = value end
    end
    return record
end

local function nearestOf(ply, className)
    if not IsValid(ply) then return nil end
    local origin = ply:GetPos()
    local best, bestDist = nil, USE_RANGE
    for _, ent in ipairs(ents.FindByClass(className)) do
        if IsValid(ent) and sameDimension(ply, ent) then
            local dist = origin:Distance(ent:GetPos())
            if dist <= bestDist then
                best, bestDist = ent, dist
            end
        end
    end
    return best
end

local function requireNear(ply, ent)
    if not IsValid(ent) then throw("not_found", "That radio object is gone.") end
    if not sameDimension(ply, ent) then throw("too_far", "Move closer.") end
    if ply:GetPos():Distance(ent:GetPos()) > USE_RANGE then
        throw("too_far", "Move closer.")
    end
    return ent
end

local function listenRange()
    return tonumber(cfg("listen_range", DEFAULT_LISTEN_RANGE)) or DEFAULT_LISTEN_RANGE
end

local function nearPoweredRadio(ply)
    if not IsValid(ply) then return false end
    local range = listenRange()
    local rangeSqr = range * range
    local origin = ply:GetPos()
    for _, ent in ipairs(ents.FindByClass(RADIO_CLASS)) do
        if IsValid(ent) and ent:GetPowered() and sameDimension(ply, ent)
            and origin:DistToSqr(ent:GetPos()) <= rangeSqr then
            return true
        end
    end
    return false
end

local function currentAd()
    local approved = Shared.ads.approved or {}
    if #approved == 0 then return nil end
    local index = ((Shared.adIndex - 1) % #approved) + 1
    return approved[index]
end

local function publicContest()
    local contest = Shared.contest
    if type(contest) ~= "table" then return nil end
    local entries = {}
    for _, entry in ipairs(contest.entries or {}) do
        entries[#entries + 1] = {
            characterId = entry.characterId,
            name = entry.name,
            answer = entry.answer,
        }
    end
    return {
        id = contest.id,
        question = contest.question,
        fee = contest.fee,
        pot = contest.pot,
        open = contest.open == true,
        entries = entries,
    }
end

local function pushState()
    local camera = nil
    local world = loadWorld()
    if world.camera then
        local ent = findById(CAMERA_CLASS, world.camera.id)
        if IsValid(ent) then camera = ent:EntIndex() end
    end
    local ad = currentAd()
    local radioOn = enabled()
    Core.PushAll("radio.state", {
        enabled = radioOn,
        micOn = radioOn and Shared.micOn == true,
        live = radioOn and Shared.live == true,
        cameraIndex = camera,
        radioPrice = Shared.radioPrice,
        adFee = Shared.adFee,
        listenRange = listenRange(),
        rotateSeconds = tonumber(cfg("ad_rotate_seconds", AD_ROTATE_SECONDS)) or AD_ROTATE_SECONDS,
        currentAd = radioOn and ad and { id = ad.id, url = ad.url, title = ad.title } or nil,
        approvedCount = #(Shared.ads.approved or {}),
        contest = publicContest(),
        hostName = (function()
            local ply = hostPlayer()
            local character = ply and characterOf(ply)
            return character and character.name or nil
        end)(),
    })
end

local function imageHosts()
    local hosts = cfg("image_hosts", {})
    return type(hosts) == "table" and hosts or {}
end

local function urlHost(url)
    local host = type(url) == "string" and url:match("^https?://([^/%?:]+)") or nil
    if not host then return nil end
    return string.lower(host)
end

local function hostAllowed(host)
    if type(host) ~= "string" or host == "" then return false end
    for _, allowed in ipairs(imageHosts()) do
        if type(allowed) == "string" and allowed ~= "" then
            local name = string.lower(allowed)
            if host == name or string.EndsWith(host, "." .. name) then
                return true
            end
        end
    end
    return false
end

local function isImageUrl(url)
    if type(url) ~= "string" then return false end
    url = U.Trim(url)
    if #url < 12 or #url > 300 then return false end
    if url:find("%s") then return false end
    if url:match("^https?://[%w%-%._~:/%?#%[%]@!%$&'%(%)%*%+,;=%%]+$") == nil then return false end
    return hostAllowed(urlHost(url))
end

local function contestSplit(pot, hostPercent)
    pot = math.max(0, math.floor(tonumber(pot) or 0))
    hostPercent = math.max(0, math.min(90, math.floor(tonumber(hostPercent) or CONTEST_HOST_PERCENT)))
    local hostCut = math.floor(pot * hostPercent / 100)
    return pot - hostCut, hostCut
end

local function notifyStreamRadio(ply, micOn)
    hook.Run("LifeRPRadioMicrophone", ply, micOn == true)
    -- StreamRadio is an optional third-party addon; probe it only when present.
    local stream = StreamRadio or STREAMRADIO
    if type(stream) ~= "table" then return end
    local ok, err, captured = Core.Diagnostics.Capture(function()
        if type(stream.SetMicrophone) == "function" then
            stream.SetMicrophone(ply, micOn == true)
        elseif type(stream.EnableMicrophone) == "function" then
            stream.EnableMicrophone(micOn == true)
        end
    end)
    if not ok then
        Core.Diagnostics.ReportCaptured("Radio", "streamradio_failed", captured, "stream radio start raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "stream radio closure completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error })
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Shared.throw = throw
Shared.now = now
Shared.cfg = cfg
Shared.enabled = enabled
Shared.classModel = classModel
Shared.loadWorld = loadWorld
Shared.saveWorld = saveWorld
Shared.loadState = loadState
Shared.saveState = saveState
Shared.loadAds = loadAds
Shared.saveAds = saveAds
Shared.currentCharacter = currentCharacter
Shared.characterOf = characterOf
Shared.isHost = isHost
Shared.requireHost = requireHost
Shared.hostPlayer = hostPlayer
Shared.hostCharacterId = hostCharacterId
Shared.requestResult = requestResult
Shared.storeRequest = storeRequest
Shared.findById = findById
Shared.sameDimension = sameDimension
Shared.spawnRecord = spawnRecord
Shared.refreshWorld = refreshWorld
Shared.saveLivePositions = saveLivePositions
Shared.placePosition = placePosition
Shared.ensurePlaceAllowed = ensurePlaceAllowed
Shared.newRecord = newRecord
Shared.nearestOf = nearestOf
Shared.requireNear = requireNear
Shared.listenRange = listenRange
Shared.nearPoweredRadio = nearPoweredRadio
Shared.currentAd = currentAd
Shared.pushState = pushState
Shared.imageHosts = imageHosts
Shared.isImageUrl = isImageUrl
Shared.contestSplit = contestSplit
Shared.notifyStreamRadio = notifyStreamRadio
Shared.applyRecordPose = applyRecordPose

Shared.HOST_CAPABILITY = HOST_CAPABILITY
Shared.HOST_JOB = HOST_JOB
Shared.USE_RANGE = USE_RANGE
Shared.MAX_RADIOS = MAX_RADIOS
Shared.MAX_SCREENS = MAX_SCREENS
Shared.MAX_KIOSKS = MAX_KIOSKS
Shared.STATION_CLASS = STATION_CLASS
Shared.RADIO_CLASS = RADIO_CLASS
Shared.CAMERA_CLASS = CAMERA_CLASS
Shared.SCREEN_CLASS = SCREEN_CLASS
Shared.KIOSK_CLASS = KIOSK_CLASS
Shared.RADIO_ITEM = RADIO_ITEM
Shared.CONTEST_HOST_PERCENT = CONTEST_HOST_PERCENT
Shared.DEFAULT_RADIO_PRICE = DEFAULT_RADIO_PRICE
Shared.DEFAULT_AD_FEE = DEFAULT_AD_FEE

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Radio.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Radio.Health(function()
    local world = loadWorld()
    local radioCount, screenCount, kioskCount = 0, 0, 0
    for _ in pairs(world.radios) do radioCount = radioCount + 1 end
    for _ in pairs(world.screens) do screenCount = screenCount + 1 end
    for _ in pairs(world.kiosks) do kioskCount = kioskCount + 1 end
    return {
        enabled = enabled(),
        micOn = Shared.micOn == true,
        live = Shared.live == true,
        radios = radioCount,
        screens = screenCount,
        kiosks = kioskCount,
        pendingAds = #(Shared.ads.pending or {}),
        approvedAds = #(Shared.ads.approved or {}),
        hostOnline = hostPlayer() ~= nil,
    }
end)

Radio.Start(function()
    Shared.Storage.Query("DELETE FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(STATE_KEY))
    Shared.Storage.Query("DELETE FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(ADS_KEY))
    loadState()
    loadAds()
    Radio.Hook("InitPostEntity", function()
        Radio.TimerSimple(1, function()
            refreshWorld()
            pushState()
        end)
    end)
    Radio.Hook("PostCleanupMap", function()
        Radio.TimerSimple(1, refreshWorld)
    end)
    Radio.Hook("PhysgunDrop", function(_, ent)
        if IsValid(ent) and ent.LifeRPRadioId then saveLivePositions() end
    end)
    Radio.Hook("GravGunOnDropped", function(_, ent)
        if IsValid(ent) and ent.LifeRPRadioId then saveLivePositions() end
    end)
    Radio.Timer(SAVE_INTERVAL, 0, saveLivePositions)
    Radio.Timer(tonumber(cfg("ad_rotate_seconds", AD_ROTATE_SECONDS)) or AD_ROTATE_SECONDS, 0, function()
        if #(Shared.ads.approved or {}) == 0 then return end
        Shared.adIndex = Shared.adIndex + 1
        pushState()
    end)
    Radio.TimerSimple(1, function()
        refreshWorld()
        pushState()
    end)

    local configService = Core.Service("Config")
    configService.OnChange("Radio", function()
        refreshWorld()
        pushState()
    end)
    Radio.OnCleanup(function()
        Core.Service("Config").OnChange("Radio", nil)
    end)
end)

Radio.Stop(function()
    saveLivePositions()
    saveState()
    saveAds()
    removeClass(STATION_CLASS)
    removeClass(RADIO_CLASS)
    removeClass(CAMERA_CLASS)
    removeClass(SCREEN_CLASS)
    removeClass(KIOSK_CLASS)
end)
