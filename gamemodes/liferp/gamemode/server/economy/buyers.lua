-- =========================================================================================================
-- LifeRP / server/economy/buyers.lua
-- Buyer points and first-income measurement (persisted in liferp_meta).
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

local Buyers = LifeRP.Core.Extend("economy").To("buyers")
local Shared = Buyers.Category().Shared

Buyers.Requires("economy.contracts", "economy.restricted")

local FIRST_INCOME_KEY = "economy_first_income"
local BUYER_RANGE = 160

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buyerKey(map)
    return "buyers:" .. tostring(map)
end

local function loadBuyers(map)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(buyerKey(map)))
    local buyers = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(buyers) ~= "table" then buyers = {} end
    return buyers
end

local function saveBuyers(map, buyers)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(buyerKey(map)) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(buyers)) .. ")")
end

local function buyerList(map)
    local buyers = loadBuyers(map)
    local list = {}
    for id, buyer in pairs(buyers) do
        if type(buyer) == "table" then
            buyer.id = buyer.id or id
            local accepted = {}
            for itemId, price in pairs(type(buyer.items) == "table" and buyer.items or {}) do
                local def = Shared.itemById(itemId)
                accepted[#accepted + 1] = {
                    itemId = itemId, itemName = def and def.name or tostring(itemId), price = tonumber(price) or 0,
                }
            end
            table.sort(accepted, function(a, b) return tostring(a.itemId) < tostring(b.itemId) end)
            list[#list + 1] = {
                id = buyer.id, name = buyer.name or buyer.id, x = tonumber(buyer.x) or 0,
                y = tonumber(buyer.y) or 0, z = tonumber(buyer.z) or 0, items = accepted,
                updatedAt = tonumber(buyer.updatedAt) or 0,
            }
        end
    end
    table.sort(list, function(a, b) return tostring(a.name):lower() < tostring(b.name):lower() end)
    return list, buyers
end

local function notifyBuyerState()
    local map = game.GetMap()
    local list = buyerList(map)
    local payload = { map = map, buyers = list }
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then Core.Push(ply, "economy.buyers", payload) end
    end
end

local function loadFirstIncome()
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(FIRST_INCOME_KEY))
    local data = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(data) ~= "table" then data = {} end
    return data
end

local function saveFirstIncome(data)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(FIRST_INCOME_KEY) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(data)) .. ")")
end

local function recordActivityStart(characterId, timestamp)
    local data = loadFirstIncome()
    local entry = type(data[characterId]) == "table" and data[characterId] or {}
    if not tonumber(entry.firstActivityAt) then
        entry.characterId = characterId
        entry.firstActivityAt = timestamp
        data[characterId] = entry
        saveFirstIncome(data)
    end
    return data[characterId]
end

local function recordFirstIncome(characterId, timestamp)
    local data = loadFirstIncome()
    local entry = type(data[characterId]) == "table" and data[characterId] or {}
    if not tonumber(entry.firstActivityAt) then
        entry.firstActivityAt = timestamp
    end
    local isFirst = false
    if not tonumber(entry.firstIncomeAt) then
        entry.firstIncomeAt = timestamp
        entry.minutes = math.max(0, (timestamp - (tonumber(entry.firstActivityAt) or timestamp)) / 60)
        isFirst = true
    end
    entry.characterId = characterId
    data[characterId] = entry
    saveFirstIncome(data)
    return entry, isFirst
end

Buyers.Service.RecordActivityStart = recordActivityStart
Buyers.Service.RecordFirstIncome = recordFirstIncome

local function refreshBuyerEntities()
    Shared.removeMarkerEntities("LifeRPBuyerId")
    for id, buyer in pairs(loadBuyers(game.GetMap())) do
        if type(buyer) == "table" then
            local ent = ents.Create("prop_dynamic")
            if IsValid(ent) then
                ent:SetModel("models/props_c17/consolebox01a.mdl")
                ent:SetPos(Vector(tonumber(buyer.x) or 0, tonumber(buyer.y) or 0, tonumber(buyer.z) or 0))
                ent:Spawn()
                ent:SetSolid(SOLID_BBOX)
                ent:SetMoveType(MOVETYPE_NONE)
                ent:SetNWString("LifeRP.Buyer", buyer.name or "Buyer")
                ent.LifeRPBuyerId = buyer.id or id
                ent:DrawShadow(false)
            end
        end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buyerListAction(ply)
    local map = game.GetMap()
    local list = buyerList(map)
    local firstIncome = loadFirstIncome()
    local record = nil
    if IsValid(ply) then
        local players = Core.Service("Players")
        local characterId = players and players.GetCharacterId and players.GetCharacterId(ply) or nil
        if characterId and type(firstIncome[characterId]) == "table" then record = firstIncome[characterId] end
    end
    return U.Ok({ map = map, buyers = list, firstIncome = record })
