-- =========================================================================================================
-- LifeRP / server/economy/contracts.lua
-- Verifiable contracts (escrow persisted in liferp_meta; automatic verification and settlement).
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

local Contracts = LifeRP.Core.Extend("economy").To("contracts")
local Shared = Contracts.Category().Shared

Contracts.Requires("economy.trade")

local CONTRACTS_META_KEY = "economy_contracts"
local CONTRACT_MAX_DURATION = 604800
local CONTRACT_CONDITIONS = { collect = true, sell = true, deliver = true }

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function contractRange()
    return math.max(32, tonumber(LifeRP.Config.Get("economy.contract_range")) or 200)
end

local function loadContracts()
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(CONTRACTS_META_KEY))
    local contracts = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(contracts) ~= "table" then contracts = {} end
    return contracts
end

local function saveContracts(contracts)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(CONTRACTS_META_KEY) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(contracts)) .. ")")
end

local function escrowAccount(contractId)
    return "escrow:" .. tostring(contractId)
end

local function contractState(contract)
    local condition = contract.condition or {}
    local def = Shared.itemById(condition.itemId)
    return {
        id = contract.id, status = contract.status, amount = contract.amount,
        progress = contract.progress or 0, createdAt = contract.createdAt, expiresAt = contract.expiresAt,
        acceptedAt = contract.acceptedAt, completedAt = contract.completedAt, closedAt = contract.closedAt,
        creator = contract.creator, executor = contract.executor, target = contract.target,
        condition = {
            type = condition.type, itemId = condition.itemId,
            itemName = def and def.name or condition.itemId, quantity = condition.quantity,
        },
        cancellationRule = "creator_before_accept",
        expiryRule = "executor_not_paid_refund_creator",
        range = contractRange(),
        settlement = contract.settlement,
    }
end

local function playerBySteam(steam)
    local trade = Core.Service("economy.trade")
    return trade and trade.PlayerBySteam(steam) or nil
end

local function pushContract(contract)
    local state = contractState(contract)
    for _, steam in ipairs({ contract.creator and contract.creator.steamid or "",
        contract.executor and contract.executor.steamid or "" }) do
        if steam ~= "" then
            local ply = playerBySteam(steam)
            if IsValid(ply) then Core.Push(ply, "economy.contract", state) end
        end
    end
end

local function refundContractEscrow(contract, reason, requestId)
    local creator = contract.creator
    local current = Shared.balanceOf(creator.characterId) or 0
    Shared.setBalance(creator.characterId, current + contract.amount)
    Shared.ledger(nil, escrowAccount(contract.id), creator.characterId, contract.amount, reason,
        requestId or ("contract_refund_" .. contract.id))
end

local function settleContract(contract, actor)
    local executor = contract.executor
    if not executor then return nil end
    local current = Shared.balanceOf(executor.characterId) or 0
    Shared.setBalance(executor.characterId, current + contract.amount)
    local requestId = "contract_pay_" .. contract.id
    Shared.ledger(nil, escrowAccount(contract.id), executor.characterId, contract.amount, "Contract payment", requestId)
    local ledgerId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))
    contract.status = Enums.ContractStatus.COMPLETED
    contract.completedAt = Shared.now()
    contract.closedAt = contract.completedAt
    contract.settlement = {
        amount = contract.amount, executorCharacterId = executor.characterId,
        creatorCharacterId = contract.creator.characterId, ledgerId = ledgerId,
        requestId = requestId, at = contract.completedAt,
    }
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.contractSettled", contract.id, {
            creator = contract.creator.characterId, executor = executor.characterId,
            amount = contract.amount, ledgerId = ledgerId, condition = contract.condition.type,
        })
    end
    return contract.settlement
end

