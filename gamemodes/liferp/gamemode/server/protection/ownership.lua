-- =========================================================================================================
-- LifeRP / server/protection/ownership.lua
-- Prop ownership tracking, limits, construction zones and protection hooks for the protection category.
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

local Ownership = LifeRP.Core.Extend("protection").To("ownership")
local Shared = Ownership.Category().Shared

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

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
    local steamid = Shared.steamidOf(ply)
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
    if reason == Enums.ZoneKind.EXCLUSION then return "This area is protected by an exclusion zone." end
    if reason == "property_restricted" then return "Only the property owner and authorized players can build here." end
    if reason == "arrested" then return "You cannot build while arrested." end
    if reason == "dead" then return "Wait until you respawn to build." end
    if reason == "no_character" then return "Select a character before building." end
    return "You cannot build here."
end

-- Authoritative construction rule for a world position (staff bypass is applied by hooks).
local function constructionCheck(ply, position)
    if not Shared.configEnabled() then return true, "disabled", nil, "disabled" end
    if not IsValid(ply) or not ply:Alive() then return false, "dead", nil, nil end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter and players.GetCharacter(ply) or nil
    if not character then return false, "no_character", nil, nil end
    if character.arrested then return false, "arrested", nil, nil end
    local zone = zoneAt(position)
    if not zone then return true, "exterior", nil, "public" end
    if zone.kind == Enums.ZoneKind.EXCLUSION then return false, "exclusion", zone, "excluded" end
    local authority = propertyAuthority(ply, zone)
    if authority == "owner" or authority == "authorized" then
        return true, zone.kind, zone, authority
    end
    return false, "property_restricted", zone, "none"
end

local function refreshTools()
    for tool in pairs(Shared.allowedTools) do Shared.allowedTools[tool] = nil end
    for _, tool in ipairs(LifeRP.Config.Get("protection.allowed_tools") or {}) do
        Shared.allowedTools[tool] = true
    end
end

local function ownerRecord(ent)
    return Shared.owned[ent]
end

local function ownedCount(steamid, characterId)
    local count = 0
    for ent, record in pairs(Shared.owned) do
        if not IsValid(ent) then
            Shared.owned[ent] = nil
        elseif record.steamid == steamid and (not characterId or record.characterId == characterId) then
            count = count + 1
        end
    end
    return count
end

local function globalOwnedCount()
    local count = 0
    for ent in pairs(Shared.owned) do
        if IsValid(ent) then count = count + 1 else Shared.owned[ent] = nil end
    end
    return count
end

local function ownedBySteamid(steamid)
    local count = 0
    for ent, record in pairs(Shared.owned) do
        if not IsValid(ent) then
            Shared.owned[ent] = nil
        elseif record.steamid == steamid then
            count = count + 1
        end
    end
    return count
end

local function audit(actor, action, target, data)
    if not (LifeRP.Admin and LifeRP.Admin.Audit) then return end
    local ok, err = pcall(LifeRP.Admin.Audit, actor, action, target, data)
    if not ok then Core.Diagnostics.Report("protection.ownership", "audit_failed", tostring(err)) end
end

local function removeOwnedBySteamid(steamid, reason)
    local removed = 0
    for ent, record in pairs(Shared.owned) do
        if not IsValid(ent) then
            Shared.owned[ent] = nil
        elseif record.steamid == steamid then
            Shared.owned[ent] = nil
            Shared.pickupOrigins[ent] = nil
            ent:Remove()
            removed = removed + 1
        end
    end
    if removed > 0 then
        audit(nil, reason or "protection.cleanup", steamid, { removed = removed, actor = "system" })
    end
    return removed
end

local function cancelPendingCleanup(steamid)
    if not steamid then return false end
    local name = "LifeRP.Protection.Grace." .. tostring(steamid)
    if timer.Exists(name) then timer.Remove(name) end
    Shared.pendingCleanup[steamid] = nil
    return true
end

