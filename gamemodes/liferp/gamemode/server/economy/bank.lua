-- =========================================================================================================
-- LifeRP / server/economy/bank.lua
-- Bank ledger operations for the economy category: reconcile, death penalty,
-- deposit, withdraw and history, exposed through the public Economy API.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Bank = LifeRP.Core.Extend("economy").To("bank")
local Shared = Bank.Category().Shared

local ROUNDING_MODES = { floor = true, nearest = true, ceil = true }

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function deathPenaltyConfig(overrides)
    local percent = tonumber(LifeRP.Config.Get("economy.death_penalty_percent"))
    if percent == nil then percent = 10 end
    local rounding = tostring(LifeRP.Config.Get("economy.death_penalty_rounding")):lower()
    if not ROUNDING_MODES[rounding] then rounding = "floor" end
    local minimum = tonumber(LifeRP.Config.Get("economy.death_penalty_min"))
    local maximum = tonumber(LifeRP.Config.Get("economy.death_penalty_max"))
    if type(overrides) == "table" then
        if tonumber(overrides.percent) ~= nil then percent = tonumber(overrides.percent) end
        if overrides.rounding ~= nil then
            local mode = tostring(overrides.rounding):lower()
            if ROUNDING_MODES[mode] then rounding = mode end
        end
        if tonumber(overrides.min) ~= nil then minimum = tonumber(overrides.min) end
        if tonumber(overrides.max) ~= nil then maximum = tonumber(overrides.max) end
    end
    percent = math.max(0, math.min(100, percent))
    minimum = math.max(0, minimum)
    maximum = math.max(0, maximum)
    return { percent = percent, rounding = rounding, min = minimum, max = maximum }
end

local function computePenaltyAmount(cash, config)
    cash = math.max(0, math.floor(tonumber(cash) or 0))
    config = config or deathPenaltyConfig()
    if cash <= 0 or config.percent <= 0 then
        return 0, { config = config, cash = cash, raw = 0, rounded = 0, capped = false }
    end
    local raw = cash * config.percent / 100
    local rounded
    if config.rounding == "ceil" then
        rounded = math.ceil(raw)
    elseif config.rounding == "nearest" then
        rounded = math.floor(raw + 0.5)
    else
        rounded = math.floor(raw)
    end
    local amount = math.max(config.min, rounded)
    local capped = false
    if config.max > 0 and amount > config.max then
        amount = config.max
        capped = true
    end
    amount = math.max(0, math.min(cash, amount))
    return amount, { config = config, cash = cash, raw = raw, rounded = rounded, capped = capped }
end

local function bankHistoryKind(row, bankId, characterId)
    if row.kind == "economy.bank.withdraw" then return "withdraw" end
    if row.kind == "economy.bank.deposit" then return "deposit" end
    if row.kind == "economy.bank.transfer" then return "transfer" end
    if row.kind == "economy.bank.credit" then return "credit" end
    if row.kind == "economy.bank.debit" then return "debit" end
    if row.from_id == characterId and row.to_id == bankId then return "deposit" end
    if row.from_id == bankId and row.to_id == characterId then return "withdraw" end
    if row.to_id == bankId then return "credit" end
    return "debit"
end

