-- =========================================================================================================
-- LifeRP / server/protection/ownership.lua
-- Prop ownership tracking, limits and pending-cleanup scheduling.
-- =========================================================================================================

local Core = LifeRP.Core
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin
local Internal = LifeRP.Modules.Folder("protection")
local PROTECTION = LifeRP.Modules.Table("protection", "PROTECTION")
local SERVICE = LifeRP.Modules.Table("protection", "SERVICE")
local owned = LifeRP.Modules.Table("protection", "owned")
local allowedTools = LifeRP.Modules.Table("protection", "allowedTools")
local lastNotice = LifeRP.Modules.Table("protection", "lastNotice")
local pickupOrigins = LifeRP.Modules.Table("protection", "pickupOrigins")
local pendingCleanup = LifeRP.Modules.Table("protection", "pendingCleanup")

local function configEnabled()
    return LifeRP.Config.Get("protection.enabled") == true
end

local function steamidOf(ply)
    return IsValid(ply) and ply:SteamID64() or nil
end

local function isBypass(ply)
    return IsValid(ply) and A.Can(ply, Enums.Privilege.PROTECTION_BYPASS)
end

local function canBuild(ply)
    if not IsValid(ply) or not ply:Alive() then return false end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter and players.GetCharacter(ply) or nil
    -- Basic construction is a common rule for active non-arrested characters.
    return character ~= nil and not character.arrested
end

local function positionInZone(position, zone)
    if not position or type(zone) ~= "table" or type(zone.min) ~= "table" or type(zone.max) ~= "table" then return false end
    return position.x >= zone.min.x and position.x <= zone.max.x
        and position.y >= zone.min.y and position.y <= zone.max.y
        and position.z >= zone.min.z and position.z <= zone.max.z
end

local function zoneAt(position)
    local properties = Core.Service("Properties")
    if not properties or not properties.ZonesActive then return nil end
    local zones = properties.ZonesActive(game.GetMap())
    for _, zone in ipairs(zones or {}) do
        if positionInZone(position, zone) then return zone end
    end
    return nil
end

local function propertyAuthority(ply, zone)
    local steamid = steamidOf(ply)
    if not steamid then return "none" end
    local storage = Core.Service("Storage")
    if not storage then return "none" end
    local map = game.GetMap()
    for _, key in ipairs(type(zone.doors) == "table" and zone.doors or {}) do
        local row = storage.Row("SELECT owner_steamid, access FROM liferp_properties WHERE map = "
            .. storage.Escape(map) .. " AND entity_key = " .. storage.Escape(key))
        if row then
            if row.owner_steamid == steamid then return "owner" end
            local list = storage.JsonDecode(row.access, {})
            if type(list) == "table" then
                for _, sid in ipairs(list) do
                    if sid == steamid then return "authorized" end
                end
            end
        end
    end
    return "none"
end

local function constructionMessage(reason)
    if reason == "exclusion" then return "This area is protected by an exclusion zone." end
    if reason == "property_restricted" then return "Only the property owner and authorized players can build here." end
    if reason == "arrested" then return "You cannot build while arrested." end
    if reason == "dead" then return "Wait until you respawn to build." end
    if reason == "no_character" then return "Select a character before building." end
    return "You cannot build here."
end

-- Authoritative construction rule for a world position (staff bypass is applied by hooks).
local function constructionCheck(ply, position)
    if not configEnabled() then return true, "disabled", nil, "disabled" end
    if not IsValid(ply) or not ply:Alive() then return false, "dead", nil, nil end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter and players.GetCharacter(ply) or nil
    if not character then return false, "no_character", nil, nil end
    if character.arrested then return false, "arrested", nil, nil end
    local zone = zoneAt(position)
    if not zone then return true, "exterior", nil, "public" end
    if zone.kind == "exclusion" then return false, "exclusion", zone, "excluded" end
    local authority = propertyAuthority(ply, zone)
    if authority == "owner" or authority == "authorized" then
        return true, zone.kind, zone, authority
    end
    return false, "property_restricted", zone, "none"
end

local function refreshTools()
    allowedTools = {}
    for _, tool in ipairs(LifeRP.Config.Get("protection.allowed_tools") or {}) do
        allowedTools[tool] = true
    end
end

local function ownerRecord(ent)
    return owned[ent]
end

local function ownedCount(steamid, characterId)
    local count = 0
    for ent, record in pairs(owned) do
        if not IsValid(ent) then
            owned[ent] = nil
        elseif record.steamid == steamid and (not characterId or record.characterId == characterId) then
            count = count + 1
        end
    end
    return count
end

local function ownershipLimit()
    return tonumber(LifeRP.Config.Get("protection.max_props")) or 40
end

local function globalLimit()
    return tonumber(LifeRP.Config.Get("protection.max_props_global")) or 200
end

local function graceSeconds()
    local value = tonumber(LifeRP.Config.Get("protection.disconnect_grace_seconds"))
    if value == nil then value = 120 end
    return math.max(0, value)
end

local function globalOwnedCount()
    local count = 0
    for ent in pairs(owned) do
        if IsValid(ent) then count = count + 1 else owned[ent] = nil end
    end
    return count
end

local function ownedBySteamid(steamid)
    local count = 0
    for ent, record in pairs(owned) do
        if not IsValid(ent) then
            owned[ent] = nil
        elseif record.steamid == steamid then
            count = count + 1
        end
    end
    return count
end