end

local function buyerPlace(actor, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(data) ~= "table" then return U.Err("invalid_request", "Invalid buyer data.") end
    local name = U.Trim(tostring(data.name or ""))
    if #name < 2 or #name > 32 or U.HasControlCharacters(name) then
        return U.Err("invalid_name", "Buyer name must be 2-32 visible characters.")
    end
    local goods = {}
    local function addGood(itemId, price)
        local def = Shared.itemById(itemId)
        if not def or def.enabled == false then return false, "item_not_found", "That accepted item does not exist or is disabled." end
        local value = U.ToInt(price, 1, 1000000000)
        if not value then return false, "invalid_price", "Price must be an integer from 1 to 1000000000." end
        goods[def.id] = value
        return true
    end
    if type(data.items) == "table" then
        if #data.items > 0 then
            for _, entry in ipairs(data.items) do
                if type(entry) ~= "table" then return U.Err("invalid_request", "Invalid accepted item.") end
                local ok, code, message = addGood(entry.itemId, entry.price)
                if not ok then return U.Err(code, message) end
            end
        else
            for itemId, price in pairs(data.items) do
                local ok, code, message = addGood(itemId, price)
                if not ok then return U.Err(code, message) end
            end
        end
    end
    if data.itemId ~= nil or data.price ~= nil then
        local ok, code, message = addGood(data.itemId, data.price)
        if not ok then return U.Err(code, message) end
    end
    if next(goods) == nil then return U.Err("invalid_items", "A buyer needs at least one accepted item and price.") end

    local map = game.GetMap()
    local buyers = loadBuyers(map)
    local existing, existingId
    if type(data.buyerId) == "string" and buyers[data.buyerId] then
        existingId = data.buyerId
        existing = buyers[existingId]
    else
        for id, buyer in pairs(buyers) do
            if type(buyer) == "table" and type(buyer.name) == "string" and buyer.name:lower() == name:lower() then
                existingId = id
                existing = buyer
                break
            end
        end
    end

    local x, y, z = tonumber(data.x), tonumber(data.y), tonumber(data.z)
    local id
    local created = false
    if existing then
        id = existingId
        existing.items = existing.items or {}
        for itemId, price in pairs(goods) do
            existing.items[itemId] = price
        end
        existing.name = name
        if x and y and z then existing.x, existing.y, existing.z = x, y, z end
        existing.updatedAt = Shared.now()
    else
        if not (x and y and z) then
            local trace = actor:GetEyeTrace()
            if trace and trace.Hit and trace.HitPos:Distance(actor:GetPos()) <= 600 then
                x, y, z = trace.HitPos.x, trace.HitPos.y, trace.HitPos.z + 2
            else
                local position = actor:GetPos() + actor:GetAimVector() * 64
                x, y, z = position.x, position.y, position.z
            end
        end
        repeat
            id = "buyer_" .. util.SHA1(string.format("%s|%s|%.2f|%.2f|%.2f|%d|%d", map, name, x, y, z,
                Shared.now(), math.random(1, 1000000000))):sub(1, 16)
        until buyers[id] == nil
        existing = {
            id = id, name = name, items = goods, x = x, y = y, z = z,
            createdAt = Shared.now(), updatedAt = Shared.now(),
        }
        created = true
    end
    Shared.Storage.Transaction(function()
        local current = loadBuyers(map)
        current[id] = existing
        saveBuyers(map, current)
    end)
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, created and "buyer.place" or "buyer.update", id, {
            map = map, name = name, items = existing.items, x = existing.x, y = existing.y, z = existing.z,
        })
    end
    notifyBuyerState()
    refreshBuyerEntities()
    local list = buyerList(map)
    local result
    for _, entry in ipairs(list) do if entry.id == id then result = entry end end
    return U.Ok(result or { id = id, name = name })
end

