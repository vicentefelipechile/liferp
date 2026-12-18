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


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildPay(scroll)
    local content = Shared.makeScrollContent(scroll, 740, 620)
    local width = content:GetWide()
    UI.PageHeading(content, "Direct payments", "Give cash to a nearby player. Review target, source and amount before confirming.", width)

    local selectedTarget, pendingQuote = UI.State._payTarget, UI.State._pendingPayQuote

    local targetsPanel = UI.Panel(content, 4, 96, 300, 300, UI.Theme.border)
    local targetsTitle = UI.Label(targetsPanel, "NEARBY PLAYERS", "LifeRP.Subtitle", UI.Theme.accent)
    targetsTitle:SetPos(14, 10); targetsTitle:SetSize(200, 22)
    local refresh = UI.Button(targetsPanel, "Refresh", function() UI.RefreshWorkPanel("pay") end)
    refresh:SetPos(212, 8); refresh:SetSize(76, 26)
    local rangeLabel = UI.Label(targetsPanel, "Searching nearby characters...", "LifeRP.Small", UI.Theme.muted)
    rangeLabel:SetPos(14, 36); rangeLabel:SetSize(272, 16)
    local targetList = UI.Panel(targetsPanel, 10, 58, 280, 232, UI.Theme.border)

    local payPanel = UI.Panel(content, 316, 96, 420, 300, UI.Theme.border)
    local payTitle = UI.Label(payPanel, "NEW PAYMENT", "LifeRP.Subtitle", UI.Theme.accent)
    payTitle:SetPos(16, 10); payTitle:SetSize(388, 22)
    local targetSummary = UI.Label(payPanel, "Select a nearby player on the left.", "DermaDefault", UI.Theme.muted)
    targetSummary:SetPos(16, 38); targetSummary:SetSize(388, 22)

    local sourceLabel = UI.Label(payPanel, "SOURCE", "LifeRP.Small", UI.Theme.muted)
    sourceLabel:SetPos(16, 74); sourceLabel:SetSize(180, 14)
    local sourceCombo = vgui.Create("DComboBox", payPanel)
    sourceCombo:SetPos(16, 90); sourceCombo:SetSize(180, 30)
    sourceCombo:AddChoice("Cash in pocket", "cash")
    sourceCombo:AddChoice("Bank balance", "bank")
    sourceCombo:ChooseOptionID(1)
    local sourceKind = "cash"
    sourceCombo.OnSelect = function(_, _, value) sourceKind = value end

    local amountLabel = UI.Label(payPanel, "AMOUNT", "LifeRP.Small", UI.Theme.muted)
    amountLabel:SetPos(212, 74); amountLabel:SetSize(180, 14)
    local amountEntry = UI.TextEntry(payPanel)
    amountEntry:SetPos(212, 90); amountEntry:SetSize(180, 30)
    amountEntry:SetPlaceholderText("Amount")

    local balances = UI.Label(payPanel, string.format("Cash %s  |  Bank %s",
        UI.Money(UI.State.cash or UI.State.balance or 0), UI.Money(UI.State.bank or 0)), "DermaDefault", UI.Theme.text)
    balances:SetPos(16, 130); balances:SetSize(388, 20)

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
    review:SetPos(16, 162); review:SetSize(180, 34)
    local hint = UI.Label(payPanel, "The server revalidates distance, identity and funds when you confirm.", "LifeRP.Small", UI.Theme.muted)
    hint:SetPos(16, 204); hint:SetSize(388, 32)

    local confirmPanel = UI.Panel(payPanel, 10, 238, 400, 54, pendingQuote and UI.Theme.accent or UI.Theme.border)
    local confirmLabel = UI.Label(confirmPanel, pendingQuote and string.format(
        "Pay %s  |  %s  |  from %s  |  Your %s -> %s  |  Their cash %s -> %s",
        tostring(pendingQuote.target.name), UI.Money(tonumber(pendingQuote.amount) or 0),
        tostring(pendingQuote.sourceLabel), UI.Money(tonumber(pendingQuote.sourceBalance) or 0),
        UI.Money(tonumber(pendingQuote.sourceAfter) or 0), UI.Money(tonumber(pendingQuote.targetBalance) or 0),
        UI.Money(tonumber(pendingQuote.targetAfter) or 0))
        or "Review a payment to see the confirmation breakdown.", "LifeRP.Small",
        pendingQuote and UI.Theme.text or UI.Theme.muted)
    confirmLabel:SetPos(10, 8); confirmLabel:SetSize(230, 38)
    local confirm = UI.Button(confirmPanel, "Confirm", function()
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
    confirm:SetPos(250, 10); confirm:SetSize(68, 32)
    confirm:SetEnabled(pendingQuote ~= nil)
    local cancel = UI.Button(confirmPanel, "Cancel", function()
        if not pendingQuote then return end
        local quoteId = pendingQuote.quoteId
        pendingQuote = nil
        UI.State._pendingPayQuote = nil
        Core.Request("economy.payCancel", { quoteId = quoteId }, function()
            UI.Notify("Payment canceled.", "info")
            UI.RefreshWorkPanel("pay")
        end)
    end, "danger")
    cancel:SetPos(324, 10); cancel:SetSize(68, 32)
    cancel:SetEnabled(pendingQuote ~= nil)

    local receipt = UI.State.paymentReceipt
    local receiptPanel = UI.Panel(content, 4, 408, 732, 86, receipt and UI.Theme.accent or UI.Theme.border)
    local receiptTitle = UI.Label(receiptPanel, "PAYMENT RECEIPT", "LifeRP.Small", UI.Theme.accent)
    receiptTitle:SetPos(14, 8); receiptTitle:SetSize(300, 16)
    local receiptLabel = UI.Label(receiptPanel, receipt and string.format(
        "%s  |  %s -> %s  |  Amount %s  |  Source %s  |  Ledger #%s\nFrom cash %s / bank %s  |  To cash %s / bank %s  |  Request %s",
        os.date("%H:%M:%S", tonumber(receipt.at) or os.time()),
        tostring(receipt.from and receipt.from.name), tostring(receipt.to and receipt.to.name),
        UI.Money(tonumber(receipt.amount) or 0), string.upper(tostring(receipt.source or "")),
        tostring(receipt.ledgerId), UI.Money(tonumber(receipt.fromCash) or 0), UI.Money(tonumber(receipt.fromBank) or 0),
        UI.Money(tonumber(receipt.toCash) or 0), UI.Money(tonumber(receipt.toBank) or 0), tostring(receipt.requestId))
        or "No payment receipt yet. Confirm a reviewed payment to print a receipt for both players.",
        "DermaDefault", receipt and UI.Theme.text or UI.Theme.muted)
    receiptLabel:SetPos(14, 28); receiptLabel:SetSize(704, 50)

    if IsValid(targetList) then end

    Core.Request("economy.payTargets", {}, function(result)
        if not IsValid(targetList) then return end
        for _, child in ipairs(targetList:GetChildren()) do child:Remove() end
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
            local none = UI.Label(targetList, "No other characters nearby.", "DermaDefault", UI.Theme.muted)
            none:SetPos(10, 10); none:SetSize(260, 20)
            return
        end
        local y = 8
        for _, target in ipairs(targets) do
            local row = UI.Panel(targetList, 8, y, 264, 48, target.inRange and UI.Theme.border or UI.Theme.muted)
            local nameLabel = UI.Label(row, target.name, "LifeRP.Body", target.inRange and UI.Theme.text or UI.Theme.muted)
            nameLabel:SetPos(8, 4); nameLabel:SetSize(120, 18)
            local distLabel = UI.Label(row, string.format("%d m%s", tonumber(target.distance) or 0, target.inRange and "" or " (too far)"),
                "LifeRP.Small", target.inRange and UI.Theme.accent or UI.Theme.danger)
            distLabel:SetPos(8, 24); distLabel:SetSize(120, 16)
            local pick = UI.Button(row, "Select", function()
                UI.State._payTarget = target
                UI.RefreshWorkPanel("pay")
            end)
            pick:SetPos(176, 10); pick:SetSize(80, 28)
            pick:SetEnabled(target.inRange == true)
            if UI.State._payTarget and UI.State._payTarget.characterId == target.characterId then
                row:SetPaintBackground(true)
                row.PaintOver = function(_, w, h)
                    surface.SetDrawColor(UI.Theme.accent)
                    surface.DrawOutlinedRect(0, 0, w, h, 2)
                end
            end
            y = y + 54
        end
    end)

    selectedTarget = UI.State._payTarget
    if selectedTarget then
        targetSummary:SetText(string.format("Paying %s  |  %.0f m away  |  %s", tostring(selectedTarget.name),
            tonumber(selectedTarget.distance) or 0, tostring(selectedTarget.characterId)))
        targetSummary:SetTextColor(UI.Theme.text)
    end
    content:SetTall(510)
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
