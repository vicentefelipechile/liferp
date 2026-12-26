-- =========================================================================================================
-- LifeRP / server/radio/ads.lua
-- Paid ad stands, pending image review, refunds and approved screen rotation.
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

local Ads = LifeRP.Core.Extend("radio").To("ads")
local Shared = Ads.Category().Shared

local MAX_PENDING = 40
local MAX_APPROVED = 24
local TITLE_MAX = 48

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function countMap(mapTable)
    local total = 0
    for _ in pairs(mapTable or {}) do total = total + 1 end
    return total
end

local function findPending(adId)
    for index, ad in ipairs(Shared.ads.pending or {}) do
        if ad.id == adId then return ad, index end
    end
    return nil, nil
end

local function publicAd(ad)
    return {
        id = ad.id,
        title = ad.title,
        url = ad.url,
        fee = ad.fee,
        ownerName = ad.ownerName,
        createdAt = ad.createdAt,
    }
end

local function openKiosk(ply, ent)
    if not IsValid(ply) or not IsValid(ent) then return end
    if not Core.ClaimUse(ply) then return end
    if ply:GetPos():Distance(ent:GetPos()) > Shared.USE_RANGE then
        Core.Notify(ply, "Move closer to the ad stand.", "warning")
        return
    end
    Core.OpenMenu(ply, "radio_kiosk", { kioskId = ent.LifeRPRadioId, adFee = Shared.adFee })
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function placeKiosk(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.placeKiosk")
        if existing then return existing end
        local character = Shared.requireHost(actor)
        local world = Shared.loadWorld()
        if countMap(world.kiosks) >= Shared.MAX_KIOSKS then
            Shared.throw("kiosk_limit", "You already placed enough ad stands.")
        end
        local record = Shared.newRecord(Shared.KIOSK_CLASS, actor, character)
        world.kiosks[record.id] = record
        Shared.saveWorld(game.GetMap(), world)
        Shared.spawnRecord(record, actor)
        Shared.storeRequest(requestId, "radio.placeKiosk", actor, character.id, { kioskId = record.id })
        Core.Notify(actor, "Ad stand placed.", "success")
        return U.Ok({ kioskId = record.id })
    end)
end

local function kioskState(actor, kioskId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        Shared.currentCharacter(actor)
        local world = Shared.loadWorld()
        local record = world.kiosks[kioskId]
        local ent = record and Shared.findById(Shared.KIOSK_CLASS, kioskId)
        Shared.requireNear(actor, ent)
        local characterId = Core.Service("Players").GetCharacterId(actor)
        return U.Ok({
            id = record.id,
            adFee = Shared.adFee,
            cash = Core.Service("Economy").GetBalance(characterId) or 0,
            currency = LifeRP.Config.Get("economy.currency") or "$",
            isHost = Shared.isHost(actor),
            imageHosts = Shared.imageHosts(),
        })
    end)
end

