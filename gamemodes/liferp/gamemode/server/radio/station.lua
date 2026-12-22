-- =========================================================================================================
-- LifeRP / server/radio/station.lua
-- Radio station, portable radios, host prices, sales and the station work panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Station = LifeRP.Core.Extend("radio").To("station")
local Shared = Station.Category().Shared

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function countMap(mapTable)
    local total = 0
    for _ in pairs(mapTable or {}) do total = total + 1 end
    return total
end

local function stationState(actor)
    local character = Shared.characterOf(actor)
    local host = Shared.isHost(actor)
    local world = Shared.loadWorld()
    return {
        isHost = host,
        micOn = Shared.micOn == true,
        live = Shared.live == true,
        radioPrice = Shared.radioPrice,
        adFee = Shared.adFee,
        radios = countMap(world.radios),
        kiosks = countMap(world.kiosks),
        cash = character and (Core.Service("Economy").GetBalance(character.id) or 0) or 0,
        currency = LifeRP.Config.Get("economy.currency") or "$",
        contest = Shared.contest,
        hostName = character and character.name or nil,
    }
end

local function ensureStation(ply, character)
    local world = Shared.loadWorld()
    if world.station then
        local ent = Shared.findById(Shared.STATION_CLASS, world.station.id)
        if IsValid(ent) then return world.station, ent end
        return world.station, Shared.spawnRecord(world.station, ply)
    end
    local record = Shared.newRecord(Shared.STATION_CLASS, ply, character)
    world.station = record
    Shared.saveWorld(game.GetMap(), world)
    return record, Shared.spawnRecord(record, ply)
end

local function ensureCamera(ply, character)
    local world = Shared.loadWorld()
    if world.camera then
        local ent = Shared.findById(Shared.CAMERA_CLASS, world.camera.id)
        if IsValid(ent) then return world.camera, ent end
        return world.camera, Shared.spawnRecord(world.camera, ply)
    end
    local record = Shared.newRecord(Shared.CAMERA_CLASS, ply, character)
    world.camera = record
    Shared.saveWorld(game.GetMap(), world)
    return record, Shared.spawnRecord(record, ply)
end

local function openStation(ply, ent)
    if not IsValid(ply) then return end
    if IsValid(ent) then
        if ply:GetPos():Distance(ent:GetPos()) > Shared.USE_RANGE then
            Core.Notify(ply, "Move closer to the radio station.", "warning")
            return
        end
    end
    Core.OpenMenu(ply, "radio_station", { stationId = IsValid(ent) and ent.LifeRPRadioId or nil })
end

local function openRadio(ply, ent)
    if not IsValid(ply) or not IsValid(ent) then return end
    if ply:GetPos():Distance(ent:GetPos()) > Shared.USE_RANGE then
        Core.Notify(ply, "Move closer to the radio.", "warning")
        return
    end
    Core.OpenMenu(ply, "radio_set", { radioId = ent.LifeRPRadioId })
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function stationSnapshot(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        Shared.currentCharacter(actor)
        return U.Ok(stationState(actor))
    end)
end

local function placeStation(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.placeStation")
        if existing then return existing end
        local character = Shared.requireHost(actor)
        local record, ent = ensureStation(actor, character)
        ensureCamera(actor, character)
        Shared.storeRequest(requestId, "radio.placeStation", actor, character.id, { stationId = record.id })
        Shared.pushState()
        Core.Notify(actor, "Radio station ready. Move the camera with the physgun or gravity gun.", "success")
        return U.Ok({ stationId = record.id, placed = IsValid(ent) })
    end)
end

local function setPrices(actor, radioPrice, adFee, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.setPrices")
        if existing then return existing end
        local character = Shared.requireHost(actor)
        radioPrice = U.ToInt(radioPrice, 0, 1000000)
        adFee = U.ToInt(adFee, 0, 1000000)
        if not radioPrice or not adFee then Shared.throw("invalid_amount", "Enter valid prices.") end
        Shared.radioPrice = radioPrice
        Shared.adFee = adFee
        Shared.saveState()
        Shared.storeRequest(requestId, "radio.setPrices", actor, character.id, { radioPrice = radioPrice, adFee = adFee })
        Shared.pushState()
        Core.Notify(actor, "Station prices updated.", "success")
        return U.Ok({ radioPrice = radioPrice, adFee = adFee })
    end)