-- Named timers stay addressable by steamid so disconnect cleanup can be cancelled on reconnect.
local function schedulePendingCleanup(steamid, delay)
    if not steamid then return 0 end
    cancelPendingCleanup(steamid)
    if ownedBySteamid(steamid) == 0 then return 0 end
    local wait = tonumber(delay)
    if wait == nil then wait = Shared.graceSeconds() end
    wait = math.max(0, wait)
    if wait <= 0 then
        return removeOwnedBySteamid(steamid, "protection.disconnectCleanup")
    end
    local name = "LifeRP.Protection.Grace." .. tostring(steamid)
    timer.Create(name, wait, 1, function()
        Shared.pendingCleanup[steamid] = nil
        removeOwnedBySteamid(steamid, "protection.disconnectCleanup")
    end)
    Shared.pendingCleanup[steamid] = { timer = name, expiresAt = os.time() + wait }
    return -1
end

local function notify(ply, message, kind)
    if not IsValid(ply) then return end
    local current = CurTime()
    if current - (Shared.lastNotice[ply] or 0) < 2 then return end
    Shared.lastNotice[ply] = current
    Core.Notify(ply, message, kind or "warning")
end

local function sameDimension(ply, ent)
    local dimensions = Core.Service("Dimensions")
    if not dimensions or not dimensions.GetPlayer or not dimensions.GetEntity then return true end
    local entDim = dimensions.GetEntity(ent)
    if entDim == nil then return false end
    return dimensions.GetPlayer(ply) == entDim
end

local function claim(ply, ent)
    if not IsValid(ply) or not IsValid(ent) then return false end
    if not Shared.configEnabled() then return true end
    if Shared.owned[ent] then return true end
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

    local maxProps = Shared.ownershipLimit()
    if maxProps > 0 and ownedCount(Shared.steamidOf(ply), character.id) >= maxProps then
        notify(ply, string.format("You reached the prop limit (%d).", maxProps), "error")
        return false
    end
    local maxGlobal = Shared.globalLimit()
    if maxGlobal > 0 and globalOwnedCount() >= maxGlobal then
        notify(ply, string.format("The server prop limit (%d) has been reached.", maxGlobal), "error")
        return false
    end

    Shared.owned[ent] = {
        steamid = Shared.steamidOf(ply),
        characterId = character.id,
        createdAt = os.time(),
    }
    local dimensions = Core.Service("Dimensions")
    if dimensions and dimensions.SetEntity then
        dimensions.SetEntity(ent, dimensions.GetPlayer and dimensions.GetPlayer(ply) or 0)
    end
    return true
end

local function canInteract(ply, ent)
    if not IsValid(ply) or not IsValid(ent) then return false end
    -- Dimensions stay a hard boundary even for bypass holders and when protection is off.
    if not sameDimension(ply, ent) then return false end
    if not Shared.configEnabled() then return true end
    local record = ownerRecord(ent)
    if not record then return true end
    if isBypass(ply) then return true end
    return record.steamid == Shared.steamidOf(ply)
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
    return canBuild(ply) and Shared.allowedTools[tool] == true
end

local function canUsePhysgun(ply)
    local tools = jobToolSet(ply)
    if tools then return tools.physgun == true end
    return canBuild(ply)
end

local function shouldBlockTool(ply, tr, tool)
    if not Shared.configEnabled() then return false end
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

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function getOwner(ent)
    local record = ownerRecord(ent)
    if not record then return nil end
    return { steamid = record.steamid, characterId = record.characterId, createdAt = record.createdAt }
end

local function cleanup(actor, targetSteamID)
    if not isBypass(actor) then
        return U.Err("not_authorized", "You are not allowed to clean up protected props.")
    end
    local removed = 0
    for ent, record in pairs(Shared.owned) do
        if IsValid(ent) and (not targetSteamID or record.steamid == targetSteamID) then
            Shared.owned[ent] = nil
            ent:Remove()
            removed = removed + 1
        elseif not IsValid(ent) then
            Shared.owned[ent] = nil
        end
    end
    audit(actor, "protection.cleanup", targetSteamID, { removed = removed })
    return U.Ok({ removed = removed })
end

local function sendState(ply)
    if not IsValid(ply) then return false end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter and players.GetCharacter(ply) or nil
    Core.Push(ply, "protection.state", {
        props = character and ownedCount(Shared.steamidOf(ply), character.id) or 0,
        limit = Shared.ownershipLimit(),
        globalProps = globalOwnedCount(),
        globalLimit = Shared.globalLimit(),
        graceSeconds = Shared.graceSeconds(),
    })
    return true