local function buyerRemove(actor, buyerId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(buyerId) ~= "string" or buyerId == "" then return U.Err("invalid_buyer", "Invalid buyer.") end
    local map = game.GetMap()
    local removed = false
    Shared.Storage.Transaction(function()
        local buyers = loadBuyers(map)
        if buyers[buyerId] ~= nil then
            buyers[buyerId] = nil
            saveBuyers(map, buyers)
            removed = true
        end
    end)
    if not removed then return U.Err("buyer_not_found", "That buyer does not exist on this map.") end
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "buyer.remove", buyerId, { map = map })
    end
    notifyBuyerState()
    refreshBuyerEntities()
    return U.Ok({ removed = buyerId })
end

local function sellToBuyer(actor, request)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(request) ~= "table" then return U.Err("invalid_request", "Invalid sale.") end
    if not U.ValidateRequestId(request.requestId) then return U.Err("invalid_request", "Invalid request id.") end
    local buyerId = request.buyerId
    local instanceId = request.itemId
    if type(buyerId) ~= "string" or buyerId == "" then return U.Err("invalid_buyer", "Invalid buyer.") end
    if type(instanceId) ~= "string" or instanceId == "" then return U.Err("invalid_item", "Invalid item.") end
    return U.Try(function()
        local kind = "economy.sellToBuyer"
        local existing = Shared.requestResult(request.requestId, kind)
        if existing then return existing end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local characterId = Shared.currentCharacter(actor)
        local map = game.GetMap()
        local buyers = loadBuyers(map)
        local buyer = buyers[buyerId]
        if type(buyer) ~= "table" then Shared.throw("buyer_not_found", "That buyer does not exist on this map.") end
        local position = actor:GetPos()
        local target = Vector(tonumber(buyer.x) or 0, tonumber(buyer.y) or 0, tonumber(buyer.z) or 0)
        if position:Distance(target) > BUYER_RANGE then Shared.throw("too_far", "Move closer to the buyer.") end
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.GetItem or not inventory.TakeFromBag then
            Shared.throw("module_unavailable", "Inventory is unavailable.")
        end
        local item = inventory.GetItem(instanceId)
        if not item or item.characterId ~= characterId then Shared.throw("item_not_found", "The item was not found.") end
        if item.location ~= Enums.InventoryLocation.GRID then Shared.throw("item_unavailable", "Only bag items can be sold to a buyer.") end
        local accepted = type(buyer.items) == "table" and buyer.items or {}
        local restricted = Core.Service("economy.restricted")
        if restricted and restricted.IsRestrictedItem and restricted.IsRestrictedItem(item.definitionId) then
            Shared.throw("restricted_goods", "Restricted merchandise is rejected by common commerce.")
        end
        local unitPrice = tonumber(accepted[item.definitionId])
        if not unitPrice or unitPrice <= 0 then Shared.throw("item_not_accepted", "That buyer does not accept this item.") end
        local quantity = request.quantity
        if quantity == nil then quantity = item.quantity end
        quantity = U.ToInt(quantity, 1, item.quantity)
        if not quantity then Shared.throw("invalid_quantity", "Invalid quantity.") end
        local amount = unitPrice * quantity
        if amount > 1000000000000 then Shared.throw("invalid_quantity", "That quantity is too large.") end
        local def = Shared.itemById(item.definitionId)
        local receipt
        local firstIncome, firstFlag
        Shared.Storage.Transaction(function()
            local balance = Shared.balanceOf(characterId)
            if balance == nil then Shared.throw("account_not_found", "Your character has no account.") end
            if balance + amount > Shared.maxBalance() then Shared.throw("balance_limit", "The resulting balance is too high.") end
            inventory.TakeFromBag(characterId, item.id, quantity)
            Shared.setBalance(characterId, balance + amount)
            local reason = "Buyer:" .. tostring(buyer.name or buyerId) .. ":" .. tostring(item.definitionId)
            Shared.ledger(actor, "system:commerce", characterId, amount, reason, request.requestId)
            firstIncome, firstFlag = recordFirstIncome(characterId, Shared.now())
            receipt = {
                requestId = request.requestId,
                buyerId = buyerId,
                buyerName = buyer.name or buyerId,
                itemId = item.id,
                instanceId = item.id,
                definitionId = item.definitionId,
                itemName = def and def.name or item.definitionId,
                quantity = quantity,
                unitPrice = unitPrice,
                amount = amount,
                balance = balance + amount,
                minutesToFirstIncome = firstIncome.minutes,
                at = Shared.now(),
            }
            Shared.storeRequest(request.requestId, kind, actor, characterId, receipt)
        end)
        if firstFlag and LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.firstIncome", characterId, {
                minutes = firstIncome.minutes, amount = receipt.amount, itemId = receipt.definitionId, kind = "buyer",
                buyer = receipt.buyerName,
            })
        end
        Shared.notifyCharacter(characterId)
        if inventory.NotifyCharacter then pcall(inventory.NotifyCharacter, characterId) end
        Core.Push(actor, "economy.receipt", receipt)
        Core.Notify(actor, string.format("Sold %d %s to %s for %s%d.",
            quantity, tostring(receipt.itemName), tostring(receipt.buyerName), Shared.currency(), amount), "success")
        local contracts = Core.Service("economy.contracts")
        contracts.Progress(characterId, "sell", receipt.definitionId, quantity, "sale")
        return U.Ok(receipt)
    end)
