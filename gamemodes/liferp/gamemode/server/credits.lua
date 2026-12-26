-- =========================================================================================================
-- LifeRP / server/credits.lua
-- Credits category root: account-bound credit balances, ledger, idempotent earn/spend and admin adjustments.
-- Children (credits.earn, credits.store, credits.cases) implement rewards, the shop and case opening.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Credits = LifeRP.Core.Extend("credits")
local Shared = Credits.Shared

Credits.Requires("Storage")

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

local function steamOf(ply)
    if not IsValid(ply) then return nil end
    return tostring(ply:SteamID64())
end

local function enabled()
    return LifeRP.Config.Get("credits.enabled")
end

local function accountRow(steamid)
    return Shared.Storage.Row("SELECT * FROM liferp_credit_accounts WHERE steamid = "
        .. Shared.Storage.Escape(steamid))
end

local function ledgerTx(actor, fromId, toId, amount, reason, requestId)
    Shared.Storage.Query(string.format(
        "INSERT INTO liferp_credit_ledger(ts, actor, from_id, to_id, amount, reason, request_id) VALUES(%d, %s, %s, %s, %d, %s, %s)",
        now(), Shared.Storage.Escape(actorLabel(actor)), Shared.Storage.Escape(fromId), Shared.Storage.Escape(toId),
        amount, Shared.Storage.Escape(U.Truncate(reason or "", 120)), Shared.Storage.Escape(requestId)
    ))
end

local function ensureAccountTx(steamid)
    local row = accountRow(steamid)
    if row then return row end
    local starting = LifeRP.Config.Get("credits.starting_balance")
    Shared.Storage.Query(string.format(
        "INSERT INTO liferp_credit_accounts(steamid, balance, revision, updated_at) VALUES(%s, %d, 0, %d)",
        Shared.Storage.Escape(steamid), starting, now()
    ))
    if starting > 0 then
        ledgerTx(nil, "system:credits", steamid, starting, "credits.starting", "credits_create_" .. steamid)
    end
    return accountRow(steamid)
end

local function balanceOf(steamid)
    local row = accountRow(steamid)
    if not row then return nil end
    return tonumber(row.balance)
end

local function setBalanceTx(steamid, value)
    Shared.Storage.Query("UPDATE liferp_credit_accounts SET balance = " .. tonumber(value)
        .. ", revision = revision + 1, updated_at = " .. now()
        .. " WHERE steamid = " .. Shared.Storage.Escape(steamid))
end

local function requestResult(requestId, kind)
    local row = Shared.Storage.Row("SELECT kind, result FROM liferp_requests WHERE id = " .. Shared.Storage.Escape(requestId))
    if not row then return nil end
    if row.kind ~= kind then
        return U.Err("request_conflict", "That request id was already used for another operation.")
    end
    return U.Ok(Shared.Storage.JsonDecode(row.result, {}))
end

local function storeRequest(requestId, kind, actor, result)
    Shared.Storage.Query(string.format(
        "INSERT INTO liferp_requests(id, kind, actor, character_id, result, created_at) VALUES(%s, %s, %s, NULL, %s, %d)",
        Shared.Storage.Escape(requestId), Shared.Storage.Escape(kind), Shared.Storage.Escape(actorLabel(actor)),
        Shared.Storage.Escape(Shared.Storage.JsonEncode(result)), now()
    ))
end

local function sendState(ply)
    if not IsValid(ply) then return false end
    local steamid = steamOf(ply)
    local row = accountRow(steamid)
    Core.Push(ply, "credits.state", {
        balance = row and tonumber(row.balance) or 0,
        streak = row and tonumber(row.streak) or 0,
        lastDaily = row and row.last_daily or "",
        revision = LifeRP.Config.GetRevision(),
    })
    return true
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function addCreditsTx(steamid, amount, reason, requestId, actor)
    local row = ensureAccountTx(steamid)
    local balance = tonumber(row.balance)
    local room = LifeRP.Config.Get("credits.max_balance") - balance
    local credited = math.min(amount, room)
    if credited <= 0 then return balance, 0 end
    setBalanceTx(steamid, balance + credited)
    ledgerTx(actor, "system:credits", steamid, credited, reason, requestId)
    return balance + credited, credited
end