local function submitAd(actor, kioskId, title, url, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.submitAd")
        if existing then return existing end
        local character = Shared.characterOf(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if character.arrested then Shared.throw("arrested", "You cannot submit an ad while arrested.") end
        local world = Shared.loadWorld()
        local record = world.kiosks[kioskId]
        local ent = record and Shared.findById(Shared.KIOSK_CLASS, kioskId)
        Shared.requireNear(actor, ent)
        title = U.SanitizeChat(title or "", TITLE_MAX)
        if not title or title == "" then Shared.throw("invalid_title", "Give the ad a short title.") end
        url = U.Trim(url or "")
        if not Shared.isImageUrl(url) then
            Shared.throw("invalid_url", "Use an image link from an allowed image host.")
        end
        if #(Shared.ads.pending or {}) >= MAX_PENDING then
            Shared.throw("queue_full", "Too many ads are waiting for review.")
        end
        local fee = Shared.adFee
        local hostId = Shared.hostCharacterId()
        if not hostId then Shared.throw("no_host", "There is no radio host online to receive the fee.") end
        local economy = Core.Service("Economy")
        local ad = {
            id = Shared.Storage.GenerateId("ad"),
            title = title,
            url = url,
            fee = fee,
            characterId = character.id,
            ownerName = character.name or "Unknown",
            hostId = hostId,
            createdAt = Shared.now(),
        }
        Shared.Storage.Transaction(function()
            if fee > 0 then
                local cash = economy.GetBalance(character.id)
                if cash == nil or cash < fee then Shared.throw("insufficient_funds", "You do not have enough money.") end
                economy.Debit(character.id, fee, "Radio ad hold", requestId, actor)
            end
            Shared.ads.pending[#Shared.ads.pending + 1] = ad
            Shared.saveAds()
            Shared.storeRequest(requestId, "radio.submitAd", actor, character.id, { adId = ad.id, fee = fee })
        end)
        economy.SendState(actor)
        Core.Notify(actor, "Ad sent for staff review.", "success")
        for _, ply in ipairs(player.GetAll()) do
            if A.Can(ply, Enums.Privilege.PANEL_VIEW) then
                Core.Notify(ply, "A radio ad is waiting for review. Use /radioads.", "info")
                Core.Push(ply, "radio.adQueued", { adId = ad.id })
            end
        end
        return U.Ok({ adId = ad.id, fee = fee })
    end)
end

local function pendingAds(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.PANEL_VIEW) then
        return U.Err("not_authorized", "Only staff can review ads.")
    end
    local pending = {}
    for _, ad in ipairs(Shared.ads.pending or {}) do
        pending[#pending + 1] = publicAd(ad)
    end
    local approved = {}
    for _, ad in ipairs(Shared.ads.approved or {}) do
        approved[#approved + 1] = publicAd(ad)
    end
    return U.Ok({ pending = pending, approved = approved })
end

local function reviewAd(actor, adId, approve, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.reviewAd")
        if existing then return existing end
        if not A.Can(actor, Enums.Privilege.PANEL_VIEW) then
            Shared.throw("not_authorized", "Only staff can review ads.")
        end
        local ad, index = findPending(adId)
        if not ad then Shared.throw("ad_not_found", "That ad is no longer waiting.") end
        local economy = Core.Service("Economy")
        Shared.Storage.Transaction(function()
            table.remove(Shared.ads.pending, index)
            if approve then
                if #(Shared.ads.approved or {}) >= MAX_APPROVED then
                    table.remove(Shared.ads.approved, 1)
                end
                Shared.ads.approved[#Shared.ads.approved + 1] = ad
                if (tonumber(ad.fee) or 0) > 0 then
                    local hostId = Shared.hostCharacterId() or ad.hostId
                    if hostId and Core.Service("Players").GetCharacterById(hostId) then
                        economy.Credit(hostId, ad.fee, "Radio ad fee", requestId, actor)
                    end
                end
            elseif (tonumber(ad.fee) or 0) > 0 then
                economy.Credit(ad.characterId, ad.fee, "Radio ad refund", requestId, actor)
            end
            Shared.saveAds()
            Shared.storeRequest(requestId, "radio.reviewAd", actor, ad.characterId, {
                adId = ad.id, approved = approve == true,
            })
        end)
        LifeRP.Admin.Audit(actor, approve and "radio.adApprove" or "radio.adReject", ad.id, {
            title = ad.title, fee = ad.fee, owner = ad.characterId,
        })
        local ownerPly = Core.Service("Players").GetPlayerByCharacterId(ad.characterId)
        if ownerPly then
            economy.SendState(ownerPly)
            Core.Notify(ownerPly, approve and "Your ad was approved." or "Your ad was rejected and the fee was returned.",
                approve and "success" or "warning")
        end
        local hostPly = Shared.hostPlayer()
        if hostPly and approve then economy.SendState(hostPly) end
        Shared.pushState()
        Core.Notify(actor, approve and "Ad approved." or "Ad rejected and refunded.", "success")
        return U.Ok({ adId = ad.id, approved = approve == true })
    end)
end

Ads.Service.OpenKiosk = openKiosk

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Ads.Start(function()
    Ads.Action("radio.placeKiosk", function(ply, data)
        return placeKiosk(ply, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Ads.Action("radio.kioskState", function(ply, data)
        return kioskState(ply, data and data.kioskId)
    end, { rate = { max = 8, window = 10 } })

    Ads.Action("radio.submitAd", function(ply, data)
        return submitAd(ply, data and data.kioskId, data and data.title, data and data.url, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Ads.Action("radio.pendingAds", function(ply)
        return function(done)
            A.Check(ply, Enums.Privilege.PANEL_VIEW, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "Only staff can review ads."))
                    return
                end
                done(pendingAds(ply))
            end)
        end
    end, { rate = { max = 6, window = 10 } })

    Ads.Action("radio.reviewAd", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.PANEL_VIEW, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "Only staff can review ads."))
                    return
                end
                done(reviewAd(ply, data and data.adId, data and data.approve == true, data and data.requestId))
            end)
        end
    end, { rate = { max = 6, window = 10 } })

    Ads.Command("radioads", "Open the pending radio ad review.", function(ply)
        if not A.Can(ply, Enums.Privilege.PANEL_VIEW) then
            Core.Notify(ply, "Only staff can review radio ads.", "error")
            return
        end
        Core.OpenMenu(ply, "radio_ads", {})
    end)

    Ads.Hook("PlayerUse", function(ply, ent)
        if IsValid(ent) and ent:GetClass() == Shared.KIOSK_CLASS then
            openKiosk(ply, ent)
            return false
        end
    end)
end)
