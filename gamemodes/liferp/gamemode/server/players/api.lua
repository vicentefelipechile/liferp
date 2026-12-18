-- =========================================================================================================
-- LifeRP / server/players/api.lua
-- Public API of the Players module: character listing, creation and selection.
-- =========================================================================================================

local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin
local Internal = LifeRP.Modules.Folder("players")
local PLAYERS = LifeRP.Modules.Table("players", "PLAYERS")

function PLAYERS.ListCharacters(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Ok(Internal.characterList(actor))
end

function PLAYERS.CreateCharacter(actor, name)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function() return Internal.createCharacter(actor, name) end)
end

function PLAYERS.SelectCharacter(actor, characterId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function() return Internal.selectCharacter(actor, characterId) end)
end

function PLAYERS.GetActiveCharacter(actor)
    local session = Internal.getSession(actor)
    return session and session.characterId or nil
end

function PLAYERS.GetMapPosition(key)
    return Internal.mapPosition(key)
end

function PLAYERS.HasCapability(actor, capability)
    if not IsValid(actor) or type(capability) ~= "string" then return false end
    local session = Internal.getSession(actor)
    if not session or not session.characterId then return false end
    if capability == "sandbox.build" then
        if session.arrested then return false end
        if session.characterId and IsValid(actor) and actor:Alive() then return true end
        return A.Can(actor, Enums.Privilege.SANDBOX_BUILD)
    end
    if Internal.hasJobCapability(actor, capability) then return true end
    return false
end

function PLAYERS.SendState(actor)
    if not IsValid(actor) then return false end
    Internal.sendState(actor)
    return true
end

