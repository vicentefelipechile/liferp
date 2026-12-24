-- =========================================================================================================
-- LifeRP / client/menus/trade.lua
-- Trade terminal work panel.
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

local Trade = LifeRP.Core.Extend("menus").To("trade")
local Shared = Trade.Category().Shared

local COLUMN_HEIGHT = 300
local COLUMN_WIDTH = 356

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function itemList(panel, participant, editable, trade)
    if #(participant.items or {}) == 0 then
        local none = UI.Label(panel, "No items offered.", "DermaDefault", UI.Theme.muted)
        none:Dock(TOP)
        none:SetTall(20)
        return
    end
    for _, item in ipairs(participant.items) do
        local row = UI.ItemRow(panel)
        row:SetTall(32)
        row:SetTitle(string.format("%s x%d", tostring(item.name), tonumber(item.quantity) or 1))
        if editable then
            local remove = UI.Button(row, "Remove", function()
                Core.Request("economy.tradeOffer", { tradeId = trade.tradeId, removeItems = { item.instanceId } }, function(res)
                    if not res.ok then UI.Notify(res.error and res.error.message or "Could not update offer.", "error") end
                end)
            end, "danger")
            row:AddAction(remove, 70)
        end
    end
end

local function buildTrade(scroll)
    local content = Shared.makeScrollContent(scroll)
    UI.Heading(content, "Secure trade", "Offer items and cash to a nearby player. Any change invalidates both acceptances; confirmation is all-or-nothing.")

    local trade = UI.State.trade
    local active = trade and trade.status == Enums.TradeStatus.OPEN
    local receipt = UI.State.tradeReceipt

    if active then
        local mySteam = LocalPlayer() and LocalPlayer():SteamID64() or ""
        local mine, theirs
        for _, participant in ipairs(trade.participants or {}) do
            if participant.steamid == mySteam then mine = participant else theirs = participant end
        end
        if not mine or not theirs then
            local missing = UI.Label(content, "Waiting for trade participants...", "DermaDefault", UI.Theme.muted)
            missing:Dock(TOP)
            missing:SetTall(22)
            return
        end

        local columns = vgui.Create("DPanel", content)
        columns:Dock(TOP)
        columns:SetTall(COLUMN_HEIGHT)
        columns:DockMargin(0, 0, 0, UI.Spacing.sm)
        columns.Paint = function() end

        local minePanel = UI.Card(columns)
        minePanel:Dock(LEFT)
        minePanel:SetWide(COLUMN_WIDTH)
        minePanel:DockMargin(0, 0, UI.Spacing.sm, 0)
        local mineTitle = UI.Label(minePanel, "YOUR OFFER", "LifeRP.Subtitle", UI.Theme.accent)
        mineTitle:Dock(TOP)
        mineTitle:SetTall(20)
        local cashRow = UI.Toolbar(minePanel)
        local cashEntry = UI.TextEntry(cashRow)
        cashEntry:SetWide(110)
        cashEntry:SetPlaceholderText("Cash")
        cashEntry:SetText(tostring(mine.cash or 0))
        local setCash = UI.Button(cashRow, "Set cash", function()
            local amount = tonumber(cashEntry:GetValue())
            if not amount or amount < 0 or amount ~= math.floor(amount) then UI.Notify("Invalid cash amount.", "error") return end
            Core.Request("economy.tradeOffer", { tradeId = trade.tradeId, cash = amount }, function(res)
                if not res.ok then UI.Notify(res.error and res.error.message or "Could not set cash.", "error") end
            end)
        end)
        setCash:SetWide(90)
        local cashNow = UI.Label(cashRow, "Offered cash: " .. UI.Money(tonumber(mine.cash) or 0), "DermaDefault", UI.Theme.text)
        cashNow:Dock(FILL)
        itemList(minePanel, mine, true, trade)
        local addTitle = UI.Label(minePanel, "ADD FROM BAG", "LifeRP.Small", UI.Theme.muted)
        addTitle:Dock(TOP)
        addTitle:SetTall(14)
        local bagList = UI.Scroll(minePanel)
        bagList:Dock(FILL)
        local bagRows = UI.FillScroll(bagList)
        Core.Request("inventory.snapshot", {}, function(result)
            if not IsValid(bagRows) or not result.ok then return end
            local offered = {}
            for _, item in ipairs(mine.items or {}) do offered[item.instanceId] = true end
            local allowed = {}
            for _, container in ipairs(result.data.containers or {}) do allowed[container.id] = true end
            local shown = 0
            for _, item in ipairs(result.data.items or {}) do
                if allowed[item.containerId] and not offered[item.id] and shown < 3 then
                    shown = shown + 1
                    local row = UI.ItemRow(bagRows)
                    row:SetTall(36)
                    row:SetTitle(string.format("%s x%d", tostring(item.name), tonumber(item.quantity) or 1))
                    local add = UI.Button(row, "Offer", function()
                        Core.Request("economy.tradeOffer", { tradeId = trade.tradeId, addItems = { item.id } }, function(res)
                            if not res.ok then UI.Notify(res.error and res.error.message or "Could not offer item.", "error") end
                        end)
                    end, "primary")
                    row:AddAction(add, 54)
                end
            end
            if shown == 0 then
                local none = UI.Label(bagRows, "No more bag items available.", "DermaDefault", UI.Theme.muted)
                none:Dock(TOP)
                none:SetTall(18)
            end
        end)

        local theirsPanel = UI.Card(columns)
        theirsPanel:Dock(FILL)
        local theirsTitle = UI.Label(theirsPanel, "THEIR OFFER - " .. string.upper(tostring(theirs.name)), "LifeRP.Subtitle", UI.Theme.accent)
        theirsTitle:Dock(TOP)
        theirsTitle:SetTall(20)
        local theirCash = UI.Label(theirsPanel, "Offered cash: " .. UI.Money(tonumber(theirs.cash) or 0), "DermaDefault", UI.Theme.text)
        theirCash:Dock(TOP)
        theirCash:SetTall(20)
        itemList(theirsPanel, theirs, false, trade)

        local statusPanel = UI.Card(content, trade.bothAccepted and UI.Theme.accent or UI.Theme.border)
        statusPanel:Dock(TOP)
        statusPanel:SetTall(52)
        statusPanel:DockMargin(0, 0, 0, UI.Spacing.sm)
        local statusLabel = UI.Label(statusPanel, string.format(
            "Revision %d  |  You accepted: %s  |  %s accepted: %s  |  %s",
            tonumber(trade.revision) or 0, mine.accepted and "YES" or "NO", tostring(theirs.name),
            theirs.accepted and "YES" or "NO", trade.bothAccepted and "READY TO CONFIRM" or "BOTH MUST ACCEPT CURRENT OFFER"),
            "DermaDefault", trade.bothAccepted and UI.Theme.text or UI.Theme.muted)
        statusLabel:Dock(FILL)

        local actions = UI.Toolbar(content)
        local accept = UI.Button(actions, mine.accepted and "Accepted" or "Accept offer", function()
            Core.Request("economy.tradeAccept", { tradeId = trade.tradeId }, function(res)
                if not res.ok then UI.Notify(res.error and res.error.message or "Could not accept trade.", "error") end
            end)
        end, "primary")
        accept:SetWide(140)
        local confirm = UI.Button(actions, "Confirm trade", function()
            Core.Request("economy.tradeConfirm", { tradeId = trade.tradeId, requestId = UI.RequestId() }, function(res)
                if not res.ok then
                    UI.Notify(res.error and res.error.message or "Trade failed.", "error")
                    return
                end
                UI.State.tradeReceipt = res.data
                UI.Notify("Trade completed.", "success")
                UI.RefreshWorkPanel("trade")
            end)
        end, "primary")
        confirm:SetWide(140)
        confirm:SetEnabled(trade.bothAccepted == true)
        local cancel = UI.Button(actions, "Cancel trade", function()
            Core.Request("economy.tradeCancel", { tradeId = trade.tradeId }, function()
                UI.State.trade = nil
                UI.Notify("Trade canceled.", "info")
                UI.RefreshWorkPanel("trade")
            end)
        end, "danger")
        cancel:SetWide(140)
    else
        local columns = vgui.Create("DPanel", content)
        columns:Dock(TOP)
        columns:SetTall(COLUMN_HEIGHT)
        columns.Paint = function() end

        local startPanel = UI.Card(columns)
        startPanel:Dock(LEFT)
        startPanel:SetWide(COLUMN_WIDTH)
        startPanel:DockMargin(0, 0, UI.Spacing.sm, 0)
        local startTitle = UI.Label(startPanel, "START A TRADE", "LifeRP.Subtitle", UI.Theme.accent)
        startTitle:Dock(TOP)
        startTitle:SetTall(20)
        local rangeLabel = UI.Label(startPanel, "Searching nearby characters...", "LifeRP.Small", UI.Theme.muted)
        rangeLabel:Dock(TOP)
        rangeLabel:SetTall(16)
        local targetList = UI.Scroll(startPanel)
        targetList:Dock(FILL)
        local targetRows = UI.FillScroll(targetList)
        Core.Request("economy.payTargets", {}, function(result)
            if not IsValid(targetRows) then return end
            targetRows:Clear()
            if not result.ok then rangeLabel:SetText(result.error and result.error.message or "Unavailable.") return end
            rangeLabel:SetText(string.format("Range %d m  |  %d nearby", tonumber(result.data.range) or 0, #(result.data.targets or {})))
            if #(result.data.targets or {}) == 0 then
                local none = UI.Label(targetRows, "No other characters nearby.", "DermaDefault", UI.Theme.muted)
                none:Dock(TOP)
                none:SetTall(20)
                return
            end
            for _, target in ipairs(result.data.targets) do
                local row = UI.ItemRow(targetRows)
                row:SetTall(48)
                row:SetTitle(string.format("%s  |  %d m%s", tostring(target.name), tonumber(target.distance) or 0,
                    target.inRange and "" or " (too far)"))
                local btn = UI.Button(row, "Trade", function()
                    Core.Request("economy.tradeCreate", { targetSteam = target.steamid, targetCharacterId = target.characterId }, function(res)
                        if not res.ok then UI.Notify(res.error and res.error.message or "Could not start trade.", "error") return end
                        UI.State.trade = res.data
                        UI.RefreshWorkPanel("trade")
                    end)
                end, "primary")
                row:AddAction(btn, 78)
                btn:SetEnabled(target.inRange == true)
            end
        end)

        local infoPanel = UI.Card(columns)
        infoPanel:Dock(FILL)
        local infoTitle = UI.Label(infoPanel, receipt and "TRADE RECEIPT" or "HOW IT WORKS", "LifeRP.Subtitle", UI.Theme.accent)
        infoTitle:Dock(TOP)
        infoTitle:SetTall(20)
        local infoText
        if receipt then
            local itemsA, itemsB = {}, {}
            for _, item in ipairs(receipt.itemsFromAToB or {}) do itemsA[#itemsA + 1] = item.name .. " x" .. tostring(item.quantity) end
            for _, item in ipairs(receipt.itemsFromBToA or {}) do itemsB[#itemsB + 1] = item.name .. " x" .. tostring(item.quantity) end
            infoText = string.format(
                "%s traded with %s  |  %s\n%s gave: %s + %s cash\n%s gave: %s + %s cash\nResulting cash: %s %s / %s %s\nLedger #%s  |  Request %s",
                tostring(receipt.playerA and receipt.playerA.name), tostring(receipt.playerB and receipt.playerB.name),
                os.date("%H:%M:%S", tonumber(receipt.at) or os.time()),
                tostring(receipt.playerA and receipt.playerA.name), #itemsA > 0 and table.concat(itemsA, ", ") or "no items", UI.Money(tonumber(receipt.cashFromA) or 0),
                tostring(receipt.playerB and receipt.playerB.name), #itemsB > 0 and table.concat(itemsB, ", ") or "no items", UI.Money(tonumber(receipt.cashFromB) or 0),
                tostring(receipt.playerA and receipt.playerA.name), UI.Money(tonumber(receipt.cashAfterA) or 0),
                tostring(receipt.playerB and receipt.playerB.name), UI.Money(tonumber(receipt.cashAfterB) or 0),
                tostring(receipt.ledgerId or "-"), tostring(receipt.requestId))
        else
            infoText = "1. Select a nearby player and start a trade.\n2. Both build an offer of bag items and cash.\n3. Any change raises the revision and clears both acceptances.\n4. Both press Accept on the same revision.\n5. Confirm revalidates distance, identity, ownership, capacity and funds; everything applies atomically or nothing changes."
        end
        local infoLabel = UI.Label(infoPanel, infoText, "DermaDefault", UI.Theme.muted)
        infoLabel:Dock(FILL)
    end

    if receipt and active then
        local receiptPanel = UI.Card(content, UI.Theme.accent)
        receiptPanel:Dock(TOP)
        receiptPanel:SetTall(42)
        local rlabel = UI.Label(receiptPanel, string.format("Trade #%s completed | ledger #%s | cash %s / %s",
            tostring(receipt.tradeId), tostring(receipt.ledgerId or "-"),
            UI.Money(tonumber(receipt.cashAfterA) or 0), UI.Money(tonumber(receipt.cashAfterB) or 0)),
            "LifeRP.Small", UI.Theme.text)
        rlabel:Dock(FILL)
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================


Shared.buildTrade = buildTrade
-- =========================================================================================================
-- Registration
-- =========================================================================================================

Trade.Start(function(ctx)
    UI.RegisterWorkPanel("trade", { title = "Trade Terminal", build = Shared.buildTrade })
end)
