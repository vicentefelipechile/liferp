-- =========================================================================================================
-- LifeRP / server/economy/payments.lua
-- Direct payments between nearby characters (quotes with revalidation).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
Enums.Define("PaymentStatus", { "pending", "used", "expired", "canceled", "invalid" })
Enums.Define("MoneySource", { "cash", "bank" })

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Payments = LifeRP.Core.Extend("economy").To("payments")
local Shared = Payments.Category().Shared

Payments.Requires("economy.terminals")

local paymentQuotes = {}
local PAYMENT_QUOTE_TTL = 30

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function directPayRange()
    return math.max(32, tonumber(LifeRP.Config.Get("economy.direct_pay_range")) or 160)
end

local function characterInfo(characterId)
    local row = Shared.Storage.Row("SELECT id, name, steamid FROM liferp_characters WHERE id = " .. Shared.Storage.Escape(characterId))
    if not row then return nil end
    return { characterId = row.id, name = row.name, steamid = row.steamid }
end

local function settleDirectPayment(actor, sourceCharacterId, targetCharacterId, amount, source, requestId, reason)
    local sourceKind = source == Enums.MoneySource.BANK and Enums.MoneySource.BANK or Enums.MoneySource.CASH
    local fromInfo = characterInfo(sourceCharacterId)
    local toInfo = characterInfo(targetCharacterId)
    if not fromInfo then Shared.throw("source_not_found", "The paying character does not exist.") end
    if not toInfo then Shared.throw("target_not_found", "The target character does not exist.") end
    local receipt
    Shared.Storage.Transaction(function()
        local sourceCash = Shared.balanceOf(sourceCharacterId)
        if sourceCash == nil then Shared.throw("account_not_found", "Your character has no account.") end
        local sourceBank = Shared.bankOf(sourceCharacterId) or 0
        if sourceKind == "cash" and sourceCash < amount then
            Shared.throw("insufficient_funds", "You do not have enough cash.")
        end
        if sourceKind == Enums.MoneySource.BANK and sourceBank < amount then
            Shared.throw("insufficient_bank_funds", "You do not have enough bank balance.")
        end
        local targetCash = Shared.balanceOf(targetCharacterId)
        if targetCash == nil then Shared.throw("target_account_not_found", "The target character has no account.") end
        if targetCash + amount > Shared.maxBalance() then Shared.throw("balance_limit", "The target account would exceed the maximum.") end
        local newSourceCash, newSourceBank = sourceCash, sourceBank
        if sourceKind == "cash" then
            newSourceCash = sourceCash - amount
            Shared.setBalance(sourceCharacterId, newSourceCash)
        else
            newSourceBank = sourceBank - amount
            Shared.setBank(sourceCharacterId, newSourceBank)
        end
        local newTargetCash = targetCash + amount
        Shared.setBalance(targetCharacterId, newTargetCash)
        local fromAccount = sourceKind == Enums.MoneySource.BANK and ("bank:" .. sourceCharacterId) or sourceCharacterId
        local reasonText = U.SanitizeChat(reason or "Direct payment", 120) or "Direct payment"
        Shared.ledger(actor, fromAccount, targetCharacterId, amount, reasonText, requestId)
        local ledgerId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))
        receipt = {
            requestId = requestId, amount = amount, source = sourceKind, reason = reasonText,
            from = { name = fromInfo.name, steamid = fromInfo.steamid, characterId = sourceCharacterId },
            to = { name = toInfo.name, steamid = toInfo.steamid, characterId = targetCharacterId },
            fromCash = newSourceCash, fromBank = newSourceBank,
            toCash = newTargetCash, toBank = Shared.bankOf(targetCharacterId) or 0,
            ledgerId = ledgerId, at = Shared.now(),
        }
        Shared.storeRequest(requestId, "economy.directPayment", actor, sourceCharacterId, receipt)
    end)
    return receipt
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function directPayment(sourceCharacterId, targetCharacterId, amount, source, requestId, reason)
    if type(requestId) ~= "string" or not U.ValidateRequestId(requestId) then
        return U.Err("invalid_request", "Invalid request id.")
    end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.directPayment")
        if existing then return existing end
        if type(sourceCharacterId) ~= "string" or not Shared.characterExists(sourceCharacterId) then
            Shared.throw("source_not_found", "The paying character does not exist.")
        end
        if type(targetCharacterId) ~= "string" or not Shared.characterExists(targetCharacterId) then
            Shared.throw("target_not_found", "The target character does not exist.")
        end
        if sourceCharacterId == targetCharacterId then Shared.throw("same_account", "You cannot pay the same character.") end
        amount = U.ToInt(amount, 1, Shared.maxBalance())
        if not amount then Shared.throw("invalid_amount", "Invalid amount.") end
        local receipt = settleDirectPayment(nil, sourceCharacterId, targetCharacterId, amount, source, requestId, reason)
        local players = Core.Service("Players")
        for _, characterId in ipairs({ sourceCharacterId, targetCharacterId }) do
            local ply = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(characterId) or nil
            if IsValid(ply) then
                Shared.sendState(ply)
                Core.Push(ply, "economy.paymentReceipt", receipt)
            end
        end
        return U.Ok(receipt)
    end)
