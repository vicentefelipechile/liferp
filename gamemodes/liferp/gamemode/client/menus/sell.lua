-- =========================================================================================================
-- LifeRP / client/menus/sell.lua
-- Buyer point work panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Sell = LifeRP.Core.Extend("menus").To("sell")
local Shared = Sell.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function loadSellData()
    sellLoadToken = sellLoadToken + 1
    local token = sellLoadToken
    local pending = 2
    local function done()
        pending = pending - 1
        if pending > 0 or token ~= sellLoadToken then return end
        if IsValid(UI.MainFrame) and UI.CurrentMainTab == "sell" then UI.RefreshWorkPanel("sell") end
    end
    Core.Request("economy.buyers", {}, function(result)
        if token == sellLoadToken and result.ok then
            UI.State.buyers = result.data.buyers or {}
            UI.State.buyersMap = result.data.map
            if result.data.firstIncome then UI.State.firstIncome = result.data.firstIncome end
        end
        done()
    end)
    Core.Request("inventory.snapshot", {}, function(result)
        if token == sellLoadToken and result.ok then UI.State.sellSnapshot = result.data end
        done()
    end)
end
local function buildSell(scroll)
    local content = Shared.makeScrollContent(scroll, 740, 260)
    local width = content:GetWide()
    local refresh = UI.Button(content, "Refresh market", function()
        UI.State.buyers = nil
        UI.State.sellSnapshot = nil
        loadSellData()
    end)
    refresh:SetPos(4, 4)
    refresh:SetSize(150, 30)

    local first = UI.State.firstIncome
    local firstText
    if first and tonumber(first.firstIncomeAt) then
        firstText = string.format("First income: %.2f min after first activity (%s)", tonumber(first.minutes) or 0, U.DateStamp(first.firstIncomeAt))
    elseif first and tonumber(first.firstActivityAt) then
        firstText = "First activity recorded; no income yet (salaries excluded)."
    else
        firstText = "Collect a resource to start the first-income timer (salaries excluded)."
    end
    local info = UI.Label(content, firstText, "DermaDefault", UI.Theme.muted)
    info:SetPos(162, 8)
    info:SetSize(width - 170, 22)

    local y = 42
    if UI.State.buyers == nil or UI.State.sellSnapshot == nil then
        local loading = UI.Label(content, "Loading buyers and inventory...", "DermaDefault", UI.Theme.muted)
        loading:SetPos(8, y)
        loading:SetSize(width - 16, 22)
        loadSellData()
        return
    end

    local receipt = UI.State.lastReceipt
    if receipt then
        local panel = UI.Panel(content, 4, y, width - 12, 74, UI.Theme.accent)
        local title = UI.Label(panel, "Receipt #" .. tostring(receipt.requestId or receipt.at or ""), "LifeRP.Subtitle", UI.Theme.text)
        title:SetPos(10, 4)
        title:SetSize(width - 160, 22)
        local detail = string.format("%d x %s sold to %s at %s each = %s | balance %s",
            tonumber(receipt.quantity) or 0, tostring(receipt.itemName), tostring(receipt.buyerName),
            UI.Money(tonumber(receipt.unitPrice) or 0),
            UI.Money(tonumber(receipt.amount) or 0),
            UI.Money(tonumber(receipt.balance) or 0))
        local detailLabel = UI.Label(panel, detail, "DermaDefault", UI.Theme.text)
        detailLabel:SetPos(10, 26)
        detailLabel:SetSize(width - 160, 20)
        local minutes = tonumber(receipt.minutesToFirstIncome)
        local timeLabel = UI.Label(panel, minutes and string.format("Minutes to first income (excluding salaries): %.2f", minutes) or "", "LifeRP.Small", UI.Theme.muted)
        timeLabel:SetPos(10, 48)
        timeLabel:SetSize(width - 160, 18)
        y = y + 84
    end

    local buyers = UI.State.buyers or {}
    if #buyers == 0 then
        local empty = UI.EmptyState(content, "No buyers on this map", "An administrator can configure buyers from the admin panel.", width, 64)
        empty:SetPos(4, y)
        content:SetTall(y + 80)
        return
    end

    local snapshot = UI.State.sellSnapshot or {}
    local allowed = {}
    for _, container in ipairs(snapshot.containers or {}) do allowed[container.id] = true end
    local bagItems = {}
    for _, item in ipairs(snapshot.items or {}) do
        if allowed[item.containerId] and (tonumber(item.quantity) or 0) > 0 then
            bagItems[#bagItems + 1] = item
        end
    end
    local playerPos = LocalPlayer() and LocalPlayer():GetPos() or Vector(0, 0, 0)

    for _, buyer in ipairs(buyers) do
        local goods = buyer.items or {}
        local rowHeight = 42 + math.max(1, #goods) * 42
        local panel = UI.Panel(content, 4, y, width - 12, rowHeight)
        local name = UI.Label(panel, string.format("%s   |   %s", tostring(buyer.name), Shared.directionText(playerPos, buyer)),
            "LifeRP.Subtitle", UI.Theme.text)
        name:SetPos(10, 6)
        name:SetSize(width - 160, 22)
        local hint = UI.Label(panel, "Walk within reach and sell items from your bag.", "LifeRP.Small", UI.Theme.muted)
        hint:SetPos(10, 26)
        hint:SetSize(width - 160, 16)
        local gy = 42
        for _, good in ipairs(goods) do
            local label = UI.Label(panel, string.format("%s: %s each", tostring(good.itemName), UI.Money(tonumber(good.price) or 0)),
                "DermaDefault", UI.Theme.text)
            label:SetPos(10, gy + 4)
            label:SetSize(230, 20)
            local stacks = {}
            for _, item in ipairs(bagItems) do
                if item.definitionId == good.itemId then stacks[#stacks + 1] = item end
            end
            if #stacks == 0 then
                local none = UI.Label(panel, "No " .. tostring(good.itemName) .. " in bag.", "DermaDefault", UI.Theme.muted)
                none:SetPos(250, gy + 4)
                none:SetSize(width - 430, 20)
            else
                local stack = stacks[1]
                local have = UI.Label(panel, string.format("In bag: %d", tonumber(stack.quantity) or 0), "DermaDefault", UI.Theme.muted)
                have:SetPos(250, gy + 4)
                have:SetSize(120, 20)
                local function sell(quantity)
                    local requestId = string.format("sell_%d_%d_%d", LocalPlayer():EntIndex(), os.time(), math.random(100000, 999999))
                    Core.Request("economy.sellToBuyer", {
                        buyerId = buyer.id, itemId = stack.id, quantity = quantity, requestId = requestId,
                    }, function(result)
                        if not result.ok then
                            UI.Notify(result.error and result.error.message or "Sale failed.", "error")
                            return
                        end
                        UI.State.lastReceipt = result.data
                        UI.Notify(string.format("Receipt: sold %d %s for %s.",
                            tonumber(result.data.quantity) or 0, tostring(result.data.itemName),
                            UI.Money(tonumber(result.data.amount) or 0)), "success")
                        UI.State.sellSnapshot = nil
                        loadSellData()
                    end)
                end
                local one = UI.Button(panel, "Sell 1", function() sell(1) end, "primary")
                one:SetPos(width - 292, gy + 2)
                one:SetSize(86, 28)
                one:SetEnabled((tonumber(stack.quantity) or 0) > 0)
                local all = UI.Button(panel, "Sell all (" .. tostring(stack.quantity) .. ")", function() sell(tonumber(stack.quantity) or 1) end)
                all:SetPos(width - 198, gy + 2)
                all:SetSize(150, 28)
                all:SetEnabled((tonumber(stack.quantity) or 0) > 0)
            end
            gy = gy + 42
        end
        y = y + rowHeight + 8
    end
    content:SetTall(y + 8)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

sellLoadToken = 0

Shared.buildSell = buildSell
-- =========================================================================================================
-- Registration
-- =========================================================================================================

Sell.Start(function(ctx)
    UI.RegisterWorkPanel("sell", { title = "Buyer Point", build = Shared.buildSell })
end)
