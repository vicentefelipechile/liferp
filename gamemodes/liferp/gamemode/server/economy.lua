-- =========================================================================================================
-- LifeRP / server/economy.lua
-- Economy category root: shared account helpers, core operations and public API surface.
-- Children (economy.bank, economy.trade, ...) implement the rest via their own handles.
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

local Economy = LifeRP.Core.Extend("economy")
local Shared = Economy.Shared

Economy.Requires("Storage", "Config", "Catalog", "Inventory")

local ADD_MONEY_REASON = "Administrative balance add"
local SET_MONEY_REASON = "Administrative balance set"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function throw(code, message, fields)
    error(U.Thrown(code, message, fields), 0)
end

local function now()
    return os.time()
end

local function actorLabel(actor)
    if actor == Core.Console then return "console" end
    if IsValid(actor) then return tostring(actor:SteamID64()) end
    return "system"
end

local function steamidOf(ply)
    return IsValid(ply) and ply:SteamID64() or nil
end

local function currentCharacter(actor)
    local players = Core.Service("Players")
    local characterId = players.GetCharacterId(actor)
    if not characterId then throw("no_character", "Select a character first.") end
    return characterId
end

local function ensureTradingAllowed(actor)
    local players = Core.Service("Players")
    local character = players.GetCharacter(actor)
    if character and character.arrested then throw("arrested", "You cannot trade while arrested.") end
end

local function accountRow(characterId)
    return Shared.Storage.Row("SELECT * FROM liferp_accounts WHERE character_id = " .. Shared.Storage.Escape(characterId))
end

local function characterExists(characterId)
    local count = tonumber(Shared.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_characters WHERE id = "
        .. Shared.Storage.Escape(characterId))) or 0
    return count > 0
end

local function currency()
    return LifeRP.Config.Get("economy.currency")
end

local function maxBalance()
    return LifeRP.Config.Get("economy.max_balance")
end

local function balanceOf(characterId)
    local row = accountRow(characterId)
    return row and tonumber(row.balance) or nil
end

local function bankOf(characterId)
    local row = accountRow(characterId)
    if not row then return nil end
    return tonumber(row.bank) or 0
end

local function setBalance(characterId, value)
    Shared.Storage.Query("UPDATE liferp_accounts SET balance = " .. tonumber(value)
        .. ", revision = revision + 1, updated_at = " .. now()
        .. " WHERE character_id = " .. Shared.Storage.Escape(characterId))
end

local function setBank(characterId, value)
    Shared.Storage.Query("UPDATE liferp_accounts SET bank = " .. tonumber(value)
        .. ", revision = revision + 1, updated_at = " .. now()
        .. " WHERE character_id = " .. Shared.Storage.Escape(characterId))
end

local function ensureBankColumn()
    local found = false
    for _, column in ipairs(Shared.Storage.Query("PRAGMA table_info(liferp_accounts)") or {}) do
        if column.name == "bank" then found = true; break end
    end
    if not found then
        Shared.Storage.Query("ALTER TABLE liferp_accounts ADD COLUMN bank INTEGER NOT NULL DEFAULT 0 CHECK(bank >= 0)")
    end
    return not found
end

local function addBalance(characterId, amount)
    local balance = balanceOf(characterId)
    if balance == nil then throw("account_not_found", "The character has no account.") end
    local nextBalance = balance + amount
    if nextBalance < 0 then throw("insufficient_funds", "The account has insufficient funds.") end
    if nextBalance > maxBalance() then throw("balance_limit", "The account would exceed the maximum balance.") end
    setBalance(characterId, nextBalance)
    return nextBalance
end

local function ledger(actor, fromId, toId, amount, reason, requestId)
    Shared.Storage.Query(string.format(
        "INSERT INTO liferp_ledger(ts, actor, from_id, to_id, amount, reason, request_id) VALUES(%d, %s, %s, %s, %d, %s, %s)",
        now(), Shared.Storage.Escape(actorLabel(actor)), Shared.Storage.Escape(fromId), Shared.Storage.Escape(toId),
        amount, Shared.Storage.Escape(U.Truncate(reason or "", 120)), Shared.Storage.Escape(requestId)
    ))