end

local function findNearbyPaymentTargets(actor)
    local players = Core.Service("Players")
    local list = {}
    if not players then return list end
    local origin = actor:GetPos()
    for _, other in ipairs(player.GetAll()) do
        if IsValid(other) and other ~= actor and other:Alive() then
            local character = players.GetCharacter(other)
            if character then
                local distance = origin:Distance(other:GetPos())
                list[#list + 1] = {
                    name = character.name, steamid = Shared.steamidOf(other), characterId = character.id,
                    distance = math.floor(distance), inRange = distance <= directPayRange(),
                }
            end
        end
    end
    table.sort(list, function(a, b) return a.distance < b.distance end)
    return list
end

local function resolvePaymentTarget(actor, targetSteam, targetCharacterId)
    local players = Core.Service("Players")
    if type(targetSteam) ~= "string" or targetSteam == "" then return nil, nil, "target_not_found" end
    for _, other in ipairs(player.GetAll()) do
        if IsValid(other) and other ~= actor and Shared.steamidOf(other) == targetSteam then
            if not other:Alive() then return nil, nil, "target_dead" end
            local character = players and players.GetCharacter(other) or nil
            if not character then return nil, nil, "target_no_character" end
            if targetCharacterId and targetCharacterId ~= "" and character.id ~= targetCharacterId then
                return nil, nil, "target_changed"
            end
            return other, character, nil
        end
    end
    return nil, nil, "target_not_found"
end

Payments.Service.ResolvePaymentTarget = resolvePaymentTarget

