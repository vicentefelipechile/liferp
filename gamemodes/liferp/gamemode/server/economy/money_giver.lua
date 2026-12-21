-- =========================================================================================================
-- LifeRP / server/economy/money_giver.lua
-- Handheld money tool, dropped cash, named cheques and DarkRP-style chat commands.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local MoneyGiver = LifeRP.Core.Extend("economy").To("money_giver")
local Shared = MoneyGiver.Category().Shared

MoneyGiver.Requires("Players", "Dimensions")

local TOOL_CLASS = "liferp_money_giver"
local MONEY_CLASS = "liferp_money"
local CHEQUE_CLASS = "liferp_cheque"
local MONEY_MODEL = "models/props/cs_assault/money.mdl"
local MONEY_FALLBACK_MODEL = "models/props_lab/box01a.mdl"
local CHEQUE_MODEL = "models/props_c17/paper01.mdl"
local CHEQUE_FALLBACK_MODEL = "models/props_lab/clipboard.mdl"
local DROP_DISTANCE = 40
local DROP_HEIGHT = 12
local USE_RANGE = 120
local GIVE_RANGE_FALLBACK = 160
local MAX_WORLD_DROPS = 64
local SAVE_INTERVAL = 20
local LOADOUT_TICK = 2
local WORLD_ACCOUNT_PREFIX = "world:"

local collecting = {}
local restoring = false

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function worldKey(map)
    return "money_world:" .. tostring(map)
end

local function loadWorld(map)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(worldKey(map)))
    local data = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(data) ~= "table" then data = {} end
    if type(data.money) ~= "table" then data.money = {} end
    if type(data.cheques) ~= "table" then data.cheques = {} end
    return data
end

local function saveWorld(map, data)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(worldKey(map)) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(data)) .. ")")
end

local function giveRange()
    return math.max(32, tonumber(LifeRP.Config.Get("economy.direct_pay_range")) or GIVE_RANGE_FALLBACK)
end

local function validModel(preferred, fallback)
    if util.IsValidModel(preferred) then return preferred end
    return fallback
end

local function dropPosition(ply)
    return ply:GetPos() + ply:GetAimVector() * DROP_DISTANCE + Vector(0, 0, DROP_HEIGHT)
end

local function sameDimension(a, b)
    local dimensions = Core.Service("Dimensions")
    if dimensions and dimensions.SameDimension then
        return dimensions.SameDimension(a, b) == true
    end
    return true
end

local function characterOf(ply)
    local players = Core.Service("Players")
    return players and players.GetCharacter(ply) or nil
end

local function playerByCharacterId(characterId)
    local players = Core.Service("Players")
    return players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(characterId) or nil
end