end

local function toggleMic(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.toggleMic")
        if existing then return existing end
        local character = Shared.requireHost(actor)
        Shared.micOn = not Shared.micOn
        Shared.saveState()
        Shared.notifyStreamRadio(actor, Shared.micOn)
        Shared.storeRequest(requestId, "radio.toggleMic", actor, character.id, { micOn = Shared.micOn })
        Shared.pushState()
        Core.Notify(actor, Shared.micOn and "Microphone is on. Nearby radios can hear you." or "Microphone is off.", "success")
        return U.Ok({ micOn = Shared.micOn })
    end)
end

local function sellRadio(actor, targetId, placeNow, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.sellRadio")
        if existing then return existing end
        if not Shared.enabled() then Shared.throw("radio_disabled", "The radio station is closed.") end
        local hostPly = Shared.hostPlayer()
        if not hostPly then Shared.throw("no_host", "There is no radio host online.") end
        local host = Shared.characterOf(hostPly)
        if not host then Shared.throw("no_host", "There is no radio host online.") end
        local price = Shared.radioPrice
        local buyerPly, buyer
        if Shared.isHost(actor) and type(targetId) == "string" and targetId ~= "" then
            buyerPly = Core.Service("Players").GetPlayerByCharacterId(targetId)
            buyer = buyerPly and Shared.characterOf(buyerPly)
        else
            buyerPly = actor
            buyer = Shared.characterOf(actor)
        end
        if not buyer then Shared.throw("target_not_found", "That buyer is not nearby.") end
        if buyer.arrested then Shared.throw("arrested", "You cannot buy a radio while arrested.") end
        if buyerPly ~= hostPly and hostPly:GetPos():Distance(buyerPly:GetPos()) > Shared.USE_RANGE
            and not Shared.nearestOf(buyerPly, Shared.STATION_CLASS) then
            Shared.throw("too_far", "Stand next to the host or the radio station.")
        end
        local world = Shared.loadWorld()
        if countMap(world.radios) >= Shared.MAX_RADIOS then
            Shared.throw("radio_limit", "The city already has too many radios.")
        end

        local economy = Core.Service("Economy")
        local inventory = Core.Service("Inventory")
        local receipt
        Shared.Storage.Transaction(function()
            if buyer.id ~= host.id and price > 0 then
                local cash = economy.GetBalance(buyer.id)
                if cash == nil or cash < price then Shared.throw("insufficient_funds", "The buyer does not have enough money.") end
                economy.Debit(buyer.id, price, "Radio purchase", requestId, actor)
                economy.Credit(host.id, price, "Radio sale", requestId .. "_sale", actor)
            end
            if placeNow then
                local record = Shared.newRecord(Shared.RADIO_CLASS, buyerPly, buyer)
                world.radios[record.id] = record
                Shared.saveWorld(game.GetMap(), world)
                Shared.spawnRecord(record, buyerPly)
                receipt = { radioId = record.id, placed = true, price = price, itemIds = {} }
            else
                local itemIds = inventory.DeliverPurchase(buyer.id, Shared.RADIO_ITEM, 1)
                receipt = { placed = false, price = price, itemIds = itemIds }
            end
            Shared.storeRequest(requestId, "radio.sellRadio", actor, buyer.id, receipt)
        end)
        economy.SendState(buyerPly)
        if hostPly ~= buyerPly then economy.SendState(hostPly) end
        inventory.NotifyCharacter(buyer.id)
        Core.Notify(buyerPly, "You bought a radio.", "success")
        if hostPly ~= buyerPly then Core.Notify(hostPly, buyer.name .. " bought a radio.", "success") end
        return U.Ok(receipt)
    end)
