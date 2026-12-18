-- =========================================================================================================
-- LifeRP / server/players/module.lua
-- Module declaration and lifecycle of the Players module.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Internal = LifeRP.Modules.Folder("players")
local PLAYERS = LifeRP.Modules.Table("players", "PLAYERS")
local SERVICE = LifeRP.Modules.Table("players", "SERVICE")
local sessions = LifeRP.Modules.Table("players", "sessions")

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
        Internal.Storage = ctx.Service("Storage")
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
            Internal.applyCharacter(ply)
            sendState(ply)
        end)

        ctx.Hook("PlayerDeath", function(ply)
            local session = getSession(ply)
            if not session then return end
            Internal.dropOnDeath(ply)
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
            Internal.updateLastSeen(session.characterId)
            local inventory = Core.Service("Inventory")
            if inventory and inventory.SessionCleanup then pcall(inventory.SessionCleanup, ply) end
            sessions[ply] = nil
        end)

        ctx.Hook("PlayerButtonDown", function(ply)
            SERVICE.Touch(ply)
        end)

        ctx.Timer(Internal.IDLE_SCAN_INTERVAL, 0, function()
            for ply, session in pairs(sessions) do
                if not IsValid(ply) then
                    sessions[ply] = nil
                else
                    local position = ply:GetPos()
                    if not session.lastPosition or position:Distance(session.lastPosition) >= Internal.POSITION_CHANGE_DISTANCE then
                        session.lastActive = Internal.now()
                        session.lastPosition = position
                    end
                end
            end
        end)

        ctx.Command("heal", "Heal a nearby player (medical jobs).", function(ply, args)
            local query = table.concat(args or {}, " ")
            local target, errorMessage = Internal.findPlayer(ply, query)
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
