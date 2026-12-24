-- =========================================================================================================
-- LifeRP / client/menus/contracts.lua
-- Contract terminal work panel.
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

local Contracts = LifeRP.Core.Extend("menus").To("contracts")
local Shared = Contracts.Category().Shared

local CREATE_WIDTH = 356
local PANEL_HEIGHT = 500

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildContracts(scroll)
    local content = Shared.makeScrollContent(scroll)
    UI.Heading(content, "Verifiable contracts", "Reserve a reward in escrow for a registered activity or delivery. The server verifies and pays once automatically; no manual approval.")

    local columns = vgui.Create("DPanel", content)
    columns:Dock(TOP)
    columns:SetTall(PANEL_HEIGHT)
    columns.Paint = function() end

    local createPanel = UI.Card(columns)
    createPanel:Dock(LEFT)
    createPanel:SetWide(CREATE_WIDTH)
    createPanel:DockMargin(0, 0, UI.Spacing.sm, 0)
    local createTitle = UI.Label(createPanel, "NEW CONTRACT", "LifeRP.Subtitle", UI.Theme.accent)
    createTitle:Dock(TOP)
    createTitle:SetTall(20)
    local createHint = UI.Label(createPanel, "Rules: creator may cancel before acceptance; at deadline the reserve is refunded and the executor is never paid.", "LifeRP.Small", UI.Theme.muted)
    createHint:Dock(TOP)
    createHint:SetTall(28)

    local pickers = UI.Toolbar(createPanel)
    pickers:SetTall(52)
    local conditionCol = vgui.Create("DPanel", pickers)
    conditionCol:Dock(LEFT)
    conditionCol:SetWide(156)
    conditionCol.Paint = function() end
    local conditionLabel = UI.Label(conditionCol, "CONDITION", "LifeRP.Small", UI.Theme.muted)
    conditionLabel:Dock(TOP)
    conditionLabel:SetTall(14)
    local conditionCombo = UI.ComboBox(conditionCol)
    conditionCombo:Dock(TOP)
    conditionCombo:AddChoice("Collect item", "collect")
    conditionCombo:AddChoice("Sell to buyer", "sell")
    conditionCombo:AddChoice("Deliver to creator", "deliver")
    conditionCombo:ChooseOptionID(1)
    local conditionType = "collect"
    conditionCombo.OnSelect = function(_, _, value) conditionType = value end

    local itemCol = vgui.Create("DPanel", pickers)
    itemCol:Dock(LEFT)
    itemCol:SetWide(164)
    itemCol:DockMargin(UI.Spacing.md, 0, 0, 0)
    itemCol.Paint = function() end
    local itemLabel = UI.Label(itemCol, "ITEM", "LifeRP.Small", UI.Theme.muted)
    itemLabel:Dock(TOP)
    itemLabel:SetTall(14)
    local itemCombo = UI.ComboBox(itemCol)
    itemCombo:Dock(TOP)
    local selectedItemId
    for index, item in ipairs(LifeRP.Config.Get("items")) do
        if item.enabled ~= false then
            itemCombo:AddChoice(item.name or item.id, item.id)
            if index == 1 then selectedItemId = item.id end
        end
    end
    itemCombo:ChooseOptionID(1)
    itemCombo.OnSelect = function(_, _, value) selectedItemId = value end

    local fields = UI.Toolbar(createPanel)
    local quantityEntry = UI.TextEntry(fields)
    quantityEntry:SetWide(100)
    quantityEntry:SetPlaceholderText("Qty")
    quantityEntry:SetText("1")
    local amountEntry = UI.TextEntry(fields)
    amountEntry:SetWide(110)
    amountEntry:SetPlaceholderText("Reward")
    amountEntry:SetText("50")
    local durationEntry = UI.TextEntry(fields)
    durationEntry:SetWide(106)
    durationEntry:SetPlaceholderText("Seconds")
    durationEntry:SetText("120")

    local createActions = UI.Toolbar(createPanel)
    local create = UI.Button(createActions, "Create & reserve reward", function()
        local quantity = tonumber(quantityEntry:GetValue())
        local amount = tonumber(amountEntry:GetValue())
        local duration = tonumber(durationEntry:GetValue())
        if not selectedItemId then UI.Notify("Select an item.", "error") return end
        if not quantity or quantity <= 0 or quantity ~= math.floor(quantity) then UI.Notify("Invalid quantity.", "error") return end
        if not amount or amount <= 0 or amount ~= math.floor(amount) then UI.Notify("Invalid reward.", "error") return end
        if not duration or duration <= 0 or duration ~= math.floor(duration) then UI.Notify("Invalid duration.", "error") return end
        Core.Request("economy.contractCreate", {
            requestId = UI.RequestId(), amount = amount, duration = duration,
            condition = { type = conditionType, itemId = selectedItemId, quantity = quantity },
        }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not create contract.", "error")
                return
            end
            UI.Notify("Contract created; reward reserved in escrow.", "success")
            UI.RefreshWorkPanel("contracts")
        end)
    end, "primary")
    create:SetWide(200)
    local refresh = UI.Button(createActions, "Refresh", function() UI.RefreshWorkPanel("contracts") end)
    refresh:SetWide(120)

    local listPanel = UI.Card(columns)
    listPanel:Dock(FILL)
    local listTitle = UI.Label(listPanel, "CONTRACTS", "LifeRP.Subtitle", UI.Theme.accent)
    listTitle:Dock(TOP)
    listTitle:SetTall(20)
    local listStatus = UI.Label(listPanel, "Loading contracts...", "LifeRP.Small", UI.Theme.muted)
    listStatus:Dock(TOP)
    listStatus:SetTall(16)
    local listScroll = UI.Scroll(listPanel)
    listScroll:Dock(FILL)
    local listRows = UI.FillScroll(listScroll)

    Core.Request("economy.contractList", {}, function(result)
        if not IsValid(listRows) then return end
        listRows:Clear()
        if not result.ok then listStatus:SetText(result.error and result.error.message or "Could not load contracts.") return end
        local list = result.data.contracts or {}
        listStatus:SetText(string.format("Cash %s | Bank %s | %d contract(s) visible",
            UI.Money(result.data.cash or 0), UI.Money(result.data.bank or 0), #list))
        local mySteam = LocalPlayer() and LocalPlayer():SteamID64() or ""
        if #list == 0 then
            local none = UI.Label(listRows, "No contracts yet. Create one on the left.", "DermaDefault", UI.Theme.muted)
            none:Dock(TOP)
            none:SetTall(20)
        end
        for _, contract in ipairs(list) do
            local row = UI.Card(listRows)
            row:Dock(TOP)
            row:SetTall(150)
            row:DockMargin(0, 0, 0, UI.Spacing.sm)
            local cond = contract.condition or {}
            local header = UI.Label(row, string.format("%s  |  %s", string.upper(tostring(contract.status)), tostring(cond.type)),
                "LifeRP.Body", contract.status == Enums.ContractStatus.OPEN and UI.Theme.accent or (contract.status == Enums.ContractStatus.COMPLETED and UI.Theme.good or UI.Theme.muted))
            header:Dock(TOP)
            header:SetTall(18)
            local detail = string.format("%s x%d  |  Reward %s  |  Progress %d/%d\nCreator: %s%s\nExpires: %s",
                tostring(cond.itemName), tonumber(cond.quantity) or 0, UI.Money(tonumber(contract.amount) or 0),
                tonumber(contract.progress) or 0, tonumber(cond.quantity) or 0,
                tostring(contract.creator and contract.creator.name),
                contract.executor and ("  |  Executor: " .. tostring(contract.executor.name)) or "",
                os.date("%H:%M:%S", tonumber(contract.expiresAt) or 0))
            local detailLabel = UI.Label(row, detail, "LifeRP.Small", UI.Theme.muted)
            detailLabel:Dock(TOP)
            detailLabel:SetTall(60)
            local buttons = {}
            if contract.status == Enums.ContractStatus.OPEN and contract.creator and contract.creator.steamid == mySteam then
                buttons[#buttons + 1] = { text = "Cancel", tone = "danger", action = "economy.contractCancel" }
            elseif contract.status == Enums.ContractStatus.OPEN then
                buttons[#buttons + 1] = { text = "Accept", tone = "primary", action = "economy.contractAccept" }
            elseif contract.status == Enums.ContractStatus.ACCEPTED and contract.executor and contract.executor.steamid == mySteam
                and cond.type == "deliver" then
                buttons[#buttons + 1] = { text = "Deliver item", tone = "primary", action = "economy.contractDeliver" }
            end
            local actionBar = UI.Toolbar(row)
            actionBar:Dock(BOTTOM)
            for _, button in ipairs(buttons) do
                local btn = UI.Button(actionBar, button.text, function()
                    if button.action == "economy.contractDeliver" then
                        Core.Request("inventory.snapshot", {}, function(snap)
                            if not snap.ok then UI.Notify("Inventory unavailable.", "error") return end
                            local target
                            local remaining = (tonumber(cond.quantity) or 0) - (tonumber(contract.progress) or 0)
                            for _, item in ipairs(snap.data.items or {}) do
                                if item.definitionId == cond.itemId and (tonumber(item.quantity) or 0) <= remaining then
                                    target = item break
                                end
                            end
                            if not target then UI.Notify("You need a matching bag stack that fits the remaining amount.", "error") return end
                            Core.Request("economy.contractDeliver", { contractId = contract.id, itemId = target.id, requestId = UI.RequestId() }, function(res)
                                if not res.ok then UI.Notify(res.error and res.error.message or "Delivery failed.", "error") return end
                                UI.Notify("Delivery accepted by the server.", "success")
                                UI.RefreshWorkPanel("contracts")
                            end)
                        end)
                    else
                        Core.Request(button.action, { contractId = contract.id, requestId = UI.RequestId() }, function(res)
                            if not res.ok then UI.Notify(res.error and res.error.message or "Contract action failed.", "error") return end
                            UI.Notify("Contract updated.", "success")
                            UI.RefreshWorkPanel("contracts")
                        end)
                    end
                end, button.tone)
                btn:SetWide(100)
            end
        end
    end)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================


Shared.buildContracts = buildContracts
-- =========================================================================================================
-- Registration
-- =========================================================================================================

Contracts.Start(function(ctx)
    UI.RegisterWorkPanel("contracts", { title = "Contract Terminal", build = Shared.buildContracts })
end)
