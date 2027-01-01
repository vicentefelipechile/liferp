-- =========================================================================================================
-- LifeRP / lua/liferp_addons/kphone_economy/server/kphone_economy.lua
-- Injects LifeRP's bank API and bank transactions into the Kometa Phones addon
-- (bank app, taxi rides and live gifts) without editing the addon.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local Economy = LifeRP.Economy
local Extensions = LifeRP.Extensions

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local BRIDGE_ID = "kphone_economy_bridge"
local TAXI_TIMER = "kphone_economy_taxi"
local TAXI_REFRESH = 2
local TRANSFER_REASON = "KPhone transfer"
local BANK_HISTORY_LIMIT = 40
local REASON_TAXI = "Такси"
local NOTE_MAX = 60
local ERR_GENERIC = "Ошибка"
local ERR_FUNDS = "Недостаточно денег"
local ERR_SELF = "Себе перевести нельзя"
local ERR_BOT = "Боту деньги не нужны"
local ERR_OFFLINE = "Получатель должен быть на сервере"
local ERR_NOT_FOUND = "Получатель не найден"
local ERR_AMOUNT = "Укажите сумму"

local requestSeq = 0
local installed = false
local taxiOrders = {}
local taxiNextId = 0

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function kphone()
    if type(KPhone) ~= "table" then return nil end
    if type(KPhone.NetH) ~= "table" or type(KPhone.Op) ~= "table" then return nil end
    if type(KPhone.DB) ~= "table" or type(KPhone.DB.Q) ~= "function" then return nil end
    if type(KPhone.Send) ~= "function" or type(KPhone.SID) ~= "function" then return nil end
    return KPhone
end

local function nextRequestId(ply, action)
    requestSeq = requestSeq + 1
    local sid = tostring(ply:SteamID64()):sub(-10)
    return string.format("kphone_%s_%s_%d_%d_%d", action, sid, os.time(), requestSeq, math.random(1000, 9999)):sub(1, 64)
end

local function errorMessage(result)
    local err = result.error
    local code = err.code
    if code == "insufficient_funds" or code == "insufficient_bank_funds" then return ERR_FUNDS end
    if code == "same_account" then return ERR_SELF end
    if code == "target_not_found" or code == "target_account_not_found" or code == "invalid_target" then
        return ERR_NOT_FOUND
    end
    if err.message then return err.message end
    return ERR_GENERIC
end

local function historyRows(K, ply, history)
    local players = Core.Service("players")
    local meSteam = K.SID(ply)
    local meName = ply:Nick()
    local myBank = "bank:" .. tostring(history.characterId)
    local rows = {}
    for _, entry in ipairs(history.entries) do
        local outgoing = (tonumber(entry.signedAmount) or 0) < 0
        local otherName = entry.reason or ""
        local otherSteam = ""
        local note = ""
        if entry.kind == "transfer" then
            local otherId = outgoing and entry.toId or entry.fromId
            if otherId ~= myBank and string.sub(otherId, 1, 5) == "bank:" then
                local character = players.GetCharacterById(string.sub(otherId, 6))
                if character then
                    otherName = character.name or otherName
                    otherSteam = tostring(character.steamid or "")
                end
            end
            note = entry.reason or ""
        end
        rows[#rows + 1] = {
            a = outgoing and meSteam or otherSteam,
            b = outgoing and otherSteam or meSteam,
            sum = tonumber(entry.amount) or 0,
            note = note,
            ts = tonumber(entry.ts) or 0,
            an = outgoing and meName or otherName,
            bn = outgoing and otherName or meName,
        }
    end
    return rows
end

local function sendBank(K, ply)
    local result = Economy.BankHistory(ply, BANK_HISTORY_LIMIT)
    if not result.ok then
        K.Send(ply, K.Op.BANK, { bal = 0, rp = true, bonus = false, rows = {} })
        return
    end
    K.Send(ply, K.Op.BANK, {
        bal = tonumber(result.data.bank) or 0,
        rp = true,
        bonus = false,
        rows = historyRows(K, ply, result.data),
    })
end

local function pay(K, from, sid, sum, note, quiet)
    if K.IsBotSID(sid) then return ERR_BOT end
    local me = K.SID(from)
    if sid == me then return ERR_SELF end
    local to = K.BySID(sid)
    if not to then return ERR_OFFLINE end
    local targetCharacterId = LifeRP.Players.GetActiveCharacter(to)
    if not targetCharacterId then return ERR_NOT_FOUND end
    local reason = (type(note) == "string" and note ~= "" and note) or TRANSFER_REASON
    local result = Economy.BankTransfer(from, {
        requestId = nextRequestId(from, "transfer"),
        toCharacterId = targetCharacterId,
        amount = sum,
        reason = reason,
    })
    if not result.ok then return errorMessage(result) end
    sendBank(K, from)
    if K.GetPhone(to) then
        sendBank(K, to)
        if not quiet then
            K.Send(to, K.Op.BANK, { got = sum, name = from:Nick(), note = note })
        end
    end
    return nil
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function taxiList(K)
    local rows = {}
    for _, order in pairs(taxiOrders) do
        local passenger = K.BySID(order.sid)
        local driver = order.driver and K.BySID(order.driver)
        if passenger then
            local pos = passenger:GetPos()
            local driverPos = driver and driver:GetPos()
            rows[#rows + 1] = {
                id = order.id,
                sid = order.sid,
                name = passenger:Nick(),
                note = order.note,
                price = order.price,
                driver = order.driver,
                dname = driver and driver:Nick(),
                x = math.floor(pos.x + 0.5),
                y = math.floor(pos.y + 0.5),
                dx = driverPos and math.floor(driverPos.x + 0.5),
                dy = driverPos and math.floor(driverPos.y + 0.5),
            }
        end
    end
    table.sort(rows, function(a, b) return a.id < b.id end)
    return rows