end

local function requestResult(requestId, kind)
    local row = Shared.Storage.Row("SELECT kind, result FROM liferp_requests WHERE id = " .. Shared.Storage.Escape(requestId))
    if not row then return nil end
    if row.kind ~= kind then
        return U.Err("request_conflict", "That request id was already used for another operation.")
    end
    return U.Ok(Shared.Storage.JsonDecode(row.result, {}))
end

local function storeRequest(requestId, kind, actor, characterId, result)
    Shared.Storage.Query(string.format(
        "INSERT INTO liferp_requests(id, kind, actor, character_id, result, created_at) VALUES(%s, %s, %s, %s, %s, %d)",
        Shared.Storage.Escape(requestId), Shared.Storage.Escape(kind), Shared.Storage.Escape(actorLabel(actor)),
        Shared.Storage.Escape(characterId), Shared.Storage.Escape(Shared.Storage.JsonEncode(result)), now()
    ))
end

local function sendState(ply)
    if not IsValid(ply) then return false end
    local players = Core.Service("Players")
    local character = players.GetCharacter(ply)
    if not character then
        Core.Push(ply, "economy.state", { balance = nil, cash = nil, bank = nil, currency = currency() })
        return true
    end
    local cash = balanceOf(character.id) or 0
    local bank = bankOf(character.id) or 0
    Core.Push(ply, "economy.state", {
        balance = cash,
        cash = cash,
        bank = bank,
        total = cash + bank,
        currency = currency(),
    })
    return true
end

local function notifyCharacter(characterId)
    local players = Core.Service("Players")
    local ply = players.GetPlayerByCharacterId(characterId)
    if ply then sendState(ply) end
    return ply
end

local function itemById(itemId)
    return Core.Service("catalog").FindItem(itemId)
end

local function removeMarkerEntities(field)
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and ent[field] then ent:Remove() end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function createCharacterAccount(characterId, startingMoney, reason)
    if accountRow(characterId) then throw("account_exists", "The character already has an account.") end
    startingMoney = U.ToInt(startingMoney, 0, maxBalance()) or 0
    Shared.Storage.Query(string.format(
        "INSERT INTO liferp_accounts(character_id, balance, revision, updated_at) VALUES(%s, %d, 0, %d)",
        Shared.Storage.Escape(characterId), startingMoney, now()
    ))
    if startingMoney > 0 then
        ledger(nil, "system:starting", characterId, startingMoney, reason or "character.create",
            "account_create_" .. characterId)
    end
    return true
end

local function paySalary(characterId, amount, requestId, jobId, interval)
    amount = U.ToInt(amount, 0, 1000000000)
    if not amount or amount <= 0 then return U.Ok({ duplicate = true, balance = balanceOf(characterId) }) end
    local kind = "economy.salary"
    local existing = requestResult(requestId, kind)
    if existing then
        if not existing.ok then return existing end
        local data = existing.data or {}
        data.duplicate = true
        return U.Ok(data)
    end

    local newBalance
    Shared.Storage.Transaction(function()
        newBalance = addBalance(characterId, amount)
        ledger(nil, "system:salary", characterId, amount, "Salary:" .. tostring(jobId or "job"), requestId)
        storeRequest(requestId, kind, nil, characterId, {
            balance = newBalance,
            amount = amount,
            jobId = jobId,
            interval = interval,
        })
    end)
    notifyCharacter(characterId)
    return U.Ok({ duplicate = false, balance = newBalance, amount = amount })
end

local function debit(characterId, amount, reason, requestId, actor)
    amount = U.ToInt(amount, 0, 1000000000)
    if amount == nil then throw("invalid_amount", "Invalid amount.") end
    local balance = balanceOf(characterId)
    if balance == nil then throw("account_not_found", "The character has no account.") end
    if balance < amount then throw("insufficient_funds", "You do not have enough money.") end
    setBalance(characterId, balance - amount)
    if amount > 0 then
        ledger(actor, characterId, "system:property", amount, reason or "Property", requestId)
    end
    return balance - amount
end

