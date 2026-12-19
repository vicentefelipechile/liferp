-- =========================================================================================================
-- LifeRP / server/economy/trade.lua
-- Secure trades (in-memory sessions; pushes state to both participants).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Trade = LifeRP.Core.Extend("economy").To("trade")
local Shared = Trade.Category().Shared

Trade.Requires("economy.payments")

local trades = {}
local TRADE_TTL = 180

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function tradeRange()
    return math.max(32, tonumber(LifeRP.Config.Get("economy.trade_range")) or 180)
end

local function playerBySteam(steam)
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and Shared.steamidOf(ply) == steam then return ply end
    end
    return nil
end

Trade.Service.PlayerBySteam = playerBySteam

local function tradeOfferEnties(offer)
    local items = {}
    for instanceId, snapshot in pairs((offer and offer.items) or {}) do
        local def = Shared.itemById(snapshot.definitionId)
        items[#items + 1] = {
            instanceId = instanceId, definitionId = snapshot.definitionId,
            name = def and def.name or snapshot.definitionId, quantity = snapshot.quantity,
        }
    end
    table.sort(items, function(a, b) return tostring(a.instanceId) < tostring(b.instanceId) end)
    return items
end

local function tradePublicState(trade)
    local participants = {}
    for steam, info in pairs(trade.participants) do
        participants[#participants + 1] = {
            steamid = steam, name = info.name, characterId = info.characterId,
            cash = trade.offers[steam] and trade.offers[steam].cash or 0,
            items = tradeOfferEnties(trade.offers[steam]),
            accepted = trade.accepted[steam] == trade.revision,
        }
    end
    table.sort(participants, function(a, b) return tostring(a.steamid) < tostring(b.steamid) end)
    return {
        tradeId = trade.id, revision = trade.revision, status = trade.status,
        expiresAt = trade.expiresAt, range = tradeRange(), participants = participants,
        bothAccepted = trade.accepted[trade.participantA] == trade.revision
            and trade.accepted[trade.participantB] == trade.revision,
        reason = trade.reason,
    }
end

local function pushTradeState(trade)
    local state = tradePublicState(trade)
    for _, steam in ipairs({ trade.participantA, trade.participantB }) do
        local ply = playerBySteam(steam)
        if IsValid(ply) then Core.Push(ply, "economy.trade", state) end
    end
end

local function invalidateTradeAccepts(trade)
    trade.accepted = {}
end

local function closeTrade(trade, status, reason)
    if trade.status ~= Enums.TradeStatus.OPEN then return end
    trade.status = status
    trade.reason = reason
    trade.closedAt = Shared.now()
    pushTradeState(trade)
end

local function cancelTradesForPlayer(ply, reason)
    local steam = Shared.steamidOf(ply)
    if not steam then return end
    for _, trade in pairs(trades) do
        if trade.status == Enums.TradeStatus.OPEN and trade.participants[steam] then
            closeTrade(trade, Enums.TradeStatus.CANCELED, reason or "participant_left")
        end
    end
end

local function tradeForActor(actor, tradeId)
    local steam = Shared.steamidOf(actor)
    local trade = trades[tradeId]
    if steam and trade and trade.participants[steam] then return trade, steam end
    return nil, steam
end

local function validateTradeParticipant(ply, requiredCharacterId)
    if not IsValid(ply) or not ply:Alive() then return false, "participant_unavailable" end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter(ply) or nil
    if not character then return false, "participant_no_character" end
    if requiredCharacterId and character.id ~= requiredCharacterId then return false, "participant_changed" end
    if character.arrested then return false, "arrested" end
    return true, character
end

local function playerForTradeParticipant(trade, steam)
    local ply = playerBySteam(steam)
    if not IsValid(ply) then return nil, "participant_offline" end
    local ok, characterOrErr = validateTradeParticipant(ply, trade.participants[steam].characterId)
    if not ok then return nil, characterOrErr end
    return ply, characterOrErr
end

