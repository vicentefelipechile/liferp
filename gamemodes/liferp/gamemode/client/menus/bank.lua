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
local Shared = Bank.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.OpenBank(data)
    data = data or {}
    if IsValid(UI.BankFrame) then UI.BankFrame:Remove() end
    if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end
    local frame = UI.CreateFrame(data.label and ("Bank Terminal - " .. tostring(data.label)) or "Bank Terminal", 720, 520)
    UI.BankFrame = frame
    frame.OnRemove = function(self)
        if UI.BankFrame == self then UI.BankFrame = nil end
    end

    local header = UI.Panel(frame, 12, 38, frame:GetWide() - 24, 64, UI.Theme.accent)
    local title = UI.Label(header, "CHAOBANK ATM", "LifeRP.Subtitle", UI.Theme.accent)
    title:SetPos(16, 10)
    title:SetSize(300, 22)
    local subtitle = UI.Label(header, string.format("Terminal %s  |  Keep the panel open only while you are at the terminal.",
        tostring(data.terminalId or "unknown")), "LifeRP.Small", UI.Theme.muted)
    subtitle:SetPos(16, 34)
    subtitle:SetSize(660, 16)

    local function statCard(parent, x, caption, value, color)
        local card = UI.Panel(parent, x, 112, 210, 62, UI.Theme.border)
        local cap = UI.Label(card, caption, "LifeRP.Small", UI.Theme.muted)
        cap:SetPos(12, 6); cap:SetSize(186, 14)
        local val = UI.Label(card, UI.Money(value), "LifeRP.Subtitle", color or UI.Theme.text)
        val:SetPos(12, 24); val:SetSize(186, 24)
        return card, val
    end
    local cashCard, cashValue = statCard(frame, 12, "CASH IN POCKET", UI.State.cash or UI.State.balance or 0, UI.Theme.text)
    local bankCard, bankValue = statCard(frame, 234, "BANK BALANCE", UI.State.bank or 0, UI.Theme.accent)

    local keypadPanel = UI.Panel(frame, 12, 186, 210, 258, UI.Theme.border)
    local keypadTitle = UI.Label(keypadPanel, "AMOUNT", "LifeRP.Small", UI.Theme.muted)
    keypadTitle:SetPos(12, 8); keypadTitle:SetSize(186, 14)
    local amountDisplay = UI.Label(keypadPanel, "$0", "LifeRP.Subtitle", UI.Theme.text)
    amountDisplay:SetPos(12, 24); amountDisplay:SetSize(186, 28)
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
    for index, key in ipairs(keys) do
        local col = (index - 1) % 3
        local row = math.floor((index - 1) / 3)
        local btn = UI.Button(keypadPanel, key, function()
            if key == "CLR" then amountText = ""
            elseif key == "<" then amountText = amountText:sub(1, -2)
            else pressDigit(key) end
            refreshAmount()
        end, key == "CLR" and "danger" or nil)
        btn:SetPos(12 + col * 62, 60 + row * 44)
        btn:SetSize(56, 38)
    end

    local receiptBox = UI.Panel(frame, 234, 186, 474, 78, UI.Theme.border)
    local receiptLabel = UI.Label(receiptBox, "Select Deposit or Withdraw to print a receipt.", "DermaDefault", UI.Theme.muted)
    receiptLabel:SetPos(12, 10); receiptLabel:SetSize(450, 58)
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
    local deposit = UI.Button(frame, "Deposit cash", function() execute("economy.deposit", "Deposited") end, "primary")
    deposit:SetPos(234, 278); deposit:SetSize(214, 40)
    local withdraw = UI.Button(frame, "Withdraw cash", function() execute("economy.withdraw", "Withdrew") end)
    withdraw:SetPos(462, 278); withdraw:SetSize(214, 40)

    local historyBox = UI.Panel(frame, 234, 330, 474, 166, UI.Theme.border)
    local historyTitle = UI.Label(historyBox, "BANK STATEMENT", "LifeRP.Small", UI.Theme.accent)
    historyTitle:SetPos(12, 8); historyTitle:SetSize(200, 14)
    reconcileLabel = UI.Label(historyBox, "Loading ledger...", "LifeRP.Small", UI.Theme.muted)
    reconcileLabel:SetPos(220, 8); reconcileLabel:SetSize(240, 14)
    historyLabel = UI.Label(historyBox, "", "LifeRP.Small", UI.Theme.muted)
    historyLabel:SetPos(12, 28); historyLabel:SetSize(450, 130)

    local function insideRange()
        if not data.x then return true end
        local ply = LocalPlayer()
        if not IsValid(ply) then return false end
        local range = tonumber(LifeRP.Config.Get("economy.bank_range")) or 150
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
