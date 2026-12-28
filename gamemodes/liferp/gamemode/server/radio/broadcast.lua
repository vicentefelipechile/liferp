-- =========================================================================================================
-- LifeRP / server/radio/broadcast.lua
-- Live camera, city screens, microphone voice routing and host pickup rights.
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

local Broadcast = LifeRP.Core.Extend("radio").To("broadcast")
local Shared = Broadcast.Category().Shared

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function countMap(mapTable)
    local total = 0
    for _ in pairs(mapTable or {}) do total = total + 1 end
    return total
end

local function isRadioCamera(ent)
    return IsValid(ent) and ent:GetClass() == Shared.CAMERA_CLASS
end

local function canMoveCamera(ply, ent)
    if not isRadioCamera(ent) then return end
    if A.Can(ply, Enums.Privilege.PROTECTION_BYPASS) then return true end
    if Shared.isHost(ply) then return true end
    return false
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function toggleLive(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.toggleLive")
        if existing then return existing end
        local character = Shared.requireHost(actor)
        Core.Service("radio.station").EnsureCamera(actor, character)
        Shared.live = not Shared.live
        Shared.saveState()
        Shared.storeRequest(requestId, "radio.toggleLive", actor, character.id, { live = Shared.live })
        Shared.pushState()
        Core.Notify(actor, Shared.live and "You are live on the city screens." or "The live broadcast ended.", "success")
        return U.Ok({ live = Shared.live })
    end)
end

local function placeScreen(actor, requestId, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.placeScreen")
        if existing then return existing end
        if not A.Can(actor, Enums.Privilege.PANEL_VIEW) then
            Shared.throw("not_authorized", "Only staff can place city screens.")
        end
        local character = Shared.characterOf(actor) or { id = "staff", name = actor:Nick() }
        local world = Shared.loadWorld()
        if countMap(world.screens) >= Shared.MAX_SCREENS then
            Shared.throw("screen_limit", "The city already has too many screens.")
        end
        local size = math.Clamp(math.floor(tonumber(data and data.size) or 1), 1, 3)
        local record = Shared.newRecord(Shared.SCREEN_CLASS, actor, character, { size = size })
        world.screens[record.id] = record
        Shared.saveWorld(game.GetMap(), world)
        Shared.spawnRecord(record, actor)
        Shared.storeRequest(requestId, "radio.placeScreen", actor, character.id, { screenId = record.id })
        LifeRP.Admin.Audit(actor, "radio.placeScreen", record.id, { map = game.GetMap() })
        Shared.pushState()
        Core.Notify(actor, "City screen placed.", "success")
        return U.Ok({ screenId = record.id })
    end)
end

local function removeScreen(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.removeScreen")
        if existing then return existing end
        if not A.Can(actor, Enums.Privilege.PANEL_VIEW) then
            Shared.throw("not_authorized", "Only staff can remove city screens.")
        end
        local ent = Shared.nearestOf(actor, Shared.SCREEN_CLASS)
        if not ent then Shared.throw("not_found", "Look at a city screen first.") end
        local world = Shared.loadWorld()
        world.screens[ent.LifeRPRadioId] = nil
        Shared.saveWorld(game.GetMap(), world)
        local screenId = ent.LifeRPRadioId
        ent:Remove()
        local characterId = Core.Service("Players").GetCharacterId(actor) or "staff"
        Shared.storeRequest(requestId, "radio.removeScreen", actor, characterId, { screenId = screenId })
        LifeRP.Admin.Audit(actor, "radio.removeScreen", screenId, { map = game.GetMap() })
        Shared.pushState()
        Core.Notify(actor, "City screen removed.", "success")
        return U.Ok({ screenId = screenId })
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Broadcast.Start(function()
    Broadcast.Action("radio.toggleLive", function(ply, data)
        return toggleLive(ply, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Broadcast.Action("radio.placeScreen", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.PANEL_VIEW, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "Only staff can place city screens."))
                    return
                end
                done(placeScreen(ply, data and data.requestId, data))
            end)
        end
    end, { rate = { max = 4, window = 10 } })

    Broadcast.Action("radio.removeScreen", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.PANEL_VIEW, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "Only staff can remove city screens."))
                    return
                end
                done(removeScreen(ply, data and data.requestId))
            end)
        end
    end, { rate = { max = 4, window = 10 } })

    Broadcast.Command("radiolive", "Start or stop the live city broadcast.", function(ply)
        local result = toggleLive(ply, "cmd_live_" .. tostring(ply:SteamID64()) .. "_" .. tostring(math.floor(CurTime())))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Broadcast.Command("radioscreen", "Place a city screen where you are looking.", function(ply)
        local result = placeScreen(ply, "cmd_scr_" .. tostring(ply:SteamID64()) .. "_" .. tostring(math.floor(CurTime())))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Broadcast.Command("radioscreenremove", "Remove the city screen you are looking at.", function(ply)
        local result = removeScreen(ply, "cmd_srm_" .. tostring(ply:SteamID64()) .. "_" .. tostring(math.floor(CurTime())))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Broadcast.Hook("PlayerCanHearPlayersVoice", function(listener, talker)
        if not Shared.enabled() or not Shared.micOn then return end
        if not Shared.isHost(talker) then return end
        if listener == talker then return true, false end
        if Shared.nearPoweredRadio(listener) then return true, false end
    end)

    Broadcast.Hook("PhysgunPickup", function(ply, ent)
        local allowed = canMoveCamera(ply, ent)
        if allowed == false then
            Core.Notify(ply, "Only the radio host can move the broadcast camera.", "warning")
            return false
        end
    end)

    Broadcast.Hook("GravGunPickupAllowed", function(ply, ent)
        local allowed = canMoveCamera(ply, ent)
        if allowed == false then return false end
    end)

    Broadcast.Hook("CanPlayerUnfreeze", function(ply, ent)
        local allowed = canMoveCamera(ply, ent)
        if allowed == false then return false end
    end)
end)
