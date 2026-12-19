-- =========================================================================================================
-- LifeRP / server/economy/shops.lua
-- Player shops (Trader stock, prices, open/close; persisted per map).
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

local Shops = LifeRP.Core.Extend("economy").To("shops")
local Shared = Shops.Category().Shared

Shops.Requires("economy.crafting", "economy.trade", "economy.restricted")

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function crafting()
    return Core.Service("economy.crafting")
end

local function shopsMetaKey(map) return "player_shops:" .. tostring(map) end
local function loadShops(map) return crafting().LoadJsonMeta(shopsMetaKey(map)) end
local function saveShops(map, shops) crafting().SaveJsonMeta(shopsMetaKey(map), shops) end
local function shopIdFor(characterId) return "shop_" .. tostring(characterId) end

local function publicShop(shop)
    if type(shop) ~= "table" then return nil end
    local items = {}
    for _, entry in pairs(shop.items or {}) do
        local def = Shared.itemById(entry.definitionId)
        items[#items + 1] = {
            instanceId = entry.instanceId, definitionId = entry.definitionId,
            name = def and def.name or entry.definitionId, quantity = entry.quantity,
            price = entry.price, total = entry.price * entry.quantity,
        }
    end
    table.sort(items, function(a, b) return tostring(a.instanceId) < tostring(b.instanceId) end)
    return {
        id = shop.id, ownerSteam = shop.ownerSteam, ownerCharacterId = shop.ownerCharacterId,
        ownerName = shop.ownerName, status = shop.status, items = items, updatedAt = shop.updatedAt,
    }
end

local function requireTrader(actor)
    local players = Core.Service("Players")
    local character = players and players.GetCharacter and players.GetCharacter(actor) or nil
    if not character then return nil, "no_character" end
    if character.jobId ~= "trader" then return nil, "not_trader" end
    return character
end

local function pushOwnShop(characterId)
    local players = Core.Service("Players")
    local ply = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(characterId) or nil
    if not IsValid(ply) then return end
    local map = game.GetMap()
    local shop = loadShops(map)[shopIdFor(characterId)]
    Core.Push(ply, "economy.shop", publicShop(shop))
end

local function playerBySteam(steam)
    local trade = Core.Service("economy.trade")
    return trade and trade.PlayerBySteam(steam) or nil
end

local function notifyShopChanged(shop)
    if not shop then return end
    pushOwnShop(shop.ownerCharacterId)
    local buyerSteam = shop.lastBuyerSteam
    if buyerSteam then
        local ply = playerBySteam(buyerSteam)
        if IsValid(ply) then Core.Push(ply, "economy.shopsDirty", { map = game.GetMap() }) end
    end
end

local function normalizeShopsOnStart()
    local map = game.GetMap()
    local shops = loadShops(map)
    local changed = false
    for id, shop in pairs(shops) do
        if type(shop) == "table" and shop.status == Enums.ShopStatus.OPEN then
            shop.status = Enums.ShopStatus.CLOSED
            shop.updatedAt = Shared.now()
            shops[id] = shop
            changed = true
        end
    end
    if changed then saveShops(map, shops) end
end