end

local function getFirstIncome(actor, targetCharacterId)
    local players = Core.Service("Players")
    local characterId = targetCharacterId
    if not characterId and IsValid(actor) and players and players.GetCharacterId then
        characterId = players.GetCharacterId(actor)
    end
    if type(characterId) ~= "string" or characterId == "" then return U.Err("no_character", "No target character.") end
    local data = loadFirstIncome()
    local entry = data[characterId]
    if type(entry) ~= "table" then return U.Ok({ characterId = characterId, pending = true }) end
    return U.Ok(entry)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Buyers.Start(function()
    Buyers.Action("economy.buyers", function(ply)
        return buyerListAction(ply)
    end, { rate = { max = 10, window = 10 } })

    Buyers.Action("economy.sellToBuyer", function(ply, data)
        return sellToBuyer(ply, data)
    end, { rate = { max = 8, window = 10 } })

    Buyers.Action("economy.firstIncome", function(ply, data)
        return getFirstIncome(ply, data and data.characterId)
    end, { rate = { max = 6, window = 10 } })

    Buyers.Action("admin.buyerPlace", function(ply, data)
        return function(done)
            LifeRP.Admin.Check(ply, LifeRP.Enums.Privilege.CONFIG_EDIT, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to configure buyers.")) return end
                done(buyerPlace(ply, data))
            end)
        end
    end, { rate = { max = 4, window = 10 } })

    Buyers.Action("admin.buyerRemove", function(ply, data)
        return function(done)
            LifeRP.Admin.Check(ply, LifeRP.Enums.Privilege.CONFIG_EDIT, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to remove buyers.")) return end
                done(buyerRemove(ply, data and data.buyerId))
            end)
        end
    end, { rate = { max = 6, window = 10 } })

    Buyers.Command("sell", "Open the buyer point you are near.", function(ply)
        local best, bestDist
        for id, buyer in pairs(loadBuyers(game.GetMap())) do
            if type(buyer) == "table" then
                local dist = ply:GetPos():Distance(Vector(tonumber(buyer.x) or 0, tonumber(buyer.y) or 0, tonumber(buyer.z) or 0))
                if dist <= BUYER_RANGE and (not bestDist or dist < bestDist) then
                    best = buyer; best.id = best.id or id; bestDist = dist
                end
            end
        end
        if not best then Core.Notify(ply, "Find a buyer point first.", "warning") return end
        Core.OpenMenu(ply, "sell", { buyerId = best.id, label = best.name })
    end)

    Buyers.Hook("PlayerUse", function(ply, ent)
        if not IsValid(ent) or not ent.LifeRPBuyerId then return end
        local buyer = loadBuyers(game.GetMap())[ent.LifeRPBuyerId]
        if type(buyer) == "table" and ply:GetPos():Distance(Vector(tonumber(buyer.x) or 0,
            tonumber(buyer.y) or 0, tonumber(buyer.z) or 0)) <= BUYER_RANGE then
            Core.OpenMenu(ply, "sell", { buyerId = buyer.id or ent.LifeRPBuyerId, label = buyer.name })
            return false
        end
    end)

    Shared.removeMarkerEntities("LifeRPBuyerId")
    timer.Simple(0.5, function() refreshBuyerEntities() end)
    notifyBuyerState()
end)
