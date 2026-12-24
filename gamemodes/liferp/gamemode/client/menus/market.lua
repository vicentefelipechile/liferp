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

local COLUMN_HEIGHT = 420
local SHOPS_WIDTH = 400

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildMarket(scroll)
    local content = Shared.makeScrollContent(scroll)
    UI.Heading(content, "Player shops", "Traders stock items with their own prices. Buyers see units available and the total before buying.")

    local columns = vgui.Create("DPanel", content)
    columns:Dock(TOP)
    columns:SetTall(COLUMN_HEIGHT)
    columns:DockMargin(0, 0, 0, UI.Spacing.sm)
    columns.Paint = function() end

    local shopsPanel = UI.Card(columns)
    shopsPanel:Dock(LEFT)
    shopsPanel:SetWide(SHOPS_WIDTH)
    shopsPanel:DockMargin(0, 0, UI.Spacing.sm, 0)
    local shopsHead = UI.Toolbar(shopsPanel)
    local shopsTitle = UI.Label(shopsHead, "OPEN SHOPS", "LifeRP.Subtitle", UI.Theme.accent)
    shopsTitle:Dock(FILL)
    local refresh = UI.Button(shopsHead, "Refresh", function() UI.RefreshWorkPanel("market") end)
    refresh:Dock(RIGHT)
    refresh:SetWide(82)
    local shopsScroll = UI.Scroll(shopsPanel)
    shopsScroll:Dock(FILL)
    local shopRows = UI.FillScroll(shopsScroll)

    local ownPanel = UI.Card(columns)
    ownPanel:Dock(FILL)
    local ownTitle = UI.Label(ownPanel, "MY SHOP (TRADER)", "LifeRP.Subtitle", UI.Theme.accent)
    ownTitle:Dock(TOP)
    ownTitle:SetTall(20)
    local ownStatus = UI.Label(ownPanel, "Loading...", "LifeRP.Small", UI.Theme.muted)
    ownStatus:Dock(TOP)
    ownStatus:SetTall(16)
    local ownActions = UI.Toolbar(ownPanel)
    local openBtn = UI.Button(ownActions, "Open shop", function()
        Core.Request("economy.shopOpen", {}, function(res)
            if not res.ok then UI.Notify(res.error and res.error.message or "Could not open shop.", "error") return end
            UI.Notify("Shop opened.", "success"); UI.RefreshWorkPanel("market")
        end)
    end, "primary")
    openBtn:SetWide(110)
    local closeBtn = UI.Button(ownActions, "Close shop", function()
        Core.Request("economy.shopClose", {}, function(res)
            if not res.ok then UI.Notify(res.error and res.error.message or "Could not close shop.", "error") return end
            UI.Notify("Shop closed; stock preserved.", "info"); UI.RefreshWorkPanel("market")
        end)
    end, "danger")
    closeBtn:SetWide(110)
    local ownScroll = UI.Scroll(ownPanel)
    ownScroll:Dock(TOP)
    ownScroll:SetTall(150)
    local ownRows = UI.FillScroll(ownScroll)
    local priceEntry = UI.TextEntry(ownPanel)
    priceEntry:Dock(TOP)
    priceEntry:SetTall(28)
    priceEntry:DockMargin(0, UI.Spacing.sm, 0, UI.Spacing.sm)
    priceEntry:SetPlaceholderText("Price/unit")
    priceEntry:SetText("10")
    local bagScroll = UI.Scroll(ownPanel)
    bagScroll:Dock(FILL)
    local bagRows = UI.FillScroll(bagScroll)

    local receiptPanel = UI.Card(content)
    receiptPanel:Dock(TOP)
    receiptPanel:SetTall(66)
    local r = UI.State.shopReceipt
    local receiptLabel = UI.Label(receiptPanel, r and string.format(
        "Receipt  |  %d x %s  |  seller %s  |  buyer %s  |  unit %s  |  total %s  |  buyer cash %s  |  remaining stock %d  |  ledger #%s",
        tonumber(r.quantity) or 0, tostring(r.itemName), tostring(r.seller and r.seller.name),
        tostring(r.buyer and r.buyer.name), UI.Money(tonumber(r.unitPrice) or 0), UI.Money(tonumber(r.total) or 0),
        UI.Money(tonumber(r.buyerCashAfter) or 0), tonumber(r.remaining) or 0, tostring(r.ledgerId or "-"))
        or "No purchase receipt in this session.", "DermaDefault", r and UI.Theme.text or UI.Theme.muted)
    receiptLabel:Dock(FILL)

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

        local openCount = 0
        for _, shop in ipairs(shops) do
            if shop.status == Enums.ShopStatus.OPEN and shop.ownerSteam ~= mySteam then
                openCount = openCount + 1
                local card = UI.Card(shopRows)
                card:Dock(TOP)
                card:SetTall(68 + math.max(1, #shop.items) * 42)
                card:DockMargin(0, 0, 0, UI.Spacing.sm)
                local title = UI.Label(card, string.format("%s's shop  |  %d item stack(s)", tostring(shop.ownerName), #shop.items),
                    "LifeRP.Body", UI.Theme.text)
                title:Dock(TOP)
                title:SetTall(18)
                if #shop.items == 0 then
                    local empty = UI.Label(card, "Sold out. The trader has not restocked yet.", "DermaDefault", UI.Theme.muted)
                    empty:Dock(TOP)
                    empty:SetTall(18)
                end
                for _, item in ipairs(shop.items) do
                    local row = UI.ItemRow(card)
                    row:SetTall(36)
                    row:SetTitle(string.format("%s  |  %d unit(s)  |  %s each  |  all: %s",
                        tostring(item.name), tonumber(item.quantity) or 0, UI.Money(tonumber(item.price) or 0),
                        UI.Money(tonumber(item.total) or 0)))
                    local buy = UI.Button(row, "Buy 1", function()
                        Core.Request("economy.shopBuy", { shopId = shop.id, itemId = item.instanceId, quantity = 1, requestId = UI.RequestId() }, function(res)
                            if not res.ok then UI.Notify(res.error and res.error.message or "Purchase failed.", "error") return end
                            UI.State.shopReceipt = res.data
                            UI.Notify(string.format("Bought %s for %s.", tostring(res.data.itemName), UI.Money(tonumber(res.data.total) or 0)), "success")
                            UI.RefreshWorkPanel("market")
                        end)
                    end, "primary")
                    row:AddAction(buy, 74)
                end
            end
        end
        if openCount == 0 then
            local none = UI.Label(shopRows, "No open player shops right now.", "DermaDefault", UI.Theme.muted)
            none:Dock(TOP)
            none:SetTall(20)
        end

        if own and #(own.items or {}) > 0 then
            for _, item in ipairs(own.items) do
                local row = UI.ItemRow(ownRows)
                row:SetTall(40)
                row:SetTitle(string.format("%s x%d @ %s", tostring(item.name), tonumber(item.quantity) or 0,
                    UI.Money(tonumber(item.price) or 0)))
                local wd = UI.Button(row, "Remove", function()
                    Core.Request("economy.shopWithdraw", { itemId = item.instanceId, requestId = UI.RequestId() }, function(res)
                        if not res.ok then UI.Notify(res.error and res.error.message or "Could not withdraw item.", "error") return end
                        UI.Notify("Item withdrawn to bag.", "success"); UI.RefreshWorkPanel("market")
                    end)
                end, "danger")
                row:AddAction(wd, 70)
            end
        else
            local none = UI.Label(ownRows, "No stock in your shop.", "DermaDefault", UI.Theme.muted)
            none:Dock(TOP)
            none:SetTall(18)
        end

        if result.data.isTrader or own then
            Core.Request("inventory.snapshot", {}, function(snap)
                if not IsValid(bagRows) or not snap.ok then return end
                local allowed = {}
                for _, c in ipairs(snap.data.containers or {}) do allowed[c.id] = true end
                for _, item in ipairs(snap.data.items or {}) do
                    if allowed[item.containerId] then
                        local row = UI.ItemRow(bagRows)
                        row:SetTall(34)
                        row:SetTitle(string.format("%s x%d", tostring(item.name), tonumber(item.quantity) or 1))
                        local dep = UI.Button(row, "Deposit", function()
                            local price = tonumber(priceEntry:GetValue())
                            if not price or price <= 0 or price ~= math.floor(price) then UI.Notify("Enter a valid unit price.", "error") return end
                            Core.Request("economy.shopDeposit", { itemId = item.id, price = price, requestId = UI.RequestId() }, function(res)
                                if not res.ok then UI.Notify(res.error and res.error.message or "Could not deposit item.", "error") return end
                                UI.Notify("Item deposited in shop stock.", "success"); UI.RefreshWorkPanel("market")
                            end)
                        end, "primary")
                        row:AddAction(dep, 70)
                    end
                end
            end)
        else
            priceEntry:SetVisible(false)
            bagScroll:SetVisible(false)
            local hint = UI.Label(ownPanel, "Switch to a Trader character to deposit stock.", "DermaDefault", UI.Theme.muted)
            hint:Dock(TOP)
            hint:SetTall(40)
        end
    end)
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