local function closeShopsForPlayer(ply, reason)
    local steam = Shared.steamidOf(ply)
    if not steam then return end
    local map = game.GetMap()
    local shops = loadShops(map)
    local changed = false
    for id, shop in pairs(shops) do
        if type(shop) == "table" and shop.ownerSteam == steam and shop.status == Enums.ShopStatus.OPEN then
            shop.status = Enums.ShopStatus.CLOSED
            shop.updatedAt = Shared.now()
            shop.closedReason = reason or "disconnect"
            shops[id] = shop
            changed = true
        end
    end
    if changed then
        saveShops(map, shops)
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, nil, "economy.shopAutoClose", steam, { map = map, reason = reason or "disconnect" })
        end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function shopList(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local map = game.GetMap()
    local shops = loadShops(map)
    local steam = Shared.steamidOf(actor)
    local players = Core.Service("Players")
    local characterId = players and players.GetCharacterId and players.GetCharacterId(actor) or nil
    local list, own = {}, nil
    for _, shop in pairs(shops) do
        if type(shop) == "table" then
            local pub = publicShop(shop)
            if shop.ownerSteam == steam then
                own = pub
                list[#list + 1] = pub
            elseif shop.status == Enums.ShopStatus.OPEN then
                list[#list + 1] = pub
            end
        end
    end
    table.sort(list, function(a, b)
        if a.status == b.status then return tostring(a.ownerName):lower() < tostring(b.ownerName):lower() end
        return a.status == Enums.ShopStatus.OPEN
    end)
    return U.Ok({
        map = map, shops = list, own = own, isTrader = (function()
            local character = players and players.GetCharacter and players.GetCharacter(actor) or nil
            return character ~= nil and character.jobId == "trader"
        end)(),
    })
end

local function isRestricted(definitionId)
    local restricted = Core.Service("economy.restricted")
    return restricted and restricted.IsRestrictedItem and restricted.IsRestrictedItem(definitionId) or false
end

local function shopDeposit(actor, instanceId, price, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(instanceId) ~= "string" or instanceId == "" then return U.Err("invalid_item", "Invalid item.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.shopDeposit")
        if existing then return existing end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        local character, traderError = requireTrader(actor)
        if not character then
            if traderError == "not_trader" then Shared.throw("not_trader", "Only Trader characters can run a player shop.") end
            Shared.throw(traderError or "no_character", "Select a character first.")
        end
        price = U.ToInt(price, 1, 1000000000)
        if not price then Shared.throw("invalid_price", "Price must be an integer from 1 to 1000000000.") end
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.HoldItem then Shared.throw("module_unavailable", "Inventory is unavailable.") end
        local map = game.GetMap()
        local shopPublic
        Shared.Storage.Transaction(function()
            local shops = loadShops(map)
            local id = shopIdFor(character.id)
            local shop = shops[id]
            if type(shop) ~= "table" then
                local row = Shared.Storage.Row("SELECT name FROM liferp_characters WHERE id = " .. Shared.Storage.Escape(character.id))
                shop = {
                    id = id, ownerSteam = Shared.steamidOf(actor), ownerCharacterId = character.id,
                    ownerName = row and row.name or actor:Nick(), status = Enums.ShopStatus.CLOSED, items = {}, updatedAt = Shared.now(),
                }
            end
            local snapshot = inventory.HoldItem(character.id, instanceId)
            local def = Shared.itemById(snapshot.definitionId)
            if not def or def.enabled == false then Shared.throw("item_unavailable", "That item is not available.") end
            if isRestricted(def.id) then
                Shared.throw("restricted_goods", "Restricted merchandise cannot be listed in common player shops.")
            end
            local entry = {
                instanceId = snapshot.id, definitionId = snapshot.definitionId,
                quantity = snapshot.quantity, price = price, snapshot = snapshot, depositedAt = Shared.now(),
            }
            shop.items[snapshot.id] = entry
            shop.updatedAt = Shared.now()
            shops[id] = shop
            saveShops(map, shops)
            local result = {
                shopId = id, instanceId = snapshot.id, definitionId = snapshot.definitionId,
                quantity = snapshot.quantity, price = price, total = snapshot.quantity * price,
            }
            Shared.storeRequest(requestId, "economy.shopDeposit", actor, character.id, result)
            shopPublic = publicShop(shop)
        end)
        if inventory.NotifyInventory then pcall(inventory.NotifyInventory, character.id) end
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.shopDeposit", shopPublic.id, {
                characterId = character.id, itemId = instanceId, price = price,
            })
        end
        pushOwnShop(character.id)
        return U.Ok({ shop = shopPublic })
    end)
end

local function shopSetPrice(actor, instanceId, price, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(instanceId) ~= "string" or instanceId == "" then return U.Err("invalid_item", "Invalid item.") end
    return U.Try(function()
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        local character, traderError = requireTrader(actor)
        if not character then
            if traderError == "not_trader" then Shared.throw("not_trader", "Only Trader characters can run a player shop.") end
            Shared.throw(traderError or "no_character", "Select a character first.")
        end
        price = U.ToInt(price, 1, 1000000000)
        if not price then Shared.throw("invalid_price", "Price must be an integer from 1 to 1000000000.") end
        local map = game.GetMap()
        local shopPublic
        Shared.Storage.Transaction(function()
            local shops = loadShops(map)
            local id = shopIdFor(character.id)
            local shop = shops[id]
            if type(shop) ~= "table" then Shared.throw("shop_not_found", "You do not have a shop yet.") end
            local entry = shop.items and shop.items[instanceId]
            if type(entry) ~= "table" then Shared.throw("not_in_shop", "That item is not stocked in your shop.") end
            entry.price = price
            shop.updatedAt = Shared.now()
            shops[id] = shop
            saveShops(map, shops)
            shopPublic = publicShop(shop)
        end)
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.shopPrice", shopPublic.id, {
                instanceId = instanceId, price = price,
            })
        end
        pushOwnShop(character.id)
        return U.Ok({ shop = shopPublic })
    end)