local function bankHistoryEntry(row, bankId, characterId)
    local kind = bankHistoryKind(row, bankId, characterId)
    local amount = tonumber(row.amount) or 0
    local signed = row.to_id == bankId and amount or -amount
    local receipt = {}
    if row.result then receipt = Shared.Storage.JsonDecode(row.result, {}) end
    local ledgerId = tonumber(row.ledger_id)
    local counterparty = row.from_id == bankId and row.to_id or row.from_id
    if kind == "deposit" then
        counterparty = "cash:" .. characterId
    elseif kind == "withdraw" then
        counterparty = "bank:" .. characterId
    end
    local cash, bank = tonumber(receipt.cash), tonumber(receipt.bank)
    local reconciled = false
    if kind == "deposit" or kind == "withdraw" then
        local expectedFrom = kind == "deposit" and characterId or bankId
        local expectedTo = kind == "deposit" and bankId or characterId
        reconciled = row.from_id == expectedFrom and row.to_id == expectedTo
            and tonumber(row.amount) == tonumber(receipt.amount)
            and cash ~= nil and bank ~= nil
    elseif kind == "transfer" then
        local sourceBank = "bank:" .. tostring(receipt.characterId)
        local targetBank = "bank:" .. tostring(receipt.toCharacterId)
        if row.from_id == sourceBank and row.to_id == targetBank then
            if row.from_id == bankId then
                cash, bank = tonumber(receipt.cash), tonumber(receipt.bank)
            else
                cash, bank = tonumber(receipt.targetCash), tonumber(receipt.targetBank)
            end
        end
        reconciled = row.from_id == sourceBank and row.to_id == targetBank
            and tonumber(row.amount) == tonumber(receipt.amount)
            and tonumber(receipt.ledgerId) == ledgerId
    elseif kind == "credit" then
        reconciled = row.from_id == "system:bank" and row.to_id == bankId
            and tonumber(row.amount) == tonumber(receipt.amount)
            and tonumber(receipt.ledgerId) == ledgerId
    else
        reconciled = row.from_id == bankId and row.to_id == "system:bank"
            and tonumber(row.amount) == tonumber(receipt.amount)
            and tonumber(receipt.ledgerId) == ledgerId
    end
    return {
        ledgerId = ledgerId, ts = tonumber(row.ts), kind = kind,
        counterparty = counterparty, amount = amount, signedAmount = signed, reason = row.reason,
        requestId = row.request_id, cash = cash, bank = bank,
        fromId = row.from_id, toId = row.to_id, reconciled = reconciled,
    }
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function reconcile(characterId)
    if type(characterId) ~= "string" or not Shared.characterExists(characterId) then
        return U.Err("target_not_found", "The character does not exist.")
    end
    local cash = Shared.balanceOf(characterId) or 0
    local bank = Shared.bankOf(characterId) or 0
    local bankId = "bank:" .. characterId
    local ledgerCash = tonumber(Shared.Storage.Scalar(
        "SELECT COALESCE(SUM(CASE WHEN to_id = " .. Shared.Storage.Escape(characterId) .. " THEN amount ELSE 0 END), 0) - "
        .. "COALESCE(SUM(CASE WHEN from_id = " .. Shared.Storage.Escape(characterId) .. " THEN amount ELSE 0 END), 0) "
        .. "FROM liferp_ledger WHERE from_id = " .. Shared.Storage.Escape(characterId)
        .. " OR to_id = " .. Shared.Storage.Escape(characterId))) or 0
    local ledgerBank = tonumber(Shared.Storage.Scalar(
        "SELECT COALESCE(SUM(CASE WHEN to_id = " .. Shared.Storage.Escape(bankId) .. " THEN amount ELSE 0 END), 0) - "
        .. "COALESCE(SUM(CASE WHEN from_id = " .. Shared.Storage.Escape(bankId) .. " THEN amount ELSE 0 END), 0) "
        .. "FROM liferp_ledger WHERE from_id = " .. Shared.Storage.Escape(bankId)
        .. " OR to_id = " .. Shared.Storage.Escape(bankId))) or 0
    return U.Ok({
        characterId = characterId, cash = cash, bank = bank,
        ledgerCash = ledgerCash, ledgerBank = ledgerBank,
        balanced = ledgerCash == cash and ledgerBank == bank,
    })
end

local function computeDeathPenalty(cash, overrides)
    local config = deathPenaltyConfig(overrides)
    local amount, details = computePenaltyAmount(cash, config)
    return U.Ok({
        cash = details.cash, amount = amount, cashAfter = math.max(0, details.cash - amount),
        raw = details.raw, rounded = details.rounded, capped = details.capped,
        percent = config.percent, rounding = config.rounding, min = config.min, max = config.max,
    })
end

local function deathPenaltyQuote(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local character = Shared.currentCharacter(actor)
        local cash = Shared.balanceOf(character)
        if cash == nil then Shared.throw("account_not_found", "Your character has no account.") end
        local config = deathPenaltyConfig()
        local amount, details = computePenaltyAmount(cash, config)
        local players = Core.Service("Players")
        local data = players.GetCharacter(actor)
        return U.Ok({
            characterId = character, cash = cash, bank = Shared.bankOf(character) or 0,
            amount = amount, cashAfter = math.max(0, cash - amount),
            raw = details.raw, rounded = details.rounded, capped = details.capped,
            percent = config.percent, rounding = config.rounding, min = config.min, max = config.max,
            arrested = data and data.arrested == true or false,
        })
    end)
