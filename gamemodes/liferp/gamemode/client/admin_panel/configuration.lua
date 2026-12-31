-- =========================================================================================================
-- LifeRP / client/admin_panel/configuration.lua
-- Configuration tab: category rail, search, settings fields, catalog sections and draft actions.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Schema = LifeRP.ConfigSchema

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Configuration = LifeRP.Core.Extend("admin_panel").To("configuration")
local Shared = Configuration.Category().Shared
local Priv = Enums.Privilege

local RAIL_WIDTH = 240
local HEADER_HEIGHT = 36
local DRAWER_HEIGHT = 180
local IMPORT_LABEL_HEIGHT = 36
local IMPORT_BUTTON_WIDTH = 220
local CATALOG_ROOTS = {
    credit_shop = "credit_shop.entries",
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function formatValue(definition, value)
    if value == nil then return "—" end
    if definition.type == "bool" then return value and "Enabled" or "Disabled" end
    if type(value) == "table" then
        if definition.type == "stringlist" then
            if #value == 0 then return "None" end
            return table.concat(value, ", ")
        end
        return #value .. " records"
    end
    if definition.unit and type(value) == "number" then return tostring(value) .. " " .. definition.unit end
    return tostring(value)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildSettings(sheet)
    local page = vgui.Create("DPanel", sheet)
    sheet:AddSheet("Configuration", page, "icon16/cog.png")
    page.Paint = function() end

    local rail = vgui.Create("DPanel", page)
    rail.Paint = function() end
    rail:Dock(LEFT)
    rail:SetWide(RAIL_WIDTH)
    rail:DockMargin(0, 0, UI.Spacing.sm, 0)

    local searchEntry = UI.TextEntry(rail)
    searchEntry:Dock(TOP)
    searchEntry:SetTall(32)
    searchEntry:DockMargin(0, 0, 0, UI.Spacing.sm)
    searchEntry:SetPlaceholderText("Search settings...")
    searchEntry:SetUpdateOnType(true)

    local railScroll = UI.Scroll(rail)
    railScroll:Dock(FILL)
    local railList = UI.FillScroll(railScroll)

    local content = vgui.Create("DPanel", page)
    content.Paint = function() end
    content:Dock(FILL)

    local header = vgui.Create("DPanel", content)
    header.Paint = function() end
    header:Dock(TOP)
    header:SetTall(HEADER_HEIGHT)
    header:DockMargin(0, 0, 0, UI.Spacing.sm)

    local drawerOpen = false
    local drawer
    local changesButton = UI.Button(header, "Changes (0)", function()
        drawerOpen = not drawerOpen
        drawer:SetVisible(drawerOpen)
        drawer:SetTall(drawerOpen and DRAWER_HEIGHT or 0)
        content:InvalidateLayout(true)
        if drawerOpen and Shared.Admin.refreshCounts then Shared.Admin.refreshCounts() end
    end)
    changesButton:Dock(RIGHT)
    changesButton:SetWide(150)

    local title = UI.Label(header, "", "LifeRP.Title")
    title:Dock(FILL)

    drawer = UI.Card(content)
    drawer:Dock(BOTTOM)
    drawer:SetTall(0)
    drawer:SetVisible(false)
    drawer:DockMargin(0, UI.Spacing.sm, 0, 0)
    local drawerScroll = UI.Scroll(drawer)
    drawerScroll:Dock(FILL)
    local drawerList = UI.FillScroll(drawerScroll)

    local body = vgui.Create("DPanel", content)
    body.Paint = function() end
    body:Dock(FILL)

    local sections = {}
    local activeSection

    local function addRailHeading(text)
        local heading = UI.Label(railList, text, "LifeRP.Subtitle")
        heading:Dock(TOP)
        heading:SetTall(24)
        heading:DockMargin(0, UI.Spacing.sm, 0, UI.Spacing.xs)
    end

    local function settingsDefinitions()
        local categories, order = {}, {}
        for _, definition in ipairs(Schema.entries) do
            if definition.type ~= "jobs" and definition.type ~= "catalog"
                and definition.type ~= "categories" and definition.type ~= "positions"
                and definition.type ~= "credit_shop" and definition.category ~= "Locker" then
                if not categories[definition.category] then
                    categories[definition.category] = {}
                    order[#order + 1] = definition.category
                end
                local fields = categories[definition.category]
                fields[#fields + 1] = definition
            end
        end
        return categories, order
    end

    local applySearch
    local refreshCounts
    local selectSection

    local function buildSectionPanel()
        local panel = vgui.Create("DPanel", body)
        panel.Paint = function() end
        panel:Dock(FILL)
        panel:SetVisible(false)
        return panel
    end

    local function registerSection(section)
        sections[#sections + 1] = section
        local button = UI.Button(railList, section.title, function() selectSection(section) end)
        button:Dock(TOP)
        button:SetTall(32)
        button:DockMargin(0, 0, 0, UI.Spacing.xs)
        section.button = button
        return section
    end

    addRailHeading("Settings")
    local categories, order = settingsDefinitions()
    for _, category in ipairs(order) do
        local panel = buildSectionPanel()
        local scroll = UI.Scroll(panel)
        scroll:Dock(FILL)
        local list = Shared.createContent(scroll)
        local section = registerSection({
            id = "settings." .. category,
            title = category,
            kind = "settings",
            category = category,
            panel = panel,
            rows = {},
        })
        for _, definition in ipairs(categories[category]) do
            local row = Shared.addField(list, definition)
            section.rows[#section.rows + 1] = { definition = definition, row = row }
        end
    end

    addRailHeading("Catalog")
    local function catalogChanged()
        Shared.Admin.draftId = nil
        if Shared.Admin.refreshCounts then Shared.Admin.refreshCounts() end
        if Shared.Admin.refreshStatus then Shared.Admin.refreshStatus() end
    end
    for _, catalog in ipairs(UI.CatalogSections(Shared.Admin.payload)) do
        local panel = buildSectionPanel()
        local holder = vgui.Create("DPanel", panel)
        holder.Paint = function() end
        holder:Dock(FILL)
        registerSection({
            id = "catalog." .. catalog[1],
            title = catalog[2],
            kind = "catalog",
            key = catalog[1],
            root = catalog[3] or CATALOG_ROOTS[catalog[1]],
            panel = panel,
        })
        UI.BuildAdminCatalogSection(holder, catalog[1], Shared.Admin.payload, Shared.can(Priv.CONFIG_EDIT), catalogChanged)
    end
    do
        local panel = buildSectionPanel()
        local holder = vgui.Create("DPanel", panel)
        holder.Paint = function() end
        holder:Dock(FILL)
        registerSection({
            id = "catalog.credit_shop",
            title = "Credits",
            kind = "catalog",
            root = CATALOG_ROOTS.credit_shop,
            panel = panel,
        })
        Shared.buildCreditShop(holder)
    end
    do
        local panel = buildSectionPanel()
        local holder = vgui.Create("DPanel", panel)
        holder.Paint = function() end
        holder:Dock(FILL)
        registerSection({
            id = "catalog.pocket",
            title = "Pocket",
            kind = "pocket",
            panel = panel,
        })
        Shared.buildPocketTab(holder)
    end

    local function changedKeysFor(section)
        local changed = {}
        if section.kind == "settings" then
            for _, rowData in ipairs(section.rows) do
                local definition = rowData.definition
                local before = U.GetPath(Shared.Admin.activePayload, definition.key)
                local after = U.GetPath(Shared.Admin.payload, definition.key)
                if not U.DeepEqual(before, after) then
                    changed[#changed + 1] = { section = section, rowData = rowData, definition = definition, before = before, after = after }
                end
            end
        elseif section.kind == "catalog" then
            local before = U.GetPath(Shared.Admin.activePayload, section.root)
            local after = U.GetPath(Shared.Admin.payload, section.root)
            if not U.DeepEqual(before, after) then
                changed[#changed + 1] = { section = section, before = before, after = after }
            end
        elseif section.kind == "pocket" then
            local beforePocket = U.GetPath(Shared.Admin.activePayload, "inventory.pocketable_entities")
            local afterPocket = U.GetPath(Shared.Admin.payload, "inventory.pocketable_entities")
            if not U.DeepEqual(beforePocket, afterPocket) then
                changed[#changed + 1] = { section = section, before = beforePocket, after = afterPocket }
            end
        end
        return changed
    end

    refreshCounts = function()
        local query = string.lower(string.Trim(searchEntry:GetValue() or ""))
        local totalChanged = 0
        local allChanged = {}
        for _, section in ipairs(sections) do
            local changed = changedKeysFor(section)
            section.changed = #changed
            totalChanged = totalChanged + #changed
            for _, entry in ipairs(changed) do allChanged[#allChanged + 1] = entry end
            local invalid = 0
            if section.kind == "settings" then
                for _, rowData in ipairs(section.rows) do
                    if Shared.Admin.invalid[rowData.definition.key] then invalid = invalid + 1 end
                end
            end
            local text = section.title
            if #changed > 0 then text = text .. " (" .. #changed .. ")" end
            if invalid > 0 then text = text .. " !" .. invalid end
            if query ~= "" and section.matches and section.matches > 0 then text = text .. " [" .. section.matches .. "]" end
            section.button:SetText(text)
        end
        changesButton:SetText("Changes (" .. totalChanged .. ")")
        if drawerOpen then
            drawerList:Clear()
            if #allChanged == 0 then
                local empty = UI.Label(drawerList, "No differences from the published configuration.", "LifeRP.Body", UI.Theme.muted)
                empty:Dock(TOP)
                empty:SetTall(24)
            end
            for _, entry in ipairs(allChanged) do
                local section = entry.section
                local text
                if entry.definition then
                    text = entry.definition.label .. ": " .. formatValue(entry.definition, entry.before)
                        .. " → " .. formatValue(entry.definition, entry.after)
                elseif section.kind == "pocket" then
                    local pseudo = { type = "stringlist" }
                    text = "Pocket & Entities: " .. formatValue(pseudo, entry.before) .. " → " .. formatValue(pseudo, entry.after)
                else
                    local beforeCount = type(entry.before) == "table" and #entry.before or 0
                    local afterCount = type(entry.after) == "table" and #entry.after or 0
                    text = section.title .. ": " .. beforeCount .. " records → " .. afterCount .. " records"
                end
                local row = UI.Card(drawerList)
                row:Dock(TOP)
                row:SetTall(36)
                row:DockMargin(0, 0, 0, UI.Spacing.xs)
                row:SetCursor("hand")
                local rowLabel = UI.Label(row, text)
                rowLabel:Dock(FILL)
                rowLabel:DockMargin(UI.Spacing.sm, 0, UI.Spacing.sm, 0)
                rowLabel:SetMouseInputEnabled(false)
                row.OnMousePressed = function()
                    selectSection(section)
                    if string.Trim(searchEntry:GetValue() or "") ~= "" then
                        searchEntry:SetText("")
                        applySearch()
                    end
                end
            end
        end
    end
    Shared.Admin.refreshCounts = refreshCounts

    applySearch = function()
        local query = string.lower(string.Trim(searchEntry:GetValue() or ""))
        for _, section in ipairs(sections) do
            section.matches = 0
            if section.kind == "settings" then
                for _, rowData in ipairs(section.rows) do
                    local definition = rowData.definition
                    local haystack = string.lower(definition.label .. " " .. definition.key .. " " .. (definition.description or ""))
                    local matched = query == "" or string.find(haystack, query, 1, true) ~= nil
                    if matched then section.matches = section.matches + 1 end
                    if section == activeSection then
                        rowData.row:SetVisible(matched)
                    end
                end
            end
        end
        if Shared.Admin.refreshCounts then Shared.Admin.refreshCounts() end
    end

    selectSection = function(section)
        activeSection = section
        Shared.Admin.configSection = section.id
        for _, candidate in ipairs(sections) do
            candidate.panel:SetVisible(candidate == section)
            candidate.button.LifeRPActive = candidate == section
        end
        local countText = ""
        if section.kind == "settings" then countText = " · " .. #section.rows .. " settings" end
        title:SetText(section.title .. countText)
        applySearch()
    end
    searchEntry.OnValueChange = applySearch

    local initial = sections[1]
    for _, section in ipairs(sections) do
        if section.id == Shared.Admin.configSection then initial = section end
    end
    selectSection(initial)
    refreshCounts()
end

local function saveDraft()
    if not Shared.Admin.payload then
        UI.Notify("There is no configuration loaded.", "error")
        return
    end
    if next(Shared.Admin.invalid) then
        local first = next(Shared.Admin.invalid)
        UI.Notify("Cannot save: " .. tostring(Shared.Admin.invalid[first]), "error")
        return
    end
    Core.Request("config.saveDraft", {
        payload = Shared.Admin.payload,
        baseRevision = Shared.Admin.revision,
    }, function(result)
        if not result.ok then
            local message = result.error.message or "Could not save the draft."
            local fields = result.error.fields
            if type(fields) == "table" then
                for _, field in ipairs(fields) do
                    if type(field.key) == "string" and field.key ~= "" then
                        Shared.Admin.invalid[field.key] = tostring(field.message or result.error.message or "Invalid value.")
                    end
                end
                if fields[1] then
                    message = message .. " " .. tostring(fields[1].message or "")
                end
            end
            if Shared.Admin.refreshFieldErrors then Shared.Admin.refreshFieldErrors() end
            if Shared.Admin.refreshCounts then Shared.Admin.refreshCounts() end
            UI.Notify(message, "error")
            return
        end
        Shared.Admin.invalid = {}
        if Shared.Admin.refreshFieldErrors then Shared.Admin.refreshFieldErrors() end
        if Shared.Admin.refreshCounts then Shared.Admin.refreshCounts() end
        Shared.Admin.draftId = result.data.draftId
        Shared.Admin.revision = result.data.revision or Shared.Admin.revision
        UI.Notify(string.format("Draft saved with %d change(s).", #(result.data.changes or {})), "success")
    end)
end

local function publishDraft()
    if not Shared.Admin.draftId then
        UI.Notify("Save a draft before publishing.", "warning")
        return
    end
    UI.ConfirmRequest(Shared.Admin.frame, "Publish this saved draft to the running server?", "config.publish", {
        draftId = Shared.Admin.draftId,
        expectedRevision = Shared.Admin.revision,
    }, function(result)
        if not result.ok then
            UI.Notify(result.error.message or "Could not publish the configuration.", "error")
            return
        end
        UI.Notify("Published configuration revision " .. tostring(result.data.revision) .. ".", "success")
        UI.OpenAdminPanel(true)
    end)
end

local function discardDraft()
    UI.ConfirmRequest(Shared.Admin.frame, "Discard your saved draft and unsaved edits?", "config.discardDraft", {}, function(result)
        if not result.ok then
            UI.Notify(result.error.message or "Could not discard the draft.", "error")
            return
        end
        Shared.Admin.draftId = nil
        UI.Notify("Draft discarded.", "success")
        UI.OpenAdminPanel(true)
    end)
end

local function exportConfig()
    if not Shared.Admin.payload then
        UI.Notify("There is no configuration to export.", "error")
        return
    end
    file.CreateDir("liferp")
    local path = string.format("liferp/config_export_%d.json", Shared.Admin.revision)
    local export = { schemaVersion = Schema.version, payload = Shared.Admin.payload }
    local ok = file.Write(path, util.TableToJSON(export, true))
    if ok then
        UI.Notify("Exported to data/" .. path, "success")
    else
        UI.Notify("Could not write the export file.", "error")
    end
end

local function openImport()
    if IsValid(Shared.Admin.importFrame) then Shared.Admin.importFrame:Remove() end
    local frame = UI.Frame("Import saved configuration", 620, 240)
    Shared.Admin.importFrame = frame

    local files = file.Find("liferp/*.json", "DATA") or {}
    local selected

    local actions = UI.Toolbar(frame)
    actions:Dock(BOTTOM)
    actions:DockMargin(0, UI.Spacing.sm, 0, 0)
    local load = UI.Button(actions, "Validate and save draft", function()
        if not selected then UI.Notify("Select a saved export first.", "warning"); return end
        local parsed = util.JSONToTable(file.Read("liferp/" .. selected, "DATA") or "")
        if type(parsed) ~= "table" then
            UI.Notify("That saved export could not be read.", "error")
            return
        end
        if parsed.schemaVersion ~= nil or parsed.payload ~= nil then
            if parsed.schemaVersion ~= Schema.version then
                UI.Notify(string.format("Unsupported configuration export version %s (expected %s).",
                    tostring(parsed.schemaVersion), tostring(Schema.version)), "error")
                return
            end
            if type(parsed.payload) ~= "table" then
                UI.Notify("That saved export has no configuration payload.", "error")
                return
            end
            parsed = parsed.payload
        end
        UI.ConfirmRequest(frame, "Replace your saved draft with this imported configuration?", "config.importDraft", {
            payload = parsed,
            baseRevision = Shared.Admin.revision,
        }, function(result)
            if not result.ok then
                local message = result.error.message or "The imported configuration was rejected."
                local fields = result.error.fields
                if type(fields) == "table" and fields[1] then message = message .. " " .. tostring(fields[1].message or "") end
                UI.Notify(message, "error")
                return
            end
            UI.Notify("Imported configuration saved as a draft.", "success")
            if IsValid(Shared.Admin.importFrame) then Shared.Admin.importFrame:Remove() end
            Shared.Admin.importFrame = nil
            UI.OpenAdminPanel(true)
        end)
    end)
    load:SetWide(IMPORT_BUTTON_WIDTH)

    local label = UI.Label(frame, "Choose a saved export. Import creates a draft; it does not activate it.",
        "LifeRP.Body", UI.Theme.muted)
    label:Dock(TOP)
    label:SetTall(IMPORT_LABEL_HEIGHT)
    label:DockMargin(0, 0, 0, UI.Spacing.sm)

    local picker = UI.ComboBox(frame)
    picker:Dock(TOP)
    for index, name in ipairs(files) do
        picker:AddChoice(name, index)
    end
    picker:SetValue(#files > 0 and "Select an export" or "No saved exports")
    picker.OnSelect = function(_, _, _, index) selected = files[index] end
end

Shared.buildSettings = buildSettings
Shared.saveDraft = saveDraft
Shared.publishDraft = publishDraft
Shared.discardDraft = discardDraft
Shared.exportConfig = exportConfig
Shared.openImport = openImport

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Configuration.Start(function(ctx)
end)