end

local function inspect(actor)
    if not isBypass(actor) then
        return U.Err("not_authorized", "You are not allowed to inspect protected props.")
    end
    local trace = IsValid(actor) and actor:GetEyeTrace() or nil
    local ent = trace and trace.Entity
    local target
    if IsValid(ent) then
        local record = ownerRecord(ent)
        target = {
            model = ent:GetModel(), class = ent:GetClass(),
            owner = record and { steamid = record.steamid, characterId = record.characterId, createdAt = record.createdAt } or nil,
        }
    end
    local list = {}
    for tracked, record in pairs(Shared.owned) do
        if IsValid(tracked) then
            local pos = tracked:GetPos()
            list[#list + 1] = {
                entity = tracked:EntIndex(), model = tracked:GetModel(),
                steamid = record.steamid, characterId = record.characterId, createdAt = record.createdAt,
                x = math.floor(pos.x), y = math.floor(pos.y), z = math.floor(pos.z),
            }
        else
            Shared.owned[tracked] = nil
        end
    end
    table.sort(list, function(a, b) return a.entity < b.entity end)
    return U.Ok({
        target = target, tracked = list, trackedCount = #list,
        limit = Shared.ownershipLimit(), globalLimit = Shared.globalLimit(), globalCount = globalOwnedCount(),
        graceSeconds = Shared.graceSeconds(),
    })
end

local function checkConstruction(ply, position)
    if type(position) == "table" and position.x and position.y and position.z then
        position = Vector(position.x, position.y, position.z)
    end
    if not position or not position.x then
        position = IsValid(ply) and ply:GetPos() or Vector(0, 0, 0)
    end
    local allowed, reason, zone, authority = constructionCheck(ply, position)
    return U.Ok({
        allowed = allowed, reason = reason, authority = authority,
        zoneId = zone and zone.id or nil, zoneKind = zone and zone.kind or nil,
        zoneName = zone and zone.name or nil,
        zoneRole = zone and zone.role or nil,
    })
end

local function pendingCleanup(steamid)
    return Shared.pendingCleanup[steamid]
end

Shared.isBypass = isBypass
Shared.canBuild = canBuild
Shared.zoneAt = zoneAt
Shared.constructionMessage = constructionMessage
Shared.constructionCheck = constructionCheck
Shared.refreshTools = refreshTools
Shared.ownerRecord = ownerRecord
Shared.ownedCount = ownedCount
Shared.ownedBySteamid = ownedBySteamid
Shared.globalOwnedCount = globalOwnedCount
Shared.cancelPendingCleanup = cancelPendingCleanup
Shared.schedulePendingCleanup = schedulePendingCleanup
Shared.notify = notify
Shared.claim = claim
Shared.canInteract = canInteract
Shared.canUseTool = canUseTool
Shared.canUsePhysgun = canUsePhysgun
Shared.shouldBlockTool = shouldBlockTool
Shared.CanInteract = canInteract
Shared.GetOwner = getOwner
Shared.Cleanup = cleanup
Shared.SendState = sendState
Shared.Inspect = inspect
Shared.Count = function(steamid) return ownedCount(steamid) end
Shared.CheckConstruction = checkConstruction
Shared.CanUseTool = canUseTool
Shared.CanUsePhysgun = canUsePhysgun
Shared.ScheduleCleanup = schedulePendingCleanup
Shared.CancelPendingCleanup = cancelPendingCleanup
Shared.PendingCleanup = pendingCleanup
Shared.GlobalCount = globalOwnedCount

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Ownership.Api("CanInteract", canInteract)
Ownership.Api("GetOwner", getOwner)
Ownership.Api("Cleanup", cleanup)
Ownership.Api("SendState", sendState)