local function processExpiredContracts()
    local snapshot = loadContracts()
    local timestamp = Shared.now()
    local expiredIds = {}
    for id, contract in pairs(snapshot) do
        if type(contract) == "table" and (contract.status == Enums.ContractStatus.OPEN or contract.status == Enums.ContractStatus.ACCEPTED)
            and (tonumber(contract.expiresAt) or 0) <= timestamp then
            expiredIds[#expiredIds + 1] = id
        end
    end
    if #expiredIds == 0 then return 0 end
    local processed = 0
    for _, id in ipairs(expiredIds) do
        local refreshed
        local ok, err = pcall(function()
            Shared.Storage.Transaction(function()
                local contracts = loadContracts()
                local contract = contracts[id]
                if type(contract) ~= "table" or (contract.status ~= Enums.ContractStatus.OPEN and contract.status ~= Enums.ContractStatus.ACCEPTED)
                    or (tonumber(contract.expiresAt) or 0) > timestamp then return end
                contract.status = Enums.ContractStatus.EXPIRED
                contract.closedAt = timestamp
                contract.expiredAt = timestamp
                contract.executorPaid = false
                refundContractEscrow(contract, "Contract expiry refund", "contract_refund_" .. id)
                contracts[id] = contract
                saveContracts(contracts)
                refreshed = contract
            end)
        end)
        if ok and refreshed then
            processed = processed + 1
            local creatorPly = playerBySteam(refreshed.creator.steamid)
            if IsValid(creatorPly) then
                Shared.sendState(creatorPly)
                Core.Push(creatorPly, "economy.contract", contractState(refreshed))
                Core.Notify(creatorPly, string.format("Contract expired. Reserved %s%d was refunded to %s.",
                    Shared.currency(), refreshed.amount, refreshed.creator.name), "warning")
            end
            if refreshed.executor then
                local executorPly = playerBySteam(refreshed.executor.steamid)
                if IsValid(executorPly) then
                    Core.Push(executorPly, "economy.contract", contractState(refreshed))
                    Core.Notify(executorPly, "A contract expired; the reserved payment was refunded and no payout was made.", "warning")
                end
            end
            if LifeRP.Admin and LifeRP.Admin.Audit then
                pcall(LifeRP.Admin.Audit, nil, "economy.contractExpired", id, {
                    creator = refreshed.creator.characterId, executor = refreshed.executor and refreshed.executor.characterId or nil,
                    amount = refreshed.amount, expiredAt = refreshed.expiresAt,
                })
            end
        elseif not ok then
            Core.Diagnostics.Report("Economy", "contract_expiry_failed", tostring(err))
        end
    end
    return processed
end

local function expireContractNow(id)
    local contracts = loadContracts()
    local contract = contracts[id]
    if type(contract) == "table" and (contract.status == Enums.ContractStatus.OPEN or contract.status == Enums.ContractStatus.ACCEPTED)
        and (tonumber(contract.expiresAt) or 0) <= Shared.now() then
        processExpiredContracts()
    end
    return loadContracts()[id]
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function contractList(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local steam = Shared.steamidOf(actor)
    local contracts = loadContracts()
    local list = {}
    for _, contract in pairs(contracts) do
        if type(contract) == "table" then
            local involved = contract.creator and contract.creator.steamid == steam
            involved = involved or (contract.executor and contract.executor.steamid == steam)
            involved = involved or (contract.target and contract.target.steamid == steam)
            if contract.status == Enums.ContractStatus.OPEN then involved = true end
            if involved then list[#list + 1] = contractState(contract) end
        end
    end
    table.sort(list, function(a, b)
        if a.status == b.status then return (tonumber(a.createdAt) or 0) > (tonumber(b.createdAt) or 0) end
        return (tonumber(a.createdAt) or 0) > (tonumber(b.createdAt) or 0)
    end)
    local players = Core.Service("Players")
    local characterId = players and players.GetCharacterId and players.GetCharacterId(actor) or nil
    return U.Ok({
        contracts = list,
        cash = characterId and (Shared.balanceOf(characterId) or 0) or 0,
        bank = characterId and (Shared.bankOf(characterId) or 0) or 0,
        rules = {
            cancellation = "Creator may cancel and receive a full refund only before a player accepts the contract.",
            expiry = "At the deadline the server refunds the reserve to the creator and never pays the executor.",
            settlement = "On verified completion the server pays the executor once automatically; no manual approval.",
        },
    })
end

local function contractCreate(actor, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(data) ~= "table" then return U.Err("invalid_request", "Invalid contract.") end
    if not U.ValidateRequestId(data.requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(data.requestId, "economy.contractCreate")
        if existing then return existing end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local creatorId = Shared.currentCharacter(actor)
        local creatorSteam = Shared.steamidOf(actor)
        local amount = U.ToInt(data.amount, 1, Shared.maxBalance())
        if not amount then Shared.throw("invalid_amount", "Reward must be a positive integer.") end
        local duration = U.ToInt(data.duration, 1, CONTRACT_MAX_DURATION)
        if not duration then Shared.throw("invalid_duration", "Duration must be between 1 and 604800 seconds.") end
        local condition = type(data.condition) == "table" and data.condition or data
        local conditionType = tostring(condition.type or "")
        if not CONTRACT_CONDITIONS[conditionType] then
            Shared.throw("invalid_condition", "Condition must be collect, sell or deliver.")
        end
        local def = Shared.itemById(condition.itemId)
        if not def or def.enabled == false then Shared.throw("item_not_found", "That item does not exist or is disabled.") end
        local quantity = U.ToInt(condition.quantity, 1, 10000)
        if not quantity then Shared.throw("invalid_quantity", "Quantity must be an integer from 1 to 10000.") end
        local target
        if data.targetSteam ~= nil and data.targetSteam ~= "" then
            local targetSteam = tostring(data.targetSteam)
            local row = Shared.Storage.Row("SELECT id, name, steamid FROM liferp_characters WHERE id = "
                .. Shared.Storage.Escape(tostring(data.targetCharacterId or "")) .. " AND steamid = " .. Shared.Storage.Escape(targetSteam))
            if not row or row.steamid ~= targetSteam then
                Shared.throw("invalid_target", "The designated recipient character does not exist.")
            end
            if row.id == creatorId then Shared.throw("invalid_target", "The creator cannot be the designated recipient.") end
            target = { steamid = row.steamid, characterId = row.id, name = row.name }
        end
        local creatorRow = Shared.Storage.Row("SELECT name, steamid FROM liferp_characters WHERE id = " .. Shared.Storage.Escape(creatorId))
        local creatorName = creatorRow and creatorRow.name or actor:Nick()
        local timestamp = Shared.now()
        local id = "contract_" .. util.SHA1(string.format("%s|%s|%s|%d|%d", creatorId, conditionType,
            condition.itemId, timestamp, math.random(1, 1000000000))):sub(1, 16)
        local contract
        Shared.Storage.Transaction(function()
            local cash = Shared.balanceOf(creatorId)
            if cash == nil then Shared.throw("account_not_found", "Your character has no account.") end
            if cash < amount then Shared.throw("insufficient_funds", "You do not have enough cash to reserve this reward.") end
            Shared.setBalance(creatorId, cash - amount)
            Shared.ledger(actor, creatorId, escrowAccount(id), amount, "Contract escrow", "contract_fund_" .. id)
            contract = {
                id = id, status = Enums.ContractStatus.OPEN, amount = amount, progress = 0,
                createdAt = timestamp, expiresAt = timestamp + duration,
                creator = { steamid = creatorSteam, characterId = creatorId, name = creatorName },
                target = target,
                condition = { type = conditionType, itemId = def.id, quantity = quantity },
            }
            local contracts = loadContracts()
            contracts[id] = contract
            saveContracts(contracts)
            Shared.storeRequest(data.requestId, "economy.contractCreate", actor, creatorId, contractState(contract))
        end)
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.contractCreate", id, {
                creator = creatorId, amount = amount, condition = conditionType,
                itemId = def.id, quantity = quantity, expiresAt = contract.expiresAt,
            })
        end
        Shared.notifyCharacter(creatorId)
        pushContract(contract)
        Core.Notify(actor, string.format("Contract created; %s%d reserved until %s.", Shared.currency(), amount,
            os.date("%H:%M:%S", contract.expiresAt)), "success")
        return U.Ok(contractState(contract))
    end)
end

local function contractAccept(actor, contractId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(contractId) ~= "string" or contractId == "" then return U.Err("contract_not_found", "Invalid contract.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.contractAccept")
        if existing then return existing end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local executorId = Shared.currentCharacter(actor)
        local executorSteam = Shared.steamidOf(actor)
        local acceptedContract
        Shared.Storage.Transaction(function()
            local contracts = loadContracts()
            local contract = contracts[contractId]
            if type(contract) ~= "table" then Shared.throw("contract_not_found", "That contract does not exist.") end
            if contract.status ~= Enums.ContractStatus.OPEN then
                if contract.status == Enums.ContractStatus.ACCEPTED then Shared.throw("contract_taken", "Another player already accepted this contract.") end
                Shared.throw("contract_closed", "That contract is no longer open.")
            end
            if (tonumber(contract.expiresAt) or 0) <= Shared.now() then Shared.throw("contract_expired", "That contract has expired.") end
            if contract.creator.characterId == executorId then
                Shared.throw("same_character", "You cannot accept your own contract with the same character.")
            end
            if contract.target then
                if contract.target.steamid ~= executorSteam or contract.target.characterId ~= executorId then
                    Shared.throw("not_designated", "This contract is reserved for another recipient.")
                end
            end
            local row = Shared.Storage.Row("SELECT name FROM liferp_characters WHERE id = " .. Shared.Storage.Escape(executorId))
            contract.executor = { steamid = executorSteam, characterId = executorId,
                name = row and row.name or actor:Nick() }
            contract.status = Enums.ContractStatus.ACCEPTED
            contract.acceptedAt = Shared.now()
            contracts[contractId] = contract
            saveContracts(contracts)
            Shared.storeRequest(requestId, "economy.contractAccept", actor, executorId, contractState(contract))
            acceptedContract = contract
        end)
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.contractAccept", contractId, {
                executor = acceptedContract.executor.characterId, creator = acceptedContract.creator.characterId,
            })
        end
        pushContract(acceptedContract)
        Core.Notify(actor, "Contract accepted. Complete the registered condition before the deadline.", "success")
        local creatorPly = playerBySteam(acceptedContract.creator.steamid)
        if IsValid(creatorPly) then
            Core.Notify(creatorPly, acceptedContract.executor.name .. " accepted your contract.", "info")
        end
        return U.Ok(contractState(acceptedContract))
    end)