local function validateTradeOfferItems(trade, steam)
    local characterId = trade.participants[steam].characterId
    local offer = trade.offers[steam]
    local inventory = Core.Service("Inventory")
    if not inventory or not inventory.TradeItemSnapshot then return false, "module_unavailable" end
    for instanceId in pairs(offer.items or {}) do
        local ok, err = pcall(inventory.TradeItemSnapshot, characterId, instanceId)
        if not ok then return false, "item_unavailable" end
        for otherId, otherTrade in pairs(trades) do
            if otherId ~= trade.id and otherTrade.status == Enums.TradeStatus.OPEN then
                for _, otherOffer in pairs(otherTrade.offers or {}) do
                    if otherOffer.items and otherOffer.items[instanceId] then return false, "item_committed" end
                end
            end
        end
    end
    return true
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function tradeGet(actor, tradeId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local trade = tradeForActor(actor, tradeId)
    if not trade then return U.Err("trade_not_found", "That trade does not exist.") end
    return U.Ok(tradePublicState(trade))
end

local function tradeCreate(actor, targetSteam, targetCharacterId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local sourceChar = Shared.currentCharacter(actor)
        local sourceSteam = Shared.steamidOf(actor)
        local payments = Core.Service("economy.payments")
        local targetPly, targetChar, targetError = payments.ResolvePaymentTarget(actor, tostring(targetSteam or ""),
            tostring(targetCharacterId or ""))
        if not targetPly then Shared.throw(targetError or "target_not_found", "The target player is not available.") end
        if actor:GetPos():Distance(targetPly:GetPos()) > tradeRange() then
            Shared.throw("too_far", "Move closer to the target player to start a trade.")
        end
        for _, trade in pairs(trades) do
            if trade.status == Enums.TradeStatus.OPEN and (trade.participants[sourceSteam] or trade.participants[Shared.steamidOf(targetPly)]) then
                Shared.throw("already_trading", "One of the players is already in an open trade.")
            end
        end
        local targetSteamId = Shared.steamidOf(targetPly)
        local sourceRow = Shared.Storage.Row("SELECT name FROM liferp_characters WHERE id = " .. Shared.Storage.Escape(sourceChar))
        local sourceName = sourceRow and sourceRow.name or actor:Nick()
        local timestamp = Shared.now()
        local id = "trade_" .. util.SHA1(string.format("%s|%s|%d|%d", sourceChar, targetChar.id, timestamp,
            math.random(1, 1000000000))):sub(1, 20)
        local trade = {
            id = id, status = Enums.TradeStatus.OPEN, revision = 1, createdAt = timestamp, expiresAt = timestamp + TRADE_TTL,
            participantA = sourceSteam, participantB = targetSteamId,
            participants = {
                [sourceSteam] = { steam = sourceSteam, characterId = sourceChar, name = sourceName },
                [targetSteamId] = { steam = targetSteamId, characterId = targetChar.id, name = targetChar.name },
            },
            offers = {
                [sourceSteam] = { cash = 0, items = {} },
                [targetSteamId] = { cash = 0, items = {} },
            },
            accepted = {},
        }
        trades[id] = trade
        pushTradeState(trade)
        return U.Ok(tradePublicState(trade))
    end)
end

local function actorNameForCharacter(actor, characterId)
    local row = Shared.Storage.Row("SELECT name FROM liferp_characters WHERE id = " .. Shared.Storage.Escape(characterId))
    return row and row.name or (IsValid(actor) and actor:Nick()) or characterId
end

local function tradeOffer(actor, tradeId, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(data) ~= "table" then return U.Err("invalid_request", "Invalid offer.") end
    return U.Try(function()
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local trade, steam = tradeForActor(actor, tradeId)
        if not trade then Shared.throw("trade_not_found", "That trade does not exist.") end
        if trade.status ~= Enums.TradeStatus.OPEN then Shared.throw("trade_closed", "That trade is already closed.") end
        if Shared.now() > trade.expiresAt then
            closeTrade(trade, Enums.TradeStatus.EXPIRED, "trade_expired")
            Shared.throw("trade_expired", "That trade expired.")
        end
        local ok, characterOrError = validateTradeParticipant(actor, trade.participants[steam].characterId)
        if not ok then Shared.throw(characterOrError, "Your character is not available for this trade.") end
        local offer = trade.offers[steam]
        local changed = false
        if data.cash ~= nil then
            local cash = U.ToInt(data.cash, 0, Shared.maxBalance())
            if not cash then Shared.throw("invalid_amount", "Invalid cash amount.") end
            if cash ~= offer.cash then offer.cash = cash; changed = true end
        end
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.TradeItemSnapshot then Shared.throw("module_unavailable", "Inventory is unavailable.") end
        local function addItem(instanceId)
            if type(instanceId) ~= "string" or instanceId == "" then Shared.throw("invalid_item", "Invalid item.") end
            if offer.items[instanceId] then return end
            local itemOk, snapshot = pcall(inventory.TradeItemSnapshot, trade.participants[steam].characterId, instanceId)
            if not itemOk then
                if U.IsThrown(snapshot) then Shared.throw(snapshot.code, snapshot.message) end
                Shared.throw("item_unavailable", "That item cannot be offered.")
            end
            for otherId, otherTrade in pairs(trades) do
                if otherId ~= trade.id and otherTrade.status == Enums.TradeStatus.OPEN then
                    for _, otherOffer in pairs(otherTrade.offers or {}) do
                        if otherOffer.items and otherOffer.items[instanceId] then
                            Shared.throw("item_committed", "That item is already offered in another trade.")
                        end
                    end
                end
            end
            offer.items[instanceId] = snapshot
            changed = true
        end
        if type(data.addItems) == "table" then
            for _, instanceId in ipairs(data.addItems) do addItem(instanceId) end
        end
        if type(data.addItem) == "string" then addItem(data.addItem) end
        if type(data.removeItems) == "table" then
            for _, instanceId in ipairs(data.removeItems) do
                if offer.items[instanceId] then offer.items[instanceId] = nil; changed = true end
            end
        end
        if type(data.removeItem) == "string" then
            if offer.items[data.removeItem] then offer.items[data.removeItem] = nil; changed = true end
        end
        if changed then
            trade.revision = trade.revision + 1
            invalidateTradeAccepts(trade)
            pushTradeState(trade)
        end
        return U.Ok(tradePublicState(trade))
    end)
end

local function tradeAccept(actor, tradeId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local trade, steam = tradeForActor(actor, tradeId)
        if not trade then Shared.throw("trade_not_found", "That trade does not exist.") end
        if trade.status ~= Enums.TradeStatus.OPEN then Shared.throw("trade_closed", "That trade is already closed.") end
        if Shared.now() > trade.expiresAt then
            closeTrade(trade, Enums.TradeStatus.EXPIRED, "trade_expired")
            Shared.throw("trade_expired", "That trade expired.")
        end
        local ok, characterOrError = validateTradeParticipant(actor, trade.participants[steam].characterId)
        if not ok then Shared.throw(characterOrError, "Your character is not available for this trade.") end
        local itemsOk, itemError = validateTradeOfferItems(trade, steam)
        if not itemsOk then
            invalidateTradeAccepts(trade); pushTradeState(trade)
            Shared.throw(itemError or "item_unavailable", "An offered item is no longer available.")
        end
        local cash = Shared.balanceOf(trade.participants[steam].characterId) or 0
        if trade.offers[steam].cash > cash then
            Shared.throw("insufficient_funds", "You do not have enough cash for this offer.")
        end
        trade.accepted[steam] = trade.revision
        pushTradeState(trade)
        return U.Ok(tradePublicState(trade))
    end)
end

local function tradeCancel(actor, tradeId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local trade = tradeForActor(actor, tradeId)
    if not trade then return U.Err("trade_not_found", "That trade does not exist.") end
    if trade.status == Enums.TradeStatus.OPEN then
        closeTrade(trade, Enums.TradeStatus.CANCELED, "canceled_by_player")
    end
    return U.Ok(tradePublicState(trade))
end

local function tradeConfirm(actor, tradeId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.trade")
        if existing then return existing end
        local trade, steam = tradeForActor(actor, tradeId)
        if not trade then Shared.throw("trade_not_found", "That trade does not exist.") end
        if trade.status ~= Enums.TradeStatus.OPEN then
            if trade.status == Enums.TradeStatus.COMPLETED then Shared.throw("trade_completed", "That trade was already completed.") end
            Shared.throw("trade_closed", "That trade is closed.")
        end
        if Shared.now() > trade.expiresAt then
            closeTrade(trade, Enums.TradeStatus.EXPIRED, "trade_expired")
            Shared.throw("trade_expired", "That trade expired.")
        end
        if trade.accepted[trade.participantA] ~= trade.revision or trade.accepted[trade.participantB] ~= trade.revision then
            Shared.throw("both_accept_required", "Both players must accept the current offer before confirming.")
        end
        local plyA, charA = playerForTradeParticipant(trade, trade.participantA)
        local plyB, charB = playerForTradeParticipant(trade, trade.participantB)
        if not plyA then
            invalidateTradeAccepts(trade); closeTrade(trade, Enums.TradeStatus.CANCELED, charA); Shared.throw(charA, "A participant is no longer available.")
        end
        if not plyB then
            invalidateTradeAccepts(trade); closeTrade(trade, Enums.TradeStatus.CANCELED, charB); Shared.throw(charB, "A participant is no longer available.")
        end
        if plyA:GetPos():Distance(plyB:GetPos()) > tradeRange() then
            invalidateTradeAccepts(trade); pushTradeState(trade)
            Shared.throw("too_far", "Both players must stay close to confirm the trade.")
        end
        local offers = trade.offers
        local offerA, offerB = offers[trade.participantA], offers[trade.participantB]
        local cashA, cashB = Shared.balanceOf(trade.participants[trade.participantA].characterId) or 0,
            Shared.balanceOf(trade.participants[trade.participantB].characterId) or 0
        if cashA < offerA.cash then
            invalidateTradeAccepts(trade); pushTradeState(trade)
            Shared.throw("insufficient_funds", "The first player no longer has enough cash.")
        end
        if cashB < offerB.cash then
            invalidateTradeAccepts(trade); pushTradeState(trade)
            Shared.throw("insufficient_funds", "The second player no longer has enough cash.")
        end
        local itemsAOk, itemsAErr = validateTradeOfferItems(trade, trade.participantA)
        local itemsBOk, itemsBErr = validateTradeOfferItems(trade, trade.participantB)
        if not itemsAOk or not itemsBOk then
            invalidateTradeAccepts(trade); pushTradeState(trade)
            Shared.throw(itemsAErr or itemsBErr or "item_unavailable", "An offered item is no longer available.")
        end
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.HoldItem or not inventory.DeliverHeldItem then
            Shared.throw("module_unavailable", "Inventory is unavailable.")
        end
        local receipt
        local okTx, txError = pcall(function()
            Shared.Storage.Transaction(function()
                local charAId, charBId = trade.participants[trade.participantA].characterId,
                    trade.participants[trade.participantB].characterId
                local snapA, snapB = {}, {}
                for instanceId in pairs(offerA.items) do snapA[#snapA + 1] = instanceId end
                for instanceId in pairs(offerB.items) do snapB[#snapB + 1] = instanceId end
                table.sort(snapA); table.sort(snapB)
                local cashNowA, cashNowB = Shared.balanceOf(charAId), Shared.balanceOf(charBId)
                if cashNowA == nil or cashNowB == nil then Shared.throw("account_not_found", "A participant has no account.") end
                if cashNowA < offerA.cash then Shared.throw("insufficient_funds", "The first player no longer has enough cash.") end
                if cashNowB < offerB.cash then Shared.throw("insufficient_funds", "The second player no longer has enough cash.") end
                local newCashA = cashNowA - offerA.cash + offerB.cash
                local newCashB = cashNowB - offerB.cash + offerA.cash
                if newCashA > Shared.maxBalance() or newCashB > Shared.maxBalance() then Shared.throw("balance_limit", "A resulting balance would exceed the maximum.") end
                local heldA, heldB = {}, {}
                for _, instanceId in ipairs(snapA) do heldA[#heldA + 1] = inventory.HoldItem(charAId, instanceId) end
                for _, instanceId in ipairs(snapB) do heldB[#heldB + 1] = inventory.HoldItem(charBId, instanceId) end
                for _, snapshot in ipairs(heldA) do inventory.DeliverHeldItem(charBId, snapshot) end
                for _, snapshot in ipairs(heldB) do inventory.DeliverHeldItem(charAId, snapshot) end
                if newCashA ~= cashNowA or newCashB ~= cashNowB then
                    Shared.setBalance(charAId, newCashA)
                    Shared.setBalance(charBId, newCashB)
                end
                local ledgerId
                if offerA.cash ~= offerB.cash then
                    if offerA.cash > offerB.cash then
                        Shared.ledger(actor, charAId, charBId, offerA.cash - offerB.cash, "Trade exchange", requestId)
                    else
                        Shared.ledger(actor, charBId, charAId, offerB.cash - offerA.cash, "Trade exchange", requestId)
                    end
                    ledgerId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))
                end
                local fromItems, toItems = {}, {}
                for _, snapshot in ipairs(heldA) do
                    local def = Shared.itemById(snapshot.definitionId)
                    fromItems[#fromItems + 1] = { instanceId = snapshot.id, definitionId = snapshot.definitionId,
                        name = def and def.name or snapshot.definitionId, quantity = snapshot.quantity }
                end
                for _, snapshot in ipairs(heldB) do
                    local def = Shared.itemById(snapshot.definitionId)
                    toItems[#toItems + 1] = { instanceId = snapshot.id, definitionId = snapshot.definitionId,
                        name = def and def.name or snapshot.definitionId, quantity = snapshot.quantity }
                end
                receipt = {
                    tradeId = trade.id, requestId = requestId, revision = trade.revision, at = Shared.now(),
                    playerA = { steamid = trade.participantA, characterId = charAId, name = trade.participants[trade.participantA].name },
                    playerB = { steamid = trade.participantB, characterId = charBId, name = trade.participants[trade.participantB].name },
                    cashFromA = offerA.cash, cashFromB = offerB.cash,
                    cashNetA = newCashA - cashNowA, cashNetB = newCashB - cashNowB,
                    cashAfterA = newCashA, cashAfterB = newCashB,
                    itemsFromAToB = fromItems, itemsFromBToA = toItems, ledgerId = ledgerId,
                }
                Shared.storeRequest(requestId, "economy.trade", actor, charAId, receipt)
            end)
        end)
        if not okTx then
            invalidateTradeAccepts(trade)
            pushTradeState(trade)
            if U.IsThrown(txError) then Shared.throw(txError.code, txError.message) end
            Shared.throw("trade_failed", tostring(txError))
        end
        trade.status = Enums.TradeStatus.COMPLETED
        trade.completedAt = Shared.now()
        trade.receipt = receipt
        pushTradeState(trade)
        for _, info in ipairs({ { ply = plyA, charId = receipt.playerA.characterId },
            { ply = plyB, charId = receipt.playerB.characterId } }) do
            Shared.sendState(info.ply)
            Core.Push(info.ply, "economy.tradeReceipt", receipt)
            local inv = Core.Service("Inventory")
            if inv and inv.NotifyInventory then pcall(inv.NotifyInventory, info.charId) end
        end
        Core.Notify(plyA, string.format("Trade completed with %s.", receipt.playerB.name), "success")
        Core.Notify(plyB, string.format("Trade completed with %s.", receipt.playerA.name), "success")
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.trade", trade.id, {
                a = receipt.playerA.characterId, b = receipt.playerB.characterId,
                cashFromA = receipt.cashFromA, cashFromB = receipt.cashFromB,
                itemsFromA = #receipt.itemsFromAToB, itemsFromB = #receipt.itemsFromBToA,
                ledgerId = receipt.ledgerId,
            })
        end
        return U.Ok(receipt)
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Trade.Api("TradeGet", tradeGet)
Trade.Api("TradeCreate", tradeCreate)
Trade.Api("TradeOffer", tradeOffer)
Trade.Api("TradeAccept", tradeAccept)
Trade.Api("TradeCancel", tradeCancel)
Trade.Api("TradeConfirm", tradeConfirm)

Trade.Start(function()
    Trade.Action("economy.tradeGet", function(ply, data)
        return tradeGet(ply, data and data.tradeId)
    end, { rate = { max = 10, window = 10 } })

    Trade.Action("economy.tradeCreate", function(ply, data)
        return tradeCreate(ply, data and data.targetSteam, data and data.targetCharacterId)
    end, { rate = { max = 4, window = 10 } })

    Trade.Action("economy.tradeOffer", function(ply, data)
        return tradeOffer(ply, data and data.tradeId, data)
    end, { rate = { max = 10, window = 10 } })

    Trade.Action("economy.tradeAccept", function(ply, data)
        return tradeAccept(ply, data and data.tradeId)
    end, { rate = { max = 8, window = 10 } })

    Trade.Action("economy.tradeCancel", function(ply, data)
        return tradeCancel(ply, data and data.tradeId)
    end, { rate = { max = 6, window = 10 } })

    Trade.Action("economy.tradeConfirm", function(ply, data)
        return tradeConfirm(ply, data and data.tradeId, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Trade.Hook("PlayerDisconnected", function(ply)
        cancelTradesForPlayer(ply, "disconnect")
    end)

    Trade.Hook("PlayerDeath", function(ply)
        cancelTradesForPlayer(ply, "death")
    end)

    Trade.Command("trade", "Open the trade service terminal you are near.", function(ply)
        local terminals = Core.Service("economy.terminals")
        local terminal = terminals and terminals.FindNearest(ply, "trade") or nil
        if not terminal then
            Core.Notify(ply, "Find and use a trade service terminal first.", "warning")
            return
        end
        Core.OpenMenu(ply, "trade", { terminalId = terminal.id, label = terminal.label, kind = "trade" })
    end)
end)
