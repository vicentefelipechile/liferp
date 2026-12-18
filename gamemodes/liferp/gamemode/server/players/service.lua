-- =========================================================================================================
-- LifeRP / server/players/service.lua
-- Internal service table of the Players module for trusted module callers.
-- =========================================================================================================

local Internal = LifeRP.Modules.Folder("players")
local PLAYERS = LifeRP.Modules.Table("players", "PLAYERS")
local SERVICE = LifeRP.Modules.Table("players", "SERVICE")
local sessions = LifeRP.Modules.Table("players", "sessions")

SERVICE.GetSession = function(ply) return Internal.Internal.getSession(ply) end
SERVICE.GetCharacterId = function(ply)
    local session = Internal.getSession(ply)
    return session and session.characterId or nil
end
SERVICE.GetCharacter = function(ply)
    local session = Internal.getSession(ply)
    if not session or not session.characterId then return nil end
    return {
        id = session.characterId,
        name = session.characterName,
        jobId = session.jobId,
        arrested = session.arrested,
    }
end
SERVICE.GetCharacterById = function(characterId)
    local row = Internal.currentCharacterRow(characterId)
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
SERVICE.SendState = function(ply) Internal.sendState(ply) end
SERVICE.SendCharacters = function(ply, open) Internal.sendCharacters(ply, open) end
SERVICE.Touch = function(ply)
    local session = Internal.getSession(ply)
    if session then session.lastActive = Internal.now() end
end
SERVICE.IsIdle = function(ply)
    local session = Internal.getSession(ply)
    if not session then return true end
    local threshold = LifeRP.Config.Get("players.idle_seconds") or 900
    return Internal.now() - session.lastActive >= threshold
end
SERVICE.GetMapPosition = function(key) return Internal.mapPosition(key) end
SERVICE.TeleportTo = function(ply, key)
    if not IsValid(ply) then return false end
    return Internal.applyPosition(ply, key)
end
SERVICE.ApplyPosition = function(ply, key) return Internal.applyPosition(ply, key) end
SERVICE.RefreshJob = function(ply, jobId)
    local session = Internal.getSession(ply)
    if not session then return false end
    session.jobId = jobId
    ply:SetNWString("LifeRP.Job", jobId or "citizen")
    Internal.sendState(ply)
    return true
end
SERVICE.SetArrested = function(ply, arrested)
    local session = Internal.getSession(ply)
    if not session then return false end
    session.arrested = arrested == true
    Internal.sendState(ply)
    return true
end
SERVICE.GiveLoadout = function(ply) Internal.giveLoadout(ply) end
SERVICE.RefreshLoadout = function(ply)
    if not IsValid(ply) then return end
    for _, class in ipairs({ "gmod_tool", "weapon_physgun", "weapon_physcannon" }) do
        ply:StripWeapon(class)
    end
    Internal.giveLoadout(ply)
end
SERVICE.ApplyCharacter = function(ply) Internal.applyCharacter(ply) end
SERVICE.IsPersistable = function(ply) return Internal.isPersistable(ply) end

