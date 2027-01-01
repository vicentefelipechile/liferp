-- =========================================================================================================
-- LifeRP / client/admin_forms/catalog.lua
-- Catalog editors: shared sidebar/search/filter shell with per-category layouts, validations and actions.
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

local Catalog = Core.Extend("admin_forms").To("catalog")
local Shared = Catalog.Category().Shared

local SIDEBAR_WIDTH = 320
local SEARCH_HEIGHT = 30
local FILTER_HEIGHT = 26
local LIST_ROW_HEIGHT = 40
local LIST_TEXT_WIDTH = 284
local ACTION_BAR_HEIGHT = 36
local HEADER_CARD_HEIGHT = 60
local HEADER_ICON_SIZE = 44
local HEADER_TEXT_WIDTH = 520
local CONTROL_WIDTH = 260
local CONTROL_WIDTH_NUMBER = 150
local CONTROL_WIDTH_BOOL = 170
local CONTROL_WIDTH_CHOICE = 230
local CONTROL_HEIGHT = 28
local LABEL_HEIGHT = 18
local DESCRIPTION_HEIGHT = 28
local ROW_PADDING = 8
local MULTILINE_HEIGHT = 68
local LIST_EDITOR_HEIGHT = 116
local COLOR_HEIGHT = 140
local BROWSE_WIDTH = 78
local CHECK_ROW_HEIGHT = 24
local OPTION_LIST_MAX_HEIGHT = 144
local WEAPON_PICKER_HEIGHT = 188
local WEAPON_ASSIGNED_ROW_HEIGHT = 40
local WEAPON_REMOVE_WIDTH = 74
local WEAPON_SELECT_WIDTH = 150
local WEAPON_DIALOG_WIDTH = 640
local WEAPON_DIALOG_HEIGHT = 560
local WEAPON_DIALOG_SEARCH_WIDTH = 420
local WEAPON_DIALOG_COUNT_WIDTH = 170
local WEAPON_DIALOG_ROW_HEIGHT = 30
local WEAPON_DIALOG_ACTION_HEIGHT = 34
local DEFAULT_ICON_MODEL = "models/props_junk/cardboard_box004a.mdl"

local DEFAULT_ITEM_SECTIONS = {
    { title = "Identity", fields = { "id", "name", "category", "description", "model" } },
    { title = "Shop & access", fields = { "price", "quantity", "jobs", "sellable", "sell_price", "purchasable", "enabled", "sort" } },
}

