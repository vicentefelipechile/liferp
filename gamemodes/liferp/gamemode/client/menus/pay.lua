-- =========================================================================================================
-- LifeRP / client/menus/pay.lua
-- Payment terminal work panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Pay = LifeRP.Core.Extend("menus").To("pay")
local Shared = Pay.Category().Shared

local COLUMN_HEIGHT = 300
local TARGETS_WIDTH = 300

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildPay(scroll)
    local content = Shared.makeScrollContent(scroll)
    UI.Heading(content, "Direct payments", "Give cash to a nearby player. Review target, source and amount before confirming.")

    local selectedTarget, pendingQuote = UI.State._payTarget, UI.State._pendingPayQuote

    local columns = vgui.Create("DPanel", content)
    columns:Dock(TOP)
    columns:SetTall(COLUMN_HEIGHT)
    columns:DockMargin(0, 0, 0, UI.Spacing.sm)
    columns.Paint = function() end

    local targetsPanel = UI.Card(columns)
    targetsPanel:Dock(LEFT)
    targetsPanel:SetWide(TARGETS_WIDTH)
    targetsPanel:DockMargin(0, 0, UI.Spacing.sm, 0)
    local targetsHead = UI.Toolbar(targetsPanel)
    local targetsTitle = UI.Label(targetsHead, "NEARBY PLAYERS", "LifeRP.Subtitle", UI.Theme.accent)
    targetsTitle:Dock(FILL)
    local refresh = UI.Button(targetsHead, "Refresh", function() UI.RefreshWorkPanel("pay") end)
    refresh:Dock(RIGHT)
    refresh:SetWide(76)
    local rangeLabel = UI.Label(targetsPanel, "Searching nearby characters...", "LifeRP.Small", UI.Theme.muted)
    rangeLabel:Dock(TOP)
    rangeLabel:SetTall(16)
    local targetList = UI.Scroll(targetsPanel)
    targetList:Dock(FILL)
    local targetRows = UI.FillScroll(targetList)

    local payPanel = UI.Card(columns)
    payPanel:Dock(FILL)
    local payTitle = UI.Label(payPanel, "NEW PAYMENT", "LifeRP.Subtitle", UI.Theme.accent)
    payTitle:Dock(TOP)
    payTitle:SetTall(22)
    local targetSummary = UI.Label(payPanel, "Select a nearby player on the left.", "DermaDefault", UI.Theme.muted)
    targetSummary:Dock(TOP)
    targetSummary:SetTall(22)

    local fields = UI.Toolbar(payPanel)
    fields:SetTall(52)
    local sourceCol = vgui.Create("DPanel", fields)
    sourceCol:Dock(LEFT)
    sourceCol:SetWide(180)
    sourceCol.Paint = function() end
    local sourceLabel = UI.Label(sourceCol, "SOURCE", "LifeRP.Small", UI.Theme.muted)
    sourceLabel:Dock(TOP)
    sourceLabel:SetTall(14)
    local sourceCombo = UI.ComboBox(sourceCol)
    sourceCombo:Dock(TOP)
    sourceCombo:AddChoice("Cash in pocket", "cash")
    sourceCombo:AddChoice("Bank balance", "bank")
    sourceCombo:ChooseOptionID(1)
    local sourceKind = "cash"
    sourceCombo.OnSelect = function(_, _, value) sourceKind = value end

    local amountCol = vgui.Create("DPanel", fields)
    amountCol:Dock(LEFT)
    amountCol:SetWide(180)
    amountCol:DockMargin(UI.Spacing.md, 0, 0, 0)
    amountCol.Paint = function() end
    local amountLabel = UI.Label(amountCol, "AMOUNT", "LifeRP.Small", UI.Theme.muted)
    amountLabel:Dock(TOP)
    amountLabel:SetTall(14)
    local amountEntry = UI.TextEntry(amountCol)
    amountEntry:Dock(TOP)
    amountEntry:SetPlaceholderText("Amount")

    local balances = UI.Label(payPanel, string.format("Cash %s  |  Bank %s",
        UI.Money(UI.State.cash or UI.State.balance or 0), UI.Money(UI.State.bank or 0)), "DermaDefault", UI.Theme.text)
    balances:Dock(TOP)
    balances:SetTall(20)

    local review = UI.Button(payPanel, "Review payment", function()
        if not selectedTarget then UI.Notify("Select a nearby player first.", "error") return end
        local amount = tonumber(amountEntry:GetValue())
        if not amount or amount <= 0 or amount ~= math.floor(amount) then
            UI.Notify("Enter a positive integer amount.", "error")
            return
        end
        Core.Request("economy.payQuote", {
            targetSteam = selectedTarget.steamid, targetCharacterId = selectedTarget.characterId,
            amount = amount, source = sourceKind,
        }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not prepare payment.", "error")
                UI.RefreshWorkPanel("pay")
                return
            end
            pendingQuote = result.data
            UI.State._pendingPayQuote = result.data
            UI.RefreshWorkPanel("pay")
        end)
    end, "primary")
    review:Dock(TOP)
    review:SetTall(34)
    review:SetWide(180)
    local hint = UI.Label(payPanel, "The server revalidates distance, identity and funds when you confirm.", "LifeRP.Small", UI.Theme.muted)
    hint:Dock(TOP)
    hint:SetTall(32)

    local confirmPanel = UI.Card(payPanel, pendingQuote and UI.Theme.accent or UI.Theme.border)
    confirmPanel:Dock(BOTTOM)
    confirmPanel:SetTall(54)
    local confirmActions = UI.Toolbar(confirmPanel)
    confirmActions:Dock(RIGHT)
    confirmActions:SetWide(150)
    local confirm = UI.Button(confirmActions, "Confirm", function()
        if not pendingQuote then return end
        Core.Request("economy.payConfirm", { quoteId = pendingQuote.quoteId, requestId = UI.RequestId() }, function(result)
            pendingQuote = nil
            UI.State._pendingPayQuote = nil
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Payment failed.", "error")
                UI.RefreshWorkPanel("pay")
                return
            end
            UI.State.paymentReceipt = result.data
            UI.Notify(string.format("Payment sent: %s to %s.", UI.Money(tonumber(result.data.amount) or 0),
                tostring(result.data.to and result.data.to.name)), "success")
            UI.RefreshWorkPanel("pay")
        end)
    end, "primary")
    confirm:SetWide(68)
    confirm:SetEnabled(pendingQuote ~= nil)
    local cancel = UI.Button(confirmActions, "Cancel", function()
        if not pendingQuote then return end
        local quoteId = pendingQuote.quoteId
        pendingQuote = nil
        UI.State._pendingPayQuote = nil
        Core.Request("economy.payCancel", { quoteId = quoteId }, function()
            UI.Notify("Payment canceled.", "info")
            UI.RefreshWorkPanel("pay")
        end)
    end, "danger")
    cancel:SetWide(68)
    cancel:SetEnabled(pendingQuote ~= nil)
    local confirmLabel = UI.Label(confirmPanel, pendingQuote and string.format(
        "Pay %s  |  %s  |  from %s  |  Your %s -> %s  |  Their cash %s -> %s",
        tostring(pendingQuote.target.name), UI.Money(tonumber(pendingQuote.amount) or 0),
        tostring(pendingQuote.sourceLabel), UI.Money(tonumber(pendingQuote.sourceBalance) or 0),
        UI.Money(tonumber(pendingQuote.sourceAfter) or 0), UI.Money(tonumber(pendingQuote.targetBalance) or 0),
        UI.Money(tonumber(pendingQuote.targetAfter) or 0))
        or "Review a payment to see the confirmation breakdown.", "LifeRP.Small",
        pendingQuote and UI.Theme.text or UI.Theme.muted)
    confirmLabel:Dock(FILL)

    local receipt = UI.State.paymentReceipt
    local receiptPanel = UI.Card(content, receipt and UI.Theme.accent or UI.Theme.border)
    receiptPanel:Dock(TOP)
    receiptPanel:SetTall(86)
    local receiptTitle = UI.Label(receiptPanel, "PAYMENT RECEIPT", "LifeRP.Small", UI.Theme.accent)
    receiptTitle:Dock(TOP)
    receiptTitle:SetTall(16)
    local receiptLabel = UI.Label(receiptPanel, receipt and string.format(
        "%s  |  %s -> %s  |  Amount %s  |  Source %s  |  Ledger #%s\nFrom cash %s / bank %s  |  To cash %s / bank %s  |  Request %s",
        os.date("%H:%M:%S", tonumber(receipt.at) or os.time()),
        tostring(receipt.from and receipt.from.name), tostring(receipt.to and receipt.to.name),
        UI.Money(tonumber(receipt.amount) or 0), string.upper(tostring(receipt.source or "")),
        tostring(receipt.ledgerId), UI.Money(tonumber(receipt.fromCash) or 0), UI.Money(tonumber(receipt.fromBank) or 0),
        UI.Money(tonumber(receipt.toCash) or 0), UI.Money(tonumber(receipt.toBank) or 0), tostring(receipt.requestId))
        or "No payment receipt yet. Confirm a reviewed payment to print a receipt for both players.",
        "DermaDefault", receipt and UI.Theme.text or UI.Theme.muted)
    receiptLabel:Dock(FILL)

    Core.Request("economy.payTargets", {}, function(result)
        if not IsValid(targetRows) then return end
        targetRows:Clear()
        if not result.ok then
            rangeLabel:SetText(result.error and result.error.message or "Could not load nearby players.")
            return
        end
        if result.data.cash then UI.State.cash = result.data.cash end
        if result.data.bank then UI.State.bank = result.data.bank end
        balances:SetText(string.format("Cash %s  |  Bank %s", UI.Money(result.data.cash or 0), UI.Money(result.data.bank or 0)))
        rangeLabel:SetText(string.format("Range %d m  |  %d nearby", tonumber(result.data.range) or 0, #(result.data.targets or {})))
        local targets = result.data.targets or {}
        if #targets == 0 then
            local none = UI.Label(targetRows, "No other characters nearby.", "DermaDefault", UI.Theme.muted)
            none:Dock(TOP)
            none:SetTall(20)
            return
        end
        for _, target in ipairs(targets) do
            local row = UI.ItemRow(targetRows)
            row:SetTall(48)
            row:SetTitle(target.name)
            row:SetDetail(string.format("%d m%s", tonumber(target.distance) or 0, target.inRange and "" or " (too far)"))
            row.title:SetTextColor(target.inRange and UI.Theme.text or UI.Theme.muted)
            row.detail:SetTextColor(target.inRange and UI.Theme.accent or UI.Theme.danger)
            local pick = UI.Button(row, "Select", function()
                UI.State._payTarget = target
                UI.RefreshWorkPanel("pay")
            end)
            row:AddAction(pick, 80)
            pick:SetEnabled(target.inRange == true)
            if UI.State._payTarget and UI.State._payTarget.characterId == target.characterId then
                row:SetAccent(UI.Theme.accent)
            end
        end
    end)

    selectedTarget = UI.State._payTarget
    if selectedTarget then
        targetSummary:SetText(string.format("Paying %s  |  %.0f m away  |  %s", tostring(selectedTarget.name),
            tonumber(selectedTarget.distance) or 0, tostring(selectedTarget.characterId)))
        targetSummary:SetTextColor(UI.Theme.text)
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================


Shared.buildPay = buildPay
-- =========================================================================================================
-- Registration
-- =========================================================================================================

Pay.Start(function(ctx)
    UI.RegisterWorkPanel("pay", { title = "Payment Terminal", build = Shared.buildPay })
end)
