-- =========================================================================================================
-- LifeRP / lua/liferp_addons/better_banking/server/economy.lua
-- Bridges Better Banking's cash and personal account management to LifeRP's cash, bank and ledger APIs.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local Economy = LifeRP.Economy
local Players = LifeRP.Players
local Extensions = LifeRP.Extensions

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local BRIDGE_FLAG = "LifeRPEconomyBridge"
local INSTALL_TIMER = "liferp_better_banking_bridge_install"
local INSTALL_ATTEMPTS = 60
local HISTORY_LIMIT = 100
local REASON_CASH_CREDIT = "Better Banking cash credit"
local REASON_CASH_DEBIT = "Better Banking cash debit"
local REASON_BANK_CREDIT = "Better Banking credit"
local REASON_BANK_DEBIT = "Better Banking debit"
local REASON_BANK_TRANSFER = "Better Banking transfer"

local requestSeq = 0
local pendingCash = {}
local pendingCashTimerScheduled = false
local pendingBankDebit = nil

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function nextRequestId(ply, action)
    requestSeq = requestSeq + 1
    local sid = IsValid(ply) and tostring(ply:SteamID64()):sub(-10) or "system"
    return string.format("bb_%s_%s_%d_%d_%d", action, sid, os.time(), requestSeq, math.random(1000, 9999)):sub(1, 64)
end

local function roundAmount(value)
    local number = tonumber(value)
    if not number then return nil end
    number = math.floor(math.abs(number) + 0.5)
    if number <= 0 then return nil end
    return number
end

local function roundDelta(value)
    local amount = roundAmount(value)
    if not amount then return nil end
    if tonumber(value) < 0 then return -amount end
    return amount
end

local function playerBySteam(steamid)
    local ply = player.GetBySteamID64(tostring(steamid))
    if not IsValid(ply) then return nil end
    return ply
end

local function actorFor(ply)
    if IsValid(ply) then return ply end
    return Core.Console
end

local function reportFailure(action, result)
    local errorData = result.error
    local code = errorData.code or "unknown_error"
    local message = errorData.message or "LifeRP economy rejected the operation."
    Core.Diagnostics.Report("BetterBanking", "bank_" .. action .. "_failed",
        "Better Banking " .. action .. " failed: " .. tostring(code) .. ": " .. tostring(message), {
            expected = "Better Banking operations complete through LifeRP economy transactions",
            found = tostring(code) .. ": " .. tostring(message),
        })
end

local function refresh(ply)
    if IsValid(ply) then
        BetterBanking.Accounts.UpdateUserCache(ply)
    end
end

local function historyLog(entry)
    local signed = tonumber(entry.signedAmount) or 0
    local amount = BetterBanking.Core.FormatMoney(math.abs(signed))
    local reason = tostring(entry.reason or entry.kind or "Transaction")
    if signed < 0 then return reason .. ": -" .. amount end
    return reason .. ": +" .. amount
end

local function applyCash(ply, delta)
    if not IsValid(ply) then return false end
    local characterId = Players.GetActiveCharacter(ply)
    if not characterId then return false end
    local economy = Core.Service("economy")
    local amount = math.abs(delta)
    local requestId = nextRequestId(ply, delta > 0 and "cashcredit" or "cashdebit")
    local ok, _, captured = Core.Diagnostics.Capture(function()
        if delta > 0 then
            return economy.Credit(characterId, amount, REASON_CASH_CREDIT, requestId, ply)
        end
        return economy.Debit(characterId, amount, REASON_CASH_DEBIT, requestId, ply)
    end)
    if not ok then
        Core.Diagnostics.ReportCaptured("BetterBanking", "cash_transaction_failed", captured,
            "Better Banking cash transaction raised: " .. Core.Diagnostics.ErrorText(captured.error), {
                characterId = characterId,
                delta = delta,
                expected = "LifeRP cash credit/debit commits without raising",
                found = Core.Diagnostics.ErrorText(captured.error),
                error = captured.error,
            })
        return false
    end
    Economy.SendState(ply)
    return true
end

local function flushPendingCash(steamid)
    local pending = pendingCash[steamid]
    if not pending then return true end
    pendingCash[steamid] = nil
    local ok = applyCash(pending.ply, pending.delta)
    refresh(pending.ply)
    return ok