local function credit(characterId, amount, reason, requestId, actor)
    amount = U.ToInt(amount, 0, 1000000000)
    if amount == nil then throw("invalid_amount", "Invalid amount.") end
    local balance = balanceOf(characterId)
    if balance == nil then throw("account_not_found", "The character has no account.") end
    if amount <= 0 then return balance end
    if balance + amount > maxBalance() then throw("balance_limit", "The resulting balance is too high.") end
    setBalance(characterId, balance + amount)
    ledger(actor, "system:property", characterId, amount, reason or "Property resale", requestId)
    return balance + amount
end

local function adminAdjustService(actor, characterId, delta, reason, requestId)
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    local kind = "economy.adjust"
    local existing = requestResult(requestId, kind)
    if existing then return existing end
    if type(characterId) ~= "string" or not characterExists(characterId) then
        return U.Err("target_not_found", "The target character does not exist.")
    end
    delta = U.ToInt(delta, -1000000000, 1000000000)
    if not delta or delta == 0 then return U.Err("invalid_amount", "Invalid adjustment.") end
    local safeReason = U.SanitizeChat(reason or "Administrative adjustment", 120) or "Administrative adjustment"

    local ok, result, captured = Core.Diagnostics.Capture(function()
        local newBalance
        Shared.Storage.Transaction(function()
            newBalance = addBalance(characterId, delta)
            if delta > 0 then
                ledger(actor, "system:admin", characterId, delta, safeReason, requestId)
            else
                ledger(actor, characterId, "system:admin", -delta, safeReason, requestId)
            end
            storeRequest(requestId, kind, actor, characterId, { balance = newBalance, delta = delta })
        end)
        notifyCharacter(characterId)
        return U.Ok({ balance = newBalance, delta = delta })
    end)
    if not ok then
        if U.IsThrown(captured.error) then return U.FromThrown(captured.error) end
        Core.Diagnostics.ReportCaptured("Economy", "adjust_internal_error", captured,
            "economy adjust for character " .. tostring(characterId) .. " delta " .. tostring(delta) .. " raised: "
                .. Core.Diagnostics.ErrorText(captured.error), {
                characterId = characterId,
                delta = delta,
                requestId = requestId,
                expected = "balance transaction commits or throws a structured economy error",
                found = Core.Diagnostics.ErrorText(captured.error),
                error = captured.error,
            })
        return U.Err("internal_error", "The balance adjustment failed on the server.")
    end
    LifeRP.Admin.Audit(actor, "economy.adjust", characterId, { delta = delta, reason = safeReason })
    return result
end

Shared.throw = throw
Shared.now = now
Shared.actorLabel = actorLabel
Shared.steamidOf = steamidOf
Shared.currentCharacter = currentCharacter
Shared.ensureTradingAllowed = ensureTradingAllowed
Shared.accountRow = accountRow
Shared.characterExists = characterExists
Shared.currency = currency
Shared.maxBalance = maxBalance
Shared.balanceOf = balanceOf
Shared.bankOf = bankOf
Shared.setBalance = setBalance
Shared.setBank = setBank
Shared.ensureBankColumn = ensureBankColumn
Shared.addBalance = addBalance
Shared.ledger = ledger
Shared.requestResult = requestResult
Shared.storeRequest = storeRequest
Shared.sendState = sendState
Shared.notifyCharacter = notifyCharacter
Shared.itemById = itemById
Shared.removeMarkerEntities = removeMarkerEntities
Shared.CreateCharacterAccount = createCharacterAccount
Shared.PaySalary = paySalary
Shared.Debit = debit
Shared.Credit = credit
Shared.AdminAdjust = adminAdjustService
Shared.GetBalance = balanceOf
Shared.SendState = sendState
Shared.Currency = currency

local function getBalance(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local characterId = currentCharacter(actor)
        local balance = balanceOf(characterId)
        if balance == nil then throw("account_not_found", "The character has no account.") end
        return U.Ok({ balance = balance, currency = currency() })
    end)
end

