-- =========================================================================================================
-- LifeRP / client/admin_panel/maintenance.lua
-- Maintenance tab of the admin panel (repair, diagnostics, lifecycle).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Maintenance = LifeRP.Core.Extend("admin_panel").To("maintenance")
local Shared = Maintenance.Category().Shared
local Priv = Enums.Privilege


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildMaintenance(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Maintenance", scroll, "icon16/wrench.png")
    local content = Shared.createContent(scroll, 980, 800)
    local y = 12

    y = Shared.addCategory(content, "Inventory", y)
    local itemEntry = UI.TextEntry(content)
    itemEntry:SetPos(12, y)
    itemEntry:SetSize(360, 26)
    itemEntry:SetPlaceholderText("Item instance id")
    y = y + 34

    local inspectResult = UI.TextEntry(content)
    inspectResult:SetMultiline(true)
    inspectResult:SetEditable(false)
    inspectResult:SetPlaceholderText("Inspect an item to view its stored state.")
    inspectResult:SetPos(12, y)
    inspectResult:SetSize(content:GetWide() - 24, 140)
    y = y + 148

    if Shared.can(Priv.INVENTORY_INSPECT) then
        local inspect = UI.Button(content, "Inspect item", function()
            Core.Request("admin.inspectItem", { itemId = itemEntry:GetValue() }, function(result)
                if not IsValid(inspectResult) then return end
                if not result.ok then
                    inspectResult:SetText(result.error.message or "Could not inspect the item.")
                    inspectResult:SetTextColor(UI.Theme.danger)
                    return
                end
                inspectResult:SetText(UI.AdminItemText(result.data))
                inspectResult:SetTextColor(UI.Theme.text)
            end)
        end)
        inspect:SetPos(12, y)
        inspect:SetSize(120, 34)
    end

    if Shared.can(Priv.INVENTORY_REPAIR) then
        local returnButton = UI.Button(content, "Return item to bag", function()
            UI.ConfirmRequest(content, "Return item " .. itemEntry:GetValue() .. " to its owner's bag?",
                "admin.returnItem", { itemId = itemEntry:GetValue() }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not return the item.", "error")
                    return
                end
                UI.Notify("Item returned to the owner's bag.", "success")
            end)
        end)
        returnButton:SetPos(144, y)
        returnButton:SetSize(180, 34)

        local reconcile = UI.Button(content, "Reconcile pending operations", function()
            UI.ConfirmRequest(content, "Retry all pending inventory operations?", "admin.reconcile", {}, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Reconciliation failed.", "error")
                    return
                end
                UI.Notify("Reconciliation completed.", "success")
            end)
        end)
        reconcile:SetPos(12, y + 44)
        reconcile:SetSize(270, 34)
    end
    y = y + 94

    if Shared.can(Priv.INVENTORY_REPAIR) then
        y = Shared.addCategory(content, "Uncategorized items", y)
        local orphanHint = UI.Label(content, "Items that no longer belong to any category stay in inventories until you remove them.",
            "DermaDefault", UI.Theme.muted)
        orphanHint:SetPos(12, y)
        orphanHint:SetSize(content:GetWide() - 24, 22)
        y = y + 28
        local orphanList = UI.ReadOnlyText(content)
        orphanList:SetPos(12, y)
        orphanList:SetSize(content:GetWide() - 24, 72)
        y = y + 80
        local orphanId = UI.TextEntry(content)
        orphanId:SetPos(12, y)
        orphanId:SetSize(240, 26)
        orphanId:SetPlaceholderText("Item id")
        local refreshOrphans = UI.Button(content, "Refresh list", function()
            Core.Request("admin.categoryOrphans", {}, function(result)
                if not IsValid(orphanList) then return end
                if not result.ok then
                    orphanList:SetText(result.error and result.error.message or "Could not list uncategorized items.")
                    return
                end
                local lines = {}
                for _, item in ipairs(result.data.items or {}) do
                    lines[#lines + 1] = string.format("%s (%s) x%s", item.name, item.id, tostring(item.count))
                end
                orphanList:SetText(#lines > 0 and table.concat(lines, "\n") or "No uncategorized items are currently stored.")
                if result.data.items and result.data.items[1] then orphanId:SetText(result.data.items[1].id) end
            end)
        end)
        refreshOrphans:SetPos(260, y)
        refreshOrphans:SetSize(120, 26)
        local purgeOrphans = UI.Button(content, "Also remove this item from all inventories", function()
            UI.ConfirmRequest(content, "Remove " .. orphanId:GetValue() .. " from every inventory?",
                "admin.categoryPurge", { itemId = orphanId:GetValue() }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not remove that item.", "error")
                    return
                end
                UI.Notify("Removed " .. tostring(result.data.removed or 0) .. " stored copies.", "success")
                refreshOrphans:DoClick()
            end)
        end, "danger")
        purgeOrphans:SetPos(388, y)
        purgeOrphans:SetSize(320, 26)
        y = y + 40
        refreshOrphans:DoClick()
    end

    if Shared.can(Priv.INVENTORY_INSPECT) or Shared.can(Priv.INVENTORY_REPAIR) then
        y = Shared.addCategory(content, "Repair without SQL", y + 10)
        local searchEntry = UI.TextEntry(content)
        searchEntry:SetPos(12, y)
        searchEntry:SetSize(360, 26)
        searchEntry:SetPlaceholderText("Character name/id, item instance id or operation id")

        local resultsText = UI.ReadOnlyText(content)
        resultsText:SetPos(12, y + 68)
        resultsText:SetSize(content:GetWide() - 24, 112)

        local targetEntry = UI.TextEntry(content)
        targetEntry:SetPos(12, y + 34)
        targetEntry:SetSize(360, 26)
        targetEntry:SetPlaceholderText("Target id (first search result prefilled)")

        local previewText = UI.ReadOnlyText(content)
        previewText:SetPos(12, y + 186)
        previewText:SetSize(content:GetWide() - 24, 140)

        local reasonEntry = UI.TextEntry(content)
        reasonEntry:SetPos(12, y + 332)
        reasonEntry:SetSize(360, 26)
        reasonEntry:SetPlaceholderText("Repair reason (required, 3-160 characters)")

        if Shared.can(Priv.INVENTORY_INSPECT) then
            local searchButton = UI.Button(content, "Search", function()
                Core.Request("admin.repairSearch", { query = searchEntry:GetValue() }, function(result)
                    if not IsValid(resultsText) then return end
                    if not result.ok then
                        resultsText:SetText(result.error and result.error.message or "Search failed.")
                        return
                    end
                    local lines = {}
                    for _, entry in ipairs(result.data.results or {}) do
                        lines[#lines + 1] = string.format("[%s] %s - %s", tostring(entry.kind), tostring(entry.id), tostring(entry.summary))
                    end
                    if #lines == 0 then
                        resultsText:SetText("No characters, item instances or operations matched.")
                    else
                        resultsText:SetText(table.concat(lines, "\n"))
                        local first = result.data.results[1]
                        if first and IsValid(targetEntry) and string.Trim(targetEntry:GetValue()) == "" then
                            targetEntry:SetText(first.id)
                        end
                    end
                end)
            end)
            searchButton:SetPos(380, y)
            searchButton:SetSize(120, 26)

            local previewButton = UI.Button(content, "Preview", function()
                Shared.Admin.repairPreview = nil
                Core.Request("admin.repairPreview", { kind = "auto", id = targetEntry:GetValue() }, function(result)
                    if not IsValid(previewText) then return end
                    if not result.ok then
                        previewText:SetText(result.error and result.error.message or "Could not preview that target.")
                        return
                    end
                    local data = result.data
                    Shared.Admin.repairPreview = data
                    local lines = {
                        string.format("Target: %s %s%s", tostring(data.kind), tostring(data.id), data.name and (" (" .. tostring(data.name) .. ")") or ""),
                        "Location: " .. tostring(data.location or "-"),
                        string.format("Can repair: %s%s", data.canRepair and "yes" or "no",
                            data.action and data.action ~= "none" and (" | action: " .. tostring(data.action)) or ""),
                        "Effect: " .. tostring(data.effect or "-"),
                        "State token: " .. tostring(data.revisionToken),
                    }
                    if type(data.items) == "table" then
                        lines[#lines + 1] = "Items (" .. #data.items .. "):"
                        for _, itemData in ipairs(data.items) do
                            lines[#lines + 1] = string.format("  %s %s x%s @ %s %s",
                                tostring(itemData.id), tostring(itemData.definitionId), tostring(itemData.quantity),
                                tostring(itemData.location), tostring(itemData.containerId or ""))
                        end
                    end
                    if type(data.operations) == "table" then
                        lines[#lines + 1] = "Operations (" .. #data.operations .. "):"
                        for _, operation in ipairs(data.operations) do
                            lines[#lines + 1] = string.format("  %s %s %s %s", tostring(operation.id),
                                tostring(operation.kind), tostring(operation.status), tostring(operation.error or ""))
                        end
                    end
                    lines[#lines + 1] = "History:"
                    if #(data.history or {}) == 0 then lines[#lines + 1] = "  none" end
                    for _, entry in ipairs(data.history or {}) do
                        lines[#lines + 1] = string.format("  %s %s %s %s",
                            U.DateStamp(entry.timestamp), tostring(entry.action), tostring(entry.actor), tostring(entry.details))
                    end
                    previewText:SetText(table.concat(lines, "\n"))
                end)
            end)
            previewButton:SetPos(380, y + 34)
            previewButton:SetSize(120, 26)
        end

        if Shared.can(Priv.INVENTORY_REPAIR) then
            local repairButton = UI.Button(content, "Confirm repair", function()
                local plan = Shared.Admin.repairPreview
                if not plan then
                    UI.Notify("Preview a repair target before confirming.", "warning")
                    return
                end
                local reason = string.Trim(reasonEntry:GetValue())
                if #reason < 3 or #reason > 160 then
                    UI.Notify("Enter a repair reason (3-160 characters).", "error")
                    return
                end
                UI.ConfirmRequest(content, "Apply this repair to " .. tostring(plan.id) .. "?\nEffect: "
                    .. tostring(plan.effect) .. "\nReason: " .. reason, "admin.repairCommit", {
                    requestId = UI.RequestId(),
                    kind = plan.kind,
                    id = plan.id,
                    action = plan.action,
                    reason = reason,
                    token = plan.revisionToken,
                }, function(result)
                    if not result.ok then
                        if result.error and result.error.code == "state_changed" then Shared.Admin.repairPreview = nil end
                        UI.Notify(result.error and result.error.message or "Repair failed.", "error")
                        return
                    end
                    Shared.Admin.repairPreview = nil
                    UI.Notify("Repair applied.", "success")
                end)
            end)
            repairButton:SetPos(380, y + 332)
            repairButton:SetSize(160, 26)
        end
        y = y + 374
    end

    if Shared.can(Priv.ECONOMY_ADJUST) then
        y = Shared.addCategory(content, "Economy adjustment", y + 10)
        local characterEntry = UI.TextEntry(content)
        characterEntry:SetPos(12, y)
        characterEntry:SetSize(300, 26)
        characterEntry:SetPlaceholderText("Character id")
        local deltaEntry = UI.TextEntry(content)
        deltaEntry:SetPos(324, y)
        deltaEntry:SetSize(100, 26)
        deltaEntry:SetPlaceholderText("Delta")
        local reasonEntry = UI.TextEntry(content)
        reasonEntry:SetPos(12, y + 40)
        reasonEntry:SetSize(300, 32)
        reasonEntry:SetPlaceholderText("Reason")
        local apply = UI.Button(content, "Apply", function()
            UI.ConfirmRequest(content, string.format("Adjust character %s by %s?\nReason: %s",
                characterEntry:GetValue(), deltaEntry:GetValue(), reasonEntry:GetValue()), "admin.economyAdjust", {
                characterId = characterEntry:GetValue(),
                delta = tonumber(deltaEntry:GetValue()),
                reason = reasonEntry:GetValue(),
                requestId = UI.RequestId(),
            }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not adjust the balance.", "error")
                    return
                end
                UI.Notify("Balance adjusted.", "success")
            end)
        end)
        apply:SetPos(324, y + 40)
        apply:SetSize(100, 32)
        y = y + 92
    end

    if Shared.can(Priv.POLICE_MANAGE) then
        y = Shared.addCategory(content, "Police release", y + 10)
        local characterEntry = UI.TextEntry(content)
        characterEntry:SetPos(12, y)
        characterEntry:SetSize(300, 26)
        characterEntry:SetPlaceholderText("Character id")
        local reasonEntry = UI.TextEntry(content)
        reasonEntry:SetPos(12, y + 40)
        reasonEntry:SetSize(300, 32)
        reasonEntry:SetPlaceholderText("Reason")
        local release = UI.Button(content, "Release", function()
            UI.ConfirmRequest(content, "Release character " .. characterEntry:GetValue() .. " from arrest?",
                "admin.policeRelease", {
                characterId = characterEntry:GetValue(),
                reason = reasonEntry:GetValue(),
                requestId = UI.RequestId(),
            }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not release the character.", "error")
                    return
                end
                UI.Notify("Character released.", "success")
            end)
        end)
        release:SetPos(324, y + 40)
        release:SetSize(120, 32)
        y = y + 92
    end

    if Shared.can(Priv.PROPERTIES_MANAGE) then
        y = Shared.addCategory(content, "Property release", y + 10)
        local propertyEntry = UI.TextEntry(content)
        propertyEntry:SetPos(12, y)
        propertyEntry:SetSize(300, 26)
        propertyEntry:SetPlaceholderText("Property id")
        local release = UI.Button(content, "Release property", function()
            UI.ConfirmRequest(content, "Release property " .. propertyEntry:GetValue() .. "? Its ownership and access will be removed.",
                "admin.releaseProperty", { propertyId = tonumber(propertyEntry:GetValue()) }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not release the property.", "error")
                    return
                end
                UI.Notify("Property released.", "success")
            end)
        end)
        release:SetPos(324, y)
        release:SetSize(150, 26)
        y = y + 40
    end

    if Shared.can(Priv.PANEL_VIEW) then
        y = Shared.addCategory(content, "Diagnostics report", y + 10)
        local reportButton = UI.Button(content, "Export diagnostics report", function()
            Core.Request("admin.report", {}, function(result)
                if not IsValid(reportButton) then return end
                if not result.ok then
                    UI.Notify(result.error and result.error.message or "Could not build the diagnostics report.", "error")
                    return
                end
                file.CreateDir("liferp")
                local stamp = os.date("%Y%m%d_%H%M%S")
                local path = "liferp/diagnostics_" .. stamp .. ".json"
                local ok = file.Write(path, util.TableToJSON(result.data, true))
                if ok then
                    UI.Notify("Diagnostics report saved to data/" .. path, "success")
                else
                    UI.Notify("Could not write the diagnostics report.", "error")
                end
            end)
        end)
        reportButton:SetPos(12, y)
        reportButton:SetSize(260, 34)
        y = y + 48
    end

    content:SetTall(y + 20)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildPanel()
    if IsValid(Shared.Admin.frame) then Shared.Admin.frame:Remove() end
    Shared.Admin.fieldErrorRefreshers = {}
    Shared.Admin.refreshDiff = nil

    local frame = UI.CreateFrame("LifeRP Administration", 1000, 700)
    Shared.Admin.frame = frame
    frame.OnRemove = function(self)
        if Shared.Admin.frame == self then Shared.Admin.frame = nil end
    end

    local headerPanel = UI.Panel(frame, 12, 40, frame:GetWide() - 24, 36)

    local cami = UI.Label(headerPanel, string.format("Revision %d  /  %s  /  Permissions checked on every action",
        Shared.Admin.revision, Shared.Admin.draftId and "Saved draft loaded" or "Published configuration"), "LifeRP.Small", UI.Theme.muted)
    cami:SetPos(8, 8)
    cami:SetSize(headerPanel:GetWide() - 210, 20)
    cami.Think = function(self)
        local errors = U.Count(Shared.Admin.invalid)
        self:SetText(string.format("Revision %d | %s%s", Shared.Admin.revision,
            Shared.Admin.draftId and "Draft saved" or "Draft not saved", errors > 0 and (" | " .. errors .. " invalid fields") or ""))
    end
    local mode = UI.ComboBox(headerPanel)
    mode:SetPos(headerPanel:GetWide() - 188, 4)
    mode:SetSize(180, 28)
    mode:AddChoice("Simple", "simple")
    mode:AddChoice("Advanced", "advanced")
    mode:SetValue(Shared.Admin.mode == Enums.AdminMode.SIMPLE and "Simple" or "Advanced")
    mode.OnSelect = function(_, _, _, selected)
        if selected ~= "simple" and selected ~= "advanced" then return end
        Shared.Admin.mode = selected
        cookie.Set("liferp.admin.editor", selected)
        Shared.buildPanel()
    end

    local sheet = UI.CreateTabs(frame, frame:GetWide() - 24, frame:GetTall() - 140)
    sheet:SetPos(12, 84)
    sheet.OnTabChanged = function(tab)
        for _, item in ipairs(sheet.Items) do
            if item.Tab == tab then Shared.Admin.tab = item.Name end
        end
    end
    local previousTab = Shared.Admin.tab

    if Shared.can(Priv.CONFIG_VIEW) and Shared.Admin.payload then
        Shared.buildSettings(sheet)
        if Shared.Admin.mode == Enums.AdminMode.ADVANCED then Shared.buildCatalog(sheet) end
        Shared.buildPocketTab(sheet)
        Shared.buildHistory(sheet)
    end
    if Shared.can(Priv.PANEL_VIEW) then Shared.buildModules(sheet) end
    if Shared.can(Priv.INVENTORY_INSPECT) or Shared.can(Priv.INVENTORY_REPAIR) or Shared.can(Priv.ECONOMY_ADJUST)
        or Shared.can(Priv.POLICE_MANAGE) or Shared.can(Priv.PROPERTIES_MANAGE) then
        buildMaintenance(sheet)
    end
    if Shared.can(Priv.AUDIT_VIEW) then Shared.buildAudit(sheet) end
    if Shared.can(Priv.CONFIG_EDIT) then Shared.buildCollection(sheet) end
    if Shared.can(Priv.CONFIG_EDIT) then Shared.buildBuyers(sheet) end
    if Shared.can(Priv.CONFIG_EDIT) then Shared.buildBuilderRemoval(sheet) end
    if Shared.can(Priv.CONFIG_EDIT) then Shared.buildZones(sheet) end
    if Shared.can(Priv.CONFIG_EDIT) then Shared.buildClandestineAdmin(sheet) end
    for _, item in ipairs(sheet.Items) do
        if item.Name == previousTab then sheet:SetActiveTab(item.Tab) end
    end

    local footerIndex = 0
    local footerCount = 2 + (Shared.can(Priv.CONFIG_EDIT) and 2 or 0) + (Shared.can(Priv.CONFIG_PUBLISH) and 1 or 0)
        + (Shared.can(Priv.CONFIG_VIEW) and 1 or 0) + (Shared.can(Priv.CONFIG_IMPORT) and 1 or 0)
    local function footerButton(text, x, callback, enabled)
        local button = UI.Button(frame, text, callback,
            text == "Publish" and "primary" or (text == "Discard" and "danger" or nil))
        local width = math.floor((frame:GetWide() - 24) / footerCount)
        button:SetPos(12 + footerIndex * width, frame:GetTall() - 44)
        button:SetSize(width - 8, 32)
        footerIndex = footerIndex + 1
        if text == "Publish" then
            button.Think = function(self) self:SetEnabled(Shared.Admin.draftId ~= nil and next(Shared.Admin.invalid) == nil) end
        end
        if enabled == false then button:SetEnabled(false) end
        return button
    end

    if Shared.can(Priv.CONFIG_EDIT) then
        footerButton("Save draft", 18, Shared.saveDraft)
    end
    if Shared.can(Priv.CONFIG_PUBLISH) then
        footerButton("Publish", 146, Shared.publishDraft)
    end
    if Shared.can(Priv.CONFIG_EDIT) then
        footerButton("Discard", 274, Shared.discardDraft)
    end
    if Shared.can(Priv.CONFIG_VIEW) then
        footerButton("Export", 402, Shared.exportConfig)
    end
    if Shared.can(Priv.CONFIG_IMPORT) then
        footerButton("Import", 530, Shared.openImport)
    end
    footerButton("Reload", 658, function() UI.OpenAdminPanel(true) end)
    footerButton("Close", 850, function() frame:Remove() end)
end

Shared.buildPanel = buildPanel
-- =========================================================================================================
-- Registration
-- =========================================================================================================

Maintenance.Start(function(ctx)
end)