local function payTargets(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local characterId = Core.Service("Players") and Core.Service("Players").GetCharacterId(actor) or nil
    if not characterId then return U.Err("no_character", "Select a character first.") end
    return U.Ok({
        range = directPayRange(), targets = findNearbyPaymentTargets(actor),
        cash = Shared.balanceOf(characterId) or 0, bank = Shared.bankOf(characterId) or 0,
    })
end

local function payQuote(actor, request)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(request) ~= "table" then return U.Err("invalid_request", "Invalid payment.") end
    return U.Try(function()
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local sourceId = Shared.currentCharacter(actor)
        local source = request.source == Enums.MoneySource.BANK and Enums.MoneySource.BANK or Enums.MoneySource.CASH
        local amount = U.ToInt(request.amount, 1, Shared.maxBalance())
        if not amount then Shared.throw("invalid_amount", "Amount must be a positive integer.") end
        local sourceInfo = characterInfo(sourceId)
        local targetPly, targetChar, targetError = resolvePaymentTarget(actor, tostring(request.targetSteam or ""),
            tostring(request.targetCharacterId or ""))
        if not targetPly then
            local messages = {
                target_not_found = "The target player is no longer nearby.",
                target_changed = "The target character changed; review the payment again.",
                target_no_character = "The target has no active character.",
                target_dead = "The target is not alive.",
            }
            Shared.throw(targetError or "target_not_found", messages[targetError] or "The target player is not available.")
        end
        local distance = actor:GetPos():Distance(targetPly:GetPos())
        if distance > directPayRange() then Shared.throw("too_far", "Move closer to the target player.") end
        local sourceBalance = source == Enums.MoneySource.BANK and (Shared.bankOf(sourceId) or 0) or (Shared.balanceOf(sourceId) or 0)
        if source == Enums.MoneySource.BANK and sourceBalance < amount then Shared.throw("insufficient_bank_funds", "You do not have enough bank balance.") end
        if source == "cash" and sourceBalance < amount then Shared.throw("insufficient_funds", "You do not have enough cash.") end
        local targetBalance = Shared.balanceOf(targetChar.id)
        if targetBalance == nil then Shared.throw("target_account_not_found", "The target character has no account.") end
        if targetBalance + amount > Shared.maxBalance() then Shared.throw("balance_limit", "The target account would exceed the maximum.") end
        local timestamp = Shared.now()
        local quoteId = "payq_" .. util.SHA1(string.format("%s|%s|%s|%d|%d|%d", sourceId, targetChar.id,
            source, amount, timestamp, math.random(1, 1000000000))):sub(1, 20)
        local quote = {
            id = quoteId, payerSteam = Shared.steamidOf(actor), payerCharacterId = sourceId,
            payerName = sourceInfo and sourceInfo.name or sourceId,
            targetSteam = tostring(request.targetSteam), targetCharacterId = targetChar.id,
            targetName = targetChar.name, amount = amount, source = source,
            createdAt = timestamp, expiresAt = timestamp + PAYMENT_QUOTE_TTL, status = Enums.PaymentStatus.PENDING,
        }
        paymentQuotes[quoteId] = quote
        return U.Ok({
            quoteId = quoteId, amount = amount, source = source,
            sourceLabel = source == "bank" and "Bank" or "Cash",
            payer = { name = quote.payerName, steamid = quote.payerSteam, characterId = sourceId },
            target = { name = targetChar.name, steamid = quote.targetSteam, characterId = targetChar.id, distance = math.floor(distance) },
            sourceBalance = sourceBalance, sourceAfter = sourceBalance - amount,
            targetBalance = targetBalance, targetAfter = targetBalance + amount,
            expiresAt = quote.expiresAt, range = directPayRange(),
        })
    end)
end

local function payCancel(actor, quoteId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local quote = paymentQuotes[quoteId]
    if not quote then return U.Err("quote_not_found", "That payment quote does not exist.") end
    if quote.payerSteam ~= Shared.steamidOf(actor) then return U.Err("not_authorized", "That payment quote belongs to another player.") end
    if quote.status == Enums.PaymentStatus.USED then return U.Err("already_processed", "That payment was already confirmed.") end
    quote.status = Enums.PaymentStatus.CANCELED
    quote.canceledAt = Shared.now()
    return U.Ok({ quoteId = quoteId, status = Enums.PaymentStatus.CANCELED })
end

local function payConfirm(actor, quoteId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(quoteId) ~= "string" or quoteId == "" then return U.Err("quote_not_found", "Missing payment quote.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.directPayment")
        if existing then return existing end
        local quote = paymentQuotes[quoteId]
        if not quote then Shared.throw("quote_not_found", "That payment quote does not exist.") end
        if quote.payerSteam ~= Shared.steamidOf(actor) then Shared.throw("not_authorized", "That payment quote belongs to another player.") end
        if quote.status == Enums.PaymentStatus.CANCELED then Shared.throw("payment_canceled", "That payment was canceled.") end
        if quote.status == Enums.PaymentStatus.USED then Shared.throw("already_processed", "That payment was already confirmed.") end
        if quote.status == Enums.PaymentStatus.INVALID then Shared.throw("quote_invalid", "That payment quote is no longer valid; review it again.") end
        if Shared.now() > quote.expiresAt then
            quote.status = Enums.PaymentStatus.EXPIRED
            Shared.throw("quote_expired", "That payment quote expired; review it again.")
        end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local sourceId = Shared.currentCharacter(actor)
        if sourceId ~= quote.payerCharacterId then
            quote.status = Enums.PaymentStatus.INVALID
            Shared.throw("payer_changed", "The active character changed; review the payment again.")
        end
        local targetPly, targetChar, targetError = resolvePaymentTarget(actor, quote.targetSteam, quote.targetCharacterId)
        if not targetPly then
            quote.status = Enums.PaymentStatus.INVALID
            Shared.throw(targetError or "target_not_found", "The target player is no longer available; payment was not sent.")
        end
        if actor:GetPos():Distance(targetPly:GetPos()) > directPayRange() then
            quote.status = Enums.PaymentStatus.INVALID
            Shared.throw("too_far", "Move closer to the target player; payment was not sent.")
        end
        local ok, receipt = pcall(function()
            return settleDirectPayment(actor, sourceId, quote.targetCharacterId, quote.amount, quote.source, requestId,
                "Direct payment to " .. tostring(quote.targetName))
        end)
        if not ok then
            -- Keep the quote pending only for funds changes (the player can cancel or review again); fail explicitly.
            if U.IsThrown(receipt) then
                Shared.throw(receipt.code, receipt.message)
            end
            Shared.throw("payment_failed", tostring(receipt))
        end
        quote.status = Enums.PaymentStatus.USED
        quote.usedAt = Shared.now()
        quote.usedRequestId = requestId
        for _, playerInfo in ipairs({ actor, targetPly }) do
            if IsValid(playerInfo) then
                Shared.sendState(playerInfo)
                Core.Push(playerInfo, "economy.paymentReceipt", receipt)
            end
        end
        Core.Notify(actor, string.format("Paid %s%d to %s from %s.", Shared.currency(), receipt.amount,
            receipt.to.name, receipt.source == Enums.MoneySource.BANK and Enums.MoneySource.BANK or Enums.MoneySource.CASH), "success")
        Core.Notify(targetPly, string.format("Received %s%d from %s.", Shared.currency(), receipt.amount, receipt.from.name), "success")
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.directPayment", receipt.to.characterId, {
                from = receipt.from.characterId, to = receipt.to.characterId, amount = receipt.amount,
                source = receipt.source, ledgerId = receipt.ledgerId, quoteId = quoteId,
            })
        end
        return U.Ok(receipt)
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Payments.Api("DirectPayment", directPayment)
Payments.Api("PayTargets", payTargets)
Payments.Api("PayQuote", payQuote)
Payments.Api("PayConfirm", payConfirm)
Payments.Api("PayCancel", payCancel)

Payments.Start(function()
    Payments.Action("economy.payTargets", function(ply)
        return payTargets(ply)
    end, { rate = { max = 8, window = 10 } })

    Payments.Action("economy.payQuote", function(ply, data)
        return payQuote(ply, data)
    end, { rate = { max = 6, window = 10 } })

    Payments.Action("economy.payConfirm", function(ply, data)
        return payConfirm(ply, data and data.quoteId, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Payments.Action("economy.payCancel", function(ply, data)
        return payCancel(ply, data and data.quoteId)
    end, { rate = { max = 8, window = 10 } })

    Payments.Command("pay", "Open the pay service terminal you are near.", function(ply)
        local terminals = Core.Service("economy.terminals")
        local terminal = terminals and terminals.FindNearest(ply, "pay") or nil
        if not terminal then
            Core.Notify(ply, "Find and use a pay service terminal first.", "warning")
            return
        end
        Core.OpenMenu(ply, "pay", { terminalId = terminal.id, label = terminal.label, kind = "pay" })
    end)
end)
