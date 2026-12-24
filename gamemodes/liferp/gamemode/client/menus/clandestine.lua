-- =========================================================================================================
-- LifeRP / client/menus/clandestine.lua
-- Clandestine point work panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Clandestine = LifeRP.Core.Extend("menus").To("clandestine")
local Shared = Clandestine.Category().Shared

local COLUMN_HEIGHT = 340
local INFO_WIDTH = 300

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildClandestine(scroll, data)
    local content = Shared.makeScrollContent(scroll)
    UI.Heading(content, "Clandestine market", "Restricted merchandise is rejected by common commerce. Sell it only near a clandestine point if you meet the requirements.")

    local columns = vgui.Create("DPanel", content)
    columns:Dock(TOP)
    columns:SetTall(COLUMN_HEIGHT)
    columns:DockMargin(0, 0, 0, UI.Spacing.sm)
    columns.Paint = function() end

    local infoPanel = UI.Card(columns)
    infoPanel:Dock(LEFT)
    infoPanel:SetWide(INFO_WIDTH)
    infoPanel:DockMargin(0, 0, UI.Spacing.sm, 0)
    local infoTitle = UI.Label(infoPanel, "CLANDESTINE POINT", "LifeRP.Subtitle", UI.Theme.danger)
    infoTitle:Dock(TOP)
    infoTitle:SetTall(20)
    local infoStatus = UI.Label(infoPanel, "Loading...", "DermaDefault", UI.Theme.muted)
    infoStatus:Dock(TOP)
    infoStatus:SetTall(60)
    local goodsScroll = UI.Scroll(infoPanel)
    goodsScroll:Dock(FILL)
    local goodsRows = UI.FillScroll(goodsScroll)

    local invPanel = UI.Card(columns)
    invPanel:Dock(FILL)
    local invHead = UI.Toolbar(invPanel)
    local invTitle = UI.Label(invHead, "YOUR CONTRABAND", "LifeRP.Subtitle", UI.Theme.accent)
    invTitle:Dock(FILL)
    local refresh = UI.Button(invHead, "Refresh", function() UI.RefreshWorkPanel("clandestine") end)
    refresh:Dock(RIGHT)
    refresh:SetWide(86)
    local invScroll = UI.Scroll(invPanel)
    invScroll:Dock(FILL)
    local invRows = UI.FillScroll(invScroll)

    local receipt = UI.State.clandestineReceipt
    local receiptPanel = UI.Card(content, receipt and UI.Theme.accent or UI.Theme.border)
    receiptPanel:Dock(TOP)
    receiptPanel:SetTall(70)
    local receiptLabel = UI.Label(receiptPanel, receipt and string.format(
        "Clandestine receipt  |  %s  |  %d x %s  |  unit %s  |  total %s  |  cash %s  |  ledger #%s  |  %s",
        tostring(receipt.pointName), tonumber(receipt.quantity) or 0, tostring(receipt.itemName),
        UI.Money(tonumber(receipt.unitPrice) or 0), UI.Money(tonumber(receipt.total) or 0),
        UI.Money(tonumber(receipt.cashAfter) or 0), tostring(receipt.ledgerId or "-"),
        os.date("%H:%M:%S", tonumber(receipt.at) or os.time()))
        or "No clandestine sale receipt yet.", "DermaDefault", receipt and UI.Theme.text or UI.Theme.muted)
    receiptLabel:Dock(FILL)

    Core.Request("economy.clandestineInfo", {}, function(result)
        if not IsValid(goodsRows) then return end
        if not result.ok then infoStatus:SetText(result.error and result.error.message or "Unavailable.") return end
        local info = result.data
        infoStatus:SetText(string.format("%s  |  %d configured good(s)  |  range %d m\nPoint: %s",
            info.isNear and "NEAR A CLANDESTINE POINT" or (info.near and "IN RANGE" or "FIND A CLANDESTINE POINT"),
            #(info.goods or {}), tonumber(info.range) or 0,
            info.near and tostring((function()
                for _, p in ipairs(info.points or {}) do if p.id == info.near then return p.name end end
                return info.near
            end)()) or "none nearby"))
        infoStatus:SetTextColor(info.isNear and UI.Theme.accent or UI.Theme.danger)
        local priceById = {}
        for _, good in ipairs(info.goods or {}) do
            priceById[good.itemId] = good
            local row = UI.Card(goodsRows)
            row:Dock(TOP)
            row:SetTall(54)
            row:DockMargin(0, 0, 0, UI.Spacing.xs)
            local label = UI.Label(row, string.format("%s (%s)\nPrice %s / unit  |  Requires: %s",
                tostring(good.label or good.name), tostring(good.itemId), UI.Money(tonumber(good.price) or 0),
                #(good.requirements or {}) > 0 and table.concat(good.requirements, ", ") or "any job"),
                "LifeRP.Small", UI.Theme.text)
            label:Dock(FILL)
        end
        if #(info.goods or {}) == 0 then
            local none = UI.Label(goodsRows, "No restricted goods configured.", "DermaDefault", UI.Theme.muted)
            none:Dock(TOP)
            none:SetTall(18)
        end

        Core.Request("inventory.snapshot", {}, function(snap)
            if not IsValid(invRows) or not snap.ok then return end
            local allowed = {}
            for _, c in ipairs(snap.data.containers or {}) do allowed[c.id] = true end
            local shown = 0
            for _, item in ipairs(snap.data.items or {}) do
                local good = priceById[item.definitionId]
                if good and allowed[item.containerId] then
                    shown = shown + 1
                    local row = UI.ItemRow(invRows)
                    row:SetTall(46)
                    row:SetTitle(string.format("%s x%d  |  %s each  |  total %s",
                        tostring(good.label or item.name), tonumber(item.quantity) or 1, UI.Money(tonumber(good.price) or 0),
                        UI.Money((tonumber(good.price) or 0) * (tonumber(item.quantity) or 1))))
                    local sellOne = UI.Button(row, "Sell 1", function()
                        Core.Request("economy.clandestineSell", { itemId = item.id, quantity = 1, requestId = UI.RequestId() }, function(res)
                            if not res.ok then UI.Notify(res.error and res.error.message or "Sale rejected.", "error") return end
                            UI.State.clandestineReceipt = res.data
                            UI.Notify("Clandestine sale completed.", "success")
                            UI.RefreshWorkPanel("clandestine")
                        end)
                    end, "primary")
                    row:AddAction(sellOne, 64)
                    local sellAll = UI.Button(row, "Sell all", function()
                        Core.Request("economy.clandestineSell", { itemId = item.id, quantity = tonumber(item.quantity) or 1, requestId = UI.RequestId() }, function(res)
                            if not res.ok then UI.Notify(res.error and res.error.message or "Sale rejected.", "error") return end
                            UI.State.clandestineReceipt = res.data
                            UI.Notify("Clandestine sale completed.", "success")
                            UI.RefreshWorkPanel("clandestine")
                        end)
                    end)
                    row:AddAction(sellAll, 70)
                end
            end
            if shown == 0 then
                local none = UI.Label(invRows, "No restricted merchandise in your carried containers.", "DermaDefault", UI.Theme.muted)
                none:Dock(TOP)
                none:SetTall(20)
            end
        end)
    end)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================


Shared.buildClandestine = buildClandestine
-- =========================================================================================================
-- Registration
-- =========================================================================================================

Clandestine.Start(function(ctx)
    UI.RegisterWorkPanel("clandestine", { title = "Clandestine Point", build = Shared.buildClandestine })
end)