end

local function applyDeathPenalty(characterId, eventId)
    if type(characterId) ~= "string" or not Shared.characterExists(characterId) then
        return U.Err("target_not_found", "The character does not exist.")
    end
    local token = tostring(eventId or ""):gsub("[^%w_%-%.]", "")
    if token == "" then return U.Err("invalid_event", "Death event id is required.") end
    local requestId = ("death_" .. characterId .. "_" .. token):sub(1, 64)
    local kind = "economy.deathPenalty"
    local existing = Shared.requestResult(requestId, kind)
    if existing then return existing end
    return U.Try(function()
        local players = Core.Service("Players")
        local onlinePly = players.GetPlayerByCharacterId(characterId)
        local onlineChar = onlinePly and players.GetCharacter(onlinePly)
        if onlineChar and onlineChar.arrested then
            return U.Ok({ skipped = true, reason = "arrested", characterId = characterId,
                eventId = token, amount = 0, cash = Shared.balanceOf(characterId), bank = Shared.bankOf(characterId) or 0 })
        end
        local config = deathPenaltyConfig()
        local receipt
        Shared.Storage.Transaction(function()
            local cash = Shared.balanceOf(characterId)
            if cash == nil then Shared.throw("account_not_found", "The character has no account.") end
            local bank = Shared.bankOf(characterId) or 0
            local amount, details = computePenaltyAmount(cash, config)
            local newCash = cash - amount
            local ledgerId = nil
            if amount > 0 then
                Shared.setBalance(characterId, newCash)
                Shared.ledger(nil, characterId, "system:deathpenalty", amount, "Death penalty", requestId)
                ledgerId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))
            end
            receipt = {
                skipped = amount <= 0, reason = amount <= 0 and "zero" or nil,
                characterId = characterId, eventId = token, requestId = requestId,
                percent = config.percent, rounding = config.rounding, min = config.min, max = config.max,
                raw = details.raw, rounded = details.rounded, capped = details.capped, amount = amount, cashBefore = cash, cashAfter = newCash, cash = newCash, bank = bank,
                bankUnchanged = true, ledgerId = ledgerId, at = Shared.now(),
            }
            Shared.storeRequest(requestId, kind, nil, characterId, receipt)
        end)
        if not receipt.skipped then
            LifeRP.Admin.Audit(nil, "economy.deathPenalty", characterId, {
                amount = receipt.amount, cashBefore = receipt.cashBefore, cashAfter = receipt.cashAfter,
                bank = receipt.bank, eventId = token, capped = receipt.capped,
            })
            local ply = Shared.notifyCharacter(characterId)
            if IsValid(ply) then
                Core.Push(ply, "economy.penalty", receipt)
                Core.Notify(ply, string.format("Death penalty: -%s%d. Cash %s%d | Bank %s%d (unchanged).",
                    Shared.currency(), receipt.amount, Shared.currency(), receipt.cashAfter, Shared.currency(), receipt.bank), "warning")
            end
        end
        return U.Ok(receipt)
    end)
end

local function deposit(actor, amount, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "economy.bank.deposit"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end
        local characterId = Shared.currentCharacter(actor)
        amount = U.ToInt(amount, 1, 1000000000)
        if not amount then Shared.throw("invalid_amount", "Amount must be a positive integer.") end
        local receipt
        Shared.Storage.Transaction(function()
            local cash = Shared.balanceOf(characterId)
            if cash == nil then Shared.throw("account_not_found", "Your character has no account.") end
            if cash < amount then Shared.throw("insufficient_funds", "You do not have enough cash.") end
            local bank = Shared.bankOf(characterId) or 0
            local newCash, newBank = cash - amount, bank + amount
            Shared.setBalance(characterId, newCash)
            Shared.setBank(characterId, newBank)
            Shared.ledger(actor, characterId, "bank:" .. characterId, amount, "Bank deposit", requestId)
            receipt = {
                kind = "deposit", characterId = characterId, amount = amount,
                counterparty = "cash:" .. characterId, cash = newCash, bank = newBank,
                total = newCash + newBank, ledgerId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id")),
                requestId = requestId, at = Shared.now(),
            }
            Shared.storeRequest(requestId, kind, actor, characterId, receipt)
        end)
        Shared.notifyCharacter(characterId)
        Core.Notify(actor, string.format("Deposited %s%d. Cash %s%d | Bank %s%d.", Shared.currency(), amount,
            Shared.currency(), receipt.cash, Shared.currency(), receipt.bank), "success")
        return U.Ok(receipt)
    end)
