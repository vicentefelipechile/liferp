-- =========================================================================================================
-- LifeRP / client/menus/market.lua
-- Market terminal work panel (player shops).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local Enums = LifeRP.Enums
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Market = LifeRP.Core.Extend("menus").To("market")
local Shared = Market.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildMarket(scroll)
    local content = Shared.makeScrollContent(scroll, 740, 620)
    local width = content:GetWide()
    UI.PageHeading(content, "Player shops", "Traders stock items with their own prices. Buyers see units available and the total before buying.", width)

    local shopsPanel = UI.Panel(content, 4, 96, 400, 420, UI.Theme.border)
    local shopsTitle = UI.Label(shopsPanel, "OPEN SHOPS", "LifeRP.Subtitle", UI.Theme.accent)
    shopsTitle:SetPos(12, 8); shopsTitle:SetSize(200, 20)
    local refresh = UI.Button(shopsPanel, "Refresh", function() UI.RefreshWorkPanel("market") end)
    refresh:SetPos(306, 6); refresh:SetSize(82, 26)
    local shopsScroll = UI.CreateScroll(shopsPanel)
    shopsScroll:SetPos(8, 40); shopsScroll:SetSize(384, 372)

    local ownPanel = UI.Panel(content, 416, 96, 320, 420, UI.Theme.border)
    local ownTitle = UI.Label(ownPanel, "MY SHOP (TRADER)", "LifeRP.Subtitle", UI.Theme.accent)
    ownTitle:SetPos(12, 8); ownTitle:SetSize(296, 20)
    local ownStatus = UI.Label(ownPanel, "Loading...", "LifeRP.Small", UI.Theme.muted)
    ownStatus:SetPos(12, 32); ownStatus:SetSize(296, 16)
    local openBtn = UI.Button(ownPanel, "Open shop", function()
        Core.Request("economy.shopOpen", {}, function(res)
            if not res.ok then UI.Notify(res.error and res.error.message or "Could not open shop.", "error") return end
            UI.Notify("Shop opened.", "success"); UI.RefreshWorkPanel("market")
        end)
    end, "primary")
    openBtn:SetPos(12, 52); openBtn:SetSize(110, 30)
    local closeBtn = UI.Button(ownPanel, "Close shop", function()
        Core.Request("economy.shopClose", {}, function(res)
            if not res.ok then UI.Notify(res.error and res.error.message or "Could not close shop.", "error") return end
            UI.Notify("Shop closed; stock preserved.", "info"); UI.RefreshWorkPanel("market")
        end)
    end, "danger")
    closeBtn:SetPos(132, 52); closeBtn:SetSize(110, 30)
    local ownScroll = UI.CreateScroll(ownPanel)
    ownScroll:SetPos(8, 92); ownScroll:SetSize(304, 150)
    local priceEntry = UI.TextEntry(ownPanel)
    priceEntry:SetPos(12, 256); priceEntry:SetSize(100, 28); priceEntry:SetPlaceholderText("Price/unit"); priceEntry:SetText("10")
    local bagScroll = UI.CreateScroll(ownPanel)
    bagScroll:SetPos(8, 294); bagScroll:SetSize(304, 116)

    local receiptPanel = UI.Panel(content, 4, 526, 732, 66, UI.Theme.border)
    local r = UI.State.shopReceipt
    local receiptLabel = UI.Label(receiptPanel, r and string.format(
        "Receipt  |  %d x %s  |  seller %s  |  buyer %s  |  unit %s  |  total %s  |  buyer cash %s  |  remaining stock %d  |  ledger #%s",
        tonumber(r.quantity) or 0, tostring(r.itemName), tostring(r.seller and r.seller.name),
        tostring(r.buyer and r.buyer.name), UI.Money(tonumber(r.unitPrice) or 0), UI.Money(tonumber(r.total) or 0),
        UI.Money(tonumber(r.buyerCashAfter) or 0), tonumber(r.remaining) or 0, tostring(r.ledgerId or "-"))
        or "No purchase receipt in this session.", "DermaDefault", r and UI.Theme.text or UI.Theme.muted)
    receiptLabel:SetPos(12, 10); receiptLabel:SetSize(708, 46)

    local mySteam = LocalPlayer() and LocalPlayer():SteamID64() or ""
    Core.Request("economy.shopList", {}, function(result)
        if not IsValid(shopsScroll) then return end
        if not result.ok then shopsTitle:SetText(result.error and result.error.message or "Shops unavailable.") return end
        local shops = result.data.shops or {}
        local own = result.data.own
        ownStatus:SetText(string.format("%s  |  %s", tostring(own and string.upper(own.status) or "no shop yet"),
            result.data.isTrader and "Trader" or "Trader job required to sell"))
        openBtn:SetEnabled(own ~= nil and own.status == Enums.ShopStatus.CLOSED)
        closeBtn:SetEnabled(own ~= nil and own.status == Enums.ShopStatus.OPEN)

        local canvas = shopsScroll:GetCanvas()
        local y = 0
        local openCount = 0
        for _, shop in ipairs(shops) do
            if shop.status == Enums.ShopStatus.OPEN and shop.ownerSteam ~= mySteam then
                openCount = openCount + 1
                local card = UI.Panel(canvas, 0, y, 368, 68 + math.max(1, #shop.items) * 42, UI.Theme.border)
                local title = UI.Label(card, string.format("%s's shop  |  %d item stack(s)", tostring(shop.ownerName), #shop.items),
                    "LifeRP.Body", UI.Theme.text)
                title:SetPos(10, 6); title:SetSize(348, 18)
                local iy = 30
                if #shop.items == 0 then
                    local empty = UI.Label(card, "Sold out. The trader has not restocked yet.", "DermaDefault", UI.Theme.muted)
                    empty:SetPos(10, iy); empty:SetSize(348, 18)
                    iy = iy + 24
                end
                for _, item in ipairs(shop.items) do
                    local row = UI.Panel(card, 8, iy, 352, 36, UI.Theme.border)
                    local label = UI.Label(row, string.format("%s  |  %d unit(s)  |  %s each  |  all: %s",
                        tostring(item.name), tonumber(item.quantity) or 0, UI.Money(tonumber(item.price) or 0),
                        UI.Money(tonumber(item.total) or 0)), "DermaDefault", UI.Theme.text)
                    label:SetPos(8, 8); label:SetSize(244, 18)
                    local buy = UI.Button(row, "Buy 1", function()
                        Core.Request("economy.shopBuy", { shopId = shop.id, itemId = item.instanceId, quantity = 1, requestId = UI.RequestId() }, function(res)
                            if not res.ok then UI.Notify(res.error and res.error.message or "Purchase failed.", "error") return end
                            UI.State.shopReceipt = res.data
                            UI.Notify(string.format("Bought %s for %s.", tostring(res.data.itemName), UI.Money(tonumber(res.data.total) or 0)), "success")
                            UI.RefreshWorkPanel("market")
                        end)
                    end, "primary")
                    buy:SetPos(270, 4); buy:SetSize(74, 28)
                    iy = iy + 42
                end
                y = y + card:GetTall() + 10
            end
        end
        if openCount == 0 then
            local none = UI.Label(canvas, "No open player shops right now.", "DermaDefault", UI.Theme.muted)
            none:SetPos(8, 8); none:SetSize(350, 20)
        end
        canvas:SetTall(math.max(60, y + 8))

        local ownCanvas = ownScroll:GetCanvas()
        local oy = 0
        if own and #(own.items or {}) > 0 then
            for _, item in ipairs(own.items) do
                local row = UI.Panel(ownCanvas, 0, oy, 284, 40, UI.Theme.border)
                local label = UI.Label(row, string.format("%s x%d @ %s", tostring(item.name), tonumber(item.quantity) or 0,
                    UI.Money(tonumber(item.price) or 0)), "DermaDefault", UI.Theme.text)
                label:SetPos(8, 10); label:SetSize(190, 18)
                local wd = UI.Button(row, "Remove", function()
                    Core.Request("economy.shopWithdraw", { itemId = item.instanceId, requestId = UI.RequestId() }, function(res)
                        if not res.ok then UI.Notify(res.error and res.error.message or "Could not withdraw item.", "error") return end
                        UI.Notify("Item withdrawn to bag.", "success"); UI.RefreshWorkPanel("market")
                    end)
                end, "danger")
                wd:SetPos(206, 6); wd:SetSize(70, 28)
                oy = oy + 46
            end
        else
            local none = UI.Label(ownCanvas, "No stock in your shop.", "DermaDefault", UI.Theme.muted)
            none:SetPos(4, 4); none:SetSize(270, 18)
        end
        ownCanvas:SetTall(math.max(40, oy + 4))

        if result.data.isTrader or own then
            Core.Request("inventory.snapshot", {}, function(snap)
                if not IsValid(bagScroll) or not snap.ok then return end
                local allowed = {}
                for _, c in ipairs(snap.data.containers or {}) do allowed[c.id] = true end
                local bagCanvas = bagScroll:GetCanvas()
                local by = 0
                for _, item in ipairs(snap.data.items or {}) do
                    if allowed[item.containerId] and by < 160 then
                        local row = UI.Panel(bagCanvas, 0, by, 284, 34, UI.Theme.border)
                        local label = UI.Label(row, string.format("%s x%d", tostring(item.name), tonumber(item.quantity) or 1),
                            "LifeRP.Small", UI.Theme.text)
                        label:SetPos(6, 8); label:SetSize(180, 16)
                        local dep = UI.Button(row, "Deposit", function()
                            local price = tonumber(priceEntry:GetValue())
                            if not price or price <= 0 or price ~= math.floor(price) then UI.Notify("Enter a valid unit price.", "error") return end
                            Core.Request("economy.shopDeposit", { itemId = item.id, price = price, requestId = UI.RequestId() }, function(res)
                                if not res.ok then UI.Notify(res.error and res.error.message or "Could not deposit item.", "error") return end
                                UI.Notify("Item deposited in shop stock.", "success"); UI.RefreshWorkPanel("market")
                            end)
                        end, "primary")
                        dep:SetPos(206, 3); dep:SetSize(70, 26)
                        by = by + 38
                    end
                end
                bagCanvas:SetTall(math.max(34, by + 4))
            end)
        else
            priceEntry:SetVisible(false)
            bagScroll:SetVisible(false)
            local hint = UI.Label(ownPanel, "Switch to a Trader character to deposit stock.", "DermaDefault", UI.Theme.muted)
            hint:SetPos(12, 260); hint:SetSize(296, 40)
        end
    end)
    content:SetTall(600)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================


Shared.buildMarket = buildMarket
-- =========================================================================================================
-- Registration
-- =========================================================================================================

Market.Start(function(ctx)
    UI.RegisterWorkPanel("market", { title = "Market Terminal", build = Shared.buildMarket })
end)