end

local function contractCancel(actor, contractId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(contractId) ~= "string" or contractId == "" then return U.Err("contract_not_found", "Invalid contract.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.contractCancel")
        if existing then return existing end
        local steam = Shared.steamidOf(actor)
        local canceled
        Shared.Storage.Transaction(function()
            local contracts = loadContracts()
            local contract = contracts[contractId]
            if type(contract) ~= "table" then Shared.throw("contract_not_found", "That contract does not exist.") end
            if contract.creator.steamid ~= steam then
                Shared.throw("not_authorized", "Only the creator can cancel this contract.")
            end
            if contract.status == Enums.ContractStatus.ACCEPTED then
                Shared.throw("cannot_cancel", "Accepted contracts cannot be canceled; they expire at the deadline.")
            end
            if contract.status ~= Enums.ContractStatus.OPEN then Shared.throw("contract_closed", "That contract is no longer open.") end
            if (tonumber(contract.expiresAt) or 0) <= Shared.now() then Shared.throw("contract_expired", "That contract already expired.") end
            contract.status = Enums.ContractStatus.CANCELED
            contract.closedAt = Shared.now()
            refundContractEscrow(contract, "Contract cancel refund", "contract_refund_" .. contractId)
            contracts[contractId] = contract
            saveContracts(contracts)
            Shared.storeRequest(requestId, "economy.contractCancel", actor, contract.creator.characterId, contractState(contract))
            canceled = contract
        end)
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.contractCancel", contractId, {
                creator = canceled.creator.characterId, amount = canceled.amount,
            })
        end
        Shared.notifyCharacter(canceled.creator.characterId)
        pushContract(canceled)
        Core.Notify(actor, string.format("Contract canceled; %s%d refunded.", Shared.currency(), canceled.amount), "success")
        return U.Ok(contractState(canceled))
    end)