end

local function withdraw(actor, amount, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "economy.bank.withdraw"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end
        local characterId = Shared.currentCharacter(actor)
        amount = U.ToInt(amount, 1, 1000000000)
        if not amount then Shared.throw("invalid_amount", "Amount must be a positive integer.") end
        local receipt
        Shared.Storage.Transaction(function()
            local cash = Shared.balanceOf(characterId)
            if cash == nil then Shared.throw("account_not_found", "Your character has no account.") end
            local bank = Shared.bankOf(characterId) or 0
            if bank < amount then Shared.throw("insufficient_bank_funds", "You do not have enough bank balance.") end
            local newCash, newBank = cash + amount, bank - amount
            Shared.setBalance(characterId, newCash)
            Shared.setBank(characterId, newBank)
            Shared.ledger(actor, "bank:" .. characterId, characterId, amount, "Bank withdrawal", requestId)
            receipt = {
                kind = "withdraw", characterId = characterId, amount = amount,
                counterparty = "bank:" .. characterId, cash = newCash, bank = newBank,
                total = newCash + newBank, ledgerId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id")),
                requestId = requestId, at = Shared.now(),
            }
            Shared.storeRequest(requestId, kind, actor, characterId, receipt)
        end)
        Shared.notifyCharacter(characterId)
        Core.Notify(actor, string.format("Withdrew %s%d. Cash %s%d | Bank %s%d.", Shared.currency(), amount,
            Shared.currency(), receipt.cash, Shared.currency(), receipt.bank), "success")
        return U.Ok(receipt)
    end)
end

local function bankTransfer(actor, request)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(request) ~= "table" then return U.Err("invalid_request", "Invalid request.") end
    if not U.ValidateRequestId(request.requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "economy.bank.transfer"
        local existing = Shared.requestResult(request.requestId, kind)
        if existing then return existing end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local sourceId = Shared.currentCharacter(actor)
        local targetId = request.toCharacterId
        if type(targetId) ~= "string" or targetId == "" or #targetId > 64 then
            Shared.throw("invalid_target", "Invalid target character.")
        end
        if sourceId == targetId then Shared.throw("same_account", "You cannot transfer to the same character.") end
        if not Shared.characterExists(targetId) then Shared.throw("target_not_found", "The target character does not exist.") end
        local amount = U.ToInt(request.amount, 1, 1000000000)
        if not amount then Shared.throw("invalid_amount", "Invalid amount.") end
        local reason = U.SanitizeChat(request.reason or "Bank transfer", 120) or "Bank transfer"
        local receipt
        Shared.Storage.Transaction(function()
            local sourceBank = Shared.bankOf(sourceId)
            if sourceBank == nil then Shared.throw("account_not_found", "Your character has no account.") end
            if sourceBank < amount then Shared.throw("insufficient_bank_funds", "You do not have enough bank balance.") end
            local targetBank = Shared.bankOf(targetId)
            if targetBank == nil then Shared.throw("target_account_not_found", "The target character has no account.") end
            local newSourceBank, newTargetBank = sourceBank - amount, targetBank + amount
            Shared.setBank(sourceId, newSourceBank)
            Shared.setBank(targetId, newTargetBank)
            Shared.ledger(actor, "bank:" .. sourceId, "bank:" .. targetId, amount, reason, request.requestId)
            local ledgerId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))
            local sourceCash = Shared.balanceOf(sourceId) or 0
            local targetCash = Shared.balanceOf(targetId) or 0
            receipt = {
                kind = "transfer", characterId = sourceId, toCharacterId = targetId, amount = amount,
                counterparty = "bank:" .. targetId, cash = sourceCash, bank = newSourceBank,
                targetCash = targetCash, targetBank = newTargetBank,
                total = sourceCash + newSourceBank, ledgerId = ledgerId, requestId = request.requestId,
                reason = reason, at = Shared.now(),
            }
            Shared.storeRequest(request.requestId, kind, actor, sourceId, receipt)
        end)
        Shared.notifyCharacter(sourceId)
        Shared.notifyCharacter(targetId)
        return U.Ok(receipt)
    end)
