-- =========================================================================================================
-- LifeRP / server/protection/api.lua
-- Public API of the Protection module: ownership checks and cleanup.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Internal = LifeRP.Modules.Folder("protection")
local PROTECTION = LifeRP.Modules.Table("protection", "PROTECTION")
local SERVICE = LifeRP.Modules.Table("protection", "SERVICE")
local owned = LifeRP.Modules.Table("protection", "owned")
local pendingCleanup = LifeRP.Modules.Table("protection", "pendingCleanup")

function PROTECTION.CanInteract(actor, ent)
    return Internal.canInteract(actor, ent)
end

function PROTECTION.GetOwner(ent)
    local record = Internal.ownerRecord(ent)
    if not record then return nil end
    return { steamid = record.steamid, characterId = record.characterId, createdAt = record.createdAt }
end

function PROTECTION.Cleanup(actor, targetSteamID)
    if not Internal.isBypass(actor) then
        return U.Err("not_authorized", "You are not allowed to clean up protected props.")
    end
    local removed = 0
    for ent, record in pairs(owned) do
        if IsValid(ent) and (not targetSteamID or record.steamid == targetSteamID) then
            owned[ent] = nil
            ent:Remove()
            removed = removed + 1
        elseif not IsValid(ent) then
            owned[ent] = nil
        end
    end
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "protection.cleanup", targetSteamID, { removed = removed })
    end
    return U.Ok({ removed = removed })
end

function PROTECTION.SendState(ply)
    if not IsValid(ply) then return false end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter and players.GetCharacter(ply) or nil
    Core.Push(ply, "protection.state", {
        props = character and Internal.ownedCount(Internal.steamidOf(ply), character.id) or 0,
        limit = Internal.ownershipLimit(),
        globalProps = Internal.globalOwnedCount(),
        globalLimit = Internal.globalLimit(),
        graceSeconds = Internal.graceSeconds(),
    })
    return true
end

function PROTECTION.Inspect(actor)
    if not Internal.isBypass(actor) then
        return U.Err("not_authorized", "You are not allowed to inspect protected props.")
    end
    local trace = IsValid(actor) and actor:GetEyeTrace() or nil
    local ent = trace and trace.Entity
    local target
    if IsValid(ent) then
        local record = Internal.ownerRecord(ent)
        target = {
            model = ent:GetModel(), class = ent:GetClass(),
            owner = record and { steamid = record.steamid, characterId = record.characterId, createdAt = record.createdAt } or nil,
        }
    end
    local list = {}
    for tracked, record in pairs(owned) do
        if IsValid(tracked) then
            local pos = tracked:GetPos()
            list[#list + 1] = {
                entity = tracked:EntIndex(), model = tracked:GetModel(),
                steamid = record.steamid, characterId = record.characterId, createdAt = record.createdAt,
                x = math.floor(pos.x), y = math.floor(pos.y), z = math.floor(pos.z),
            }
        else
            owned[tracked] = nil
        end
    end
    table.sort(list, function(a, b) return a.entity < b.entity end)
    return U.Ok({
        target = target, tracked = list, trackedCount = #list,
        limit = Internal.ownershipLimit(), globalLimit = Internal.globalLimit(), globalCount = Internal.globalOwnedCount(),
        graceSeconds = Internal.graceSeconds(),
    })
end

-- =========================================================================================================
-- Service
-- =========================================================================================================

SERVICE.CanInteract = function(ply, ent) return Internal.canInteract(ply, ent) end
SERVICE.GetOwner = function(ent) return PROTECTION.GetOwner(ent) end
SERVICE.Count = function(steamid) return Internal.ownedCount(steamid) end
SERVICE.CheckConstruction = function(ply, position)
    if type(position) == "table" and position.x and position.y and position.z then
        position = Vector(position.x, position.y, position.z)
    end
    if not position or not position.x then
        position = IsValid(ply) and ply:GetPos() or Vector(0, 0, 0)
    end
    local allowed, reason, zone, authority = Internal.constructionCheck(ply, position)
    return U.Ok({
        allowed = allowed, reason = reason, authority = authority,
        zoneId = zone and zone.id or nil, zoneKind = zone and zone.kind or nil,
        zoneName = zone and zone.name or nil,
        zoneRole = zone and zone.role or nil,
    })
end
SERVICE.CanUseTool = function(ply, tool)
    return Internal.canUseTool(ply, tool)
end
SERVICE.CanUsePhysgun = function(ply)
    return Internal.canUsePhysgun(ply)
end
SERVICE.Inspect = function(actor) return PROTECTION.Inspect(actor) end
SERVICE.ScheduleCleanup = function(steamid, delay)
    return Internal.schedulePendingCleanup(steamid, delay)
end
SERVICE.CancelPendingCleanup = function(steamid)
    return Internal.cancelPendingCleanup(steamid)
end
SERVICE.PendingCleanup = function(steamid)
    return pendingCleanup[steamid]
end
SERVICE.GlobalCount = function() return Internal.globalOwnedCount() end
SERVICE.OwnershipLimit = function() return Internal.ownershipLimit() end
SERVICE.GlobalLimit = function() return Internal.globalLimit() end