end

local function scheduleCashFlush()
    if pendingCashTimerScheduled then return end
    pendingCashTimerScheduled = true
    timer.Simple(0, function()
        pendingCashTimerScheduled = false
        local pendingIds = {}
        for steamid in pairs(pendingCash) do pendingIds[#pendingIds + 1] = steamid end
        for _, steamid in ipairs(pendingIds) do flushPendingCash(steamid) end
    end)
end

local function flushPendingBankDebit()
    local pending = pendingBankDebit
    if not pending then return true end
    pendingBankDebit = nil
    if not IsValid(pending.ply) then return false end
    local result = Economy.BankDebit(actorFor(pending.ply), pending.characterId, pending.amount,
        REASON_BANK_DEBIT, nextRequestId(pending.ply, "debit"))
    if not result.ok then
        reportFailure("debit", result)
        refresh(pending.ply)
        return false
    end
    refresh(pending.ply)
    return true
end

local function flushPlayerPending(steamid)
    if pendingCash[steamid] then flushPendingCash(steamid) end
    if pendingBankDebit and pendingBankDebit.steamid == steamid then flushPendingBankDebit() end
end

local function applyBankCredit(ply, characterId, amount, reason)
    local result = Economy.BankCredit(actorFor(ply), characterId, amount, reason, nextRequestId(ply, "credit"))
    if not result.ok then
        reportFailure("credit", result)
        refresh(ply)
        return false
    end
    refresh(ply)
    return true
end

local function personalAccount(steamid)
    local ply = playerBySteam(steamid)
    if not ply then return nil end
    if Players.GetActiveCharacter(ply) == nil then return nil end
    flushPlayerPending(tostring(steamid))
    local result = Economy.BankHistory(ply, HISTORY_LIMIT)
    if not result.ok then return nil end
    local entries = result.data.entries
    local history = {}
    for index = #entries, 1, -1 do
        local entry = entries[index]
        history[#history + 1] = {
            timestamp = tonumber(entry.ts) or 0,
            log = historyLog(entry),
        }
    end
    return {
        balance = tonumber(result.data.bank) or 0,
        history = history,
    }
end

local function hasPersonalAccount(steamid)
    local ply = playerBySteam(steamid)
    if not ply then return false end
    return Players.GetActiveCharacter(ply) ~= nil
end

local function createPersonalAccount(ply)
    refresh(ply)
end

local function deletePersonalAccount(ply)
    refresh(ply)
end

local function alterAccountMoney(steamid, change, ply)
    local delta = roundDelta(change)
    if not delta then return false end
    local id = tostring(steamid)
    local targetPly = IsValid(ply) and ply or playerBySteam(id)
    if not IsValid(targetPly) then return false end
    id = tostring(targetPly:SteamID64())
    local characterId = Players.GetActiveCharacter(targetPly)
    if not characterId then return false end

    -- A cash movement immediately followed by the opposite bank movement is a
    -- deposit or withdrawal; execute it through the public LifeRP bank API.
    local cashPending = pendingCash[id]
    if cashPending and cashPending.delta == -delta then
        pendingCash[id] = nil
        local amount = math.abs(delta)
        local requestId = nextRequestId(targetPly, delta > 0 and "deposit" or "withdraw")
        local result
        if delta > 0 then
            result = Economy.Deposit(cashPending.ply, amount, requestId)
        else
            result = Economy.Withdraw(cashPending.ply, amount, requestId)
        end
        if not result.ok then
            reportFailure(delta > 0 and "deposit" or "withdraw", result)
            refresh(targetPly)
            return false
        end
        refresh(targetPly)
        return true
    end
    if cashPending then flushPendingCash(id) end

    if delta > 0 then
        local pending = pendingBankDebit
        if pending and pending.time == CurTime() and pending.steamid ~= id and pending.amount == delta then
            pendingBankDebit = nil
            local result = Economy.BankTransfer(pending.ply, {
                requestId = nextRequestId(pending.ply, "transfer"),
                toCharacterId = characterId,
                amount = delta,
                reason = REASON_BANK_TRANSFER,
            })
            if not result.ok then
                reportFailure("transfer", result)
                refresh(pending.ply)
                refresh(targetPly)
                return false
            end
            refresh(pending.ply)
            refresh(targetPly)
            return true
        end
        return applyBankCredit(targetPly, characterId, delta, REASON_BANK_CREDIT)
    end

    if pendingBankDebit then flushPendingBankDebit() end
    pendingBankDebit = {
        steamid = id,
        ply = targetPly,
        characterId = characterId,
        amount = math.abs(delta),
        time = CurTime(),
    }
    timer.Simple(0, function()
        if pendingBankDebit then flushPendingBankDebit() end
    end)
    return true
end

local function addToHistory(id, ispersonal, log, ply)
    return true
end

local function cashOf(ply)
    if not IsValid(ply) then return nil end
    flushPendingCash(tostring(ply:SteamID64()))
    local result = Economy.GetBalances(ply)
    if not result.ok then return nil end
    return result.data.cash
end

local function addMoney(ply, x)
    if not IsValid(ply) then return false end
    local delta = roundDelta(x)
    if not delta then return false end
    local steamid = tostring(ply:SteamID64())
    if pendingCash[steamid] then flushPendingCash(steamid) end
    pendingCash[steamid] = { ply = ply, delta = delta }
    scheduleCashFlush()
    return true
end

local function canAfford(ply, amount)
    if not IsValid(ply) then return false end
    local value = roundAmount(amount)
    if not value then return false end
    local cash = cashOf(ply)
    return cash ~= nil and cash >= value
end

local function getMoney(ply)
    if not IsValid(ply) then return 0 end
    local cash = cashOf(ply)
    if cash == nil then return 0 end
    return cash
end

local function install()
    if type(BetterBanking) ~= "table" or type(BetterBanking.Core) ~= "table"
        or type(BetterBanking.Accounts) ~= "table" then
        return false
    end
    if BetterBanking[BRIDGE_FLAG] then return true end
    BetterBanking.Core.AddMoney = addMoney
    BetterBanking.Core.CanAfford = canAfford
    BetterBanking.Core.GetMoney = getMoney
    BetterBanking.Accounts.HasPersonalAccount = hasPersonalAccount
    BetterBanking.Accounts.GetPersonalAccount = personalAccount
    BetterBanking.Accounts.CreatePersonalAccount = createPersonalAccount
    BetterBanking.Accounts.DeletePersonalAccount = deletePersonalAccount
    BetterBanking.Accounts.AlterAccountMoney = alterAccountMoney
    BetterBanking.Accounts.AddToHistory = addToHistory
    BetterBanking[BRIDGE_FLAG] = true
    Core.Log("BetterBanking", "LifeRP economy bridge active: Better Banking cash and personal accounts use LifeRP.")
    return true
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

local refreshHooksAttached = false
local function attachRefreshHooks()
    if refreshHooksAttached then return end
    refreshHooksAttached = true
    local function pushCache(ply, delay)
        timer.Simple(delay or 0.25, function()
            if IsValid(ply) and BetterBanking and BetterBanking.Accounts
                and BetterBanking.Accounts.UpdateUserCache then
                refresh(ply)
            end
        end)
    end
    hook.Add("PlayerSpawn", "BetterBankingLifeRPRefresh", function(ply) pushCache(ply, 0.35) end)
    hook.Add("PlayerInitialSpawn", "BetterBankingLifeRPRefresh", function(ply) pushCache(ply, 1) end)
end

Extensions.Ready(function()
    attachRefreshHooks()
    if install() then return end
    local attempts = 0
    timer.Remove(INSTALL_TIMER)
    timer.Create(INSTALL_TIMER, 1, INSTALL_ATTEMPTS, function()
        attempts = attempts + 1
        if install() or attempts >= INSTALL_ATTEMPTS then
            timer.Remove(INSTALL_TIMER)
            if type(BetterBanking) ~= "table" or not BetterBanking[BRIDGE_FLAG] then
                Core.Diagnostics.Report("BetterBanking", "addon_missing",
                    "Better Banking addon did not load; the LifeRP economy bridge is inactive.")
            end
        end
    end)
end)
