-- =========================================================================================================
-- LifeRP / client/menus/bank.lua
-- Bank terminal panel: ATM keypad, deposit/withdraw and statement.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Bank = LifeRP.Core.Extend("menus").To("bank")

local KEYPAD_WIDTH = 220
local STAT_HEIGHT = 62
local RECEIPT_HEIGHT = 78
local ACTION_HEIGHT = 40
local KEY_HEIGHT = 38

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function statCard(parent, caption, value, color)
    local card = UI.Card(parent)
    card:Dock(LEFT)
    card:SetWide(210)
    card:DockMargin(0, 0, UI.Spacing.sm, 0)
    local cap = UI.Label(card, caption, "LifeRP.Small", UI.Theme.muted)
    cap:Dock(TOP)
    cap:SetTall(14)
    local val = UI.Label(card, UI.Money(value), "LifeRP.Subtitle", color or UI.Theme.text)
    val:Dock(FILL)
    return val
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.OpenBank(data)
    data = data or {}
    if IsValid(UI.BankFrame) then UI.BankFrame:Remove() end
    if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end
    local frame = UI.Frame(data.label and ("Bank Terminal - " .. tostring(data.label)) or "Bank Terminal", 720, 520)
    UI.BankFrame = frame
    frame.OnRemove = function(self)
        if UI.BankFrame == self then UI.BankFrame = nil end
    end

    local header = UI.Card(frame, UI.Theme.accent)
    header:Dock(TOP)
    header:SetTall(64)
    header:DockMargin(0, 0, 0, UI.Spacing.sm)
    local title = UI.Label(header, "CHAOBANK ATM", "LifeRP.Subtitle", UI.Theme.accent)
    title:Dock(TOP)
    title:SetTall(22)
    local subtitle = UI.Label(header, string.format("Terminal %s  |  Keep the panel open only while you are at the terminal.",
        tostring(data.terminalId or "unknown")), "LifeRP.Small", UI.Theme.muted)
    subtitle:Dock(FILL)

    local stats = vgui.Create("DPanel", frame)
    stats:Dock(TOP)
    stats:SetTall(STAT_HEIGHT)
    stats:DockMargin(0, 0, 0, UI.Spacing.sm)
    stats.Paint = function() end
    local cashValue = statCard(stats, "CASH IN POCKET", UI.State.cash or UI.State.balance or 0, UI.Theme.text)
    local bankValue = statCard(stats, "BANK BALANCE", UI.State.bank or 0, UI.Theme.accent)

    local body = vgui.Create("DPanel", frame)
    body:Dock(FILL)
    body.Paint = function() end

    local keypadPanel = UI.Card(body)
    keypadPanel:Dock(LEFT)
    keypadPanel:SetWide(KEYPAD_WIDTH)
    keypadPanel:DockMargin(0, 0, UI.Spacing.sm, 0)
    local keypadTitle = UI.Label(keypadPanel, "AMOUNT", "LifeRP.Small", UI.Theme.muted)
    keypadTitle:Dock(TOP)
    keypadTitle:SetTall(14)
    local amountDisplay = UI.Label(keypadPanel, "$0", "LifeRP.Subtitle", UI.Theme.text)
    amountDisplay:Dock(TOP)
    amountDisplay:SetTall(28)
    amountDisplay:DockMargin(0, 0, 0, UI.Spacing.sm)
    local amountText = ""
    local function refreshAmount()
        amountDisplay:SetText(UI.Money(tonumber(amountText) or 0))
        amountDisplay:SetTextColor(amountText ~= "" and UI.Theme.text or UI.Theme.muted)
    end
    local function pressDigit(digit)
        if #amountText >= 9 then return end
        if amountText == "0" then amountText = digit else amountText = amountText .. digit end
        refreshAmount()
    end
    local keys = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "CLR", "0", "<" }
    for rowIndex = 0, 3 do
        local row = UI.Toolbar(keypadPanel)
        row:SetTall(KEY_HEIGHT)
        for col = 1, 3 do
            local key = keys[rowIndex * 3 + col]
            local btn = UI.Button(row, key, function()
                if key == "CLR" then amountText = ""
                elseif key == "<" then amountText = amountText:sub(1, -2)
                else pressDigit(key) end
                refreshAmount()
            end, key == "CLR" and "danger" or nil)
            btn:SetWide(56)
        end
    end

    local right = vgui.Create("DPanel", body)
    right:Dock(FILL)
    right.Paint = function() end

    local receiptBox = UI.Card(right)
    receiptBox:Dock(TOP)
    receiptBox:SetTall(RECEIPT_HEIGHT)
    receiptBox:DockMargin(0, 0, 0, UI.Spacing.sm)
    local receiptLabel = UI.Label(receiptBox, "Select Deposit or Withdraw to print a receipt.", "DermaDefault", UI.Theme.muted)
    receiptLabel:Dock(FILL)
    local reconcileLabel, historyLabel

    local function refreshHistory()
        Core.Request("economy.bankHistory", {}, function(result)
            if not IsValid(historyLabel) then return end
            if not result.ok then
                historyLabel:SetText(result.error and result.error.message or "History unavailable.")
                return
            end
            cashValue:SetText(UI.Money(tonumber(result.data.cash) or 0))
            bankValue:SetText(UI.Money(tonumber(result.data.bank) or 0))
            reconcileLabel:SetText(string.format("Ledger %s | %s",
                UI.Money((tonumber(result.data.ledgerCash) or 0) + (tonumber(result.data.ledgerBank) or 0)),
                result.data.balanced and "RECONCILED" or "MISMATCH"))
            reconcileLabel:SetTextColor(result.data.balanced and UI.Theme.accent or UI.Theme.danger)
            local lines = {}
            for _, entry in ipairs(result.data.entries or {}) do
                lines[#lines + 1] = string.format("#%s %s %-8s %s%s | C %s B %s | %s",
                    tostring(entry.ledgerId), os.date("%H:%M:%S", tonumber(entry.ts) or 0),
                    string.upper(tostring(entry.kind)),
                    entry.signedAmount and entry.signedAmount >= 0 and "+" or "-",
                    UI.Money(math.abs(tonumber(entry.signedAmount) or 0)),
                    UI.Money(tonumber(entry.cash) or 0), UI.Money(tonumber(entry.bank) or 0),
                    entry.reconciled and "OK" or "CHECK")
            end
            if #lines == 0 then lines[1] = "No bank movements yet." end
            historyLabel:SetText(table.concat(lines, "\n"))
        end)
    end

    local function execute(action, label)
        local amount = tonumber(amountText)
        if not amount or amount <= 0 then
            UI.Notify("Enter a positive amount with the keypad.", "error")
            return
        end
        Core.Request(action, { amount = amount, requestId = UI.RequestId() }, function(result)
            if not IsValid(frame) then return end
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Bank operation failed.", "error")
                return
            end
            local r = result.data
            UI.State.bankReceipt = r
            receiptLabel:SetText(string.format("%s  |  %s  |  Amount %s\nCash %s  |  Bank %s  |  Ledger #%s  |  Terminal %s",
                string.upper(tostring(r.kind)), os.date("%H:%M:%S", tonumber(r.at) or os.time()),
                UI.Money(tonumber(r.amount) or 0), UI.Money(tonumber(r.cash) or 0),
                UI.Money(tonumber(r.bank) or 0), tostring(r.ledgerId), tostring(r.terminalLabel or data.label or "")))
            receiptLabel:SetTextColor(UI.Theme.text)
            amountText = ""
            refreshAmount()
            UI.Notify(string.format("%s %s. Cash %s | Bank %s.", label, UI.Money(tonumber(r.amount) or 0),
                UI.Money(tonumber(r.cash) or 0), UI.Money(tonumber(r.bank) or 0)), "success")
            refreshHistory()
        end)
    end

    local actions = UI.Toolbar(right)
    actions:SetTall(ACTION_HEIGHT)
    local deposit = UI.Button(actions, "Deposit cash", function() execute("economy.deposit", "Deposited") end, "primary")
    deposit:SetWide(214)
    local withdraw = UI.Button(actions, "Withdraw cash", function() execute("economy.withdraw", "Withdrew") end)
    withdraw:SetWide(214)

    local historyBox = UI.Card(right)
    historyBox:Dock(FILL)
    local historyHead = UI.Toolbar(historyBox)
    historyHead:SetTall(18)
    local historyTitle = UI.Label(historyHead, "BANK STATEMENT", "LifeRP.Small", UI.Theme.accent)
    historyTitle:SetWide(200)
    reconcileLabel = UI.Label(historyHead, "Loading ledger...", "LifeRP.Small", UI.Theme.muted)
    reconcileLabel:Dock(FILL)
    historyLabel = UI.Label(historyBox, "", "LifeRP.Small", UI.Theme.muted)
    historyLabel:Dock(FILL)

    local function insideRange()
        if not data.x then return true end
        local ply = LocalPlayer()
        if not IsValid(ply) then return false end
        local range = LifeRP.Config.Get("economy.bank_range")
        return ply:GetPos():Distance(Vector(data.x, data.y, data.z)) <= range
    end
    frame.Think = function(self)
        if not insideRange() then
            self:Remove()
            UI.Notify("You walked away from the bank terminal.", "warning")
        end
    end

    refreshAmount()
    refreshHistory()
    frame:MakePopup()
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Bank.Start(function(ctx)
end)
