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


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildClandestine(scroll, data)
    local content = Shared.makeScrollContent(scroll, 740, 520)
    local width = content:GetWide()
    UI.PageHeading(content, "Clandestine market", "Restricted merchandise is rejected by common commerce. Sell it only near a clandestine point if you meet the requirements.", width)

    local infoPanel = UI.Panel(content, 4, 96, 300, 340, UI.Theme.border)
    local infoTitle = UI.Label(infoPanel, "CLANDESTINE POINT", "LifeRP.Subtitle", UI.Theme.danger)
    infoTitle:SetPos(12, 8); infoTitle:SetSize(276, 20)
    local infoStatus = UI.Label(infoPanel, "Loading...", "DermaDefault", UI.Theme.muted)
    infoStatus:SetPos(12, 34); infoStatus:SetSize(276, 60)
    local goodsScroll = UI.CreateScroll(infoPanel)
    goodsScroll:SetPos(8, 100); goodsScroll:SetSize(284, 228)

    local invPanel = UI.Panel(content, 316, 96, 420, 340, UI.Theme.border)
    local invTitle = UI.Label(invPanel, "YOUR CONTRABAND", "LifeRP.Subtitle", UI.Theme.accent)
    invTitle:SetPos(12, 8); invTitle:SetSize(260, 20)
    local refresh = UI.Button(invPanel, "Refresh", function() UI.RefreshWorkPanel("clandestine") end)
    refresh:SetPos(322, 6); refresh:SetSize(86, 26)
    local invScroll = UI.CreateScroll(invPanel)
    invScroll:SetPos(8, 40); invScroll:SetSize(404, 288)

    local receipt = UI.State.clandestineReceipt
    local receiptPanel = UI.Panel(content, 4, 448, 732, 70, receipt and UI.Theme.accent or UI.Theme.border)
    local receiptLabel = UI.Label(receiptPanel, receipt and string.format(
        "Clandestine receipt  |  %s  |  %d x %s  |  unit %s  |  total %s  |  cash %s  |  ledger #%s  |  %s",
        tostring(receipt.pointName), tonumber(receipt.quantity) or 0, tostring(receipt.itemName),
        UI.Money(tonumber(receipt.unitPrice) or 0), UI.Money(tonumber(receipt.total) or 0),
        UI.Money(tonumber(receipt.cashAfter) or 0), tostring(receipt.ledgerId or "-"),
        os.date("%H:%M:%S", tonumber(receipt.at) or os.time()))
        or "No clandestine sale receipt yet.", "DermaDefault", receipt and UI.Theme.text or UI.Theme.muted)
    receiptLabel:SetPos(12, 10); receiptLabel:SetSize(708, 50)

    Core.Request("economy.clandestineInfo", {}, function(result)
        if not IsValid(goodsScroll) then return end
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
        local goodsCanvas = goodsScroll:GetCanvas()
        local y = 0
        local priceById = {}
        for _, good in ipairs(info.goods or {}) do
            priceById[good.itemId] = good
            local row = UI.Panel(goodsCanvas, 0, y, 264, 54, UI.Theme.border)
            local label = UI.Label(row, string.format("%s (%s)\nPrice %s / unit  |  Requires: %s",
                tostring(good.label or good.name), tostring(good.itemId), UI.Money(tonumber(good.price) or 0),
                #(good.requirements or {}) > 0 and table.concat(good.requirements, ", ") or "any job"),
                "LifeRP.Small", UI.Theme.text)
            label:SetPos(8, 6); label:SetSize(248, 42)
            y = y + 60
        end
        if #(info.goods or {}) == 0 then
            local none = UI.Label(goodsCanvas, "No restricted goods configured.", "DermaDefault", UI.Theme.muted)
            none:SetPos(6, 6); none:SetSize(250, 18)
        end
        goodsCanvas:SetTall(math.max(40, y + 4))

        Core.Request("inventory.snapshot", {}, function(snap)
            if not IsValid(invScroll) or not snap.ok then return end
            local allowed = {}
            for _, c in ipairs(snap.data.containers or {}) do allowed[c.id] = true end
            local invCanvas = invScroll:GetCanvas()
            local iy = 0
            local shown = 0
            for _, item in ipairs(snap.data.items or {}) do
                local good = priceById[item.definitionId]
                if good and allowed[item.containerId] then
                    shown = shown + 1
                    local row = UI.Panel(invCanvas, 0, iy, 384, 46, UI.Theme.border)
                    local label = UI.Label(row, string.format("%s x%d  |  %s each  |  total %s",
                        tostring(good.label or item.name), tonumber(item.quantity) or 1, UI.Money(tonumber(good.price) or 0),
                        UI.Money((tonumber(good.price) or 0) * (tonumber(item.quantity) or 1))),
                        "DermaDefault", UI.Theme.text)
                    label:SetPos(8, 12); label:SetSize(240, 20)
                    local sellOne = UI.Button(row, "Sell 1", function()
                        Core.Request("economy.clandestineSell", { itemId = item.id, quantity = 1, requestId = UI.RequestId() }, function(res)
                            if not res.ok then UI.Notify(res.error and res.error.message or "Sale rejected.", "error") return end
                            UI.State.clandestineReceipt = res.data
                            UI.Notify("Clandestine sale completed.", "success")
                            UI.RefreshWorkPanel("clandestine")
                        end)
                    end, "primary")
                    sellOne:SetPos(250, 9); sellOne:SetSize(64, 28)
                    local sellAll = UI.Button(row, "Sell all", function()
                        Core.Request("economy.clandestineSell", { itemId = item.id, quantity = tonumber(item.quantity) or 1, requestId = UI.RequestId() }, function(res)
                            if not res.ok then UI.Notify(res.error and res.error.message or "Sale rejected.", "error") return end
                            UI.State.clandestineReceipt = res.data
                            UI.Notify("Clandestine sale completed.", "success")
                            UI.RefreshWorkPanel("clandestine")
                        end)
                    end)
                    sellAll:SetPos(320, 9); sellAll:SetSize(58, 28)
                    iy = iy + 52
                end
            end
            if shown == 0 then
                local none = UI.Label(invCanvas, "No restricted merchandise in your carried containers.", "DermaDefault", UI.Theme.muted)
                none:SetPos(6, 6); none:SetSize(380, 20)
            end
            invCanvas:SetTall(math.max(40, iy + 4))
        end)
    end)
    content:SetTall(530)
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