end

local function bankCredit(actor, characterId, amount, reason, requestId)
    if type(characterId) ~= "string" or not Shared.characterExists(characterId) then
        return U.Err("target_not_found", "The character does not exist.")
    end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "economy.bank.credit"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end
        local value = U.ToInt(amount, 1, 1000000000)
        if not value then Shared.throw("invalid_amount", "Amount must be a positive integer.") end
        local safeReason = U.SanitizeChat(reason or "Bank credit", 120) or "Bank credit"
        local receipt
        Shared.Storage.Transaction(function()
            local bank = Shared.bankOf(characterId)
            if bank == nil then Shared.throw("account_not_found", "The character has no account.") end
            local newBank = bank + value
            Shared.setBank(characterId, newBank)
            Shared.ledger(actor, "system:bank", "bank:" .. characterId, value, safeReason, requestId)
            local ledgerId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))
            local cash = Shared.balanceOf(characterId) or 0
            receipt = {
                kind = "credit", characterId = characterId, amount = value,
                counterparty = "system:bank", cash = cash, bank = newBank,
                total = cash + newBank, ledgerId = ledgerId, requestId = requestId,
                reason = safeReason, at = Shared.now(),
            }
            Shared.storeRequest(requestId, kind, actor, characterId, receipt)
        end)
        Shared.notifyCharacter(characterId)
        return U.Ok(receipt)
    end)
end

local function bankDebit(actor, characterId, amount, reason, requestId)
    if type(characterId) ~= "string" or not Shared.characterExists(characterId) then
        return U.Err("target_not_found", "The character does not exist.")
    end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "economy.bank.debit"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end
        local value = U.ToInt(amount, 1, 1000000000)
        if not value then Shared.throw("invalid_amount", "Amount must be a positive integer.") end
        local safeReason = U.SanitizeChat(reason or "Bank debit", 120) or "Bank debit"
        local receipt
        Shared.Storage.Transaction(function()
            local bank = Shared.bankOf(characterId)
            if bank == nil then Shared.throw("account_not_found", "The character has no account.") end
            if bank < value then Shared.throw("insufficient_bank_funds", "The character does not have enough bank balance.") end
            local newBank = bank - value
            Shared.setBank(characterId, newBank)
            Shared.ledger(actor, "bank:" .. characterId, "system:bank", value, safeReason, requestId)
            local ledgerId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))
            local cash = Shared.balanceOf(characterId) or 0
            receipt = {
                kind = "debit", characterId = characterId, amount = value,
                counterparty = "system:bank", cash = cash, bank = newBank,
                total = cash + newBank, ledgerId = ledgerId, requestId = requestId,
                reason = safeReason, at = Shared.now(),
            }
            Shared.storeRequest(requestId, kind, actor, characterId, receipt)
        end)
        Shared.notifyCharacter(characterId)
        return U.Ok(receipt)
    end)
end

