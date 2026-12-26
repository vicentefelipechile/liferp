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

local HEADER_HEIGHT = 36
local MODE_WIDTH = 180
local FOOTER_BUTTON_WIDTH = 120
local INSPECT_HEIGHT = 140
local RESULTS_HEIGHT = 112
local PREVIEW_HEIGHT = 140
local ORPHAN_HEIGHT = 72
local HINT_HEIGHT = 22
local ENTRY_WIDTH = 360
local SHORT_WIDTH = 120
local MEDIUM_WIDTH = 160
local WIDE_WIDTH = 270
local PURGE_WIDTH = 320
local DELTA_WIDTH = 100
local APPLY_WIDTH = 100
local RELEASE_WIDTH = 120
local PROPERTY_WIDTH = 150
local REPORT_WIDTH = 260
local REASON_HEIGHT = 32

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function dockTop(panel)
    panel:Dock(TOP)
    panel:DockMargin(0, 0, 0, UI.Spacing.sm)
    return panel
end

local function buildMaintenance(sheet)
    local scroll = UI.Scroll(sheet)
    sheet:AddSheet("Maintenance", scroll, "icon16/wrench.png")
    local content = Shared.createContent(scroll)

    Shared.addCategory(content, "Inventory")
    local itemEntry = dockTop(UI.TextEntry(content))
    itemEntry:SetPlaceholderText("Item instance id")
    itemEntry:SetWide(ENTRY_WIDTH)

    local inspectResult = UI.TextEntry(content)
    inspectResult:SetMultiline(true)
    inspectResult:SetEditable(false)
    inspectResult:SetPlaceholderText("Inspect an item to view its stored state.")
    inspectResult:SetTall(INSPECT_HEIGHT)
    dockTop(inspectResult)

    local inventoryActions = UI.Toolbar(content)
    if Shared.can(Priv.INVENTORY_INSPECT) then
        local inspect = UI.Button(inventoryActions, "Inspect item", function()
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
        inspect:SetWide(SHORT_WIDTH)
    end

    if Shared.can(Priv.INVENTORY_REPAIR) then
        local returnButton = UI.Button(inventoryActions, "Return item to bag", function()
            UI.ConfirmRequest(content, "Return item " .. itemEntry:GetValue() .. " to its owner's bag?",
                "admin.returnItem", { itemId = itemEntry:GetValue() }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not return the item.", "error")
                    return
                end
                UI.Notify("Item returned to the owner's bag.", "success")
            end)
        end)
        returnButton:SetWide(MEDIUM_WIDTH + 20)

        local reconcile = UI.Button(content, "Reconcile pending operations", function()
            UI.ConfirmRequest(content, "Retry all pending inventory operations?", "admin.reconcile", {}, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Reconciliation failed.", "error")
                    return
                end
                UI.Notify("Reconciliation completed.", "success")
            end)
        end)
        reconcile:SetWide(WIDE_WIDTH)
        dockTop(reconcile)
    end

    if Shared.can(Priv.INVENTORY_REPAIR) then
        Shared.addCategory(content, "Uncategorized items")
        local orphanHint = UI.Label(content, "Items that no longer belong to any category stay in inventories until you remove them.",
            "DermaDefault", UI.Theme.muted)
        orphanHint:SetTall(HINT_HEIGHT)
        dockTop(orphanHint)
        local orphanList = UI.ReadOnlyText(content)
        orphanList:SetTall(ORPHAN_HEIGHT)
        dockTop(orphanList)
        local orphanRow = UI.Toolbar(content)
        local orphanId = UI.TextEntry(orphanRow)
        orphanId:SetWide(240)
        orphanId:SetPlaceholderText("Item id")
        local refreshOrphans = UI.Button(orphanRow, "Refresh list", function()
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
        refreshOrphans:SetWide(SHORT_WIDTH)
        local purgeOrphans = UI.Button(orphanRow, "Also remove this item from all inventories", function()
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
        purgeOrphans:SetWide(PURGE_WIDTH)
        refreshOrphans:DoClick()
    end

    if Shared.can(Priv.INVENTORY_INSPECT) or Shared.can(Priv.INVENTORY_REPAIR) then
        Shared.addCategory(content, "Repair without SQL")
        local searchRow = UI.Toolbar(content)
        local searchEntry = UI.TextEntry(searchRow)
        searchEntry:SetWide(ENTRY_WIDTH)
        searchEntry:SetPlaceholderText("Character name/id, item instance id or operation id")

        local targetRow = UI.Toolbar(content)
        local targetEntry = UI.TextEntry(targetRow)
        targetEntry:SetWide(ENTRY_WIDTH)
        targetEntry:SetPlaceholderText("Target id (first search result prefilled)")

        local resultsText = UI.ReadOnlyText(content)
        resultsText:SetTall(RESULTS_HEIGHT)
        dockTop(resultsText)

        local previewText = UI.ReadOnlyText(content)
        previewText:SetTall(PREVIEW_HEIGHT)
        dockTop(previewText)

        local reasonRow = UI.Toolbar(content)
        local reasonEntry = UI.TextEntry(reasonRow)
        reasonEntry:SetWide(ENTRY_WIDTH)
        reasonEntry:SetPlaceholderText("Repair reason (required, 3-160 characters)")

        if Shared.can(Priv.INVENTORY_INSPECT) then
            local searchButton = UI.Button(searchRow, "Search", function()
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
            searchButton:SetWide(SHORT_WIDTH)

            local previewButton = UI.Button(targetRow, "Preview", function()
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
            previewButton:SetWide(SHORT_WIDTH)
        end

        if Shared.can(Priv.INVENTORY_REPAIR) then
            local repairButton = UI.Button(reasonRow, "Confirm repair", function()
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
            repairButton:SetWide(MEDIUM_WIDTH)
        end
    end

    if Shared.can(Priv.ECONOMY_ADJUST) then
        Shared.addCategory(content, "Economy adjustment")
        local economyRow = UI.Toolbar(content)
        local characterEntry = UI.TextEntry(economyRow)
        characterEntry:SetWide(ENTRY_WIDTH - 60)
        characterEntry:SetPlaceholderText("Character id")
        local deltaEntry = UI.TextEntry(economyRow)
        deltaEntry:SetWide(DELTA_WIDTH)
        deltaEntry:SetPlaceholderText("Delta")
        local economyReasonRow = UI.Toolbar(content)
        local reasonEntry = UI.TextEntry(economyReasonRow)
        reasonEntry:SetTall(REASON_HEIGHT)
        reasonEntry:SetWide(ENTRY_WIDTH - 60)
        reasonEntry:SetPlaceholderText("Reason")
        local apply = UI.Button(economyReasonRow, "Apply", function()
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
        apply:SetWide(APPLY_WIDTH)
    end

    if Shared.can(Priv.POLICE_MANAGE) then
        Shared.addCategory(content, "Police release")
        local policeId = dockTop(UI.TextEntry(content))
        policeId:SetPlaceholderText("Character id")
        policeId:SetWide(ENTRY_WIDTH - 60)
        local policeRow = UI.Toolbar(content)
        local reasonEntry = UI.TextEntry(policeRow)
        reasonEntry:SetTall(REASON_HEIGHT)
        reasonEntry:SetWide(ENTRY_WIDTH - 60)
        reasonEntry:SetPlaceholderText("Reason")
        local release = UI.Button(policeRow, "Release", function()
            UI.ConfirmRequest(content, "Release character " .. policeId:GetValue() .. " from arrest?",
                "admin.policeRelease", {
                characterId = policeId:GetValue(),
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
        release:SetWide(RELEASE_WIDTH)
    end

    if Shared.can(Priv.PROPERTIES_MANAGE) then
        Shared.addCategory(content, "Property release")
        local propertyRow = UI.Toolbar(content)
        local propertyEntry = UI.TextEntry(propertyRow)
        propertyEntry:SetWide(ENTRY_WIDTH - 60)
        propertyEntry:SetPlaceholderText("Property id")
        local release = UI.Button(propertyRow, "Release property", function()
            UI.ConfirmRequest(content, "Release property " .. propertyEntry:GetValue() .. "? Its ownership and access will be removed.",
                "admin.releaseProperty", { propertyId = tonumber(propertyEntry:GetValue()) }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not release the property.", "error")
                    return
                end
                UI.Notify("Property released.", "success")
            end)
        end)
        release:SetWide(PROPERTY_WIDTH)
    end

    if Shared.can(Priv.PANEL_VIEW) then
        Shared.addCategory(content, "Diagnostics report")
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
        reportButton:SetWide(REPORT_WIDTH)
        dockTop(reportButton)
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildPanel()
    if IsValid(Shared.Admin.frame) then Shared.Admin.frame:Remove() end
    Shared.Admin.fieldErrorRefreshers = {}
    Shared.Admin.refreshDiff = nil

    local frame = UI.Frame("LifeRP Administration", 1000, 700)
    Shared.Admin.frame = frame
    frame.OnRemove = function(self)
        if Shared.Admin.frame == self then Shared.Admin.frame = nil end
    end

    local headerPanel = UI.Card(frame)
    headerPanel:Dock(TOP)
    headerPanel:SetTall(HEADER_HEIGHT)
    headerPanel:DockMargin(0, 0, 0, UI.Spacing.sm)

    local mode = UI.ComboBox(headerPanel)
    mode:Dock(RIGHT)
    mode:SetWide(MODE_WIDTH)
    mode:AddChoice("Simple", "simple")
    mode:AddChoice("Advanced", "advanced")
    mode:SetValue(Shared.Admin.mode == Enums.AdminMode.SIMPLE and "Simple" or "Advanced")
    mode.OnSelect = function(_, _, _, selected)
        if selected ~= "simple" and selected ~= "advanced" then return end
        Shared.Admin.mode = selected
        cookie.Set("liferp.admin.editor", selected)
        Shared.buildPanel()
    end
    local cami = UI.Label(headerPanel, string.format("Revision %d  /  %s  /  Permissions checked on every action",
        Shared.Admin.revision, Shared.Admin.draftId and "Saved draft loaded" or "Published configuration"), "LifeRP.Small", UI.Theme.muted)
    cami:Dock(FILL)
    cami.Think = function(self)
        local errors = U.Count(Shared.Admin.invalid)
        self:SetText(string.format("Revision %d | %s%s", Shared.Admin.revision,
            Shared.Admin.draftId and "Draft saved" or "Draft not saved", errors > 0 and (" | " .. errors .. " invalid fields") or ""))
    end

    local footer = UI.Toolbar(frame)
    footer:Dock(BOTTOM)
    footer:DockMargin(0, UI.Spacing.sm, 0, 0)
    local function footerButton(text, callback, enabled)
        local button = UI.Button(footer, text, callback,
            text == "Publish" and "primary" or (text == "Discard" and "danger" or nil))
        button:SetWide(FOOTER_BUTTON_WIDTH)
        if text == "Publish" then
            button.Think = function(self) self:SetEnabled(Shared.Admin.draftId ~= nil and next(Shared.Admin.invalid) == nil) end
        end
        if enabled == false then button:SetEnabled(false) end
        return button
    end

    if Shared.can(Priv.CONFIG_EDIT) then
        footerButton("Save draft", Shared.saveDraft)
    end
    if Shared.can(Priv.CONFIG_PUBLISH) then
        footerButton("Publish", Shared.publishDraft)
    end
    if Shared.can(Priv.CONFIG_EDIT) then
        footerButton("Discard", Shared.discardDraft)
    end
    if Shared.can(Priv.CONFIG_VIEW) then
        footerButton("Export", Shared.exportConfig)
    end
    if Shared.can(Priv.CONFIG_IMPORT) then
        footerButton("Import", Shared.openImport)
    end
    footerButton("Reload", function() UI.OpenAdminPanel(true) end)
    footerButton("Close", function() frame:Remove() end)

    local sheet = UI.Tabs(frame)
    sheet:Dock(FILL)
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
        Shared.buildPropertiesTab(sheet)
        Shared.buildCreditShop(sheet)
    end
    if Shared.can(Priv.INVENTORY_INSPECT) or Shared.can(Priv.INVENTORY_REPAIR) or Shared.can(Priv.ECONOMY_ADJUST)
        or Shared.can(Priv.POLICE_MANAGE) or Shared.can(Priv.PROPERTIES_MANAGE) then
        buildMaintenance(sheet)
    end
    if Shared.can(Priv.AUDIT_VIEW) then Shared.buildAudit(sheet) end
    if Shared.can(Priv.CONFIG_EDIT) then Shared.buildCollection(sheet) end
    if Shared.can(Priv.CONFIG_EDIT) then Shared.buildBuyers(sheet) end
    if Shared.can(Priv.CONFIG_EDIT) then Shared.buildZones(sheet) end
    if Shared.can(Priv.CONFIG_EDIT) then Shared.buildClandestineAdmin(sheet) end
    for _, item in ipairs(sheet.Items) do
        if item.Name == previousTab then sheet:SetActiveTab(item.Tab) end
    end
end

Shared.buildPanel = buildPanel
-- =========================================================================================================
-- Registration
-- =========================================================================================================

Maintenance.Start(function(ctx)
end)