end

local function taxiPush(K, note, to)
    K.ToAll(K.Op.TAXI, { list = taxiList(K), note = note, to = to })
end

local function taxiByDriver(sid)
    for _, order in pairs(taxiOrders) do
        if order.driver == sid then return order end
    end
    return nil
end

local function handleBank(K, ply, t, me)
    if t.act == "send" then
        local peer = K.NetPeer(t, me)
        if not peer then return K.NetErr(ply, ERR_NOT_FOUND) end
        local sum = K.NetInt(t.sum, 0, 1e9)
        if not sum or sum < 1 then return K.NetErr(ply, ERR_AMOUNT) end
        local err = pay(K, ply, peer, sum, K.Clean(t.note, NOTE_MAX))
        if err then K.NetErr(ply, err) end
        return
    end
    sendBank(K, ply)
end

local function handleTaxi(K, ply, t, me)
    local act = t.act
    local mine = taxiOrders[me]
    if act == "order" then
        if mine then return K.NetErr(ply, "Вы уже вызвали такси") end
        if taxiByDriver(me) then return K.NetErr(ply, "Сначала завершите свою поездку") end
        local price = K.NetInt(t.price, 0, 1e6) or 0
        local balances = Economy.GetBalances(ply)
        if not balances.ok then return K.NetErr(ply, errorMessage(balances)) end
        if balances.data.bank < price then return K.NetErr(ply, ERR_FUNDS) end
        taxiNextId = taxiNextId + 1
        taxiOrders[me] = { id = taxiNextId, sid = me, price = price, note = K.Clean(t.note, NOTE_MAX) }
        taxiPush(K, "new", me)
        return
    end
    if act == "take" then
        if taxiByDriver(me) then return K.NetErr(ply, "Вы уже везёте пассажира") end
        if mine then return K.NetErr(ply, "Сначала отмените свой заказ") end
        for _, order in pairs(taxiOrders) do
            if order.id == t.id then
                if order.driver then return K.NetErr(ply, "Заказ уже взяли") end
                order.driver = me
                return taxiPush(K, "taken", order.sid)
            end
        end
        return K.NetErr(ply, "Заказ уже отменён")
    end
    if act == "cancel" then
        local driven = taxiByDriver(me)
        if mine then
            taxiOrders[me] = nil
            taxiPush(K, "cancel", mine.driver)
        elseif driven then
            driven.driver = nil
            taxiPush(K, "left", driven.sid)
        end
        return
    end
    if act == "done" and mine and mine.driver then
        if mine.price > 0 then
            local err = pay(K, ply, mine.driver, mine.price, REASON_TAXI)
            if err then return K.NetErr(ply, err) end
        end
        taxiOrders[me] = nil
        taxiPush(K, "done", mine.driver)
        return
    end
    K.Send(ply, K.Op.TAXI, { list = taxiList(K) })
end

local function startTaxiBridge(K)
    timer.Remove(TAXI_TIMER)
    timer.Create(TAXI_TIMER, TAXI_REFRESH, 0, function()
        local current = kphone()
        if not current then return end
        local list
        for _, order in pairs(taxiOrders) do
            if order.driver then
                list = list or taxiList(current)
                for _, sid in ipairs({ order.sid, order.driver }) do
                    local ply = current.BySID(sid)
                    if ply and current.GetPhone(ply) then
                        current.Send(ply, current.Op.TAXI, { list = list })
                    end
                end
            end
        end
    end)
    hook.Add("PlayerDisconnected", BRIDGE_ID .. "_taxi", function(ply)
        local current = kphone()
        if not current then return end
        local sid = current.SID(ply)
        local driven = taxiByDriver(sid)
        if not taxiOrders[sid] and not driven then return end
        taxiOrders[sid] = nil
        if driven then driven.driver = nil end
        timer.Simple(0, function()
            local now = kphone()
            if now then taxiPush(now, nil, nil) end
        end)
    end)
end

local function install()
    local K = kphone()
    if not K then return false, "KPhone is not loaded." end
    K.NetH[K.Op.BANK] = function(ply, t, me) handleBank(K, ply, t, me) end
    K.NetH[K.Op.TAXI] = function(ply, t, me) handleTaxi(K, ply, t, me) end
    K.Pay = function(from, sid, sum, note, quiet) return pay(K, from, sid, sum, note, quiet) end
    if not installed then
        installed = true
        startTaxiBridge(K)
    end
    return true, "LifeRP bank is now the KPhone bank."
end

local function tryInstall()
    if installed then return true end
    local ok, message = install()
    if ok then
        Core.Log("KPhoneEconomy", message)
    end
    return ok
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Extensions.Ready(function()
    if tryInstall() then return end
    local attempts = 0
    local timerId = BRIDGE_ID .. "_install"
    timer.Remove(timerId)
    timer.Create(timerId, 1, 60, function()
        attempts = attempts + 1
        if tryInstall() or attempts >= 60 then
            timer.Remove(timerId)
            if not installed then
                Core.Diagnostics.Report("KPhoneEconomy", "kphone_missing",
                    "KPhone addon did not load; the phone economy bridge is inactive.")
            end
        end
    end)
end)

Extensions.Command("kphoneeconomy", "Reapply the LifeRP bank bridge to Kometa Phones (admins).", function(ply)
    if not ply:IsAdmin() then
        Core.Notify(ply, "Only admins can use /kphoneeconomy.", "error")
        return
    end
    if installed then
        install()
        Core.Notify(ply, "KPhone bank bridge reapplied.", "info")
        return
    end
    local ok, message = install()
    if not ok then
        Core.Notify(ply, message, "error")
        return
    end
    Core.Notify(ply, message, "info")
end)