local function bankHistory(actor, limit)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local characterId = Shared.currentCharacter(actor)
        local bankId = "bank:" .. characterId
        local maxEntries = U.ToInt(limit, 1, 500) or 100
        local rows = Shared.Storage.Query(
            "SELECT l.id AS ledger_id, l.ts, l.amount, l.from_id, l.to_id, l.reason, l.request_id, r.kind, r.result "
            .. "FROM liferp_ledger l LEFT JOIN liferp_requests r ON r.id = l.request_id "
            .. "WHERE (l.from_id = " .. Shared.Storage.Escape(bankId) .. " OR l.to_id = " .. Shared.Storage.Escape(bankId) .. ") "
            .. "ORDER BY l.id DESC LIMIT " .. maxEntries)
        local entries = {}
        for _, row in ipairs(rows) do
            entries[#entries + 1] = bankHistoryEntry(row, bankId, characterId)
        end
        local reconcileResult = reconcile(characterId)
        return U.Ok({
            characterId = characterId, cash = Shared.balanceOf(characterId) or 0, bank = Shared.bankOf(characterId) or 0,
            balanced = reconcileResult.ok and reconcileResult.data.balanced or false,
            ledgerCash = reconcileResult.ok and reconcileResult.data.ledgerCash or nil,
            ledgerBank = reconcileResult.ok and reconcileResult.data.ledgerBank or nil,
            entries = entries,
        })
    end)
end

local function validateConfig(payload)
    for _, entry in ipairs(LifeRP.Internal.Catalog.ItemsWithPaths(payload)) do
        local item = entry.item
        if item.sell_price ~= nil and not U.IsInteger(item.sell_price).AtLeast(0) then
            return U.Err("invalid_config", "Invalid sell price.", {
                { key = entry.path .. ".sell_price", message = "Sell price must be a non-negative integer." },
            })
        end
    end
    local economy = type(payload) == "table" and payload.economy or {}
    local rounding = tostring(economy.death_penalty_rounding or "floor"):lower()
    if rounding ~= "floor" and rounding ~= "nearest" and rounding ~= "ceil" then
        return U.Err("invalid_config", "Invalid death penalty rounding.", {
            { key = "economy.death_penalty_rounding", message = "Rounding must be floor, nearest or ceil." },
        })
    end
    local minimum, maximum = tonumber(economy.death_penalty_min) or 0, tonumber(economy.death_penalty_max) or 0
    if maximum > 0 and maximum < minimum then
        return U.Err("invalid_config", "Invalid death penalty limits.", {
            { key = "economy.death_penalty_max", message = "Maximum cannot be lower than minimum." },
        })
    end
    return U.Ok(true)
end
-- =========================================================================================================
-- Registration
-- =========================================================================================================

Bank.Api("Reconcile", reconcile)
Bank.Api("ComputeDeathPenalty", computeDeathPenalty)
Bank.Api("DeathPenaltyQuote", deathPenaltyQuote)
Bank.Api("ApplyDeathPenalty", applyDeathPenalty)
Bank.Api("Deposit", deposit)
Bank.Api("Withdraw", withdraw)
Bank.Api("BankTransfer", bankTransfer)
Bank.Api("BankCredit", bankCredit)
Bank.Api("BankDebit", bankDebit)
Bank.Api("BankHistory", bankHistory)
Bank.Api("ValidateConfig", validateConfig)

Bank.Start(function()
    Bank.Action("economy.deposit", function(ply, data)
        return deposit(ply, data and data.amount, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Bank.Action("economy.withdraw", function(ply, data)
        return withdraw(ply, data and data.amount, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Bank.Action("economy.bankHistory", function(ply)
        return bankHistory(ply)
    end, { rate = { max = 8, window = 10 } })

    Bank.Action("economy.reconcile", function(ply, data)
        local characterId = data and data.characterId
        if not characterId then
            local players = Core.Service("Players")
            characterId = players.GetCharacterId(ply)
        end
        return reconcile(characterId)
    end, { rate = { max = 8, window = 10 } })

    Bank.Action("economy.deathPenaltyQuote", function(ply)
        return deathPenaltyQuote(ply)
    end, { rate = { max = 8, window = 10 } })

    Bank.Action("economy.computeDeathPenalty", function(ply, data)
        return computeDeathPenalty(data and data.cash or 0, data and data.overrides)
    end, { rate = { max = 8, window = 10 } })

    Bank.Hook("PlayerDeath", function(ply)
        local players = Core.Service("Players")
        local character = players.GetCharacter(ply)
        if not character then return end
        local deathTime = ply.DeathTime and tonumber(ply.DeathTime()) or nil
        if not deathTime or deathTime <= 0 then deathTime = CurTime() end
        local token = string.format("%d", math.floor(deathTime * 1000))
        applyDeathPenalty(character.id, token)
    end)
end)