local function subtractCreditsTx(steamid, amount, reason, requestId, actor)
    local row = ensureAccountTx(steamid)
    local balance = tonumber(row.balance)
    if balance < amount then throw("insufficient_credits", "You do not have enough credits.") end
    setBalanceTx(steamid, balance - amount)
    if amount > 0 then
        ledgerTx(actor, steamid, "system:credits", amount, reason, requestId)
    end
    return balance - amount
end

local function earnSteam(steamid, amount, reason, requestId, actor, notifyPly)
    amount = U.ToInt(amount, 0, 1000000000)
    if amount == nil then return U.Err("invalid_amount", "Invalid credit amount.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    if not enabled() then return U.Ok({ credited = 0, duplicate = true, balance = balanceOf(steamid) or 0 }) end

    local existing = requestResult(requestId, "credits.earn")
    if existing then
        if not existing.ok then return existing end
        local data = existing.data or {}
        data.duplicate = true
        return U.Ok(data)
    end

    local result
    Shared.Storage.Transaction(function()
        local newBalance, credited = addCreditsTx(steamid, amount, reason, requestId, actor)
        result = { credited = credited, balance = newBalance, duplicate = false }
        storeRequest(requestId, "credits.earn", actor, result)
    end)

    if IsValid(notifyPly) then
        if result.credited > 0 then
            Core.Notify(notifyPly, string.format("+%d credits (%s).", result.credited, reason), "success")
        end
        Shared.SendState(notifyPly)
    end
    return U.Ok(result)
end

local function getBalance(steamid)
    local row
    Shared.Storage.Transaction(function()
        row = ensureAccountTx(steamid)
    end)
    return tonumber(row.balance)
end

local function accountInfo(steamid)
    local row
    Shared.Storage.Transaction(function()
        row = ensureAccountTx(steamid)
    end)
    return {
        balance = tonumber(row.balance),
        streak = tonumber(row.streak),
        lastDaily = row.last_daily,
    }
end

local function adjustCredits(actor, steamid, delta, reason, requestId)
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    local existing = requestResult(requestId, "credits.adjust")
    if existing then return existing end
    if type(steamid) ~= "string" or not steamid:match("^%d+$") then
        return U.Err("invalid_target", "Invalid target account.")
    end
    delta = U.ToInt(delta, -1000000000, 1000000000)
    if not delta or delta == 0 then return U.Err("invalid_amount", "Invalid adjustment.") end
    local safeReason = U.SanitizeChat(reason or "Administrative adjustment", 120) or "Administrative adjustment"

    return U.Try(function()
        local result
        Shared.Storage.Transaction(function()
            local newBalance
            if delta > 0 then
                newBalance = addCreditsTx(steamid, delta, safeReason, requestId, actor)
            else
                newBalance = subtractCreditsTx(steamid, -delta, safeReason, requestId, actor)
            end
            result = { steamid = steamid, delta = delta, balance = newBalance }
            storeRequest(requestId, "credits.adjust", actor, result)
        end)
        local auditOk, auditError = pcall(LifeRP.Admin.Audit, actor, "credits.adjust", steamid, { delta = delta, reason = safeReason })
        if not auditOk then Core.Diagnostics.Report("Credits", "audit_failed", tostring(auditError)) end
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) and tostring(ply:SteamID64()) == steamid then
                Shared.SendState(ply)
                break
            end
        end
        return U.Ok(result)
    end)
end

Shared.throw = throw
Shared.now = now
Shared.actorLabel = actorLabel
Shared.steamOf = steamOf
Shared.enabled = enabled
Shared.accountRow = accountRow
Shared.ensureAccountTx = ensureAccountTx
Shared.balanceOf = balanceOf
Shared.ledgerTx = ledgerTx
Shared.requestResult = requestResult
Shared.storeRequest = storeRequest
Shared.addCreditsTx = addCreditsTx
Shared.subtractCreditsTx = subtractCreditsTx
Shared.EarnSteam = earnSteam
Shared.GetBalance = getBalance
Shared.AccountInfo = accountInfo
Shared.AdjustCredits = adjustCredits
Shared.SendState = sendState

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Credits.RawApi("GetBalance")
Credits.Api("GetBalance", getBalance)
Credits.RawApi("Earn")
Credits.Api("Earn", earnSteam)

Credits.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Credits.Health(function()
    local count = tonumber(Shared.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_credit_accounts")) or 0
    return { accounts = count, enabled = enabled() }
end)
