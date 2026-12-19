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


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildTrade(scroll)
    local content = Shared.makeScrollContent(scroll, 740, 560)
    local width = content:GetWide()
    UI.PageHeading(content, "Secure trade", "Offer items and cash to a nearby player. Any change invalidates both acceptances; confirmation is all-or-nothing.", width)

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
            missing:SetPos(8, 100); missing:SetSize(width - 16, 22)
            return
        end
        local function itemList(panel, participant, editable, yStart)
            local y = yStart
            if #(participant.items or {}) == 0 then
                local none = UI.Label(panel, "No items offered.", "DermaDefault", UI.Theme.muted)
                none:SetPos(12, y); none:SetSize(340, 20)
                return y + 26
            end
            for _, item in ipairs(participant.items) do
                local row = UI.Panel(panel, 8, y, 340, 32, UI.Theme.border)
                local label = UI.Label(row, string.format("%s x%d", tostring(item.name), tonumber(item.quantity) or 1),
                    "DermaDefault", UI.Theme.text)
                label:SetPos(8, 6); label:SetSize(230, 18)
                if editable then
                    local remove = UI.Button(row, "Remove", function()
                        Core.Request("economy.tradeOffer", { tradeId = trade.tradeId, removeItems = { item.instanceId } }, function(res)
                            if not res.ok then UI.Notify(res.error and res.error.message or "Could not update offer.", "error") end
                        end)
                    end, "danger")
                    remove:SetPos(286, 3); remove:SetSize(50, 26)
                end
                y = y + 38
            end
            return y
        end

        local minePanel = UI.Panel(content, 4, 96, 356, 300, UI.Theme.border)
        local mineTitle = UI.Label(minePanel, "YOUR OFFER", "LifeRP.Subtitle", UI.Theme.accent)
        mineTitle:SetPos(12, 8); mineTitle:SetSize(200, 20)
        local cashEntry = UI.TextEntry(minePanel)
        cashEntry:SetPos(12, 36); cashEntry:SetSize(110, 30); cashEntry:SetPlaceholderText("Cash")
        cashEntry:SetText(tostring(mine.cash or 0))
        local setCash = UI.Button(minePanel, "Set cash", function()
            local amount = tonumber(cashEntry:GetValue())
            if not amount or amount < 0 or amount ~= math.floor(amount) then UI.Notify("Invalid cash amount.", "error") return end
            Core.Request("economy.tradeOffer", { tradeId = trade.tradeId, cash = amount }, function(res)
                if not res.ok then UI.Notify(res.error and res.error.message or "Could not set cash.", "error") end
            end)
        end)
        setCash:SetPos(130, 36); setCash:SetSize(90, 30)
        local cashNow = UI.Label(minePanel, "Offered cash: " .. UI.Money(tonumber(mine.cash) or 0), "DermaDefault", UI.Theme.text)
        cashNow:SetPos(230, 42); cashNow:SetSize(116, 20)
        local yMine = itemList(minePanel, mine, true, 76)
        local addTitle = UI.Label(minePanel, "ADD FROM BAG", "LifeRP.Small", UI.Theme.muted)
        addTitle:SetPos(12, yMine); addTitle:SetSize(200, 14)
        local bagList = UI.Panel(minePanel, 8, yMine + 18, 340, 128, UI.Theme.border)
        local bagY = 6
        Core.Request("inventory.snapshot", {}, function(result)
            if not IsValid(bagList) or not result.ok then return end
            local offered = {}
            for _, item in ipairs(mine.items or {}) do offered[item.instanceId] = true end
            local allowed = {}
            for _, container in ipairs(result.data.containers or {}) do allowed[container.id] = true end
            local shown = 0
            for _, item in ipairs(result.data.items or {}) do
                if allowed[item.containerId] and not offered[item.id] and shown < 3 then
                    shown = shown + 1
                    local row = UI.Panel(bagList, 4, bagY, 330, 36, UI.Theme.border)
                    local label = UI.Label(row, string.format("%s x%d", tostring(item.name), tonumber(item.quantity) or 1),
                        "DermaDefault", UI.Theme.text)
                    label:SetPos(8, 8); label:SetSize(220, 18)
                    local add = UI.Button(row, "Offer", function()
                        Core.Request("economy.tradeOffer", { tradeId = trade.tradeId, addItems = { item.id } }, function(res)
                            if not res.ok then UI.Notify(res.error and res.error.message or "Could not offer item.", "error") end
                        end)
                    end, "primary")
                    add:SetPos(270, 4); add:SetSize(54, 28)
                    bagY = bagY + 40
                end
            end
            if shown == 0 then
                local none = UI.Label(bagList, "No more bag items available.", "DermaDefault", UI.Theme.muted)
                none:SetPos(8, 8); none:SetSize(310, 18)
            end
        end)

        local theirsPanel = UI.Panel(content, 380, 96, 356, 300, UI.Theme.border)
        local theirsTitle = UI.Label(theirsPanel, "THEIR OFFER - " .. string.upper(tostring(theirs.name)), "LifeRP.Subtitle", UI.Theme.accent)
        theirsTitle:SetPos(12, 8); theirsTitle:SetSize(332, 20)
        local theirCash = UI.Label(theirsPanel, "Offered cash: " .. UI.Money(tonumber(theirs.cash) or 0), "DermaDefault", UI.Theme.text)
        theirCash:SetPos(12, 36); theirCash:SetSize(332, 20)
        itemList(theirsPanel, theirs, false, 68)

        local statusPanel = UI.Panel(content, 4, 404, 732, 52, trade.bothAccepted and UI.Theme.accent or UI.Theme.border)
        local statusLabel = UI.Label(statusPanel, string.format(
            "Revision %d  |  You accepted: %s  |  %s accepted: %s  |  %s",
            tonumber(trade.revision) or 0, mine.accepted and "YES" or "NO", tostring(theirs.name),
            theirs.accepted and "YES" or "NO", trade.bothAccepted and "READY TO CONFIRM" or "BOTH MUST ACCEPT CURRENT OFFER"),
            "DermaDefault", trade.bothAccepted and UI.Theme.text or UI.Theme.muted)
        statusLabel:SetPos(12, 16); statusLabel:SetSize(708, 20)

        local accept = UI.Button(content, mine.accepted and "Accepted" or "Accept offer", function()
            Core.Request("economy.tradeAccept", { tradeId = trade.tradeId }, function(res)
                if not res.ok then UI.Notify(res.error and res.error.message or "Could not accept trade.", "error") end
            end)
        end, "primary")
        accept:SetPos(4, 466); accept:SetSize(140, 34)
        local confirm = UI.Button(content, "Confirm trade", function()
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
        confirm:SetPos(152, 466); confirm:SetSize(140, 34)
        confirm:SetEnabled(trade.bothAccepted == true)
        local cancel = UI.Button(content, "Cancel trade", function()
            Core.Request("economy.tradeCancel", { tradeId = trade.tradeId }, function()
                UI.State.trade = nil
                UI.Notify("Trade canceled.", "info")
                UI.RefreshWorkPanel("trade")
            end)
        end, "danger")
        cancel:SetPos(300, 466); cancel:SetSize(140, 34)
        content:SetTall(540)
    else
        local startPanel = UI.Panel(content, 4, 96, 356, 300, UI.Theme.border)
        local startTitle = UI.Label(startPanel, "START A TRADE", "LifeRP.Subtitle", UI.Theme.accent)
        startTitle:SetPos(12, 8); startTitle:SetSize(332, 20)
        local rangeLabel = UI.Label(startPanel, "Searching nearby characters...", "LifeRP.Small", UI.Theme.muted)
        rangeLabel:SetPos(12, 34); rangeLabel:SetSize(332, 16)
        local targetList = UI.Panel(startPanel, 8, 56, 340, 236, UI.Theme.border)
        Core.Request("economy.payTargets", {}, function(result)
            if not IsValid(targetList) then return end
            for _, child in ipairs(targetList:GetChildren()) do child:Remove() end
            if not result.ok then rangeLabel:SetText(result.error and result.error.message or "Unavailable.") return end
            rangeLabel:SetText(string.format("Range %d m  |  %d nearby", tonumber(result.data.range) or 0, #(result.data.targets or {})))
            if #(result.data.targets or {}) == 0 then
                local none = UI.Label(targetList, "No other characters nearby.", "DermaDefault", UI.Theme.muted)
                none:SetPos(10, 10); none:SetSize(320, 20)
                return
            end
            local y = 8
            for _, target in ipairs(result.data.targets) do
                local row = UI.Panel(targetList, 8, y, 324, 48, UI.Theme.border)
                local label = UI.Label(row, string.format("%s  |  %d m%s", tostring(target.name), tonumber(target.distance) or 0,
                    target.inRange and "" or " (too far)"), "DermaDefault", UI.Theme.text)
                label:SetPos(10, 14); label:SetSize(210, 20)
                local btn = UI.Button(row, "Trade", function()
                    Core.Request("economy.tradeCreate", { targetSteam = target.steamid, targetCharacterId = target.characterId }, function(res)
                        if not res.ok then UI.Notify(res.error and res.error.message or "Could not start trade.", "error") return end
                        UI.State.trade = res.data
                        UI.RefreshWorkPanel("trade")
                    end)
                end, "primary")
                btn:SetPos(236, 10); btn:SetSize(78, 28)
                btn:SetEnabled(target.inRange == true)
                y = y + 54
            end
        end)

        local infoPanel = UI.Panel(content, 380, 96, 356, 300, UI.Theme.border)
        local infoTitle = UI.Label(infoPanel, receipt and "TRADE RECEIPT" or "HOW IT WORKS", "LifeRP.Subtitle", UI.Theme.accent)
        infoTitle:SetPos(12, 8); infoTitle:SetSize(332, 20)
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
        infoText = infoText:gsub("\n", "\n")
        local infoLabel = UI.Label(infoPanel, infoText, "DermaDefault", UI.Theme.muted)
        infoLabel:SetPos(12, 36); infoLabel:SetSize(332, 240)
        content:SetTall(470)
    end

    if receipt and active then
        local receiptPanel = UI.Panel(content, 4, 508, 732, 42, UI.Theme.accent)
        local rlabel = UI.Label(receiptPanel, string.format("Trade #%s completed | ledger #%s | cash %s / %s",
            tostring(receipt.tradeId), tostring(receipt.ledgerId or "-"),
            UI.Money(tonumber(receipt.cashAfterA) or 0), UI.Money(tonumber(receipt.cashAfterB) or 0)),
            "LifeRP.Small", UI.Theme.text)
        rlabel:SetPos(10, 12); rlabel:SetSize(712, 18)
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