end

local function placeOwnedRadio(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.placeOwned")
        if existing then return existing end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        local character = Shared.characterOf(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if character.arrested then Shared.throw("arrested", "You cannot place a radio while arrested.") end
        local inventory = Core.Service("Inventory")
        if inventory.CountItem(character.id, Shared.RADIO_ITEM) < 1 then
            Shared.throw("no_radio", "You do not have a portable radio.")
        end
        local world = Shared.loadWorld()
        if countMap(world.radios) >= Shared.MAX_RADIOS then
            Shared.throw("radio_limit", "The city already has too many radios.")
        end
        local record = Shared.newRecord(Shared.RADIO_CLASS, actor, character)
        Shared.Storage.Transaction(function()
            inventory.ConsumeItem(character.id, Shared.RADIO_ITEM, 1)
            world.radios[record.id] = record
            Shared.saveWorld(game.GetMap(), world)
            Shared.storeRequest(requestId, "radio.placeOwned", actor, character.id, { radioId = record.id })
        end)
        Shared.spawnRecord(record, actor)
        inventory.NotifyCharacter(character.id)
        Core.Notify(actor, "Radio placed.", "success")
        return U.Ok({ radioId = record.id })
    end)
end

local function radioSnapshot(actor, radioId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local characterId = Shared.currentCharacter(actor)
        local world = Shared.loadWorld()
        local record = world.radios[radioId]
        local ent = record and Shared.findById(Shared.RADIO_CLASS, radioId)
        Shared.requireNear(actor, ent)
        return U.Ok({
            id = record.id,
            ownerName = record.ownerName,
            isOwner = record.characterId == characterId,
            powered = record.powered ~= false,
            micOn = Shared.micOn == true,
            contest = Shared.contest,
        })
    end)
end

local function toggleRadio(actor, radioId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.toggleRadio")
        if existing then return existing end
        local characterId = Shared.currentCharacter(actor)
        local world = Shared.loadWorld()
        local record = world.radios[radioId]
        local ent = record and Shared.findById(Shared.RADIO_CLASS, radioId)
        Shared.requireNear(actor, ent)
        if record.characterId ~= characterId and not Shared.isHost(actor) then
            Shared.throw("not_owner", "Only the owner can switch this radio.")
        end
        record.powered = not (record.powered ~= false)
        world.radios[radioId] = record
        Shared.saveWorld(game.GetMap(), world)
        if IsValid(ent) and ent.SetPowered then ent:SetPowered(record.powered) end
        Shared.storeRequest(requestId, "radio.toggleRadio", actor, characterId, { radioId = radioId, powered = record.powered })
        return U.Ok({ radioId = radioId, powered = record.powered })
    end)
end

local function packRadio(actor, radioId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.packRadio")
        if existing then return existing end
        local characterId = Shared.currentCharacter(actor)
        local world = Shared.loadWorld()
        local record = world.radios[radioId]
        local ent = record and Shared.findById(Shared.RADIO_CLASS, radioId)
        Shared.requireNear(actor, ent)
        if record.characterId ~= characterId and not Shared.isHost(actor) then
            Shared.throw("not_owner", "Only the owner can pack this radio.")
        end
        local inventory = Core.Service("Inventory")
        Shared.Storage.Transaction(function()
            inventory.DeliverPurchase(record.characterId, Shared.RADIO_ITEM, 1)
            world.radios[radioId] = nil
            Shared.saveWorld(game.GetMap(), world)
            Shared.storeRequest(requestId, "radio.packRadio", actor, characterId, { radioId = radioId })
        end)
        if IsValid(ent) then ent:Remove() end
        inventory.NotifyCharacter(record.characterId)
        Core.Notify(actor, "Radio packed up.", "success")
        return U.Ok({ radioId = radioId })
    end)
end

Station.Service.OpenStation = openStation
Station.Service.OpenRadio = openRadio
Station.Service.EnsureStation = ensureStation
Station.Service.EnsureCamera = ensureCamera

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Station.Start(function()
    Station.Action("radio.stationState", function(ply)
        return stationSnapshot(ply)
    end, { rate = { max = 8, window = 10 } })

    Station.Action("radio.placeStation", function(ply, data)
        return placeStation(ply, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Station.Action("radio.setPrices", function(ply, data)
        return setPrices(ply, data and data.radioPrice, data and data.adFee, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Station.Action("radio.toggleMic", function(ply, data)
        return toggleMic(ply, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Station.Action("radio.sellRadio", function(ply, data)
        return sellRadio(ply, data and data.targetId, data and data.placeNow == true, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Station.Action("radio.placeOwned", function(ply, data)
        return placeOwnedRadio(ply, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Station.Action("radio.radioState", function(ply, data)
        return radioSnapshot(ply, data and data.radioId)
    end, { rate = { max = 8, window = 10 } })

    Station.Action("radio.toggleRadio", function(ply, data)
        return toggleRadio(ply, data and data.radioId, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Station.Action("radio.packRadio", function(ply, data)
        return packRadio(ply, data and data.radioId, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Station.Command("radio", "Open a nearby radio, station or ad stand.", function(ply)
        local station = Shared.nearestOf(ply, Shared.STATION_CLASS)
        if station then return openStation(ply, station) end
        local radio = Shared.nearestOf(ply, Shared.RADIO_CLASS)
        if radio then return openRadio(ply, radio) end
        local kiosk = Shared.nearestOf(ply, Shared.KIOSK_CLASS)
        if kiosk then
            Core.Service("radio.ads").OpenKiosk(ply, kiosk)
            return
        end
        if Shared.isHost(ply) then
            Core.OpenMenu(ply, "radio_station", {})
            return
        end
        Core.Notify(ply, "Find a radio, the station or an ad stand first.", "warning")
    end)

    Station.Command("radiostation", "Open or place the radio station.", function(ply)
        if not Shared.isHost(ply) then
            local station = Shared.nearestOf(ply, Shared.STATION_CLASS)
            if not station then
                Core.Notify(ply, "Move closer to the radio station.", "warning")
                return
            end
            openStation(ply, station)
            return
        end
        local result = U.Try(function()
            local character = Shared.requireHost(ply)
            ensureStation(ply, character)
            ensureCamera(ply, character)
            return U.Ok(true)
        end)
        if not result.ok then
            Core.Notify(ply, result.error.message, "error")
            return
        end
        openStation(ply, Shared.nearestOf(ply, Shared.STATION_CLASS))
    end)

    Station.Command("placeradio", "Place a portable radio from your bag.", function(ply)
        local result = placeOwnedRadio(ply, "cmd_place_" .. tostring(ply:SteamID64()) .. "_" .. tostring(math.floor(CurTime())))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Station.Command("radiomic", "Turn the radio microphone on or off.", function(ply)
        local result = toggleMic(ply, "cmd_mic_" .. tostring(ply:SteamID64()) .. "_" .. tostring(math.floor(CurTime())))
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Station.Hook("PlayerUse", function(ply, ent)
        if not IsValid(ent) then return end
        if ent:GetClass() == Shared.STATION_CLASS then
            openStation(ply, ent)
            return false
        end
        if ent:GetClass() == Shared.RADIO_CLASS then
            openRadio(ply, ent)
            return false
        end
    end)

    Station.Hook("PlayerSpawn", function(ply)
        if not Shared.isHost(ply) then
            if Shared.micOn or Shared.live then
                local host = Shared.hostPlayer()
                if not host then
                    Shared.micOn = false
                    Shared.live = false
                    Shared.saveState()
                    Shared.pushState()
                end
            end
            return
        end
        local character = Shared.characterOf(ply)
        if not character then return end
        local ok, err = pcall(function()
            ensureStation(ply, character)
            ensureCamera(ply, character)
        end)
        if not ok then
            Core.Diagnostics.Report("Radio", "host_spawn_failed", tostring(err))
        end
    end)
end)
