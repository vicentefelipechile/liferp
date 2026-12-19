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


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildContracts(scroll)
    local content = Shared.makeScrollContent(scroll, 740, 760)
    local width = content:GetWide()
    UI.PageHeading(content, "Verifiable contracts", "Reserve a reward in escrow for a registered activity or delivery. The server verifies and pays once automatically; no manual approval.", width)

    local createPanel = UI.Panel(content, 4, 96, 356, 300, UI.Theme.border)
    local createTitle = UI.Label(createPanel, "NEW CONTRACT", "LifeRP.Subtitle", UI.Theme.accent)
    createTitle:SetPos(12, 8); createTitle:SetSize(332, 20)
    local createHint = UI.Label(createPanel, "Rules: creator may cancel before acceptance; at deadline the reserve is refunded and the executor is never paid.", "LifeRP.Small", UI.Theme.muted)
    createHint:SetPos(12, 30); createHint:SetSize(332, 28)

    local conditionLabel = UI.Label(createPanel, "CONDITION", "LifeRP.Small", UI.Theme.muted)
    conditionLabel:SetPos(12, 66); conditionLabel:SetSize(110, 14)
    local conditionCombo = vgui.Create("DComboBox", createPanel)
    conditionCombo:SetPos(12, 82); conditionCombo:SetSize(156, 28)
    conditionCombo:AddChoice("Collect item", "collect")
    conditionCombo:AddChoice("Sell to buyer", "sell")
    conditionCombo:AddChoice("Deliver to creator", "deliver")
    conditionCombo:ChooseOptionID(1)
    local conditionType = "collect"
    conditionCombo.OnSelect = function(_, _, value) conditionType = value end

    local itemLabel = UI.Label(createPanel, "ITEM", "LifeRP.Small", UI.Theme.muted)
    itemLabel:SetPos(180, 66); itemLabel:SetSize(164, 14)
    local itemCombo = vgui.Create("DComboBox", createPanel)
    itemCombo:SetPos(180, 82); itemCombo:SetSize(164, 28)
    local selectedItemId
    for index, item in ipairs(LifeRP.Config.Get("items") or {}) do
        if item.enabled ~= false then
            itemCombo:AddChoice(item.name or item.id, item.id)
            if index == 1 then selectedItemId = item.id end
        end
    end
    itemCombo:ChooseOptionID(1)
    itemCombo.OnSelect = function(_, _, value) selectedItemId = value end

    local function makeField(x, y, w, placeholder, default)
        local entry = UI.TextEntry(createPanel)
        entry:SetPos(x, y); entry:SetSize(w, 28); entry:SetPlaceholderText(placeholder)
        if default ~= nil then entry:SetText(tostring(default)) end
        return entry
    end
    local quantityEntry = makeField(12, 130, 100, "Qty", 1)
    local amountEntry = makeField(120, 130, 110, "Reward", 50)
    local durationEntry = makeField(238, 130, 106, "Seconds", 120)

    local create = UI.Button(createPanel, "Create & reserve reward", function()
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
    create:SetPos(12, 172); create:SetSize(200, 34)
    local refresh = UI.Button(createPanel, "Refresh", function() UI.RefreshWorkPanel("contracts") end)
    refresh:SetPos(224, 172); refresh:SetSize(120, 34)

    local listPanel = UI.Panel(content, 372, 96, 364, 500, UI.Theme.border)
    local listTitle = UI.Label(listPanel, "CONTRACTS", "LifeRP.Subtitle", UI.Theme.accent)
    listTitle:SetPos(12, 8); listTitle:SetSize(200, 20)
    local listStatus = UI.Label(listPanel, "Loading contracts...", "LifeRP.Small", UI.Theme.muted)
    listStatus:SetPos(12, 30); listStatus:SetSize(340, 16)
    local listScroll = UI.CreateScroll(listPanel)
    listScroll:SetPos(8, 52); listScroll:SetSize(348, 440)

    Core.Request("economy.contractList", {}, function(result)
        if not IsValid(listScroll) then return end
        for _, child in ipairs(listScroll:GetChildren()) do if IsValid(child) and child ~= listScroll:GetCanvas() then child:Remove() end end
        if not result.ok then listStatus:SetText(result.error and result.error.message or "Could not load contracts.") return end
        local list = result.data.contracts or {}
        listStatus:SetText(string.format("Cash %s | Bank %s | %d contract(s) visible",
            UI.Money(result.data.cash or 0), UI.Money(result.data.bank or 0), #list))
        local mySteam = LocalPlayer() and LocalPlayer():SteamID64() or ""
        local canvas = listScroll:GetCanvas()
        local y = 0
        if #list == 0 then
            local none = UI.Label(canvas, "No contracts yet. Create one on the left.", "DermaDefault", UI.Theme.muted)
            none:SetPos(8, 8); none:SetSize(320, 20)
        end
        for _, contract in ipairs(list) do
            local rowHeight = 150
            local row = UI.Panel(canvas, 0, y, 332, rowHeight, UI.Theme.border)
            local cond = contract.condition or {}
            local header = UI.Label(row, string.format("%s  |  %s", string.upper(tostring(contract.status)), tostring(cond.type)),
                "LifeRP.Body", contract.status == Enums.ContractStatus.OPEN and UI.Theme.accent or (contract.status == Enums.ContractStatus.COMPLETED and UI.Theme.good or UI.Theme.muted))
            header:SetPos(10, 8); header:SetSize(312, 18)
            local detail = string.format("%s x%d  |  Reward %s  |  Progress %d/%d\nCreator: %s%s\nExpires: %s",
                tostring(cond.itemName), tonumber(cond.quantity) or 0, UI.Money(tonumber(contract.amount) or 0),
                tonumber(contract.progress) or 0, tonumber(cond.quantity) or 0,
                tostring(contract.creator and contract.creator.name),
                contract.executor and ("  |  Executor: " .. tostring(contract.executor.name)) or "",
                os.date("%H:%M:%S", tonumber(contract.expiresAt) or 0))
            local detailLabel = UI.Label(row, detail, "LifeRP.Small", UI.Theme.muted)
            detailLabel:SetPos(10, 28); detailLabel:SetSize(312, 60)
            local buttons = {}
            if contract.status == Enums.ContractStatus.OPEN and contract.creator and contract.creator.steamid == mySteam then
                buttons[#buttons + 1] = { text = "Cancel", tone = "danger", action = "economy.contractCancel" }
            elseif contract.status == Enums.ContractStatus.OPEN then
                buttons[#buttons + 1] = { text = "Accept", tone = "primary", action = "economy.contractAccept" }
            elseif contract.status == Enums.ContractStatus.ACCEPTED and contract.executor and contract.executor.steamid == mySteam
                and cond.type == "deliver" then
                buttons[#buttons + 1] = { text = "Deliver item", tone = "primary", action = "economy.contractDeliver" }
            end
            local bx = 210
            for _, button in ipairs(buttons) do
                local btn = UI.Button(row, button.text, function()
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
                btn:SetPos(bx, 108); btn:SetSize(100, 30)
                bx = bx - 108
            end
            y = y + rowHeight + 8
        end
        canvas:SetTall(math.max(60, y + 8))
    end)
    content:SetTall(620)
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