end

local function contractDeliver(actor, contractId, instanceId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(contractId) ~= "string" or contractId == "" then return U.Err("contract_not_found", "Invalid contract.") end
    if type(instanceId) ~= "string" or instanceId == "" then return U.Err("invalid_item", "Select an item to deliver.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.contractDeliver")
        if existing then return existing end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local executorId = Shared.currentCharacter(actor)
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.TradeItemSnapshot or not inventory.HoldItem or not inventory.DeliverHeldItem then
            Shared.throw("module_unavailable", "Inventory is unavailable.")
        end
        local creatorPly, resultReceipt, updatedContract
        Shared.Storage.Transaction(function()
            local contracts = loadContracts()
            local contract = contracts[contractId]
            if type(contract) ~= "table" then Shared.throw("contract_not_found", "That contract does not exist.") end
            if contract.status ~= Enums.ContractStatus.ACCEPTED then Shared.throw("contract_closed", "That contract is not active.") end
            if (tonumber(contract.expiresAt) or 0) <= Shared.now() then Shared.throw("contract_expired", "That contract has expired.") end
            if contract.condition.type ~= "deliver" then Shared.throw("invalid_condition", "This contract does not require a delivery.") end
            if not contract.executor or contract.executor.characterId ~= executorId then
                Shared.throw("not_executor", "You are not the executor of this contract.")
            end
            creatorPly = playerBySteam(contract.creator.steamid)
            if not IsValid(creatorPly) then Shared.throw("creator_offline", "The contract creator must be online to receive the delivery.") end
            local creatorChar = Core.Service("Players").GetCharacter(creatorPly)
            if not creatorChar or creatorChar.id ~= contract.creator.characterId then
                Shared.throw("creator_unavailable", "The contract creator is not with the expected character.")
            end
            if actor:GetPos():Distance(creatorPly:GetPos()) > contractRange() then
                Shared.throw("too_far", "Move closer to the contract creator to deliver.")
            end
            local snapshotOk, snapshot = pcall(inventory.TradeItemSnapshot, executorId, instanceId)
            if not snapshotOk then
                if U.IsThrown(snapshot) then Shared.throw(snapshot.code, snapshot.message) end
                Shared.throw("item_unavailable", "That item cannot be delivered.")
            end
            if snapshot.definitionId ~= contract.condition.itemId then
                Shared.throw("wrong_item", "That item does not match the contract condition.")
            end
            local remaining = contract.condition.quantity - (contract.progress or 0)
            if snapshot.quantity > remaining then
                Shared.throw("invalid_quantity", string.format("Deliver at most the remaining %d unit(s).", remaining))
            end
            local held = inventory.HoldItem(executorId, instanceId)
            inventory.DeliverHeldItem(contract.creator.characterId, held)
            contract.progress = (contract.progress or 0) + held.quantity
            local completed = contract.progress >= contract.condition.quantity
            local settlement
            if completed then
                settlement = settleContract(contract, actor)
            else
                contract.updatedAt = Shared.now()
            end
            contracts[contractId] = contract
            saveContracts(contracts)
            updatedContract = contract
            resultReceipt = {
                contractId = contractId, deliveredItemId = held.id, definitionId = held.definitionId,
                quantity = held.quantity, progress = contract.progress,
                required = contract.condition.quantity, completed = completed, settlement = settlement,
                at = Shared.now(),
            }
            Shared.storeRequest(requestId, "economy.contractDeliver", actor, executorId, resultReceipt)
        end)
        local inv = Core.Service("Inventory")
        if inv and inv.NotifyInventory then
            pcall(inv.NotifyInventory, updatedContract.executor.characterId)
            pcall(inv.NotifyInventory, updatedContract.creator.characterId)
        end
        local executorPly = playerBySteam(updatedContract.executor.steamid)
        for _, info in ipairs({ { ply = executorPly, charId = updatedContract.executor.characterId },
            { ply = creatorPly, charId = updatedContract.creator.characterId } }) do
            if IsValid(info.ply) then
                Shared.sendState(info.ply)
                Core.Push(info.ply, "economy.contract", contractState(updatedContract))
                Core.Push(info.ply, "economy.contractReceipt", resultReceipt)
            end
        end
        if resultReceipt.completed then
            if IsValid(executorPly) then
                Core.Notify(executorPly, string.format("Contract completed; %s%d paid to you.", Shared.currency(), updatedContract.amount), "success")
            end
            if IsValid(creatorPly) then
                Core.Notify(creatorPly, "Delivery received; the contract was settled automatically.", "success")
            end
        end
        return U.Ok({ contract = contractState(updatedContract), receipt = resultReceipt })
    end)