local ITEM_SECTIONS = {
    entity = {
        { title = "Identity", fields = { "id", "name", "category", "description", "model" } },
        { title = "Shop & access", fields = { "price", "quantity", "jobs", "sellable", "sell_price", "purchasable", "enabled", "sort" } },
        { title = "Inventory & equipment", fields = { "width", "height", "container_cols", "container_rows", "stackable", "max_stack", "weapon_class", "adapter" } },
        { title = "Use & placement", fields = { "usable", "use_health", "use_armor", "use_sound", "place_class", "max_owned", "direct_purchase" } },
    },
    shipment = {
        { title = "Identity", fields = { "id", "name", "category", "description", "model" } },
        { title = "Shop & access", fields = { "price", "quantity", "jobs", "sellable", "sell_price", "purchasable", "enabled", "sort" } },
        { title = "Weapon delivery", fields = { "width", "height", "stackable", "max_stack", "weapon_class", "adapter", "weapon_batch" } },
    },
    ammo = {
        { title = "Identity", fields = { "id", "name", "category", "description", "model" } },
        { title = "Shop & access", fields = { "price", "quantity", "jobs", "sellable", "sell_price", "purchasable", "enabled", "sort" } },
        { title = "Ammo placement", fields = { "width", "height", "stackable", "max_stack", "place_class", "use_sound" } },
    },
    vehicle = {
        { title = "Identity", fields = { "id", "name", "category", "description", "model" } },
        { title = "Shop & access", fields = { "price", "quantity", "jobs", "sellable", "sell_price", "purchasable", "enabled", "sort" } },
        { title = "Vehicle", fields = { "vehicle_class", "vehicle_script" } },
    },
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function adminShared()
    return Core.Service("admin_panel")
end

local function adminPayload()
    return adminShared().Admin.payload
end

local function categoryForSection(key)
    if type(key) ~= "string" then return nil end
    local categoryId = key:match("^catalog%.(.+)$")
    if not categoryId then return nil end
    return LifeRP.Catalog.Category(categoryId)
end

local function payloadItems(payload)
    return LifeRP.Catalog.ItemsFromPayload(payload or {})
end

local function sortedKeys(value)
    local keys = {}
    for key in pairs(value or {}) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

local function recordsFor(payload, key)
    if key == "jobs" or key == "categories" then return U.Copy(payload[key] or {}) end
    local category = categoryForSection(key)
    if category then
        local list = U.GetPath(payload, category.configKey)
        return U.Copy(type(list) == "table" and list or {})
    end
    local records = {}
    local maps = payload.positions.maps
    for _, map in ipairs(sortedKeys(maps)) do
        for _, name in ipairs(sortedKeys(maps[map])) do
            local value = maps[map][name]
            local ang = value.ang or {}
            records[#records + 1] = {
                map = map, kind = name,
                x = value.pos.x, y = value.pos.y, z = value.pos.z,
                pitch = ang.p or 0, yaw = ang.y or 0, roll = ang.r or 0,
            }
        end
    end
    return records
end

local function writeRecords(payload, key, records)
    if key == "jobs" or key == "categories" then
        payload[key] = records
        return
    end
    local category = categoryForSection(key)
    if category then
        U.SetPath(payload, category.configKey, U.Copy(records))
        return
    end
    local maps = payload.positions.maps
    for map in pairs(maps) do maps[map] = {} end
    for _, record in ipairs(records) do
        maps[record.map] = maps[record.map] or {}
        maps[record.map][record.kind] = {
            pos = { x = record.x, y = record.y, z = record.z },
            ang = { p = record.pitch, y = record.yaw, r = record.roll },
        }
    end
end

local function recordKey(record)
    return record.id or (tostring(record.map) .. "/" .. tostring(record.key or record.kind))
end

local function errorsText(result)
    local messages = {}
    for index, issue in ipairs(result.errors or {}) do
        if index > 5 then
            messages[#messages + 1] = "..."
            break
        end
        messages[#messages + 1] = Shared.detailLabel(issue.key) .. ": " .. tostring(issue.message)
    end
    return table.concat(messages, " | ")
end

local function validateChange(payload, key, records)
    local candidate = U.Copy(payload)
    writeRecords(candidate, key, records)
    local result = Schema.Validate(candidate)
    if not result.ok then return false, errorsText(result) end
    writeRecords(payload, key, records)
    return true
end

local function specFromRaw(raw)
    local spec = { key = raw[1], label = raw[2], kind = raw[3], description = raw[5] }
    if raw[3] == "choice" or raw[3] == "location" then
        spec.options = raw[4]
    elseif raw[3] == "list" or raw[3] == "capabilities" then
        spec.source = raw[4]
    end
    return spec
end

local function makeField(key, label, kind, description, extra)
    local spec = { key = key, label = label, kind = kind, description = description }
    for name, value in pairs(extra or {}) do spec[name] = value end
    return spec
end

local function fieldsFromRaw(rawList)
    local fields, order = {}, {}
    for _, raw in ipairs(rawList or {}) do
        local spec = specFromRaw(raw)
        fields[spec.key] = spec
        order[#order + 1] = spec.key
    end
    return fields, order
end

local function buildSections(fields, order, mapping)
    local sections, used = {}, {}
    for _, entry in ipairs(mapping) do
        local keys = {}
        for _, key in ipairs(entry.fields) do
            if fields[key] and not used[key] then
                used[key] = true
                keys[#keys + 1] = key
            end
        end
        if #keys > 0 then sections[#sections + 1] = { title = entry.title, fields = keys } end
    end
    local rest = {}
    for _, key in ipairs(order) do
        if fields[key] and not used[key] then
            used[key] = true
            rest[#rest + 1] = key
        end
    end
    if #rest > 0 then sections[#sections + 1] = { title = "More details", fields = rest } end
    return sections
end

local function itemCategoryChoices(payload)
    local presets = { "Food", "Medical", "Weapons", "Tools", "Gear", "Contraband", "Devices" }
    local seen, choices, extra = {}, {}, {}
    for _, value in ipairs(presets) do
        seen[value] = true
        choices[#choices + 1] = { value, value }
    end
    for _, item in ipairs(payloadItems(payload)) do
        local value = item.category
        if type(value) == "string" and value ~= "" and not seen[value] then
            seen[value] = true
            extra[#extra + 1] = { value, value }
        end
    end
    table.sort(extra, function(a, b) return a[1] < b[1] end)
    for _, entry in ipairs(extra) do choices[#choices + 1] = entry end
    return choices
end

local function buildItemFieldLayout(category)
    local fields, order = fieldsFromRaw(category.fields or {})
    for _, spec in pairs(fields) do
        if spec.key == "model" then
            spec.browser = "model"
            spec.stacked = true
        elseif spec.key == "category" then
            spec.kind = "choice"
            spec.options = function(payload) return itemCategoryChoices(payload) end
        end
    end
    local mapping = ITEM_SECTIONS[category.id] or DEFAULT_ITEM_SECTIONS
    return fields, buildSections(fields, order, mapping)
end

local function jobChoices(payload)
    local choices = {}
    for _, job in ipairs(payload.jobs or {}) do
        if type(job) == "table" and type(job.id) == "string" and job.id ~= "" then
            choices[#choices + 1] = { job.id, job.name or job.id }
        end
    end
    return choices
end

local function itemChoices(payload)
    local choices, seen = {}, {}
    for _, item in ipairs(payloadItems(payload)) do
        if type(item.id) == "string" and item.id ~= "" and not seen[item.id] then
            seen[item.id] = true
            choices[#choices + 1] = { item.id, item.name or item.id }
        end
    end
    return choices
end

local function mapPointChoices(payload)
    local choices, seen = {}, {}
    local maps = (payload.positions and payload.positions.maps) or {}
    for _, definitions in pairs(maps) do
        if type(definitions) == "table" then
            for key in pairs(definitions) do
                if type(key) == "string" and not seen[key] then
                    seen[key] = true
                    choices[#choices + 1] = { key, key }
                end
            end
        end
    end
    table.sort(choices, function(a, b) return a[1] < b[1] end)
    return choices
end

local function weaponChoices(payload)
    local choices, seen = {}, {}
    for _, item in ipairs(payloadItems(payload)) do
        local class = LifeRP.Catalog.WeaponClass(item, payload)
        if class ~= "" and not seen[class] then
            seen[class] = true
            choices[#choices + 1] = { class, item.name or class }
        end
    end
    return choices
end

local function weaponDisplayName(payload, class)
    for _, option in ipairs(weaponChoices(payload)) do
        if option[1] == class then return option[2] end
    end
    local stored = weapons.GetStored(class)
    if stored and type(stored.PrintName) == "string" and stored.PrintName ~= "" then
        return stored.PrintName
    end
    return class
end

local function allWeaponEntries(payload)
    local names, ordered, entries = {}, {}, {}
    for _, option in ipairs(weaponChoices(payload)) do
        if not names[option[1]] then
            names[option[1]] = option[2] or option[1]
            ordered[#ordered + 1] = option[1]
        end
    end
    for _, class in ipairs(ordered) do
        entries[#entries + 1] = { class = class, name = names[class] }
    end
    local extra, seen = {}, {}
    for class in pairs(names) do seen[class] = true end
    for _, definition in ipairs(weapons.GetList() or {}) do
        local class = definition.ClassName
        if type(class) == "string" and class ~= "" and not seen[class] then
            seen[class] = true
            extra[#extra + 1] = { class = class, name = definition.PrintName or class }
        end
    end
    table.sort(extra, function(a, b)
        local left, right = string.lower(tostring(a.name)), string.lower(tostring(b.name))
        if left == right then return a.class < b.class end
        return left < right
    end)
    for _, entry in ipairs(extra) do entries[#entries + 1] = entry end
    return entries
end

local function resolveFieldOptions(field, payload)
    if type(field.options) == "function" then return field.options(payload) end
    if field.kind == "choice" or field.kind == "location" then return field.options end
    if field.kind == "capabilities" then return Shared.CAPABILITIES end
    local source = field.source
    if source == "jobs" then return jobChoices(payload) end
    if source == "items" then return itemChoices(payload) end
    if source == "map_points" then return mapPointChoices(payload) end
    if source == "tools" then return Shared.JOB_TOOLS end
    if source == "weapons" or source == "weapon_classes" then return weaponChoices(payload) end
    return nil
end

local function setEnabledRecursive(panel, enabled)
    panel:SetEnabled(enabled)
    for _, child in ipairs(panel:GetChildren()) do setEnabledRecursive(child, enabled) end
end

local function buttonWidth(text)
    surface.SetFont("LifeRP.Body")
    return math.max(84, math.ceil(surface.GetTextSize(tostring(text or ""))) + 28)
end

local function isStackedField(field)
    return field.stacked == true or field.kind == "text" or field.kind == "list"
        or field.kind == "capabilities" or field.kind == "color" or field.kind == "job_categories"
end

local function controlWidthFor(field)
    if field.controlWidth then return field.controlWidth end
    if field.kind == "number" then return CONTROL_WIDTH_NUMBER end
    if field.kind == "bool" then return CONTROL_WIDTH_BOOL end
    if field.kind == "choice" or field.kind == "location" then return CONTROL_WIDTH_CHOICE end
    return CONTROL_WIDTH
end

-- =========================================================================================================
-- Field controls
-- =========================================================================================================

local function createTextControl(parent, field, ctx, multiline)
    local entry = UI.TextEntry(parent)
    entry:Dock(TOP)
    entry:SetTall(multiline and MULTILINE_HEIGHT or CONTROL_HEIGHT)
    entry:SetUpdateOnType(true)
    if multiline then
        entry:SetMultiline(true)
    end
    local loading = false
    entry.OnValueChange = function()
        if loading then return end
        ctx.onChange()
    end
    local control = { panel = entry, height = multiline and MULTILINE_HEIGHT or CONTROL_HEIGHT }
    function control.setValue(value)
        loading = true
        entry:SetText(value == nil and "" or tostring(value))
        loading = false
    end
    function control.getValue()
        return entry:GetValue()
    end
    function control.setEditable(enabled)
        entry:SetEditable(enabled)
        entry:SetEnabled(enabled)
    end
    return control
end

local function createNumberControl(parent, field, ctx)
    local entry = UI.TextEntry(parent, "DNumberWang")
    entry:Dock(TOP)
    entry:SetTall(CONTROL_HEIGHT)
    entry:SetDecimals(0)
    entry:SetMinMax(field.min or -1000000000, field.max or 1000000000)
    local loading = false
    entry.OnValueChanged = function()
        if loading then return end
        ctx.onChange()
    end
    local control = { panel = entry, height = CONTROL_HEIGHT }
    function control.setValue(value)
        loading = true
        entry:SetValue(tonumber(value) or 0)
        loading = false
    end
    function control.getValue()
        return tonumber(entry:GetValue()) or 0
    end
    function control.setEditable(enabled)
        entry:SetEnabled(enabled)
    end
    return control
end

local function createModelControl(parent, field, ctx)
    local container = vgui.Create("DPanel", parent)
    container:Dock(TOP)
    container:SetTall(CONTROL_HEIGHT)
    container.Paint = function() end
    local browse = UI.Button(container, "Browse...", function()
        UI.OpenModelBrowser(function(path)
            local entry = container.entry
            entry:SetText(path)
            ctx.onChange()
        end, field.browser)
    end)
    browse:Dock(RIGHT)
    browse:SetWide(BROWSE_WIDTH)
    browse:DockMargin(UI.Spacing.xs, 0, 0, 0)
    local entry = UI.TextEntry(container)
    entry:Dock(FILL)
    entry:SetUpdateOnType(true)
    container.entry = entry
    local loading = false
    entry.OnValueChange = function()
        if loading then return end
        ctx.onChange()
    end
    local control = { panel = container, height = CONTROL_HEIGHT }
    function control.setValue(value)
        loading = true
        entry:SetText(value == nil and "" or tostring(value))
        loading = false
    end
    function control.getValue()
        return entry:GetValue()
    end
    function control.setEditable(enabled)
        entry:SetEditable(enabled)
        entry:SetEnabled(enabled)
        browse:SetEnabled(enabled)
    end
    return control
end

local function createBoolControl(parent, field, ctx)
    local check = vgui.Create("DCheckBoxLabel", parent)
    check:Dock(TOP)
    check:SetTall(CHECK_ROW_HEIGHT)
    check:SetFont("LifeRP.Body")
    check:SetTextColor(UI.Theme.text)
    check:SetText(field.label or "Enabled")
    local loading = false
    check.OnChange = function(_, value)
        check:SetText(value and "Enabled" or "Disabled")
        if loading then return end
        ctx.onChange()
    end
    local control = { panel = check, height = CHECK_ROW_HEIGHT }
    function control.setValue(value)
        loading = true
        check:SetChecked(value == true)
        check:SetText(value == true and "Enabled" or "Disabled")
        loading = false
    end
    function control.getValue()
        return check:GetChecked()
    end
    function control.setEditable(enabled)
        check:SetEnabled(enabled)
    end
    return control
end

local function createChoiceControl(parent, field, ctx)
    local combo = UI.ComboBox(parent)
    combo:Dock(TOP)
    combo:SetTall(CONTROL_HEIGHT)
    local choices = resolveFieldOptions(field, ctx.payload()) or {}
    local labels = {}
    for _, option in ipairs(choices) do
        labels[option[1]] = option[2]
        combo:AddChoice(tostring(option[2]), option[1])
    end
    local chosen
    local loading = false
    combo.OnSelect = function(_, _, _, data)
        if loading then return end
        chosen = data
        ctx.onChange()
    end
    local control = { panel = combo, height = CONTROL_HEIGHT }
    function control.setValue(value)
        loading = true
        chosen = value
        local label = labels[value]
        combo:SetValue(label ~= nil and tostring(label) or (value ~= nil and tostring(value) or ""))
        loading = false
    end
    function control.getValue()
        return chosen
    end
    function control.setEditable(enabled)
        combo:SetEnabled(enabled)
    end
    return control
end

local function createColorControl(parent, field, ctx)
    local mixer = vgui.Create("DColorMixer", parent)
    mixer:Dock(TOP)
    mixer:SetTall(COLOR_HEIGHT)
    mixer:SetPalette(false)
    mixer:SetAlphaBar(false)
    mixer:SetWangs(true)
    local loading = false
    mixer.ValueChanged = function()
        if loading then return end
        ctx.onChange()
    end
    local control = { panel = mixer, height = COLOR_HEIGHT }
    function control.setValue(value)
        loading = true
        local color = type(value) == "table" and value or { 200, 200, 200 }
        mixer:SetColor(Color(tonumber(color[1]) or 200, tonumber(color[2]) or 200, tonumber(color[3]) or 200))
        loading = false
    end
    function control.getValue()
        local picked = mixer:GetColor()
        return { math.floor(picked.r + 0.5), math.floor(picked.g + 0.5), math.floor(picked.b + 0.5) }
    end
    function control.setEditable(enabled)
        mixer:SetEnabled(enabled)
    end
    return control
end

local function createFreeListControl(parent, field, ctx)
    local loading = false
    local editor = UI.StringListEditor(parent, {}, nil, LIST_EDITOR_HEIGHT, function()
        if loading then return end
        ctx.onChange()
    end, nil)
    local control = { panel = editor, height = LIST_EDITOR_HEIGHT }
    function control.setValue(value)
        loading = true
        editor:SetValues(type(value) == "table" and value or {})
        loading = false
    end
    function control.getValue()
        return editor:GetValues()
    end
    function control.setEditable(enabled)
        setEnabledRecursive(editor, enabled)
    end
    return control
end

local function openWeaponSelection(currentValues, payload, onApply)
    local frame = UI.Frame("Select weapons", WEAPON_DIALOG_WIDTH, WEAPON_DIALOG_HEIGHT)
    local bar = UI.Toolbar(frame)
    local search = UI.TextEntry(bar)
    search:SetWide(WEAPON_DIALOG_SEARCH_WIDTH)
    search:SetPlaceholderText("Search weapons...")
    search:SetUpdateOnType(true)
    local countLabel = UI.Label(bar, "", "LifeRP.Small", UI.Theme.muted)
    countLabel:SetWide(WEAPON_DIALOG_COUNT_WIDTH)

    local scroll = UI.Scroll(frame)
    scroll:Dock(FILL)
    local list = UI.FillScroll(scroll)

    local selectedList, selectedSet = {}, {}
    for _, class in ipairs(currentValues) do
        if not selectedSet[class] then
            selectedSet[class] = true
            selectedList[#selectedList + 1] = class
        end
    end

    local entries = allWeaponEntries(payload)
    local known = {}
    for _, entry in ipairs(entries) do known[entry.class] = true end
    for _, class in ipairs(currentValues) do
        if not known[class] then
            known[class] = true
            entries[#entries + 1] = { class = class, name = weaponDisplayName(payload, class) }
        end
    end

    local actions = vgui.Create("DPanel", frame)
    actions:Dock(BOTTOM)
    actions:SetTall(WEAPON_DIALOG_ACTION_HEIGHT)
    actions:DockMargin(0, UI.Spacing.sm, 0, 0)
    actions.Paint = function() end
    local applyButton
    local function updateCounts()
        local shown = 0
        for _, row in ipairs(list:GetChildren()) do
            if IsValid(row) and row:IsVisible() then shown = shown + 1 end
        end
        countLabel:SetText(string.format("%d shown · %d selected", shown, #selectedList))
        if applyButton then
            applyButton:SetText(string.format("Apply selection (%d)", #selectedList))
        end
    end

    local rows = {}
    local function rowText(entry)
        local selected = selectedSet[entry.class] == true
        local text = entry.name == entry.class and entry.class
            or (tostring(entry.name) .. "  ·  " .. entry.class)
        return (selected and "[X] " or "[ ] ") .. text
    end
    local function toggle(entry)
        if selectedSet[entry.class] then
            selectedSet[entry.class] = nil
            for index = #selectedList, 1, -1 do
                if selectedList[index] == entry.class then table.remove(selectedList, index) end
            end
        else
            selectedSet[entry.class] = true
            selectedList[#selectedList + 1] = entry.class
        end
        local row = rows[entry.class]
        row.button.LifeRPActive = selectedSet[entry.class] == true
        row.button:SetText(rowText(entry))
        updateCounts()
    end

    for _, entry in ipairs(entries) do
        local row = {
            entry = entry,
            haystack = string.lower(tostring(entry.name or entry.class)) .. " " .. entry.class,
        }
        row.button = UI.Button(list, rowText(entry), function() toggle(entry) end)
        row.button:SetTall(WEAPON_DIALOG_ROW_HEIGHT)
        row.button:SetTooltip(entry.class)
        row.button.LifeRPActive = selectedSet[entry.class] == true
        rows[entry.class] = row
    end

    local function applySearch()
        local query = string.lower(string.Trim(search:GetValue() or ""))
        for _, row in pairs(rows) do
            row.button:SetVisible(query == "" or row.haystack:find(query, 1, true) ~= nil)
        end
        list:InvalidateLayout(true)
        scroll:InvalidateLayout(true)
        updateCounts()
    end
    search.OnValueChange = function() applySearch() end

    applyButton = UI.Button(actions, "Apply selection", function()
        frame:Remove()
        onApply(U.Copy(selectedList))
    end, "primary")
    applyButton:Dock(RIGHT)
    applyButton:DockMargin(UI.Spacing.xs, 0, 0, 0)
    applyButton:SetWide(180)
    local cancelButton = UI.Button(actions, "Cancel", function() frame:Remove() end)
    cancelButton:Dock(RIGHT)
    cancelButton:SetWide(100)

    applySearch()
end

local function createWeaponPickerControl(parent, ctx)
    local container = vgui.Create("DPanel", parent)
    container:Dock(TOP)
    container:SetTall(WEAPON_PICKER_HEIGHT)
    container.Paint = function() end

    local topBar = vgui.Create("DPanel", container)
    topBar:Dock(TOP)
    topBar:SetTall(30)
    topBar.Paint = function() end
    local assignedTitle = UI.Label(topBar, "Assigned (0)", "LifeRP.Small", UI.Theme.muted)
    assignedTitle:Dock(FILL)
    assignedTitle:SetMouseInputEnabled(false)
    local selectButton = UI.Button(topBar, "Select weapons...", function()
        if not editable then return end
        openWeaponSelection(values, ctx.payload(), function(selected)
            applyValues(selected, true)
        end)
    end)
    selectButton:Dock(RIGHT)
    selectButton:SetWide(WEAPON_SELECT_WIDTH)

    local assignedScroll = UI.Scroll(container)
    assignedScroll:Dock(FILL)
    assignedScroll:DockMargin(0, UI.Spacing.xs, 0, 0)
    local assignedRows = UI.FillScroll(assignedScroll)
    local emptyLabel = UI.Label(assignedRows, "No weapons assigned. Use Select weapons to add them.",
        "LifeRP.Small", UI.Theme.muted)
    emptyLabel:Dock(TOP)
    emptyLabel:SetTall(24)
    emptyLabel:SetMouseInputEnabled(false)

    local values, selectedSet = {}, {}
    local assignedRowByClass = {}
    local editable = true
    local loading = false

    local function changed()
        if loading then return end
        ctx.onChange()
    end

    local syncAssignedRows
    local removeWeapon
    removeWeapon = function(class)
        if not editable or not selectedSet[class] then return end
        for index = #values, 1, -1 do
            if values[index] == class then table.remove(values, index) end
        end
        selectedSet[class] = nil
        syncAssignedRows()
        changed()
    end

    local function createAssignedRow(class)
        local row = UI.Card(assignedRows)
        row:Dock(TOP)
        row:SetTall(WEAPON_ASSIGNED_ROW_HEIGHT)
        row:DockMargin(0, 0, 0, UI.Spacing.xs)
        local remove = UI.Button(row, "Remove", function() removeWeapon(class) end, "danger")
        remove:Dock(RIGHT)
        remove:SetWide(WEAPON_REMOVE_WIDTH)
        remove:DockMargin(UI.Spacing.xs, 4, 4, 4)
        remove:SetEnabled(editable)
        local body = vgui.Create("DPanel", row)
        body:Dock(FILL)
        body:DockMargin(8, 3, 4, 3)
        body.Paint = function() end
        local name = UI.Label(body, weaponDisplayName(ctx.payload(), class), "LifeRP.Body")
        name:Dock(TOP)
        name:SetTall(18)
        name:SetMouseInputEnabled(false)
        local classLabel = UI.Label(body, class, "LifeRP.Small", UI.Theme.muted)
        classLabel:Dock(FILL)
        classLabel:SetMouseInputEnabled(false)
        assignedRowByClass[class] = { panel = row, remove = remove }
    end

    syncAssignedRows = function()
        if not IsValid(assignedRows) then return end
        for class, entry in pairs(assignedRowByClass) do
            if not selectedSet[class] then
                entry.panel:Remove()
                assignedRowByClass[class] = nil
            end
        end
        for _, class in ipairs(values) do
            if not assignedRowByClass[class] then createAssignedRow(class) end
        end
        assignedTitle:SetText("Assigned (" .. #values .. ")")
        emptyLabel:SetVisible(#values == 0)
        assignedRows:InvalidateLayout(true)
        assignedScroll:InvalidateLayout(true)
    end

    local function applyValues(newValues, notify)
        values, selectedSet = {}, {}
        for _, class in ipairs(newValues or {}) do
            if not selectedSet[class] then
                selectedSet[class] = true
                values[#values + 1] = class
            end
        end
        syncAssignedRows()
        if notify then changed() end
    end

    local control = { panel = container, height = WEAPON_PICKER_HEIGHT }
    function control.setValue(value)
        loading = true
        local list, seen = {}, {}
        if type(value) == "table" then
            for key, entry in pairs(value) do
                local class = type(key) == "number" and entry or (entry and key)
                if type(class) == "string" and class ~= "" and not seen[class] then
                    seen[class] = true
                    list[#list + 1] = class
                end
            end
        end
        applyValues(list, false)
        loading = false
    end
    function control.getValue()
        return U.Copy(values)
    end
    function control.setEditable(enabled)
        editable = enabled
        selectButton:SetEnabled(enabled)
        for _, entry in pairs(assignedRowByClass) do entry.remove:SetEnabled(enabled) end
    end
    syncAssignedRows()
    return control
end

local function createCheckListControl(parent, optionsFn, ctx)
    local scroll = UI.Scroll(parent)
    scroll:Dock(TOP)
    scroll:SetTall(CHECK_ROW_HEIGHT)
    local canvas = vgui.Create("DPanel", scroll)
    scroll:AddItem(canvas)
    canvas:Dock(TOP)
    canvas.Paint = function() end
    canvas.PerformLayout = function(self) self:SizeToChildren(false, true) end
    local boxes, selected, currentOptions = {}, {}, {}
    local signature
    local loading = false
    local control = { panel = scroll, height = CHECK_ROW_HEIGHT, editable = true }

    local function updateHeight(count)
        local height = math.min(OPTION_LIST_MAX_HEIGHT, math.max(CHECK_ROW_HEIGHT, count * CHECK_ROW_HEIGHT))
        scroll:SetTall(height)
        control.height = height
        if ctx.resize then ctx.resize() end
    end

    local function rebuild(options)
        boxes = {}
        currentOptions = options
        canvas:Clear()
        if #options == 0 then
            local empty = UI.Label(canvas, "No options available.", "LifeRP.Small", UI.Theme.muted)
            empty:Dock(TOP)
            empty:SetTall(CHECK_ROW_HEIGHT)
            empty:SetMouseInputEnabled(false)
        end
        for _, option in ipairs(options) do
            local check = vgui.Create("DCheckBoxLabel", canvas)
            check:Dock(TOP)
            check:SetTall(CHECK_ROW_HEIGHT)
            check:SetFont("LifeRP.Body")
            check:SetTextColor(UI.Theme.text)
            check:SetText(tostring(option[2]))
            check:SetChecked(selected[option[1]] == true)
            check:SetEnabled(control.editable)
            check.OnChange = function(_, enabled)
                if loading then return end
                if enabled then
                    selected[option[1]] = true
                else
                    selected[option[1]] = nil
                end
                ctx.onChange()
            end
            boxes[#boxes + 1] = { value = option[1], check = check }
        end
        canvas:InvalidateLayout(true)
        scroll:InvalidateLayout(true)
        updateHeight(#options)
    end

    local function optionsWithSelection()
        local list, seen = {}, {}
        for _, option in ipairs(optionsFn() or {}) do
            if not seen[option[1]] then
                seen[option[1]] = true
                list[#list + 1] = { option[1], option[2] or tostring(option[1]) }
            end
        end
        for value in pairs(selected) do
            if not seen[value] then
                seen[value] = true
                list[#list + 1] = { value, tostring(value) }
            end
        end
        return list
    end

    function control.setValue(value)
        loading = true
        selected = {}
        if type(value) == "table" then
            for key, entry in pairs(value) do
                if type(key) == "number" then
                    selected[entry] = true
                elseif entry then
                    selected[key] = true
                end
            end
        end
        local options = optionsWithSelection()
        local parts = {}
        for _, option in ipairs(options) do
            parts[#parts + 1] = tostring(option[1]) .. "=" .. tostring(option[2])
        end
        local nextSignature = table.concat(parts, "\0")
        if nextSignature ~= signature then
            signature = nextSignature
            rebuild(options)
        else
            for _, entry in ipairs(boxes) do
                entry.check:SetChecked(selected[entry.value] == true)
            end
        end
        loading = false
    end

    function control.getValue()
        local result, seen = {}, {}
        for _, option in ipairs(currentOptions) do
            if selected[option[1]] and not seen[option[1]] then
                seen[option[1]] = true
                result[#result + 1] = option[1]
            end
        end
        for value in pairs(selected) do
            if not seen[value] then
                seen[value] = true
                result[#result + 1] = value
            end
        end
        return result
    end

    function control.setEditable(enabled)
        control.editable = enabled
        for _, entry in ipairs(boxes) do entry.check:SetEnabled(enabled) end
    end
    return control
end

local function buildFieldControl(parent, field, ctx)
    if field.picker == "weapons" then
        return createWeaponPickerControl(parent, ctx)
    end
    if field.browser == "model" or field.browser == "playermodel" then
        return createModelControl(parent, field, ctx)
    end
    if field.kind == "id" or field.kind == "string" then
        return createTextControl(parent, field, ctx, false)
    end
    if field.kind == "text" then
        return createTextControl(parent, field, ctx, true)
    end
    if field.kind == "number" then
        return createNumberControl(parent, field, ctx)
    end
    if field.kind == "bool" then
        return createBoolControl(parent, field, ctx)
    end
    if field.kind == "choice" or field.kind == "location" then
        return createChoiceControl(parent, field, ctx)
    end
    if field.kind == "color" then
        return createColorControl(parent, field, ctx)
    end
    if field.kind == "job_categories" then
        return createCheckListControl(parent, function()
            local choices = {}
            for _, category in ipairs(ctx.payload().categories or {}) do
                choices[#choices + 1] = { category.id, category.name or category.id }
            end
            return choices
        end, ctx)
    end
    if field.kind == "list" or field.kind == "capabilities" then
        local options = resolveFieldOptions(field, ctx.payload())
        if options == nil then
            return createFreeListControl(parent, field, ctx)
        end
        return createCheckListControl(parent, function()
            return resolveFieldOptions(field, ctx.payload()) or {}
        end, ctx)
    end
    error("Unknown catalog field kind " .. tostring(field.kind), 0)
end

-- =========================================================================================================
-- Editor shell
-- =========================================================================================================

local function buildCatalogEditor(parent, config)
    local editable = config.editable
    if type(config.filters) ~= "table" or #config.filters == 0 then
        config.filters = { { id = "all", label = "All", test = function() return true end } }
    end
    local state = {
        records = {}, entries = {}, current = nil, base = nil,
        selectedKey = nil, originalKey = nil, isNew = false, explicitNew = false,
        dirty = false, suppress = false, filterId = config.filters[1].id, query = "",
    }
    local updateActions, updateActiveRow, applyFilters, refreshList, loadRecord
    local showForm, showEmpty, selectEntry, startNew, saveCurrent, revertCurrent, deleteCurrent, duplicateCurrent
    local updateHeader

    local sidebar = vgui.Create("DPanel", parent)
    sidebar:Dock(LEFT)
    sidebar:SetWide(SIDEBAR_WIDTH)
    sidebar:DockMargin(0, 0, UI.Spacing.sm, 0)
    sidebar.Paint = function() end

    local search = UI.TextEntry(sidebar)
    search:Dock(TOP)
    search:SetTall(SEARCH_HEIGHT)
    search:DockMargin(0, 0, 0, UI.Spacing.xs)
    search:SetPlaceholderText(config.searchPlaceholder or "Search...")
    search:SetUpdateOnType(true)

    local filterBar = vgui.Create("DPanel", sidebar)
    filterBar:Dock(TOP)
    filterBar:DockMargin(0, 0, 0, UI.Spacing.xs)
    filterBar.Paint = function() end
    local filterRows = math.ceil(#config.filters / 2)
    local filterWidth = math.floor((SIDEBAR_WIDTH - UI.Spacing.xs) / 2)
    filterBar:SetTall(filterRows * FILTER_HEIGHT + (filterRows - 1) * UI.Spacing.xs)
    local filterButtons = {}
    for index, filter in ipairs(config.filters) do
        local column = (index - 1) % 2
        local rowIndex = math.floor((index - 1) / 2)
        local button = UI.Button(filterBar, filter.label, function()
            state.filterId = filter.id
            applyFilters()
        end)
        button:SetPos(column * (filterWidth + UI.Spacing.xs), rowIndex * (FILTER_HEIGHT + UI.Spacing.xs))
        button:SetSize(filterWidth, FILTER_HEIGHT)
        filterButtons[filter.id] = button
    end

    local newButton
    if config.newRecord then
        newButton = UI.Button(sidebar, config.newButtonLabel or "New item", function()
            startNew(nil, false)
        end, "primary")
        newButton:Dock(BOTTOM)
        newButton:SetTall(30)
        newButton:DockMargin(0, UI.Spacing.sm, 0, 0)
        newButton:SetEnabled(editable)
    end

    local listScroll = UI.Scroll(sidebar)
    listScroll:Dock(FILL)
    local listCanvas = vgui.Create("DPanel", listScroll)
    listScroll:AddItem(listCanvas)
    listCanvas:Dock(TOP)
    listCanvas.Paint = function() end
    listCanvas.PerformLayout = function(self) self:SizeToChildren(false, true) end
    local listEmptyLabel = UI.Label(listCanvas, "No matches.", "LifeRP.Body", UI.Theme.muted)
    listEmptyLabel:Dock(TOP)
    listEmptyLabel:SetTall(24)
    listEmptyLabel:DockMargin(UI.Spacing.xs, 0, 0, 0)
    listEmptyLabel:SetVisible(false)

    local detail = vgui.Create("DPanel", parent)
    detail:Dock(FILL)
    detail.Paint = function() end

    local actionBar = vgui.Create("DPanel", detail)
    actionBar:Dock(BOTTOM)
    actionBar:SetTall(ACTION_BAR_HEIGHT)
    actionBar:DockMargin(0, UI.Spacing.sm, 0, 0)
    actionBar.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end

    local detailScroll = UI.Scroll(detail)
    detailScroll:Dock(FILL)
    local inner = UI.FillScroll(detailScroll)

    local api
    local primary = UI.Button(actionBar, config.addLabel or "Add to draft", function()
        saveCurrent()
    end, "primary")
    primary:Dock(RIGHT)
    primary:DockMargin(UI.Spacing.xs, UI.Spacing.xs, 0, UI.Spacing.xs)

    local revertButton = UI.Button(actionBar, "Revert", function()
        revertCurrent()
    end)
    revertButton:Dock(RIGHT)
    revertButton:DockMargin(UI.Spacing.xs, UI.Spacing.xs, 0, UI.Spacing.xs)

    local duplicateButton
    if config.duplicate then
        duplicateButton = UI.Button(actionBar, "Duplicate", function()
            duplicateCurrent()
        end)
        duplicateButton:Dock(RIGHT)
        duplicateButton:DockMargin(UI.Spacing.xs, UI.Spacing.xs, 0, UI.Spacing.xs)
    end

    local deleteButton
    if config.remove then
        deleteButton = UI.Button(actionBar, "Remove", function()
            deleteCurrent()
        end, "danger")
        deleteButton:Dock(RIGHT)
        deleteButton:DockMargin(UI.Spacing.xs, UI.Spacing.xs, 0, UI.Spacing.xs)
    end

    local extraButtons = {}
    for _, action in ipairs(config.actions or {}) do
        local button = UI.Button(actionBar, action.label, function()
            if action.handler and api then action.handler(api) end
        end, action.tone)
        button:Dock(RIGHT)
        button:DockMargin(UI.Spacing.xs, UI.Spacing.xs, 0, UI.Spacing.xs)
        button:SetWide(buttonWidth(action.label))
        extraButtons[#extraButtons + 1] = button
    end

    local statusLabel = UI.Label(actionBar, "", "LifeRP.Small", UI.Theme.muted)
    statusLabel:Dock(FILL)
    statusLabel:DockMargin(UI.Spacing.sm, 0, UI.Spacing.sm, 0)
    statusLabel:SetContentAlignment(4)

    local headerCard = UI.Card(inner)
    headerCard:SetTall(HEADER_CARD_HEIGHT)
    local headerIcon
    if config.showPreview then
        headerIcon = UI.ModelIcon(headerCard, DEFAULT_ICON_MODEL, HEADER_ICON_SIZE)
        if headerIcon then
            headerIcon:Dock(RIGHT)
            headerIcon:DockMargin(UI.Spacing.sm, 0, 0, 0)
        end
    end
    local headerTitle = UI.Label(headerCard, "", "LifeRP.Subtitle")
    headerTitle:Dock(TOP)
    headerTitle:SetTall(22)
    local headerDetail = UI.Label(headerCard, "", "LifeRP.Small", UI.Theme.muted)
    headerDetail:Dock(FILL)

    local emptyCard = UI.Empty(inner, config.emptyTitle or "No entries", config.emptyMessage or "Use the sidebar to create one.")
    emptyCard:SetVisible(false)

    local sectionPanels = {}
    local fieldRows = {}
    local rowsByKey = {}

    local function markDirty()
        state.dirty = true
        updateActions()
    end

    local function updateHeaderModel()
        if not headerIcon then return end
        local modelField = rowsByKey.model
        local model = modelField and modelField.control.getValue()
        if type(model) ~= "string" or model == "" or not util.IsValidModel(model) then
            model = DEFAULT_ICON_MODEL
        end
        headerIcon:SetModel(model)
    end

    local function handleFieldChange(field)
        if state.suppress then return end
        state.dirty = true
        if field.key == "model" then updateHeaderModel() end
        updateActions()
    end

    for _, section in ipairs(config.sections) do
        local category = UI.Category(inner, section.title)
        local body = category:GetBody()
        body:DockPadding(UI.Spacing.xs, 0, UI.Spacing.xs, 0)
        sectionPanels[#sectionPanels + 1] = category
        for _, key in ipairs(section.fields) do
            local field = config.fields[key]
            if field then
                local row = vgui.Create("DPanel", body)
                row:Dock(TOP)
                row.Paint = function(_, w, h)
                    surface.SetDrawColor(UI.Theme.border)
                    surface.DrawRect(0, h - 1, w, 1)
                end
                local left = vgui.Create("DPanel", row)
                left.Paint = function() end
                local label = UI.Label(left, field.label or field.key, "LifeRP.Body")
                label:Dock(TOP)
                label:SetTall(LABEL_HEIGHT)
                local description
                if field.description and field.description ~= "" then
                    description = UI.Label(left, field.description, "LifeRP.Small", UI.Theme.muted)
                    description:Dock(TOP)
                    description:SetTall(DESCRIPTION_HEIGHT)
                end
                local host = vgui.Create("DPanel", row)
                host.Paint = function() end
                local stacked = isStackedField(field)
                local layoutRow
                local control = buildFieldControl(host, field, {
                    payload = config.payload,
                    onChange = function() handleFieldChange(field) end,
                    resize = function() if layoutRow then layoutRow() end end,
                })
                local labelBlock = LABEL_HEIGHT + (description and DESCRIPTION_HEIGHT or 0)
                if stacked then
                    left:Dock(TOP)
                    host:Dock(TOP)
                    host:DockMargin(0, UI.Spacing.xs, 0, 0)
                else
                    host:Dock(RIGHT)
                    host:SetWide(controlWidthFor(field))
                    host:DockMargin(UI.Spacing.sm, 0, 0, 0)
                    left:Dock(FILL)
                end
                layoutRow = function()
                    local controlH = control.height or CONTROL_HEIGHT
                    local rowH
                    if stacked then
                        rowH = labelBlock + UI.Spacing.xs + controlH + ROW_PADDING
                        left:SetTall(labelBlock)
                        host:SetTall(controlH)
                    else
                        rowH = math.max(labelBlock, controlH) + ROW_PADDING
                        left:SetTall(rowH)
                        host:SetTall(rowH)
                    end
                    row:SetTall(rowH)
                    if IsValid(body) then body:InvalidateLayout(true) end
                    if IsValid(category) then category:InvalidateLayout(true) end
                    if IsValid(inner) then inner:InvalidateLayout(true) end
                end
                layoutRow()
                local rowData = { field = field, control = control, panel = row }
                fieldRows[#fieldRows + 1] = rowData
                rowsByKey[field.key] = rowData
            end
        end
    end

    local function findEntry(key)
        if key == nil then return nil end
        for _, entry in ipairs(state.entries) do
            if entry.key == key then return entry end
        end
        return nil
    end

    local function applyFilterRow(entry)
        local payload = config.payload()
        local query = string.lower(string.Trim(state.query or ""))
        local activeFilter = config.filters[1]
        for _, filter in ipairs(config.filters) do
            if filter.id == state.filterId then activeFilter = filter end
        end
        local haystack = string.lower(
            (entry.title or "") .. " " .. tostring(entry.key or "") .. " " .. (entry.detail or "") .. " " .. (entry.search or "")
        )
        local visible = activeFilter.test(entry.record, payload)
            and (query == "" or haystack:find(query, 1, true) ~= nil)
        entry.row:SetVisible(visible)
        entry.row.LifeRPActive = state.selectedKey ~= nil and not state.explicitNew and entry.key == state.selectedKey
        return visible
    end

    applyFilters = function()
        local payload = config.payload()
        local counts = {}
        for _, filter in ipairs(config.filters) do counts[filter.id] = 0 end
        for _, entry in ipairs(state.entries) do
            for _, filter in ipairs(config.filters) do
                if filter.test(entry.record, payload) then counts[filter.id] = counts[filter.id] + 1 end
            end
        end
        local shown = 0
        for _, entry in ipairs(state.entries) do
            if applyFilterRow(entry) then shown = shown + 1 end
        end
        for _, filter in ipairs(config.filters) do
            local button = filterButtons[filter.id]
            if button then
                button:SetText(filter.label .. " (" .. tostring(counts[filter.id] or 0) .. ")")
                button.LifeRPActive = filter.id == state.filterId
            end
        end
        listEmptyLabel:SetVisible(shown == 0)
        listCanvas:InvalidateLayout(true)
        listScroll:InvalidateLayout(true)
    end

    search.OnValueChange = function()
        state.query = search:GetValue() or ""
        applyFilters()
    end

    showEmpty = function()
        headerCard:SetVisible(false)
        for _, section in ipairs(sectionPanels) do section:SetVisible(false) end
        emptyCard:SetVisible(true)
        actionBar:SetVisible(false)
        inner:InvalidateLayout(true)
    end

    showForm = function()
        emptyCard:SetVisible(false)
        headerCard:SetVisible(true)
        for _, section in ipairs(sectionPanels) do section:SetVisible(true) end
        actionBar:SetVisible(true)
        inner:InvalidateLayout(true)
    end

    updateHeader = function(record)
        local title, detail
        if state.explicitNew then
            title = config.newTitle or "New entry"
            detail = config.newDetail or "Not added to the draft yet."
        else
            title = config.titleOf(record)
            detail = config.detailOf(record)
        end
        title = tostring(title or "")
        detail = tostring(detail or "")
        headerTitle:SetText(UI.FitText(title, "LifeRP.Subtitle", HEADER_TEXT_WIDTH))
        headerTitle:SetTooltip(title)
        headerDetail:SetText(UI.FitText(detail, "LifeRP.Small", HEADER_TEXT_WIDTH))
        headerDetail:SetTooltip(detail)
        updateHeaderModel()
    end

    updateActions = function()
        local hasCurrent = state.current ~= nil
        local canPrimary = editable and hasCurrent and (state.isNew or state.dirty)
        primary:SetText(state.isNew and (config.addLabel or "Add to draft") or (config.saveLabel or "Save changes"))
        primary:SetWide(buttonWidth(primary:GetText()))
        primary:SetEnabled(canPrimary)
        revertButton:SetText(state.isNew and "Cancel" or "Revert")
        revertButton:SetWide(buttonWidth(revertButton:GetText()))
        revertButton:SetVisible(hasCurrent)
        revertButton:SetEnabled(editable and hasCurrent and (state.isNew or state.dirty))
        if duplicateButton then
            duplicateButton:SetVisible(hasCurrent and not state.isNew)
            duplicateButton:SetEnabled(editable and hasCurrent and not state.isNew)
        end
        if deleteButton then
            deleteButton:SetVisible(hasCurrent and not state.isNew)
            deleteButton:SetEnabled(editable and hasCurrent and not state.isNew)
        end
        for _, button in ipairs(extraButtons) do
            button:SetEnabled(editable and hasCurrent)
        end
        local status, color
        if not editable then
            status, color = "Read-only", UI.Theme.muted
        elseif state.dirty then
            status, color = "Unsaved changes", UI.Theme.warning
        elseif state.isNew then
            status, color = "New record", UI.Theme.muted
        else
            status, color = "Saved in draft", UI.Theme.muted
        end
        statusLabel:SetText(status)
        statusLabel:SetTextColor(color)
        actionBar:InvalidateLayout(true)
    end

    updateActiveRow = function()
        for _, entry in ipairs(state.entries) do
            entry.row.LifeRPActive = state.selectedKey ~= nil and not state.explicitNew and entry.key == state.selectedKey
        end
    end

    loadRecord = function(record, opts)
        opts = opts or {}
        state.current = record
        state.base = U.Copy(record)
        state.isNew = opts.isNew == true
        state.explicitNew = opts.explicitNew == true
        if state.explicitNew then
            state.originalKey = nil
        else
            state.originalKey = config.keyOf(record)
        end
        local payload = config.payload()
        state.suppress = true
        for _, rowData in ipairs(fieldRows) do
            rowData.control.setValue(record[rowData.field.key], payload)
            local allowed = editable
            if config.fieldEditable then
                allowed = allowed and config.fieldEditable(rowData.field, state.isNew)
            end
            rowData.control.setEditable(allowed)
        end
        state.suppress = false
        state.dirty = false
        updateHeader(record)
        updateActions()
        showForm()
        updateActiveRow()
        detailScroll:ScrollToChild(headerCard)
    end

    selectEntry = function(entry, skipConfirm)
        if not entry then return end
        local function apply()
            state.explicitNew = false
            state.selectedKey = entry.key
            local isNew = false
            if config.isNew then isNew = config.isNew(entry.record) == true end
            loadRecord(entry.record, { isNew = isNew, explicitNew = false })
        end
        if state.dirty and not skipConfirm and (state.explicitNew or state.selectedKey ~= entry.key) then
            UI.ConfirmAction(parent, "Discard unsaved changes?", apply, {
                title = "Unsaved changes", confirm = "Discard", danger = true,
            })
            return
        end
        apply()
    end

    startNew = function(template, dirtyAfter)
        if not config.newRecord and not template then return end
        local function apply()
            local record = template and U.Copy(template) or config.newRecord()
            if not record then return end
            state.selectedKey = nil
            loadRecord(record, { isNew = true, explicitNew = true })
            if dirtyAfter then markDirty() end
            updateActiveRow()
        end
        if state.dirty then
            UI.ConfirmAction(parent, "Discard unsaved changes and create a new record?", apply, {
                title = "Unsaved changes", confirm = "Discard", danger = true,
            })
        else
            apply()
        end
    end

    local function collect()
        local working = U.Copy(state.base or {})
        for _, rowData in ipairs(fieldRows) do
            working[rowData.field.key] = rowData.control.getValue()
        end
        return working
    end

    saveCurrent = function()
        if not editable or not state.current then return end
        local working = collect()
        local ok, err = config.save(working, state.isNew, state.originalKey)
        if not ok then
            UI.Notify(tostring(err or "Could not save the changes."), "error")
            return
        end
        if config.changed then config.changed() end
        if config.saved then config.saved() end
        local key = config.keyOf(working)
        state.dirty = false
        refreshList()
        local entry = findEntry(key)
        state.selectedKey = key
        state.explicitNew = false
        if entry then
            local isNew = false
            if config.isNew then isNew = config.isNew(entry.record) == true end
            loadRecord(entry.record, { isNew = isNew, explicitNew = false })
        else
            loadRecord(working, { isNew = false, explicitNew = false })
        end
        updateActiveRow()
        UI.Notify(config.savedMessage or "Saved to draft.", "success")
    end

    revertCurrent = function()
        if state.isNew and state.explicitNew then
            state.current = nil
            state.base = nil
            state.explicitNew = false
            state.selectedKey = nil
            state.dirty = false
            refreshList()
            return
        end
        if not state.current then return end
        local key = state.originalKey
        local records = config.getRecords(config.payload())
        local found
        for _, record in ipairs(records) do
            if config.keyOf(record) == key then found = record break end
        end
        if found then
            local isNew = false
            if config.isNew then isNew = config.isNew(found) == true end
            loadRecord(found, { isNew = isNew, explicitNew = false })
        else
            refreshList()
        end
    end

    deleteCurrent = function()
        if not editable or not state.current or state.isNew or not config.remove then return end
        local key = state.originalKey
        local title = config.titleOf(state.current) or key
        UI.ConfirmAction(parent, "Remove " .. tostring(title) .. " from the draft?", function()
            local ok, err = config.remove(key)
            if not ok then
                UI.Notify(tostring(err or "Could not remove the record."), "error")
                return
            end
            if config.changed then config.changed() end
            if config.saved then config.saved() end
            state.current = nil
            state.base = nil
            state.selectedKey = nil
            state.explicitNew = false
            state.dirty = false
            refreshList()
            UI.Notify("Removed from the draft.", "success")
        end, { title = "Remove", confirm = "Remove", danger = true })
    end

    duplicateCurrent = function()
        if not editable or not state.current or state.isNew or not config.duplicate then return end
        local ok, newKey, err = config.duplicate(U.Copy(state.base))
        if not ok then
            UI.Notify(tostring(err or "Could not duplicate the record."), "error")
            return
        end
        if config.changed then config.changed() end
        if config.saved then config.saved() end
        state.dirty = false
        refreshList()
        local entry = findEntry(newKey)
        if entry then
            selectEntry(entry, true)
        end
    end

    refreshList = function()
        local records = config.getRecords(config.payload())
        state.records = records
        for _, entry in ipairs(state.entries) do entry.row:Remove() end
        state.entries = {}
        for _, record in ipairs(records) do
            local key = config.keyOf(record)
            local entry = { record = record, key = key }
            local row = UI.Button(listCanvas, "", function() selectEntry(entry) end)
            row:Dock(TOP)
            row:SetTall(LIST_ROW_HEIGHT)
            row:DockMargin(0, 0, 0, UI.Spacing.xs)
            local titleLabel = UI.Label(row, "", "LifeRP.Body")
            titleLabel:Dock(TOP)
            titleLabel:SetTall(18)
            titleLabel:DockMargin(UI.Spacing.sm, 3, UI.Spacing.sm, 0)
            titleLabel:SetMouseInputEnabled(false)
            local detailLabel = UI.Label(row, "", "LifeRP.Small", UI.Theme.muted)
            detailLabel:Dock(TOP)
            detailLabel:SetTall(15)
            detailLabel:DockMargin(UI.Spacing.sm, 0, UI.Spacing.sm, 0)
            detailLabel:SetMouseInputEnabled(false)
            entry.row = row
            entry.titleLabel = titleLabel
            entry.detailLabel = detailLabel
            entry.title = config.titleOf(record)
            entry.detail = config.detailOf(record)
            entry.search = config.searchText and config.searchText(record) or ""
            titleLabel:SetText(UI.FitText(tostring(entry.title or ""), "LifeRP.Body", LIST_TEXT_WIDTH))
            titleLabel:SetTooltip(tostring(entry.title or ""))
            detailLabel:SetText(UI.FitText(tostring(entry.detail or ""), "LifeRP.Small", LIST_TEXT_WIDTH))
            detailLabel:SetTooltip(tostring(entry.detail or ""))
            state.entries[#state.entries + 1] = entry
        end
        applyFilters()
        if state.current == nil and not state.explicitNew then
            if #state.entries > 0 then
                local entry = findEntry(state.selectedKey) or state.entries[1]
                selectEntry(entry, true)
            else
                showEmpty()
            end
        elseif state.selectedKey ~= nil then
            updateActiveRow()
            applyFilters()
        end
    end

    api = {
        Refresh = function() refreshList() end,
        SelectKey = function(key)
            local entry = findEntry(key)
            if entry then selectEntry(entry, true) end
        end,
        NewRecord = function(template, dirtyAfter) startNew(template, dirtyAfter) end,
        SetField = function(key, value)
            local rowData = rowsByKey[key]
            if not rowData then return end
            state.suppress = true
            rowData.control.setValue(value, config.payload())
            state.suppress = false
            if key == "model" then updateHeaderModel() end
            markDirty()
        end,
        GetField = function(key)
            local rowData = rowsByKey[key]
            if not rowData then return nil end
            return rowData.control.getValue()
        end,
        MarkDirty = markDirty,
        IsDirty = function() return state.dirty end,
        Notify = UI.Notify,
    }

    refreshList()
    return api
end

-- =========================================================================================================
-- Item catalog configs
-- =========================================================================================================

local function itemFilters(categoryId)
    if categoryId == "entity" then
        return {
            { id = "all", label = "All", test = function() return true end },
            { id = "shop", label = "Shop", test = function(record) return record.purchasable ~= false end },
            { id = "usable", label = "Usable", test = function(record)
                return (record.usable and record.usable ~= "none") or (type(record.weapon_class) == "string" and record.weapon_class ~= "")
            end },
            { id = "disabled", label = "Disabled", test = function(record) return record.enabled == false end },
        }
    elseif categoryId == "shipment" then
        return {
            { id = "all", label = "All", test = function() return true end },
            { id = "crates", label = "Crates", test = function(record) return record.weapon_batch == true end },
            { id = "direct", label = "Direct", test = function(record) return record.weapon_batch ~= true end },
            { id = "disabled", label = "Disabled", test = function(record) return record.enabled == false end },
        }
    elseif categoryId == "ammo" then
        return {
            { id = "all", label = "All", test = function() return true end },
            { id = "shop", label = "Shop", test = function(record) return record.purchasable ~= false end },
            { id = "locked", label = "Job-locked", test = function(record) return type(record.jobs) == "table" and #record.jobs > 0 end },
            { id = "disabled", label = "Disabled", test = function(record) return record.enabled == false end },
        }
    elseif categoryId == "vehicle" then
        return {
            { id = "all", label = "All", test = function() return true end },
            { id = "shop", label = "Shop", test = function(record) return record.purchasable ~= false end },
            { id = "scripted", label = "Scripted", test = function(record) return type(record.vehicle_script) == "string" and record.vehicle_script ~= "" end },
            { id = "disabled", label = "Disabled", test = function(record) return record.enabled == false end },
        }
    end
    return {
        { id = "all", label = "All", test = function() return true end },
        { id = "shop", label = "Shop", test = function(record) return record.purchasable ~= false end },
        { id = "locked", label = "Job-locked", test = function(record) return type(record.jobs) == "table" and #record.jobs > 0 end },
        { id = "disabled", label = "Disabled", test = function(record) return record.enabled == false end },
    }
end

local function idFieldEditable(field, isNew)
    if field.key == "id" then return isNew == true end
    return true
end

local function normalizeIdentifier(value, prefix)
    local text = string.lower(string.Trim(tostring(value or "")))
    text = text:gsub("%s+", "_")
    text = text:gsub("[^a-z0-9_%-]", "")
    if text ~= "" and not text:match("^[a-z]") then text = prefix .. text end
    return text
end

local function buildItemConfig(category, editable, changed)
    local fields, sections = buildItemFieldLayout(category)
    local key = "catalog." .. category.id
    local function payload()
        return adminPayload()
    end
    local config = {
        editable = editable,
        changed = changed or function() adminShared().markDraftDirty() end,
        payload = payload,
        fields = fields,
        sections = sections,
        filters = itemFilters(category.id),
        searchPlaceholder = "Search " .. string.lower(category.adminTitle or category.title) .. "...",
        newButtonLabel = "New item",
        addLabel = "Add to draft",
        saveLabel = "Save changes",
        newTitle = "New " .. string.lower(category.adminTitle or category.title) .. " item",
        emptyTitle = "No " .. string.lower(category.adminTitle or category.title) .. " items",
        emptyMessage = "Use New item in the sidebar to create the first one.",
        showPreview = true,
        fieldEditable = idFieldEditable,
        keyOf = function(record) return record.id end,
        titleOf = function(record)
            local name = record.name
            if type(name) == "string" and name ~= "" then return name end
            return tostring(record.id or "Unnamed")
        end,
        detailOf = function(record)
            local parts = { tostring(record.id or "—") }
            if type(record.category) == "string" and record.category ~= "" then parts[#parts + 1] = record.category end
            parts[#parts + 1] = record.enabled == false and "Disabled" or "Enabled"
            if record.purchasable == false then parts[#parts + 1] = "Not sold" end
            return table.concat(parts, " · ")
        end,
        searchText = function(record)
            return tostring(record.description or "")
        end,
        getRecords = function() return recordsFor(payload(), key) end,
        newRecord = function() return LifeRP.Catalog.NewItem(category.id) end,
        save = function(working, isNew, originalKey)
            local data = U.Copy(working)
            local list = recordsFor(payload(), key)
            if isNew then
                data.id = normalizeIdentifier(data.id, category.id .. "_")
                if data.id == "" then return false, "Write an identifier." end
                working.id = data.id
                for _, existing in ipairs(list) do
                    if existing.id == data.id then return false, "That identifier already exists." end
                end
                list[#list + 1] = data
            else
                local index
                for i, existing in ipairs(list) do
                    if existing.id == originalKey then index = i break end
                end
                if not index then return false, "This item changed. Select it again before saving." end
                list[index] = data
            end
            return validateChange(payload(), key, list)
        end,
        remove = function(originalKey)
            local list = recordsFor(payload(), key)
            local kept = {}
            for _, existing in ipairs(list) do
                if existing.id ~= originalKey then kept[#kept + 1] = existing end
            end
            if #kept == #list then return false, "That item no longer exists." end
            return validateChange(payload(), key, kept)
        end,
        duplicate = function(record)
            local source = U.Copy(record)
            local list = recordsFor(payload(), key)
            local used = {}
            for _, existing in ipairs(list) do used[existing.id] = true end
            local base = tostring(source.id or category.id) .. "_copy"
            local newId, suffix = base, 2
            while used[newId] do
                newId = base .. tostring(suffix)
                suffix = suffix + 1
            end
            source.id = newId
            source.name = tostring(source.name or newId) .. " (copy)"
            source.enabled = true
            list[#list + 1] = source
            local ok, msg = validateChange(payload(), key, list)
            if not ok then return false, nil, msg end
            return true, newId
        end,
    }
    return config
end

-- =========================================================================================================
-- Jobs config
-- =========================================================================================================

local function buildJobFieldLayout()
    local fields = {
        id = makeField("id", "Stable identifier", "id", "Identifier used by jobs, messages and category membership."),
        name = makeField("name", "Name", "string", "Shown in job lists and menus."),
        description = makeField("description", "Description", "text", "Text shown to players in the job list."),
        enabled = makeField("enabled", "Enabled / offered", "bool", "Whether players can join this job."),
        color = makeField("color", "Job color", "color", "Accent color shown in menus and labels."),
        salary = makeField("salary", "Salary", "number", "Paid every salary cycle."),
        max = makeField("max", "Maximum players (0 = unlimited)", "number", "Open slots for this job."),
        sort = makeField("sort", "Display order", "number", "Lower values show first."),
        model = makeField("model", "World model", "string", "Playermodel used for jobs without variants.", {
            browser = "playermodel", stacked = true,
        }),
        admin = makeField("admin", "Admin job", "bool", "Absolute access to every job ability and tool, police gear, and all shop entities and shipments."),
        models = makeField("models", "Playermodel variants", "list", "Empty uses the world model above."),
        weapons = makeField("weapons", "Weapons", "list", "Weapons granted on spawn. Add or remove them in the list.", {
            picker = "weapons",
            stacked = true,
        }),
        capabilities = makeField("capabilities", "Abilities", "capabilities", "Registered activities this job can perform."),
        tools = makeField("tools", "Tools", "list", "Sandbox tools available to this job.", {
            options = function() return Shared.JOB_TOOLS end,
        }),
        requirements = makeField("requirements", "Required items", "list", "Items needed to take this job.", {
            options = function(payload) return itemChoices(payload) end,
        }),
        reward_items = makeField("reward_items", "Reward items", "list", "Items granted with this job.", {
            options = function(payload) return itemChoices(payload) end,
        }),
        map_points = makeField("map_points", "Map points", "list", "Map positions tied to this job.", {
            options = function(payload) return mapPointChoices(payload) end,
        }),
        _categories = makeField("_categories", "Job categories", "job_categories", "Categories where this job is listed."),
    }
    local order = {
        "id", "name", "description", "enabled", "color", "admin", "salary", "max", "sort",
        "model", "models", "weapons", "capabilities", "tools", "requirements", "reward_items",
        "map_points", "_categories",
    }
    local sections = buildSections(fields, order, {
        { title = "Identity", fields = { "id", "name", "description", "enabled", "color", "admin" } },
        { title = "Pay & slots", fields = { "salary", "max", "sort" } },
        { title = "Appearance", fields = { "model", "models" } },
        { title = "Weapons", fields = { "weapons" } },
        { title = "Abilities & tools", fields = { "capabilities", "tools" } },
        { title = "Requirements & rewards", fields = { "requirements", "reward_items", "map_points" } },
        { title = "Categories", fields = { "_categories" } },
    })
    return fields, sections
end

local function jobRecords(payload)
    local jobs = U.Copy(payload.jobs or {})
    local memberships = {}
    for _, category in ipairs(payload.categories or {}) do
        for _, jobId in ipairs(category.member_jobs or {}) do
            memberships[jobId] = memberships[jobId] or {}
            memberships[jobId][#memberships[jobId] + 1] = category.id
        end
    end
    for _, job in ipairs(jobs) do
        job._categories = U.Copy(memberships[job.id] or {})
    end
    return jobs
end

local function saveJob(working, isNew, originalKey)
    local payload = adminPayload()
    local record = U.Copy(working)
    local memberOf = U.Copy(record._categories or {})
    record._categories = nil
    local jobs = recordsFor(payload, "jobs")
    local index
    if isNew then
        record.id = normalizeIdentifier(record.id, "job_")
        if record.id == "" then return false, "Write an identifier." end
        working.id = record.id
        for _, existing in ipairs(jobs) do
            if existing.id == record.id then return false, "That identifier already exists." end
        end
        jobs[#jobs + 1] = record
    else
        for i, existing in ipairs(jobs) do
            if existing.id == originalKey then index = i break end
        end
        if not index then return false, "This job changed. Select it again before saving." end
        jobs[index] = record
    end
    local candidate = U.Copy(payload)
    candidate.jobs = jobs
    local memberSet = {}
    for _, categoryId in ipairs(memberOf) do memberSet[categoryId] = true end
    for _, category in ipairs(candidate.categories or {}) do
        local members = {}
        for _, jobId in ipairs(category.member_jobs or {}) do
            if jobId ~= record.id then members[#members + 1] = jobId end
        end
        if memberSet[category.id] then members[#members + 1] = record.id end
        category.member_jobs = members
    end
    local result = Schema.Validate(candidate)
    if not result.ok then return false, errorsText(result) end
    payload.jobs = jobs
    payload.categories = candidate.categories
    return true
end

local function buildJobsConfig(editable, changed)
    local fields, sections = buildJobFieldLayout()
    local function payload() return adminPayload() end
    return {
        editable = editable,
        changed = changed or function() adminShared().markDraftDirty() end,
        payload = payload,
        fields = fields,
        sections = sections,
        filters = {
            { id = "all", label = "All", test = function() return true end },
            { id = "offered", label = "Offered", test = function(record) return record.enabled ~= false end },
            { id = "disabled", label = "Disabled", test = function(record) return record.enabled == false end },
            { id = "ungrouped", label = "Ungrouped", test = function(record) return #(record._categories or {}) == 0 end },
        },
        searchPlaceholder = "Search jobs...",
        newButtonLabel = "New job",
        addLabel = "Add job to draft",
        saveLabel = "Save changes",
        newTitle = "New job",
        emptyTitle = "No jobs",
        emptyMessage = "Use New job in the sidebar to create the first one.",
        fieldEditable = idFieldEditable,
        keyOf = function(record) return record.id end,
        titleOf = function(record)
            local name = record.name
            if type(name) == "string" and name ~= "" then return name end
            return tostring(record.id or "Unnamed")
        end,
        detailOf = function(record)
            local maxPlayers = tonumber(record.max) or 0
            local slots = maxPlayers == 0 and "unlimited" or tostring(maxPlayers)
            local categories = record._categories and #record._categories or 0
            local suffix = categories > 0 and (tostring(categories) .. " cat") or "No category"
            if record.admin then suffix = "Admin · " .. suffix end
            return UI.Money(record.salary or 0) .. " · slots " .. slots .. " · " .. suffix
        end,
        searchText = function(record)
            return tostring(record.description or "")
        end,
        getRecords = function() return jobRecords(payload()) end,
        newRecord = function()
            local template = U.Copy(Schema.Defaults().jobs[1])
            template.id = ""
            template.name = ""
            template.description = ""
            -- New jobs inherit the server's essential permanent SWEPs by default.
            template.weapons = U.Copy(payload().players.default_weapons)
            template.capabilities = {}
            template.tools = {}
            template.requirements = {}
            template.reward_items = {}
            template.map_points = {}
            template.models = {}
            template.model = ""
            template.enabled = true
            template.admin = false
            template._categories = {}
            return template
        end,
        actions = {
            {
                label = "Admin",
                tone = "primary",
                handler = function(editor)
                    local payload = payload()
                    local capabilities = {}
                    for _, option in ipairs(Shared.CAPABILITIES) do capabilities[#capabilities + 1] = option[1] end
                    local tools = {}
                    for _, option in ipairs(Shared.JOB_TOOLS) do tools[#tools + 1] = option[1] end
                    -- Admin access covers police gear and every shop entity/shipment;
                    -- it does not grant every other job's weapons.
                    local weapons, seen = {}, {}
                    local function addWeapon(class)
                        if type(class) ~= "string" or class == "" or seen[class] then return end
                        seen[class] = true
                        weapons[#weapons + 1] = class
                    end
                    for _, job in ipairs(payload.jobs or {}) do
                        if job.id == "police" then
                            for _, class in ipairs(job.weapons or {}) do addWeapon(class) end
                        end
                    end
                    table.sort(weapons)
                    editor.SetField("admin", true)
                    editor.SetField("capabilities", capabilities)
                    editor.SetField("tools", tools)
                    editor.SetField("weapons", weapons)
                end,
            },
        },
        save = saveJob,
        remove = function(originalKey)
            local jobs = recordsFor(payload(), "jobs")
            local kept = {}
            for _, job in ipairs(jobs) do
                if job.id ~= originalKey then kept[#kept + 1] = job end
            end
            if #kept == #jobs then return false, "That job no longer exists." end
            local candidate = U.Copy(payload())
            candidate.jobs = kept
            for _, category in ipairs(candidate.categories or {}) do
                local members = {}
                for _, jobId in ipairs(category.member_jobs or {}) do
                    if jobId ~= originalKey then members[#members + 1] = jobId end
                end
                category.member_jobs = members
            end
            local result = Schema.Validate(candidate)
            if not result.ok then return false, errorsText(result) end
            payload().jobs = kept
            payload().categories = candidate.categories
            return true
        end,
        duplicate = function(record)
            local source = U.Copy(record)
            local jobs = recordsFor(payload(), "jobs")
            local used = {}
            for _, job in ipairs(jobs) do used[job.id] = true end
            local base = tostring(source.id or "job") .. "_copy"
            local newId, suffix = base, 2
            while used[newId] do
                newId = base .. tostring(suffix)
                suffix = suffix + 1
            end
            source.id = newId
            source.name = tostring(source.name or newId) .. " (copy)"
            source.enabled = true
            local ok, err = saveJob(source, true, nil)
            if not ok then return false, nil, err end
            return true, newId
        end,
    }
end

-- =========================================================================================================
-- Job categories and map positions configs
-- =========================================================================================================

local function buildCategoriesConfig(editable, changed)
    local fields, order = fieldsFromRaw(Shared.CATEGORY_FIELDS)
    local sections = buildSections(fields, order, {
        { title = "Identity", fields = { "id", "name", "enabled", "color", "sort" } },
        { title = "Access", fields = { "min_playtime_minutes", "jobs", "ranks" } },
        { title = "Members", fields = { "member_jobs" } },
    })
    local function payload() return adminPayload() end
    return {
        editable = editable,
        changed = changed or function() adminShared().markDraftDirty() end,
        payload = payload,
        fields = fields,
        sections = sections,
        filters = {
            { id = "all", label = "All", test = function() return true end },
            { id = "enabled", label = "Enabled", test = function(record) return record.enabled ~= false end },
            { id = "disabled", label = "Disabled", test = function(record) return record.enabled == false end },
            { id = "members", label = "With members", test = function(record) return #(record.member_jobs or {}) > 0 end },
        },
        searchPlaceholder = "Search categories...",
        newButtonLabel = "New category",
        addLabel = "Add category to draft",
        saveLabel = "Save changes",
        newTitle = "New category",
        emptyTitle = "No categories",
        emptyMessage = "Use New category in the sidebar to create one.",
        fieldEditable = idFieldEditable,
        keyOf = function(record) return record.id end,
        titleOf = function(record)
            local name = record.name
            if type(name) == "string" and name ~= "" then return name end
            return tostring(record.id or "Unnamed")
        end,
        detailOf = function(record)
            return tostring(record.id or "—") .. " · " .. tostring(record.min_playtime_minutes or 0) .. " min playtime · "
                .. (record.enabled == false and "Disabled" or "Enabled")
        end,
        getRecords = function() return recordsFor(payload(), "categories") end,
        newRecord = function()
            return {
                id = "", name = "", color = { 160, 160, 160 }, enabled = true, sort = 100,
                min_playtime_minutes = 0, jobs = {}, ranks = {}, member_jobs = {},
            }
        end,
        save = function(working, isNew, originalKey)
            local data = U.Copy(working)
            local list = recordsFor(payload(), "categories")
            if isNew then
                data.id = normalizeIdentifier(data.id, "category_")
                if data.id == "" then return false, "Write an identifier." end
                working.id = data.id
                for _, existing in ipairs(list) do
                    if existing.id == data.id then return false, "That identifier already exists." end
                end
                list[#list + 1] = data
            else
                local index
                for i, existing in ipairs(list) do
                    if existing.id == originalKey then index = i break end
                end
                if not index then return false, "This category changed. Select it again before saving." end
                list[index] = data
            end
            return validateChange(payload(), "categories", list)
        end,
        remove = function(originalKey)
            local list = recordsFor(payload(), "categories")
            local kept = {}
            for _, existing in ipairs(list) do
                if existing.id ~= originalKey then kept[#kept + 1] = existing end
            end
            if #kept == #list then return false, "That category no longer exists." end
            return validateChange(payload(), "categories", kept)
        end,
        duplicate = function(record)
            local source = U.Copy(record)
            local list = recordsFor(payload(), "categories")
            local used = {}
            for _, existing in ipairs(list) do used[existing.id] = true end
            local base = tostring(source.id or "category") .. "_copy"
            local newId, suffix = base, 2
            while used[newId] do
                newId = base .. tostring(suffix)
                suffix = suffix + 1
            end
            source.id = newId
            source.name = tostring(source.name or newId) .. " (copy)"
            source.enabled = true
            list[#list + 1] = source
            local ok, msg = validateChange(payload(), "categories", list)
            if not ok then return false, nil, msg end
            return true, newId
        end,
    }
end

local function buildPositionsConfig(editable, changed)
    local fields, order = fieldsFromRaw(Shared.POSITION_FIELDS)
    local sections = buildSections(fields, order, {
        { title = "Location", fields = { "map", "kind" } },
        { title = "Coordinates", fields = { "x", "y", "z" } },
        { title = "Angles", fields = { "pitch", "yaw", "roll" } },
    })
    local function payload() return adminPayload() end
    return {
        editable = editable,
        changed = changed or function() adminShared().markDraftDirty() end,
        payload = payload,
        fields = fields,
        sections = sections,
        filters = {
            { id = "all", label = "All", test = function() return true end },
            { id = "spawn", label = "Spawn", test = function(record) return record.kind == Enums.PositionKind.SPAWN end },
            { id = "jail", label = "Jail", test = function(record) return record.kind == Enums.PositionKind.JAIL end },
            { id = "release", label = "Release", test = function(record) return record.kind == Enums.PositionKind.RELEASE end },
        },
        searchPlaceholder = "Search positions...",
        newButtonLabel = "New position",
        addLabel = "Add position to draft",
        saveLabel = "Save changes",
        newTitle = "New position",
        emptyTitle = "No map positions",
        emptyMessage = "Create one with New position or capture the current position.",
        fieldEditable = function(field, isNew)
            if field.kind == "location" then return isNew == true end
            return true
        end,
        keyOf = recordKey,
        titleOf = function(record)
            return tostring(record.kind or "position") .. " · " .. tostring(record.map or "?")
        end,
        detailOf = function(record)
            return string.format("%.0f, %.0f, %.0f", tonumber(record.x) or 0, tonumber(record.y) or 0, tonumber(record.z) or 0)
        end,
        getRecords = function() return recordsFor(payload(), "positions") end,
        newRecord = function()
            return {
                map = game.GetMap(), kind = Enums.PositionKind.SPAWN,
                x = 0, y = 0, z = 0, pitch = 0, yaw = 0, roll = 0,
            }
        end,
        save = function(working, isNew, originalKey)
            local data = U.Copy(working)
            local list = recordsFor(payload(), "positions")
            local key = recordKey(data)
            if isNew then
                for _, existing in ipairs(list) do
                    if recordKey(existing) == key then return false, "A position for that map and kind already exists." end
                end
                list[#list + 1] = data
            else
                local index
                for i, existing in ipairs(list) do
                    if recordKey(existing) == originalKey then index = i break end
                end
                if not index then return false, "This position changed. Select it again before saving." end
                list[index] = data
            end
            return validateChange(payload(), "positions", list)
        end,
        remove = function(originalKey)
            local list = recordsFor(payload(), "positions")
            local kept = {}
            for _, existing in ipairs(list) do
                if recordKey(existing) ~= originalKey then kept[#kept + 1] = existing end
            end
            if #kept == #list then return false, "That position no longer exists." end
            return validateChange(payload(), "positions", kept)
        end,
        actions = {
            {
                label = "Use my position",
                handler = function(editor)
                    if editor.IsDirty() then
                        editor.Notify("Save or revert your changes before capturing a position.", "warning")
                        return
                    end
                    local kind = editor.GetField("kind") or Enums.PositionKind.SPAWN
                    Core.Request("config.capturePosition", {}, function(result)
                        if not result.ok then
                            editor.Notify(result.error and result.error.message or "Could not capture position.", "error")
                            return
                        end
                        local data = result.data
                        local record = {
                            map = data.map, kind = kind,
                            x = data.position.pos.x, y = data.position.pos.y, z = data.position.pos.z,
                            pitch = data.position.ang.p, yaw = data.position.ang.y, roll = data.position.ang.r,
                        }
                        local existingKey = recordKey(record)
                        local found = false
                        for _, item in ipairs(recordsFor(adminPayload(), "positions")) do
                            if recordKey(item) == existingKey then found = true break end
                        end
                        if found then
                            editor.SelectKey(existingKey)
                            editor.SetField("x", record.x)
                            editor.SetField("y", record.y)
                            editor.SetField("z", record.z)
                            editor.SetField("pitch", record.pitch)
                            editor.SetField("yaw", record.yaw)
                            editor.SetField("roll", record.roll)
                        else
                            editor.NewRecord(record, true)
                        end
                    end)
                end,
            },
        },
    }
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.BuildCatalogEditor(parent, config)
    return buildCatalogEditor(parent, config)
end

function UI.CatalogItemLayout(categoryId)
    local category = LifeRP.Catalog.Category(categoryId)
    return buildItemFieldLayout(category)
end

function UI.BuildAdminCatalogSection(parent, key, payload, editable, changed, saved)
    local config
    if key == "jobs" then
        config = buildJobsConfig(editable, changed)
    elseif key == "categories" then
        config = buildCategoriesConfig(editable, changed)
    elseif key == "positions" then
        config = buildPositionsConfig(editable, changed)
    else
        local category = categoryForSection(key)
        if not category then error("Unknown catalog section " .. tostring(key), 0) end
        config = buildItemConfig(category, editable, changed)
    end
    config.saved = saved
    return UI.BuildCatalogEditor(parent, config)
end

function UI.CatalogSections(payload)
    local sections = { { "jobs", "Jobs", "jobs", true } }
    for _, category in ipairs(LifeRP.Catalog.Categories()) do
        sections[#sections + 1] = {
            "catalog." .. category.id,
            category.adminTitle or category.title,
            category.configKey,
            LifeRP.Catalog.CategoryEnabled(category.id, payload),
        }
    end
    sections[#sections + 1] = { "categories", "Categories", "categories", true }
    sections[#sections + 1] = { "positions", "Map positions", "positions.maps", true }
    return sections
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Catalog.Start(function(ctx)
end)