local function transfer(actor, request)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if type(request) ~= "table" then return U.Err("invalid_request", "Invalid request.") end
    if not U.ValidateRequestId(request.requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "economy.transfer"
        local existing = requestResult(request.requestId, kind)
        if existing then return existing end

        ensureTradingAllowed(actor)
        local sourceId = currentCharacter(actor)
        local targetId = request.toCharacterId
        if type(targetId) ~= "string" or targetId == "" or #targetId > 64 then
            throw("invalid_target", "Invalid target character.")
        end
        if sourceId == targetId then throw("same_account", "You cannot transfer to the same character.") end
        if not characterExists(targetId) then throw("target_not_found", "The target character does not exist.") end

        local amount = U.ToInt(request.amount, 1, maxBalance())
        if not amount then throw("invalid_amount", "Invalid amount.") end
        local reason = U.SanitizeChat(request.reason or "Player transfer", 120) or "Player transfer"

        local newBalance
        Shared.Storage.Transaction(function()
            local source = balanceOf(sourceId)
            if source == nil then throw("account_not_found", "Your character has no account.") end
            if source < amount then throw("insufficient_funds", "You do not have enough money.") end
            local target = balanceOf(targetId)
            if target == nil then throw("target_account_not_found", "The target character has no account.") end
            if target + amount > maxBalance() then throw("balance_limit", "The target account would exceed the maximum.") end

            setBalance(sourceId, source - amount)
            setBalance(targetId, target + amount)
            ledger(actor, sourceId, targetId, amount, reason, request.requestId)
            newBalance = source - amount
            storeRequest(request.requestId, kind, actor, sourceId, {
                from = sourceId,
                to = targetId,
                amount = amount,
                balance = newBalance,
            })
        end)

        notifyCharacter(sourceId)
        notifyCharacter(targetId)
        return U.Ok({ from = sourceId, to = targetId, amount = amount, balance = newBalance })
    end)
end

local function purchase(actor, itemId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "economy.purchase"
        local existing = requestResult(requestId, kind)
        if existing then
            if existing.ok and existing.data then
                Core.Service("catalog").ReplayPurchase(existing.data)
            end
            return existing
        end

        ensureTradingAllowed(actor)
        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then throw("no_character", "Select a character first.") end
        local catalog = Core.Service("catalog")
        local offer, code, message = catalog.ResolvePurchase(itemId, character)
        if not offer then throw(code or "item_unavailable", message or "That item is not available.") end
        return catalog.CompletePurchase(offer, {
            actor = actor,
            character = character,
            characterId = character.id,
            requestId = requestId,
            kind = kind,
        })
    end)
end

local function sell(actor, itemId, quantity, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "economy.sell"
        local existing = requestResult(requestId, kind)
        if existing then return existing end

        ensureTradingAllowed(actor)
        local characterId = currentCharacter(actor)
        local inventory = Core.Service("Inventory")

        local item = inventory.GetItem(itemId)
        if not item or item.characterId ~= characterId then throw("item_not_found", "The item was not found.") end
        if item.location ~= Enums.InventoryLocation.GRID then throw("item_unavailable", "Only bag items can be sold.") end
        local def = itemById(item.definitionId)
        if not def or def.sellable == false then throw("not_sellable", "That item cannot be sold.") end
        local unitPrice = U.ToInt(def.sell_price, 0, 1000000000) or 0
        if unitPrice <= 0 then throw("not_sellable", "That item has no sell value.") end

        quantity = U.ToInt(quantity, 1, item.quantity)
        if not quantity then throw("invalid_quantity", "Invalid quantity.") end
        local percent = LifeRP.Config.Get("economy.sell_percent")
        local amount = math.floor(unitPrice * quantity * percent / 100)
        if amount <= 0 then throw("not_sellable", "That quantity has no sell value.") end

        local newBalance
        Shared.Storage.Transaction(function()
            local balance = balanceOf(characterId)
            if balance == nil then throw("account_not_found", "Your character has no account.") end
            if balance + amount > maxBalance() then throw("balance_limit", "The resulting balance is too high.") end
            inventory.TakeFromBag(characterId, item.id, quantity)
            setBalance(characterId, balance + amount)
            ledger(actor, "system:commerce", characterId, amount, "Sale:" .. def.id, requestId)
            newBalance = balance + amount
            storeRequest(requestId, kind, actor, characterId, {
                itemId = item.id,
                quantity = quantity,
                amount = amount,
                balance = newBalance,
            })
        end)

        notifyCharacter(characterId)
        inventory.NotifyCharacter(characterId)
        local contracts = Core.Service("economy.contracts")
        contracts.Progress(characterId, "sell", def.id, quantity, "sale")
        Core.Service("credits").EarnActivity(actor, "sell")
        return U.Ok({ itemId = item.id, quantity = quantity, amount = amount, balance = newBalance })
    end)