end

local function setShopStatus(actor, open)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        local character, traderError = requireTrader(actor)
        if not character then
            if traderError == "not_trader" then Shared.throw("not_trader", "Only Trader characters can run a player shop.") end
            Shared.throw(traderError or "no_character", "Select a character first.")
        end
        local map = game.GetMap()
        local shopPublic
        Shared.Storage.Transaction(function()
            local shops = loadShops(map)
            local id = shopIdFor(character.id)
            local shop = shops[id]
            if type(shop) ~= "table" then Shared.throw("shop_not_found", "You do not have a shop yet.") end
            if open and next(shop.items or {}) == nil then Shared.throw("empty_shop", "Stock at least one item before opening your shop.") end
            shop.status = open and Enums.ShopStatus.OPEN or Enums.ShopStatus.CLOSED
            shop.updatedAt = Shared.now()
            shops[id] = shop
            saveShops(map, shops)
            shopPublic = publicShop(shop)
        end)
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, open and "economy.shopOpen" or "economy.shopClose", shopPublic.id, {
                characterId = character.id, status = shopPublic.status,
            })
        end
        pushOwnShop(character.id)
        return U.Ok({ shop = shopPublic })
    end)
end

local function shopOpen(actor) return setShopStatus(actor, true) end
local function shopClose(actor) return setShopStatus(actor, false) end

local function shopWithdraw(actor, instanceId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(instanceId) ~= "string" or instanceId == "" then return U.Err("invalid_item", "Invalid item.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.shopWithdraw")
        if existing then return existing end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        local character, traderError = requireTrader(actor)
        if not character then
            if traderError == "not_trader" then Shared.throw("not_trader", "Only Trader characters can run a player shop.") end
            Shared.throw(traderError or "no_character", "Select a character first.")
        end
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.DeliverHeldItem then Shared.throw("module_unavailable", "Inventory is unavailable.") end
        local map = game.GetMap()
        local shopPublic, receipt
        Shared.Storage.Transaction(function()
            local shops = loadShops(map)
            local id = shopIdFor(character.id)
            local shop = shops[id]
            if type(shop) ~= "table" then Shared.throw("shop_not_found", "You do not have a shop yet.") end
            local entry = shop.items and shop.items[instanceId]
            if type(entry) ~= "table" then Shared.throw("not_in_shop", "That item is not stocked in your shop.") end
            inventory.DeliverHeldItem(character.id, entry.snapshot)
            shop.items[instanceId] = nil
            shop.updatedAt = Shared.now()
            shops[id] = shop
            saveShops(map, shops)
            receipt = {
                shopId = id, instanceId = instanceId, definitionId = entry.definitionId,
                quantity = entry.quantity, returned = true,
            }
            Shared.storeRequest(requestId, "economy.shopWithdraw", actor, character.id, receipt)
            shopPublic = publicShop(shop)
        end)
        if inventory.NotifyInventory then pcall(inventory.NotifyInventory, character.id) end
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.shopWithdraw", shopPublic.id, {
                instanceId = instanceId, quantity = receipt.quantity,
            })
        end
        pushOwnShop(character.id)
        return U.Ok({ shop = shopPublic, withdrawn = receipt })
    end)