local function findPlayer(actor, query)
    query = string.lower(U.Trim(query or ""))
    if query == "" then return nil, "Write a player name." end
    local exact, partial = {}, {}
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply ~= actor then
            local nick = string.lower(ply:Nick())
            local character = string.lower(ply:GetNWString("LifeRP.Character", ""))
            if nick == query or character == query then
                exact[#exact + 1] = ply
            elseif nick:find(query, 1, true) or character:find(query, 1, true) then
                partial[#partial + 1] = ply
            end
        end
    end
    if #exact == 1 then return exact[1] end
    if #exact > 1 then return nil, "That name is ambiguous." end
    if #partial == 1 then return partial[1] end
    if #partial > 1 then return nil, "That name is ambiguous." end
    return nil, "Player not found."
end

local function parseAmountAndName(args)
    args = args or {}
    if #args < 2 then return nil, nil, "Write a player name and an amount." end
    local amount = U.ToInt(args[#args], 1, Shared.maxBalance())
    if not amount then return nil, nil, "Invalid amount." end
    local name = U.Trim(table.concat(args, " ", 1, #args - 1))
    if name == "" then return nil, nil, "Write a player name and an amount." end
    return amount, name, nil
end

local function ensureActorReady(actor)
    if not IsValid(actor) then Shared.throw("invalid_actor", "Invalid player.") end
    if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
    Shared.ensureTradingAllowed(actor)
    return Shared.currentCharacter(actor)
end

local function countWorldDrops(data)
    local total = 0
    for _ in pairs(data.money) do total = total + 1 end
    for _ in pairs(data.cheques) do total = total + 1 end
    return total
end

local function findMoneyEntity(dropId)
    for _, ent in ipairs(ents.FindByClass(MONEY_CLASS)) do
        if IsValid(ent) and ent.LifeRPMoneyId == dropId then return ent end
    end
    return nil
end

local function findChequeEntity(chequeId)
    for _, ent in ipairs(ents.FindByClass(CHEQUE_CLASS)) do
        if IsValid(ent) and ent.LifeRPChequeId == chequeId then return ent end
    end
    return nil
end

local function persistEntity(record, ent)
    if not record or not IsValid(ent) then return record end
    local pos = ent:GetPos()
    record.x, record.y, record.z = pos.x, pos.y, pos.z
    return record
end

local function spawnMoneyEntity(drop)
    local existing = findMoneyEntity(drop.id)
    if IsValid(existing) then return existing end
    local ent = ents.Create(MONEY_CLASS)
    if not IsValid(ent) then
        Core.Diagnostics.Report("Economy", "money_create_failed", MONEY_CLASS .. " is not registered")
        return nil
    end
    ent:SetPos(Vector(tonumber(drop.x) or 0, tonumber(drop.y) or 0, tonumber(drop.z) or 0))
    ent:Spawn()
    ent:Activate()
    ent.LifeRPMoneyId = drop.id
    ent:SetAmount(tonumber(drop.amount) or 0)
    ent:SetModel(validModel(MONEY_MODEL, MONEY_FALLBACK_MODEL))
    return ent
end

local function spawnChequeEntity(cheque)
    local existing = findChequeEntity(cheque.id)
    if IsValid(existing) then return existing end
    local ent = ents.Create(CHEQUE_CLASS)
    if not IsValid(ent) then
        Core.Diagnostics.Report("Economy", "cheque_create_failed", CHEQUE_CLASS .. " is not registered")
        return nil
    end
    ent:SetPos(Vector(tonumber(cheque.x) or 0, tonumber(cheque.y) or 0, tonumber(cheque.z) or 0))
    ent:Spawn()
    ent:Activate()
    ent.LifeRPChequeId = cheque.id
    ent:SetAmount(tonumber(cheque.amount) or 0)
    ent:SetRecipientName(cheque.recipientName or "Unknown")
    ent:SetWriterName(cheque.writerName or "Unknown")
    ent:SetModel(validModel(CHEQUE_MODEL, CHEQUE_FALLBACK_MODEL))
    return ent
end

local function saveLivePositions()
    local map = game.GetMap()
    local data = loadWorld(map)
    local dirty = false
    for id, drop in pairs(data.money) do
        local ent = findMoneyEntity(id)
        if IsValid(ent) and type(drop) == "table" then
            persistEntity(drop, ent)
            dirty = true
        end
    end
    for id, cheque in pairs(data.cheques) do
        local ent = findChequeEntity(id)
        if IsValid(ent) and type(cheque) == "table" then
            persistEntity(cheque, ent)
            dirty = true
        end
    end
    if dirty then saveWorld(map, data) end
end

local function refreshWorldEntities()
    restoring = true
    for _, ent in ipairs(ents.FindByClass(MONEY_CLASS)) do
        if IsValid(ent) then
            ent.LifeRPCollected = true
            ent:Remove()
        end
    end
    for _, ent in ipairs(ents.FindByClass(CHEQUE_CLASS)) do
        if IsValid(ent) then
            ent.LifeRPCollected = true
            ent:Remove()
        end
    end
    local data = loadWorld(game.GetMap())
    for _, drop in pairs(data.money) do
        if type(drop) == "table" and type(drop.id) == "string" then spawnMoneyEntity(drop) end
    end
    for _, cheque in pairs(data.cheques) do
        if type(cheque) == "table" and type(cheque.id) == "string" then spawnChequeEntity(cheque) end
    end
    restoring = false
end

local function shouldHaveTool(ply)
    if not IsValid(ply) or not ply:Alive() then return false end
    local character = characterOf(ply)
    if not character or character.arrested then return false end
    return true
end

local function ensureTool(ply)
    if not shouldHaveTool(ply) then
        if IsValid(ply) and ply:HasWeapon(TOOL_CLASS) then ply:StripWeapon(TOOL_CLASS) end
        return
    end
    if not ply:HasWeapon(TOOL_CLASS) then ply:Give(TOOL_CLASS) end
end

local function ensureAllTools()
    for _, ply in ipairs(player.GetAll()) do
        ensureTool(ply)
    end
end

local function aimedPlayer(actor)
    local trace = actor:GetEyeTrace()
    local target = trace and trace.Entity or nil
    if not IsValid(target) or not target:IsPlayer() or target == actor then
        Shared.throw("no_target", "Look at the player you want to pay.")
    end
    if not target:Alive() then Shared.throw("target_dead", "The target is not alive.") end
    if not sameDimension(actor, target) then Shared.throw("too_far", "The target is too far away.") end
    if actor:GetPos():Distance(target:GetPos()) > giveRange() then
        Shared.throw("too_far", "Move closer to the target player.")
    end
    local character = characterOf(target)
    if not character then Shared.throw("target_no_character", "The target has no active character.") end
    return target, character
end

local function transferCash(actor, sourceId, targetId, amount, reason, requestId, kind)
    local existing = Shared.requestResult(requestId, kind)
    if existing then return existing end
    local newBalance
    Shared.Storage.Transaction(function()
        local source = Shared.balanceOf(sourceId)
        if source == nil then Shared.throw("account_not_found", "Your character has no account.") end
        if source < amount then Shared.throw("insufficient_funds", "You do not have enough money.") end
        local target = Shared.balanceOf(targetId)
        if target == nil then Shared.throw("target_account_not_found", "The target character has no account.") end
        if target + amount > Shared.maxBalance() then
            Shared.throw("balance_limit", "The target account would exceed the maximum.")
        end
        Shared.setBalance(sourceId, source - amount)
        Shared.setBalance(targetId, target + amount)
        Shared.ledger(actor, sourceId, targetId, amount, reason, requestId)
        newBalance = source - amount
        Shared.storeRequest(requestId, kind, actor, sourceId, {
            from = sourceId,
            to = targetId,
            amount = amount,
            balance = newBalance,
        })
    end)
    Shared.notifyCharacter(sourceId)
    Shared.notifyCharacter(targetId)
    return U.Ok({ from = sourceId, to = targetId, amount = amount, balance = newBalance })
end

local function debitToWorld(actor, characterId, amount, worldAccount, reason, requestId, kind, extra, persistFn)
    local existing = Shared.requestResult(requestId, kind)
    if existing then return existing end
    local newBalance
    Shared.Storage.Transaction(function()
        local source = Shared.balanceOf(characterId)
        if source == nil then Shared.throw("account_not_found", "Your character has no account.") end
        if source < amount then Shared.throw("insufficient_funds", "You do not have enough money.") end
        Shared.setBalance(characterId, source - amount)
        Shared.ledger(actor, characterId, worldAccount, amount, reason, requestId)
        newBalance = source - amount
        local result = extra or {}
        result.amount = amount
        result.balance = newBalance
        Shared.storeRequest(requestId, kind, actor, characterId, result)
        -- Keep the wallet debit and the world record in one commit so a crash cannot lose the cash.
        if persistFn then persistFn() end
    end)
    Shared.notifyCharacter(characterId)
    return U.Ok({ amount = amount, balance = newBalance })
end

local function creditFromWorld(actor, characterId, amount, worldAccount, reason, requestId, kind, persistFn)
    local existing = Shared.requestResult(requestId, kind)
    if existing then return existing end
    local newBalance
    Shared.Storage.Transaction(function()
        local target = Shared.balanceOf(characterId)
        if target == nil then Shared.throw("account_not_found", "Your character has no account.") end
        if target + amount > Shared.maxBalance() then
            Shared.throw("balance_limit", "The resulting balance is too high.")
        end
        Shared.setBalance(characterId, target + amount)
        Shared.ledger(actor, worldAccount, characterId, amount, reason, requestId)
        newBalance = target + amount
        Shared.storeRequest(requestId, kind, actor, characterId, {
            amount = amount,
            balance = newBalance,
        })
        if persistFn then persistFn() end
    end)
    Shared.notifyCharacter(characterId)
    return U.Ok({ amount = amount, balance = newBalance })
end

local function refundWorld(characterId, amount, worldAccount, reason, requestId, persistFn)
    if not characterId or not Shared.characterExists(characterId) then return false end
    local existing = Shared.requestResult(requestId, "economy.moneyRefund")
    if existing then return existing.ok == true end
    local ok, err = pcall(function()
        Shared.Storage.Transaction(function()
            Shared.addBalance(characterId, amount)
            Shared.ledger(nil, worldAccount, characterId, amount, reason, requestId)
            Shared.storeRequest(requestId, "economy.moneyRefund", nil, characterId, { amount = amount })
            if persistFn then persistFn() end
        end)
    end)
    if not ok then
        Core.Diagnostics.Report("Economy", "money_refund_failed", tostring(err))
        return false
    end
    Shared.notifyCharacter(characterId)
    return true
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function giveMoney(actor, amount, requestId)
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local sourceId = ensureActorReady(actor)
        amount = U.ToInt(amount, 1, Shared.maxBalance())
        if not amount then Shared.throw("invalid_amount", "Invalid amount.") end
        local target, targetChar = aimedPlayer(actor)
        local result = transferCash(actor, sourceId, targetChar.id, amount,
            "Gave cash to " .. tostring(targetChar.name), requestId, "economy.moneyGive")
        if result.ok and not (result.data and result.data.duplicate) then
            Core.Notify(actor, string.format("You gave %s%d to %s.", Shared.currency(), amount, targetChar.name), "success")
            Core.Notify(target, string.format("You received %s%d.", Shared.currency(), amount), "success")
        end
        return result
    end)
end

local function dropMoney(actor, amount, requestId)
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.dropMoney")
        if existing then
            local dropId = existing.data and existing.data.dropId
            if existing.ok and type(dropId) == "string" then
                local drop = loadWorld(game.GetMap()).money[dropId]
                if type(drop) == "table" then spawnMoneyEntity(drop) end
            end
            return existing
        end
        local characterId = ensureActorReady(actor)
        amount = U.ToInt(amount, 1, Shared.maxBalance())
        if not amount then Shared.throw("invalid_amount", "Invalid amount.") end
        local map = game.GetMap()
        local data = loadWorld(map)
        if countWorldDrops(data) >= MAX_WORLD_DROPS then
            Shared.throw("world_full", "There is too much cash and too many cheques on the ground.")
        end
        local dropId = Shared.Storage.GenerateId("money")
        local worldAccount = WORLD_ACCOUNT_PREFIX .. "money:" .. dropId
        local position = dropPosition(actor)
        data.money[dropId] = {
            id = dropId,
            amount = amount,
            ownerCharacterId = characterId,
            x = position.x, y = position.y, z = position.z,
        }
        debitToWorld(actor, characterId, amount, worldAccount, "Dropped cash", requestId, "economy.dropMoney", {
            dropId = dropId,
        }, function()
            saveWorld(map, data)
        end)
        local ent = spawnMoneyEntity(data.money[dropId])
        if not IsValid(ent) then
            Core.Diagnostics.Report("Economy", "money_spawn_failed", dropId)
            spawnMoneyEntity(data.money[dropId])
        end
        Core.Notify(actor, string.format("You dropped %s%d.", Shared.currency(), amount), "success")
        return U.Ok({ dropId = dropId, amount = amount })
    end)
end

local function writeCheque(actor, targetPly, amount, requestId)
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.writeCheque")
        if existing then
            local chequeId = existing.data and existing.data.chequeId
            if existing.ok and type(chequeId) == "string" then
                local cheque = loadWorld(game.GetMap()).cheques[chequeId]
                if type(cheque) == "table" then spawnChequeEntity(cheque) end
            end
            return existing
        end
        local writerId = ensureActorReady(actor)
        amount = U.ToInt(amount, 1, Shared.maxBalance())
        if not amount then Shared.throw("invalid_amount", "Invalid amount.") end
        if not IsValid(targetPly) or not targetPly:IsPlayer() then
            Shared.throw("target_not_found", "Player not found.")
        end
        if targetPly == actor then Shared.throw("same_account", "You cannot write a cheque to yourself.") end
        local recipient = characterOf(targetPly)
        if not recipient then Shared.throw("target_no_character", "The target has no active character.") end
        local writer = characterOf(actor)
        local map = game.GetMap()
        local data = loadWorld(map)
        if countWorldDrops(data) >= MAX_WORLD_DROPS then
            Shared.throw("world_full", "There is too much cash and too many cheques on the ground.")
        end
        local chequeId = Shared.Storage.GenerateId("cheque")
        local worldAccount = WORLD_ACCOUNT_PREFIX .. "cheque:" .. chequeId
        local position = dropPosition(actor)
        data.cheques[chequeId] = {
            id = chequeId,
            amount = amount,
            writerCharacterId = writerId,
            writerName = writer and writer.name or actor:Nick(),
            recipientCharacterId = recipient.id,
            recipientName = recipient.name,
            x = position.x, y = position.y, z = position.z,
        }
        debitToWorld(actor, writerId, amount, worldAccount, "Wrote cheque for " .. tostring(recipient.name),
            requestId, "economy.writeCheque", { chequeId = chequeId, to = recipient.id }, function()
                saveWorld(map, data)
            end)
        local ent = spawnChequeEntity(data.cheques[chequeId])
        if not IsValid(ent) then
            Core.Diagnostics.Report("Economy", "cheque_spawn_failed", chequeId)
            spawnChequeEntity(data.cheques[chequeId])
        end
        Core.Notify(actor, string.format("You wrote a cheque for %s%d to %s.",
            Shared.currency(), amount, recipient.name), "success")
        Core.Notify(targetPly, string.format("%s wrote you a cheque for %s%d.",
            writer and writer.name or actor:Nick(), Shared.currency(), amount), "info")
        return U.Ok({ chequeId = chequeId, amount = amount, to = recipient.id })
    end)
end

local function pickupMoney(actor, ent)
    if not IsValid(ent) or not ent.LifeRPMoneyId then return U.Err("not_found", "That money is gone.") end
    return U.Try(function()
        local characterId = ensureActorReady(actor)
        if actor:GetPos():Distance(ent:GetPos()) > USE_RANGE then
            Shared.throw("too_far", "Move closer to the money.")
        end
        if not sameDimension(actor, ent) then Shared.throw("too_far", "Move closer to the money.") end
        local dropId = ent.LifeRPMoneyId
        if collecting[dropId] then Shared.throw("busy", "Someone else is picking that up.") end
        collecting[dropId] = true
        local map = game.GetMap()
        local data = loadWorld(map)
        local drop = data.money[dropId]
        if type(drop) ~= "table" then
            collecting[dropId] = nil
            Shared.throw("not_found", "That money is gone.")
        end
        local amount = U.ToInt(drop.amount, 1, Shared.maxBalance())
        if not amount then
            collecting[dropId] = nil
            Shared.throw("invalid_amount", "That money is invalid.")
        end
        local requestId = "pickup_" .. dropId
        local ok, result = pcall(creditFromWorld, actor, characterId, amount,
            WORLD_ACCOUNT_PREFIX .. "money:" .. dropId, "Picked up cash", requestId, "economy.pickupMoney",
            function()
                data.money[dropId] = nil
                saveWorld(map, data)
            end)
        if not ok then
            collecting[dropId] = nil
            if U.IsThrown(result) then Shared.throw(result.code, result.message) end
            Shared.throw("pickup_failed", tostring(result))
        end
        if not result.ok then
            collecting[dropId] = nil
            return result
        end
        if data.money[dropId] then
            data.money[dropId] = nil
            saveWorld(map, data)
        end
        ent.LifeRPCollected = true
        if IsValid(ent) then ent:Remove() end
        collecting[dropId] = nil
        Core.Notify(actor, string.format("You picked up %s%d.", Shared.currency(), amount), "success")
        return result
    end)
end

local function cashCheque(actor, ent)
    if not IsValid(ent) or not ent.LifeRPChequeId then return U.Err("not_found", "That cheque is gone.") end
    return U.Try(function()
        local characterId = ensureActorReady(actor)
        if actor:GetPos():Distance(ent:GetPos()) > USE_RANGE then
            Shared.throw("too_far", "Move closer to the cheque.")
        end
        if not sameDimension(actor, ent) then Shared.throw("too_far", "Move closer to the cheque.") end
        local chequeId = ent.LifeRPChequeId
        if collecting[chequeId] then Shared.throw("busy", "Someone else is cashing that cheque.") end
        collecting[chequeId] = true
        local map = game.GetMap()
        local data = loadWorld(map)
        local cheque = data.cheques[chequeId]
        if type(cheque) ~= "table" then
            collecting[chequeId] = nil
            Shared.throw("not_found", "That cheque is gone.")
        end
        if cheque.recipientCharacterId ~= characterId then
            collecting[chequeId] = nil
            Shared.throw("not_authorized", "Only the player named on this cheque can cash it.")
        end
        local amount = U.ToInt(cheque.amount, 1, Shared.maxBalance())
        if not amount then
            collecting[chequeId] = nil
            Shared.throw("invalid_amount", "That cheque is invalid.")
        end
        local requestId = "cash_" .. chequeId
        local ok, result = pcall(creditFromWorld, actor, characterId, amount,
            WORLD_ACCOUNT_PREFIX .. "cheque:" .. chequeId, "Cashed cheque", requestId, "economy.cashCheque",
            function()
                data.cheques[chequeId] = nil
                saveWorld(map, data)
            end)
        if not ok then
            collecting[chequeId] = nil
            if U.IsThrown(result) then Shared.throw(result.code, result.message) end
            Shared.throw("cash_failed", tostring(result))
        end
        if not result.ok then
            collecting[chequeId] = nil
            return result
        end
        if data.cheques[chequeId] then
            data.cheques[chequeId] = nil
            saveWorld(map, data)
        end
        ent.LifeRPCollected = true
        if IsValid(ent) then ent:Remove() end
        collecting[chequeId] = nil
        Core.Notify(actor, string.format("You cashed a cheque for %s%d.", Shared.currency(), amount), "success")
        local writerPly = playerByCharacterId(cheque.writerCharacterId)
        if IsValid(writerPly) then
            Core.Notify(writerPly, string.format("%s cashed your cheque for %s%d.",
                characterOf(actor) and characterOf(actor).name or actor:Nick(), Shared.currency(), amount), "info")
        end
        return result
    end)
end

local function onMoneyRemoved(ent)
    if restoring or not IsValid(ent) or ent.LifeRPCollected or not ent.LifeRPMoneyId then return end
    local dropId = ent.LifeRPMoneyId
    if collecting[dropId] then return end
    local map = game.GetMap()
    local data = loadWorld(map)
    local drop = data.money[dropId]
    if type(drop) ~= "table" then return end
    local amount = U.ToInt(drop.amount, 1, Shared.maxBalance()) or 0
    if amount > 0 then
        local refunded = refundWorld(drop.ownerCharacterId, amount, WORLD_ACCOUNT_PREFIX .. "money:" .. dropId,
            "Cash drop returned", "refund_" .. dropId, function()
                data.money[dropId] = nil
                saveWorld(map, data)
            end)
        if not refunded then
            spawnMoneyEntity(drop)
            return
        end
        return
    end
    data.money[dropId] = nil
    saveWorld(map, data)
end

local function onChequeRemoved(ent)
    if restoring or not IsValid(ent) or ent.LifeRPCollected or not ent.LifeRPChequeId then return end
    local chequeId = ent.LifeRPChequeId
    if collecting[chequeId] then return end
    local map = game.GetMap()
    local data = loadWorld(map)
    local cheque = data.cheques[chequeId]
    if type(cheque) ~= "table" then return end
    local amount = U.ToInt(cheque.amount, 1, Shared.maxBalance()) or 0
    if amount > 0 then
        local refunded = refundWorld(cheque.writerCharacterId, amount, WORLD_ACCOUNT_PREFIX .. "cheque:" .. chequeId,
            "Cheque returned", "refund_" .. chequeId, function()
                data.cheques[chequeId] = nil
                saveWorld(map, data)
            end)
        if not refunded then
            spawnChequeEntity(cheque)
            return
        end
        return
    end
    data.cheques[chequeId] = nil
    saveWorld(map, data)
end

local function isUtilityWeapon(weapon)
    if not IsValid(weapon) then return false end
    if weapon.LifeRPUtility then return true end
    local class = weapon:GetClass()
    return class == TOOL_CLASS
end

local function hasPolicePower(actor)
    if not IsValid(actor) then return false end
    local players = Core.Service("Players")
    return players and players.HasCapability and players.HasCapability(actor, "police.arrest") or false
end

local function searchPlayer(actor, targetPly)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        if not hasPolicePower(actor) then Shared.throw("not_authorized", "You are not on police duty.") end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        if not IsValid(targetPly) or not targetPly:IsPlayer() then
            Shared.throw("target_not_found", "Player not found.")
        end
        if targetPly == actor then Shared.throw("invalid_target", "You cannot search yourself.") end
        local range = LifeRP.Config.Get("police.arrest_range") or 120
        if actor:GetPos():Distance(targetPly:GetPos()) > range then
            Shared.throw("too_far", "The target is too far away.")
        end
        if not sameDimension(actor, targetPly) then Shared.throw("too_far", "The target is too far away.") end
        local weaponsFound = {}
        for _, weapon in ipairs(targetPly:GetWeapons()) do
            if IsValid(weapon) and not isUtilityWeapon(weapon) then
                local class = weapon:GetClass()
                if class ~= "liferp_pocket" and class ~= "gmod_tool" and class ~= "weapon_physgun"
                    and class ~= "weapon_physcannon" then
                    weaponsFound[#weaponsFound + 1] = weapon:GetPrintName() ~= "" and weapon:GetPrintName() or class
                end
            end
        end
        table.sort(weaponsFound)
        if #weaponsFound == 0 then
            Core.Notify(actor, targetPly:Nick() .. " is not carrying any weapons.", "info")
        else
            Core.Notify(actor, targetPly:Nick() .. " is carrying: " .. table.concat(weaponsFound, ", "), "info")
        end
        Core.Notify(targetPly, actor:Nick() .. " searched you.", "warning")
        return U.Ok({ weapons = weaponsFound })
    end)
end

local function commandDropMoney(ply, args)
    local amount = U.ToInt(args and args[1], 1, Shared.maxBalance())
    if not amount then
        Core.Notify(ply, "Write /dropmoney <amount>.", "error")
        return
    end
    local result = dropMoney(ply, amount, Shared.Storage.GenerateId("dropmoney"))
    if not result.ok then Core.Notify(ply, result.error.message, "error") end
end

local function commandCheque(ply, args)
    local amount, name, parseError = parseAmountAndName(args)
    if not amount then
        Core.Notify(ply, parseError or "Write /cheque <player> <amount>.", "error")
        return
    end
    local target, findError = findPlayer(ply, name)
    if not target then
        Core.Notify(ply, findError or "Player not found.", "error")
        return
    end
    local result = writeCheque(ply, target, amount, Shared.Storage.GenerateId("cheque"))
    if not result.ok then Core.Notify(ply, result.error.message, "error") end
end

MoneyGiver.Service.GiveMoney = giveMoney
MoneyGiver.Service.DropMoney = dropMoney
MoneyGiver.Service.WriteCheque = writeCheque
MoneyGiver.Service.PickupMoney = pickupMoney
MoneyGiver.Service.CashCheque = cashCheque
MoneyGiver.Service.OnMoneyRemoved = onMoneyRemoved
MoneyGiver.Service.OnChequeRemoved = onChequeRemoved
MoneyGiver.Service.EnsureTool = ensureTool
MoneyGiver.Service.IsUtilityWeapon = isUtilityWeapon
MoneyGiver.Service.SearchPlayer = searchPlayer

-- =========================================================================================================
-- Registration
-- =========================================================================================================

MoneyGiver.Api("GiveMoney", giveMoney)
MoneyGiver.Api("DropMoney", dropMoney)
MoneyGiver.Api("WriteCheque", writeCheque)

MoneyGiver.Start(function()
    MoneyGiver.Action("economy.moneyGive", function(ply, data)
        return giveMoney(ply, data and data.amount, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    MoneyGiver.Action("economy.moneyDrop", function(ply, data)
        return dropMoney(ply, data and data.amount, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    MoneyGiver.Action("economy.chequeDrop", function(ply, data)
        local target
        if data and type(data.targetSteam) == "string" then
            for _, other in ipairs(player.GetAll()) do
                if IsValid(other) and other:SteamID64() == data.targetSteam then
                    target = other
                    break
                end
            end
        end
        return writeCheque(ply, target, data and data.amount, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    MoneyGiver.Command("dropmoney", "Drop cash on the ground.", function(ply, args)
        commandDropMoney(ply, args)
    end)

    MoneyGiver.Command("cheque", "Write a cheque for another player.", function(ply, args)
        commandCheque(ply, args)
    end)

    MoneyGiver.Command("check", "Write a cheque for another player.", function(ply, args)
        commandCheque(ply, args)
    end)

    MoneyGiver.Command("search", "Search a nearby player's weapons (police only).", function(ply, args)
        local query = table.concat(args or {}, " ")
        local target, message = findPlayer(ply, query)
        if not target then
            Core.Notify(ply, message or "Player not found.", "error")
            return
        end
        local result = searchPlayer(ply, target)
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    MoneyGiver.Hook("PlayerSpawn", function(ply)
        MoneyGiver.TimerSimple(0.3, function()
            if IsValid(ply) then ensureTool(ply) end
        end)
    end)

    MoneyGiver.Hook("PlayerCanPickupWeapon", function(_, weapon)
        if IsValid(weapon) and weapon:GetClass() == TOOL_CLASS then return false end
    end)

    MoneyGiver.Hook("canDropWeapon", function(_, weapon)
        if IsValid(weapon) and weapon:GetClass() == TOOL_CLASS then return false end
    end)

    MoneyGiver.Hook("PhysgunDrop", function(_, ent)
        if not IsValid(ent) then return end
        if ent.LifeRPMoneyId or ent.LifeRPChequeId then saveLivePositions() end
    end)

    MoneyGiver.Hook("InitPostEntity", function()
        MoneyGiver.TimerSimple(1, refreshWorldEntities)
        MoneyGiver.TimerSimple(1.2, ensureAllTools)
    end)

    MoneyGiver.Hook("PostCleanupMap", function()
        MoneyGiver.TimerSimple(1, refreshWorldEntities)
        MoneyGiver.TimerSimple(1.2, ensureAllTools)
    end)

    MoneyGiver.Timer(SAVE_INTERVAL, 0, saveLivePositions)
    MoneyGiver.Timer(LOADOUT_TICK, 0, ensureAllTools)
    MoneyGiver.TimerSimple(1, refreshWorldEntities)
    MoneyGiver.TimerSimple(1.2, ensureAllTools)
end)

MoneyGiver.Stop(function()
    saveLivePositions()
    restoring = true
    for _, ent in ipairs(ents.FindByClass(MONEY_CLASS)) do
        if IsValid(ent) then
            ent.LifeRPCollected = true
            ent:Remove()
        end
    end
    for _, ent in ipairs(ents.FindByClass(CHEQUE_CLASS)) do
        if IsValid(ent) then
            ent.LifeRPCollected = true
            ent:Remove()
        end
    end
    restoring = false
end)