local function removeOwnedBySteamid(steamid, reason)
    local removed = 0
    for ent, record in pairs(owned) do
        if not IsValid(ent) then
            owned[ent] = nil
        elseif record.steamid == steamid then
            owned[ent] = nil
            pickupOrigins[ent] = nil
            ent:Remove()
            removed = removed + 1
        end
    end
    if LifeRP.Admin and LifeRP.Admin.Audit and removed > 0 then
        pcall(LifeRP.Admin.Audit, nil, reason or "protection.cleanup", steamid, { removed = removed, actor = "system" })
    end
    return removed
end

local function cancelPendingCleanup(steamid)
    if not steamid then return false end
    local name = "LifeRP.Protection.Grace." .. tostring(steamid)
    if timer.Exists(name) then timer.Remove(name) end
    pendingCleanup[steamid] = nil
    return true
end

local function schedulePendingCleanup(steamid, delay)
    if not steamid then return 0 end
    cancelPendingCleanup(steamid)
    if ownedBySteamid(steamid) == 0 then return 0 end
    local wait = tonumber(delay)
    if wait == nil then wait = graceSeconds() end
    wait = math.max(0, wait)
    if wait <= 0 then
        return removeOwnedBySteamid(steamid, "protection.disconnectCleanup")
    end
    local name = "LifeRP.Protection.Grace." .. tostring(steamid)
    timer.Create(name, wait, 1, function()
        pendingCleanup[steamid] = nil
        removeOwnedBySteamid(steamid, "protection.disconnectCleanup")
    end)
    pendingCleanup[steamid] = { timer = name, expiresAt = os.time() + wait }
    return -1
end

local function notify(ply, message, kind)
    if not IsValid(ply) then return end
    local current = CurTime()
    if current - (lastNotice[ply] or 0) < 2 then return end
    lastNotice[ply] = current
    Core.Notify(ply, message, kind or "warning")
end

local function claim(ply, ent)
    if not IsValid(ply) or not IsValid(ent) then return false end
    if not configEnabled() then return true end
    if owned[ent] then return true end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter(ply)
    if not character then
        notify(ply, "Select a character before spawning props.", "error")
        return false
    end
    if not canBuild(ply) and not isBypass(ply) then
        notify(ply, "You do not have construction permissions.", "error")
        return false
    end
    if not isBypass(ply) then
        local allowed, reason = constructionCheck(ply, ent:GetPos())
        if not allowed then
            notify(ply, constructionMessage(reason), "error")
            return false
        end
    end

    local maxProps = ownershipLimit()
    if maxProps > 0 and ownedCount(steamidOf(ply), character.id) >= maxProps then
        notify(ply, string.format("You reached the prop limit (%d).", maxProps), "error")
        return false
    end
    local maxGlobal = globalLimit()
    if maxGlobal > 0 and globalOwnedCount() >= maxGlobal then
        notify(ply, string.format("The server prop limit (%d) has been reached.", maxGlobal), "error")
        return false
    end

    owned[ent] = {
        steamid = steamidOf(ply),
        characterId = character.id,
        createdAt = os.time(),
    }
    return true
end

local function canInteract(ply, ent)
    if not configEnabled() then return true end
    if not IsValid(ply) or not IsValid(ent) then return false end
    local record = ownerRecord(ent)
    if not record then return true end
    if isBypass(ply) then return true end
    return record.steamid == steamidOf(ply)
end

local function jobFor(ply)
    local players = Core.Service("Players")
    local character = players and players.GetCharacter and players.GetCharacter(ply) or nil
    if not character then return nil end
    for _, job in ipairs(LifeRP.Config.Get("jobs") or {}) do
        if job.id == character.jobId then return job end
    end
    return nil
end

local function jobToolSet(ply)
    local job = jobFor(ply)
    if not job or type(job.tools) ~= "table" then return nil end
    local set = {}
    for _, tool in ipairs(job.tools) do set[tool] = true end
    return set
end

local function canUseTool(ply, tool)
    local tools = jobToolSet(ply)
    if tools then return tools[tool] == true end
    return canBuild(ply) and allowedTools[tool] == true
end

local function canUsePhysgun(ply)
    local tools = jobToolSet(ply)
    if tools then return tools.physgun == true end
    return canBuild(ply)
end

local function shouldBlockTool(ply, tr, tool)
    if not configEnabled() then return false end
    if isBypass(ply) then return false end
    if not canUseTool(ply, tool) then return true end
    if tr and IsValid(tr.Entity) then
        if not canInteract(ply, tr.Entity) then return true end
    end
    local targetPos = tr and tr.HitPos or (tr and IsValid(tr.Entity) and tr.Entity:GetPos()) or ply:GetPos()
    local allowed = constructionCheck(ply, targetPos)
    if not allowed then return true end
    return false
end

LifeRP.Modules.Define("protection", {
    configEnabled = configEnabled,
    steamidOf = steamidOf,
    isBypass = isBypass,
    canBuild = canBuild,
    zoneAt = zoneAt,
    constructionMessage = constructionMessage,
    constructionCheck = constructionCheck,
    refreshTools = refreshTools,
    ownerRecord = ownerRecord,
    ownedCount = ownedCount,
    ownershipLimit = ownershipLimit,
    globalLimit = globalLimit,
    graceSeconds = graceSeconds,
    globalOwnedCount = globalOwnedCount,
    ownedBySteamid = ownedBySteamid,
    cancelPendingCleanup = cancelPendingCleanup,
    schedulePendingCleanup = schedulePendingCleanup,
    notify = notify,
    claim = claim,
    canInteract = canInteract,
    canUseTool = canUseTool,
    canUsePhysgun = canUsePhysgun,
    shouldBlockTool = shouldBlockTool,
})