end

local function getBalances(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local characterId = currentCharacter(actor)
        local cash, bank = balanceOf(characterId), bankOf(characterId)
        if cash == nil then throw("account_not_found", "Your character has no account.") end
        return U.Ok({ characterId = characterId, cash = cash, bank = bank or 0, total = cash + (bank or 0) })
    end)
end

local function adminAdjust(actor, characterId, delta, reason, requestId)
    if not A.Can(actor, Enums.Privilege.ECONOMY_ADJUST) then
        return U.Err("not_authorized", "You are not allowed to adjust balances.")
    end
    return U.Try(function() return adminAdjustService(actor, characterId, delta, reason, requestId) end)
end

local function findOnlinePlayer(query)
    query = string.lower(U.Trim(query or ""))
    if query == "" then return nil, "Write a player name." end
    local exact, partial = {}, {}
    for _, target in ipairs(player.GetAll()) do
        if IsValid(target) then
            local nick = string.lower(target:Nick())
            local character = string.lower(target:GetNWString("LifeRP.Character", ""))
            local steamid = string.lower(target:SteamID64())
            if nick == query or character == query or steamid == query then
                exact[#exact + 1] = target
            elseif nick:find(query, 1, true) or character:find(query, 1, true) then
                partial[#partial + 1] = target
            end
        end
    end
    if #exact == 1 then return exact[1] end
    if #exact > 1 then return nil, "That name is ambiguous." end
    if #partial == 1 then return partial[1] end
    if #partial > 1 then return nil, "That name is ambiguous." end
    return nil, "Player not found."
end

local function parseAdminMoneyArgs(ply, args, minAmount)
    args = args or {}
    if #args == 0 then return nil, nil, nil, "missing_arguments" end
    local target, amount, amountIndex = ply, U.ToInt(args[1], minAmount, maxBalance()), 1
    if amount == nil then
        target = nil
        for index, token in ipairs(args) do
            local parsed = U.ToInt(token, minAmount, maxBalance())
            if parsed ~= nil then
                amount = parsed
                amountIndex = index
                break
            end
        end
        if amount == nil then return nil, nil, nil, "invalid_amount" end
        local name = U.Trim(table.concat(args, " ", 1, amountIndex - 1))
        if name ~= "" then
            local message
            target, message = findOnlinePlayer(name)
            if not target then return nil, nil, nil, message or "Player not found." end
        else
            target = ply
        end
    end
    local reasonParts = {}
    for index = amountIndex + 1, #args do reasonParts[#reasonParts + 1] = args[index] end
    local reason = #reasonParts > 0 and table.concat(reasonParts, " ") or nil
    return target, amount, reason
end

local function requireAdminMoneyCommand(ply)
    if A.Can(ply, Enums.Privilege.ECONOMY_ADJUST) then return true end
    Core.Notify(ply, "You are not allowed to adjust balances.", "error")
    return false
end

local function applyAdminMoneyAdjustment(ply, targetPly, targetCharacter, delta, reason, prefix)
    local result = adminAdjustService(ply, targetCharacter.id, delta, reason, Shared.Storage.GenerateId(prefix))
    if not result.ok then
        Core.Notify(ply, result.error.message or "Could not adjust the balance.", "error")
        return
    end
    local symbol = currency()
    local deltaText = U.FormatMoney(math.abs(delta), symbol)
    local balanceText = U.FormatMoney(result.data.balance or 0, symbol)
    if delta > 0 then
        Core.Notify(ply, string.format("Added %s to %s. Balance: %s.", deltaText, targetCharacter.name, balanceText), "success")
        if targetPly ~= ply then
            Core.Notify(targetPly, string.format("An administrator added %s to your balance.", deltaText), "success")
        end
    else
        Core.Notify(ply, string.format("Removed %s from %s. Balance: %s.", deltaText, targetCharacter.name, balanceText), "success")
        if targetPly ~= ply then
            Core.Notify(targetPly, string.format("An administrator removed %s from your balance.", deltaText), "warning")
        end
    end
end

local function commandAddMoney(ply, args)
    if not requireAdminMoneyCommand(ply) then return end
    local targetPly, amount, reason, parseError = parseAdminMoneyArgs(ply, args, 1)
    if not targetPly then
        if parseError == "invalid_amount" or parseError == "missing_arguments" then
            Core.Notify(ply, "Write /addmoney [player] <amount> [reason].", "error")
        else
            Core.Notify(ply, parseError or "Write /addmoney [player] <amount> [reason].", "error")
        end
        return
    end
    local players = Core.Service("Players")
    local targetCharacter = players.GetCharacter(targetPly)
    if not targetCharacter then
        Core.Notify(ply, targetPly == ply and "Select a character first." or "That player has no active character.", "error")
        return
    end
    applyAdminMoneyAdjustment(ply, targetPly, targetCharacter, amount, reason or ADD_MONEY_REASON, "addmoney")
end

local function commandSetMoney(ply, args)
    if not requireAdminMoneyCommand(ply) then return end
    local targetPly, amount, reason, parseError = parseAdminMoneyArgs(ply, args, 0)
    if not targetPly then
        if parseError == "invalid_amount" or parseError == "missing_arguments" then
            Core.Notify(ply, "Write /setmoney [player] <amount> [reason].", "error")
        else
            Core.Notify(ply, parseError or "Write /setmoney [player] <amount> [reason].", "error")
        end
        return
    end
    local players = Core.Service("Players")
    local targetCharacter = players.GetCharacter(targetPly)
    if not targetCharacter then
        Core.Notify(ply, targetPly == ply and "Select a character first." or "That player has no active character.", "error")
        return
    end
    local balance = balanceOf(targetCharacter.id)
    if balance == nil then
        Core.Notify(ply, "That character has no account.", "error")
        return
    end
    local delta = amount - balance
    if delta == 0 then
        Core.Notify(ply, "The balance is already " .. U.FormatMoney(balance, currency()) .. ".", "info")
        return
    end
    applyAdminMoneyAdjustment(ply, targetPly, targetCharacter, delta, reason or SET_MONEY_REASON, "setmoney")
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Economy.Api("GetBalance", getBalance)
Economy.Api("Transfer", transfer)
Economy.Api("Purchase", purchase)
Economy.Api("Sell", sell)
Economy.Api("GetBalances", getBalances)
Economy.RawApi("SendState")
Economy.Api("SendState", sendState)
Economy.Api("AdminAdjust", adminAdjust)

Economy.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Economy.Health(function()
    return {
        maxBalance = maxBalance(),
        currency = currency(),
    }
end)

Economy.Start(function()
    ensureBankColumn()
    Economy.Action("economy.balance", function(ply)
        return getBalance(ply)
    end, { rate = { max = 8, window = 10 } })

    Economy.Action("economy.purchase", function(ply, data)
        return purchase(ply, data.itemId, data.requestId)
    end, { rate = { max = 8, window = 10 } })

    Economy.Action("economy.sell", function(ply, data)
        return sell(ply, data.itemId, data.quantity, data.requestId)
    end, { rate = { max = 8, window = 10 } })

    Economy.Action("economy.balances", function(ply)
        return getBalances(ply)
    end, { rate = { max = 8, window = 10 } })

    Economy.Action("admin.economyAdjust", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.ECONOMY_ADJUST, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to adjust balances.")) return end
                done(adminAdjustService(ply, data.characterId, data.delta, data.reason, data.requestId))
            end)
        end
    end, { rate = { max = 4, window = 10 } })

    Economy.Command("addmoney", "Add cash to your character or another online player. Usage: /addmoney [player] <amount> [reason].", function(ply, args)
        commandAddMoney(ply, args)
    end)

    Economy.Command("setmoney", "Set the cash balance of your character or another online player. Usage: /setmoney [player] <amount> [reason].", function(ply, args)
        commandSetMoney(ply, args)
    end)
end)