Ownership.Start(function()
    local function spawnAllowed(ply)
        if not canBuild(ply) then
            notify(ply, constructionMessage(not IsValid(ply) or not ply:Alive() and "dead" or "arrested"), "error")
            return false
        end
        local players = Core.Service("Players")
        local character = players and players.GetCharacter and players.GetCharacter(ply) or nil
        local maxProps = Shared.ownershipLimit()
        if character and maxProps > 0 and ownedCount(Shared.steamidOf(ply), character.id) >= maxProps then
            notify(ply, string.format("You reached the prop limit (%d).", maxProps), "error")
            return false
        end
        local maxGlobal = Shared.globalLimit()
        if maxGlobal > 0 and globalOwnedCount() >= maxGlobal then
            notify(ply, string.format("The server prop limit (%d) has been reached.", maxGlobal), "error")
            return false
        end
        if isBypass(ply) then return true end
        local trace = IsValid(ply) and ply:GetEyeTrace() or nil
        local position = trace and trace.HitPos or (ply:GetPos() + ply:GetAimVector() * 64)
        local allowed, reason = constructionCheck(ply, position)
        if not allowed then
            notify(ply, constructionMessage(reason), "error")
            return false
        end
        return true
    end
    Ownership.Hook("PlayerSpawnProp", function(ply)
        if not spawnAllowed(ply) then return false end
    end)
    Ownership.Hook("PlayerSpawnRagdoll", function(ply)
        if not spawnAllowed(ply) then return false end
    end)

    local function register(ply, ent)
        if not IsValid(ply) or not IsValid(ent) then return end
        if not claim(ply, ent) then
            ent:Remove()
        end
    end

    Ownership.Hook("PlayerSpawnedProp", function(ply, model, ent) register(ply, ent) end)
    Ownership.Hook("PlayerSpawnedRagdoll", function(ply, model, ent) register(ply, ent) end)
    Ownership.Hook("PlayerSpawnedVehicle", function(ply, ent) register(ply, ent) end)
    Ownership.Hook("PlayerSpawnedSENT", function(ply, ent) register(ply, ent) end)

    Ownership.Hook("EntityRemoved", function(ent)
        Shared.owned[ent] = nil
        Shared.pickupOrigins[ent] = nil
    end)

    Ownership.Hook("CanTool", function(ply, tr, tool)
        if shouldBlockTool(ply, tr, tool) then
            notify(ply, "You cannot use that tool here.", "warning")
            return false
        end
    end)

    Ownership.Hook("PhysgunPickup", function(ply, ent)
        if not Shared.configEnabled() then return end
        if isBypass(ply) then return end
        if not canUsePhysgun(ply) then return false end
        if not LifeRP.Config.Get("protection.allow_physgun") then return false end
        if not canInteract(ply, ent) then
            notify(ply, "That prop belongs to another player.", "warning")
            return false
        end
        local allowed, reason = constructionCheck(ply, ent:GetPos())
        if not allowed then
            notify(ply, constructionMessage(reason), "warning")
            return false
        end
        Shared.pickupOrigins[ent] = { pos = ent:GetPos(), ply = ply }
    end)

    local function checkDropOrigin(ply, ent)
        local origin = Shared.pickupOrigins[ent]
        Shared.pickupOrigins[ent] = nil
        if not origin or origin.ply ~= ply then return end
        if isBypass(ply) then return end
        local allowed, reason = constructionCheck(ply, ent:GetPos())
        if not allowed then
            ent:SetPos(origin.pos)
            ent:SetVelocity(Vector(0, 0, 0))
            notify(ply, constructionMessage(reason), "warning")
            return false
        end
    end
    Ownership.Hook("PhysgunDrop", checkDropOrigin)
    Ownership.Hook("GravGunOnDropped", checkDropOrigin)

    Ownership.Hook("GravGunPickupAllowed", function(ply, ent)
        if not Shared.configEnabled() then return end
        if isBypass(ply) then return end
        if not canBuild(ply) then return false end
        if not canInteract(ply, ent) then
            notify(ply, "That prop belongs to another player.", "warning")
            return false
        end
        local allowed, reason = constructionCheck(ply, ent:GetPos())
        if not allowed then
            notify(ply, constructionMessage(reason), "warning")
            return false
        end
        Shared.pickupOrigins[ent] = { pos = ent:GetPos(), ply = ply }
    end)

    Ownership.Hook("GravGunPunt", function(ply, ent)
        if not Shared.configEnabled() then return end
        if isBypass(ply) then return end
        if not canBuild(ply) then return false end
        if not canInteract(ply, ent) then
            notify(ply, "That prop belongs to another player.", "warning")
            return false
        end
    end)

    Ownership.Hook("AllowPlayerPickup", function(ply, ent)
        if not Shared.configEnabled() then return end
        if isBypass(ply) then return end
        if ownerRecord(ent) and not canInteract(ply, ent) then
            notify(ply, "That prop belongs to another player.", "warning")
            return false
        end
    end)

    Ownership.Hook("PlayerUse", function(ply, ent)
        if not Shared.configEnabled() then return end
        if isBypass(ply) then return end
        if ownerRecord(ent) and not canInteract(ply, ent) then
            notify(ply, "That prop belongs to another player.", "warning")
            return false
        end
    end)

    Ownership.Hook("EntityTakeDamage", function(target, damageInfo)
        if IsValid(target) and target.GetJarId and target:GetJarId() ~= "" then return end
        if not Shared.configEnabled() then return end
        local attacker = damageInfo:GetAttacker()
        local attackerPly = IsValid(attacker) and attacker:IsPlayer() and attacker or nil
        if not ownerRecord(target) then
            -- Protected zones keep map and player props safe from unauthorized damage.
            if IsValid(target) and not (attackerPly and isBypass(attackerPly)) then
                local zone = zoneAt(target:GetPos())
                if zone then
                    if zone.kind == Enums.ZoneKind.EXCLUSION then return true end
                    if not attackerPly then return true end
                    local allowed = constructionCheck(attackerPly, target:GetPos())
                    if not allowed then return true end
                end
            end
            return
        end
        if LifeRP.Config.Get("protection.allow_prop_damage") then return end
        if IsValid(attacker) and attacker:IsPlayer() then
            if isBypass(attacker) then return end
            if ownerRecord(target).steamid == Shared.steamidOf(attacker) then return end
        end
        return true
    end)

    Ownership.Command("cleanupprops", "Remove your protected props.", function(ply)
        if not isBypass(ply) then
            local players = Core.Service("Players")
            local character = players and players.GetCharacter(ply)
            if not character then Core.Notify(ply, "Select a character first.", "error") return end
            local removed = 0
            for ent, record in pairs(Shared.owned) do
                if IsValid(ent) and record.steamid == Shared.steamidOf(ply) then
                    Shared.owned[ent] = nil
                    Shared.pickupOrigins[ent] = nil
                    ent:Remove()
                    removed = removed + 1
                elseif not IsValid(ent) then
                    Shared.owned[ent] = nil
                end
            end
            Core.Notify(ply, string.format("Removed %d prop(s).", removed), "success")
            return
        end
        local result = cleanup(ply, nil)
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Ownership.Action("protection.state", function(ply)
        local players = Core.Service("Players")
        local character = players and players.GetCharacter(ply)
        if not character then
            return U.Ok({ props = 0, limit = Shared.ownershipLimit(), globalProps = globalOwnedCount(),
                globalLimit = Shared.globalLimit(), graceSeconds = Shared.graceSeconds() })
        end
        return U.Ok({
            props = ownedCount(Shared.steamidOf(ply), character.id),
            limit = Shared.ownershipLimit(),
            globalProps = globalOwnedCount(),
            globalLimit = Shared.globalLimit(),
            graceSeconds = Shared.graceSeconds(),
        })
    end, { rate = { max = 4, window = 10 } })

    Ownership.Action("admin.protectionInspect", function(ply)
        return inspect(ply)
    end, { rate = { max = 6, window = 10 } })

    Ownership.Action("admin.protectionCleanup", function(ply, data)
        if not isBypass(ply) then return U.Err("not_authorized", "You are not allowed to clean up protected props.") end
        local target = data and type(data.steamid) == "string" and data.steamid ~= "" and data.steamid or nil
        return cleanup(ply, target)
    end, { rate = { max = 4, window = 10 } })

    Ownership.Hook("PlayerDisconnected", function(ply)
        local steamid = Shared.steamidOf(ply)
        if steamid then schedulePendingCleanup(steamid) end
    end)

    Ownership.Hook("PlayerInitialSpawn", function(ply)
        local steamid = Shared.steamidOf(ply)
        if steamid then cancelPendingCleanup(steamid) end
    end)
end)