end

local function shopBuy(actor, shopId, instanceId, quantity, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(shopId) ~= "string" or shopId == "" then return U.Err("shop_not_found", "Invalid shop.") end
    if type(instanceId) ~= "string" or instanceId == "" then return U.Err("invalid_item", "Invalid item.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.shopBuy")
        if existing then return existing end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local buyerId = Shared.currentCharacter(actor)
        quantity = U.ToInt(quantity, 1, 10000)
        if not quantity then Shared.throw("invalid_quantity", "Quantity must be an integer from 1 to 10000.") end
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.DeliverHeldItem then Shared.throw("module_unavailable", "Inventory is unavailable.") end
        local map = game.GetMap()
        local receipt
        Shared.Storage.Transaction(function()
            local shops = loadShops(map)
            local shop = shops[shopId]
            if type(shop) ~= "table" then Shared.throw("shop_not_found", "That shop does not exist.") end
            if shop.status ~= Enums.ShopStatus.OPEN then Shared.throw("shop_closed", "That shop is closed.") end
            if shop.ownerCharacterId == buyerId then Shared.throw("own_shop", "You cannot buy from your own shop.") end
            local entry = shop.items and shop.items[instanceId]
            if type(entry) ~= "table" or (tonumber(entry.quantity) or 0) < quantity then
                Shared.throw("out_of_stock", "That item does not have enough units available.")
            end
            local total = entry.price * quantity
            local buyerCash = Shared.balanceOf(buyerId)
            if buyerCash == nil then Shared.throw("account_not_found", "Your character has no account.") end
            if buyerCash < total then Shared.throw("insufficient_funds", "You do not have enough cash.") end
            local sellerId = shop.ownerCharacterId
            local sellerCash = Shared.balanceOf(sellerId)
            if sellerCash == nil then Shared.throw("seller_account_not_found", "The seller has no account.") end
            if isRestricted(entry.definitionId) then
                Shared.throw("restricted_goods", "Restricted merchandise is rejected by common commerce.")
            end
            local snapshot = entry.snapshot or {}
            local deliveredId = Shared.Storage.GenerateId("item")
            inventory.DeliverHeldItem(buyerId, {
                id = deliveredId, definitionId = entry.definitionId, quantity = quantity,
                w = snapshot.w, h = snapshot.h, rotated = snapshot.rotated,
                metadata = snapshot.metadata, createdAt = Shared.now(),
            })
            Shared.setBalance(buyerId, buyerCash - total)
            Shared.setBalance(sellerId, sellerCash + total)
            local def = Shared.itemById(entry.definitionId)
            local itemName = def and def.name or entry.definitionId
            Shared.ledger(actor, buyerId, sellerId, total, "Shop purchase:" .. entry.definitionId, requestId)
            local ledgerId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))
            entry.quantity = entry.quantity - quantity
            local remaining = entry.quantity
            if entry.quantity <= 0 then
                shop.items[instanceId] = nil
                remaining = 0
            else
                entry.snapshot.quantity = entry.quantity
                shop.items[instanceId] = entry
            end
            shop.updatedAt = Shared.now()
            shop.lastBuyerSteam = Shared.steamidOf(actor)
            shops[shopId] = shop
            saveShops(map, shops)
            local buyerRow = Shared.Storage.Row("SELECT name FROM liferp_characters WHERE id = " .. Shared.Storage.Escape(buyerId))
            receipt = {
                shopId = shopId, seller = { name = shop.ownerName, steamid = shop.ownerSteam, characterId = sellerId },
                buyer = { name = buyerRow and buyerRow.name or actor:Nick(), steamid = Shared.steamidOf(actor), characterId = buyerId },
                itemId = instanceId, deliveredInstanceId = deliveredId, definitionId = entry.definitionId, itemName = itemName,
                quantity = quantity, unitPrice = entry.price, total = total,
                buyerCashAfter = buyerCash - total, sellerCashAfter = sellerCash + total,
                remaining = remaining, shopStatus = shop.status, ledgerId = ledgerId,
                requestId = requestId, at = Shared.now(),
            }
            Shared.storeRequest(requestId, "economy.shopBuy", actor, buyerId, receipt)
        end)
        Shared.notifyCharacter(buyerId)
        local sellerPly = Shared.notifyCharacter(receipt.seller.characterId)
        local buyerPly = playerBySteam(receipt.buyer.steamid)
        if inventory.NotifyInventory then pcall(inventory.NotifyInventory, buyerId) end
        if IsValid(buyerPly) then
            Core.Push(buyerPly, "economy.shopBuy", receipt)
            Core.Notify(buyerPly, string.format("Bought %d x %s for %s%d.", receipt.quantity, receipt.itemName,
                Shared.currency(), receipt.total), "success")
        end
        if IsValid(sellerPly) then
            Core.Push(sellerPly, "economy.shopBuy", receipt)
            Core.Notify(sellerPly, string.format("Player shop sale: %d x %s for %s%d from %s.", receipt.quantity,
                receipt.itemName, Shared.currency(), receipt.total, receipt.buyer.name), "success")
        end
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.shopBuy", shopId, {
                buyer = receipt.buyer.characterId, seller = receipt.seller.characterId,
                itemId = receipt.itemId, quantity = receipt.quantity, total = receipt.total,
                ledgerId = receipt.ledgerId,
            })
        end
        pushOwnShop(receipt.seller.characterId)
        return U.Ok(receipt)
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Shops.Api("ShopList", shopList)
Shops.Api("ShopDeposit", shopDeposit)
Shops.Api("ShopSetPrice", shopSetPrice)
Shops.Api("ShopOpen", shopOpen)
Shops.Api("ShopClose", shopClose)
Shops.Api("ShopWithdraw", shopWithdraw)
Shops.Api("ShopBuy", shopBuy)