end

local function progressContractsForEvent(executorCharacterId, conditionType, itemId, quantity, sourceLabel)
    if type(executorCharacterId) ~= "string" or not CONTRACT_CONDITIONS[conditionType] or type(itemId) ~= "string" then
        return 0
    end
    quantity = math.max(1, math.floor(tonumber(quantity) or 1))
    local affected = {}
    local ok, err = pcall(function()
        Shared.Storage.Transaction(function()
            local contracts = loadContracts()
            local changed = false
            for id, contract in pairs(contracts) do
                if type(contract) == "table" and contract.status == Enums.ContractStatus.ACCEPTED
                    and contract.executor and contract.executor.characterId == executorCharacterId
                    and contract.condition.type == conditionType and contract.condition.itemId == itemId
                    and (tonumber(contract.expiresAt) or 0) > Shared.now() then
                    contract.progress = (contract.progress or 0) + quantity
                    if contract.progress >= contract.condition.quantity then
                        settleContract(contract, nil)
                    else
                        contract.updatedAt = Shared.now()
                    end
                    contracts[id] = contract
                    changed = true
                    affected[#affected + 1] = contract
                end
            end
            if changed then saveContracts(contracts) end
        end)
    end)
    if not ok then
        Core.Diagnostics.Report("Economy", "contract_progress_failed", tostring(err))
        return 0
    end
    for _, contract in ipairs(affected) do
        for _, steam in ipairs({ contract.creator.steamid,
            contract.executor and contract.executor.steamid or "" }) do
            if steam ~= "" then
                local ply = playerBySteam(steam)
                if IsValid(ply) then
                    Shared.sendState(ply)
                    Core.Push(ply, "economy.contract", contractState(contract))
                    if contract.status == Enums.ContractStatus.COMPLETED then
                        Core.Notify(ply, string.format("Contract completed via %s; %s%d paid to %s.",
                            sourceLabel or conditionType, Shared.currency(), contract.amount,
                            contract.executor and contract.executor.name or "executor"), "success")
                    end
                end
            end
        end
    end
    return #affected
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Contracts.Service.Progress = progressContractsForEvent

Contracts.Api("ContractList", contractList)
Contracts.Api("ContractCreate", contractCreate)
Contracts.Api("ContractAccept", contractAccept)
Contracts.Api("ContractCancel", contractCancel)
Contracts.Api("ContractDeliver", contractDeliver)

Contracts.Start(function()
    Contracts.Action("economy.contractList", function(ply)
        return contractList(ply)
    end, { rate = { max = 8, window = 10 } })

    Contracts.Action("economy.contractCreate", function(ply, data)
        return contractCreate(ply, data)
    end, { rate = { max = 3, window = 10 } })

    Contracts.Action("economy.contractAccept", function(ply, data)
        return contractAccept(ply, data and data.contractId, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Contracts.Action("economy.contractCancel", function(ply, data)
        return contractCancel(ply, data and data.contractId, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Contracts.Action("economy.contractDeliver", function(ply, data)
        return contractDeliver(ply, data and data.contractId, data and data.itemId, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Contracts.Timer(1, 0, function() processExpiredContracts() end)
    processExpiredContracts()

    Contracts.Command("contracts", "Open the contracts service terminal you are near.", function(ply)
        local terminals = Core.Service("economy.terminals")
        local terminal = terminals and terminals.FindNearest(ply, "contracts") or nil
        if not terminal then
            Core.Notify(ply, "Find and use a contracts service terminal first.", "warning")
            return
        end
        Core.OpenMenu(ply, "contracts", { terminalId = terminal.id, label = terminal.label, kind = "contracts" })
    end)
end)