Shops.Start(function()
    Shops.Action("economy.shopList", function(ply)
        return shopList(ply)
    end, { rate = { max = 8, window = 10 } })

    Shops.Action("economy.shopDeposit", function(ply, data)
        return shopDeposit(ply, data and data.itemId, data and data.price, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Shops.Action("economy.shopSetPrice", function(ply, data)
        return shopSetPrice(ply, data and data.itemId, data and data.price, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Shops.Action("economy.shopOpen", function(ply)
        return shopOpen(ply)
    end, { rate = { max = 6, window = 10 } })

    Shops.Action("economy.shopClose", function(ply)
        return shopClose(ply)
    end, { rate = { max = 6, window = 10 } })

    Shops.Action("economy.shopWithdraw", function(ply, data)
        return shopWithdraw(ply, data and data.itemId, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Shops.Action("economy.shopBuy", function(ply, data)
        return shopBuy(ply, data and data.shopId, data and data.itemId, data and data.quantity, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Shops.Hook("PlayerDisconnected", function(ply)
        closeShopsForPlayer(ply, "disconnect")
    end)

    Shops.Command("market", "Open the market service terminal you are near.", function(ply)
        local terminals = Core.Service("economy.terminals")
        local terminal = terminals and terminals.FindNearest(ply, "market") or nil
        if not terminal then
            Core.Notify(ply, "Find and use a market service terminal first.", "warning")
            return
        end
        Core.OpenMenu(ply, "market", { terminalId = terminal.id, label = terminal.label, kind = "market" })
    end)

    normalizeShopsOnStart()
end)
