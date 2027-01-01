-- =========================================================================================================
-- LifeRP / client/admin_panel.lua
-- Admin panel category root: shared draft state and field helpers for the administration tabs.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local AdminPanel = LifeRP.Core.Extend("admin_panel")
local Shared = AdminPanel.Shared

local Priv = Enums.Privilege

local CONTROL_WIDTH = 300
local CONTROL_HEIGHT = 32
local CHIPS_HEIGHT = 26
local HINT_HEIGHT = 16
local LABEL_HEIGHT = 20
local DESCRIPTION_HEIGHT = 28
local ERROR_HEIGHT = 18
local MULTILINE_CONTROL_HEIGHT = 90
local LIST_CONTROL_HEIGHT = 118
local ROW_PADDING = 16

Shared.Admin = Shared.Admin or {
    frame = nil,
    caps = {},
    cami = false,
    payload = nil,
    revision = 0,
    draftId = nil,
    dirty = false,
    editVersion = 0,
    health = nil,
    history = nil,
    audit = nil,
    invalid = {},
    importFrame = nil,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function can(privilege)
    return Shared.Admin.caps[privilege] == true
end

local function markDraftDirty()
    Shared.Admin.draftId = nil
    Shared.Admin.dirty = true
    Shared.Admin.editVersion = (Shared.Admin.editVersion or 0) + 1
    if Shared.Admin.refreshCounts then Shared.Admin.refreshCounts() end
    if Shared.Admin.refreshStatus then Shared.Admin.refreshStatus() end
end

local function markInvalid(key, valid, reason)
    if valid then
        Shared.Admin.invalid[key] = nil
    else
        Shared.Admin.invalid[key] = reason or "Invalid value."
    end
    if Shared.Admin.refreshFieldErrors then Shared.Admin.refreshFieldErrors() end
    markDraftDirty()
end

local function createContent(scroll)
    return UI.FillScroll(scroll)
end

local function addCategory(content, text)
    UI.Heading(content, text, "")
end

local function formatNumber(value)
    if type(value) ~= "number" then return tostring(value) end
    local text = tostring(value)
    local digits, fraction = text:match("^(-?%d+)(%.?%d*)$")
    if not digits then return text end
    local sign = ""
    if string.sub(digits, 1, 1) == "-" then
        sign = "-"
        digits = string.sub(digits, 2)
    end
    while #digits > 3 do
        fraction = "," .. string.sub(digits, -3) .. fraction
        digits = string.sub(digits, 1, -4)
    end
    return sign .. digits .. fraction
end

local function rangeHint(definition)
    if definition.type ~= "int" and definition.type ~= "number" then return nil end
    if definition.min == nil or definition.max == nil then return nil end
    local unit = definition.unit and (" " .. definition.unit) or ""
    return formatNumber(definition.min) .. "–" .. formatNumber(definition.max) .. unit
        .. " · default " .. formatNumber(definition.default) .. unit
end

local function addField(content, definition)
    local editor = definition.editor or {}
    local presets = editor.presets
    local value = U.GetPath(Shared.Admin.payload, definition.key)
    if value == nil then value = definition.default end

    local stacked = definition.type == "text" or definition.type == "stringlist"
    local hint = rangeHint(definition)
    local hostTall = CONTROL_HEIGHT
    if hint then hostTall = hostTall + HINT_HEIGHT + UI.Spacing.xs end
    if presets then hostTall = hostTall + CHIPS_HEIGHT + UI.Spacing.xs end
    local controlTall
    if definition.type == "text" then
        controlTall = MULTILINE_CONTROL_HEIGHT
    elseif definition.type == "stringlist" then
        controlTall = LIST_CONTROL_HEIGHT
    end
    local baseTall
    if stacked then
        baseTall = LABEL_HEIGHT + DESCRIPTION_HEIGHT + UI.Spacing.xs + hostTall + CONTROL_HEIGHT + ROW_PADDING
        if controlTall then baseTall = LABEL_HEIGHT + DESCRIPTION_HEIGHT + UI.Spacing.xs + controlTall + ROW_PADDING end
        if presets and definition.type == "stringlist" then baseTall = baseTall + CHIPS_HEIGHT + UI.Spacing.xs end
    else
        baseTall = math.max(hostTall, LABEL_HEIGHT + DESCRIPTION_HEIGHT) + ROW_PADDING
    end

    local row = UI.Card(content)
    row:Dock(TOP)
    row:DockMargin(0, 0, 0, UI.Spacing.sm)
    row:SetTall(baseTall)

    local left = vgui.Create("DPanel", row)
    left.Paint = function() end
    local label = UI.Label(left, definition.label, "LifeRP.Subtitle")
    label:Dock(TOP)
    label:SetTall(LABEL_HEIGHT)
    local description = UI.Label(left, definition.description or "", "LifeRP.Small", UI.Theme.muted)
    description:Dock(TOP)
    description:SetTall(DESCRIPTION_HEIGHT)

    local host = vgui.Create("DPanel", row)
    host.Paint = function() end
    if stacked then
        left:Dock(TOP)
        left:SetTall(LABEL_HEIGHT + DESCRIPTION_HEIGHT)
        host:Dock(TOP)
        host:SetTall(baseTall - LABEL_HEIGHT - DESCRIPTION_HEIGHT - UI.Spacing.xs - ROW_PADDING)
        host:DockMargin(0, UI.Spacing.xs, 0, 0)
    else
        host:Dock(RIGHT)
        host:SetWide(CONTROL_WIDTH)
        host:DockMargin(UI.Spacing.sm, 0, 0, 0)
    end

    local errorLabel = UI.Label(row, "", "LifeRP.Body", UI.Theme.danger)
    errorLabel:Dock(BOTTOM)
    errorLabel:SetTall(0)
    if not stacked then left:Dock(FILL) end

    local function update(newValue)
        U.SetPath(Shared.Admin.payload, definition.key, U.Copy(newValue))
        markInvalid(definition.key, true)
        if Shared.Admin.onFieldChanged then Shared.Admin.onFieldChanged(definition.key, newValue) end
    end

    local applyValue

    local function addChips(onPick)
        if not presets then return end
        local chips = vgui.Create("DPanel", host)
        chips.Paint = function() end
        chips:Dock(TOP)
        chips:SetTall(CHIPS_HEIGHT)
        chips:DockMargin(0, UI.Spacing.xs, 0, 0)
        surface.SetFont("LifeRP.Body")
        for _, preset in ipairs(presets) do
            local text = tostring(preset[1])
            if U.DeepEqual(preset[2], definition.default) then text = text .. " · default" end
            local chipValue = preset[2]
            local chip = UI.Button(chips, text, function() onPick(U.Copy(chipValue)) end)
            chip:Dock(LEFT)
            chip:DockMargin(0, 0, UI.Spacing.xs, 0)
            chip:SetTall(CHIPS_HEIGHT)
            chip:SetWide(surface.GetTextSize(text) + 18)
            chip:SetEnabled(can(Priv.CONFIG_EDIT))
        end
    end

    local function addHint()
        if not hint then return end
        local hintLabel = UI.Label(host, hint, "LifeRP.Small", UI.Theme.muted)
        hintLabel:Dock(TOP)
        hintLabel:SetTall(HINT_HEIGHT)
        hintLabel:DockMargin(0, UI.Spacing.xs, 0, 0)
        hintLabel:SetContentAlignment(3)
    end

    if definition.type == "bool" then
        local switchRow = vgui.Create("DPanel", host)
        switchRow.Paint = function() end
        switchRow:Dock(TOP)
        switchRow:SetTall(CONTROL_HEIGHT)
        local check = vgui.Create("DCheckBox", switchRow)
        check:Dock(LEFT)
        check:SetSize(24, 24)
        check:DockMargin(0, 4, UI.Spacing.xs, 4)
        local state = UI.Label(switchRow, value and "Enabled" or "Disabled")
        state:Dock(FILL)
        check:SetChecked(value == true)
        check.OnChange = function(_, enabled)
            state:SetText(enabled and "Enabled" or "Disabled")
            update(enabled)
        end
        applyValue = function(newValue)
            check:SetChecked(newValue == true)
            state:SetText(newValue == true and "Enabled" or "Disabled")
        end
    elseif definition.type == "enum" or editor.source == "jobs" then
        local choices = {}
        if editor.source == "jobs" then
            for _, job in ipairs(Shared.Admin.payload.jobs or {}) do choices[#choices + 1] = { job.id, job.name or job.id } end
        else
            for _, option in ipairs(definition.values or {}) do
                if type(option) == "table" then
                    choices[#choices + 1] = { option[1], option[2] }
                else
                    choices[#choices + 1] = { option, option }
                end
            end
        end
        local combo = UI.ComboBox(host)
        combo:Dock(TOP)
        combo:SetTall(CONTROL_HEIGHT)
        local matched = false
        for _, option in ipairs(choices) do
            combo:AddChoice(tostring(option[2]), option[1])
            if U.DeepEqual(option[1], value) then combo:SetValue(tostring(option[2])); matched = true end
        end
        if not matched then
            combo:AddChoice("Custom: " .. tostring(value), value)
            combo:SetValue("Custom: " .. tostring(value))
        end
        combo.OnSelect = function(_, _, _, data) update(data) end
        applyValue = function(newValue)
            local found = false
            for _, option in ipairs(choices) do
                if U.DeepEqual(option[1], newValue) then combo:SetValue(tostring(option[2])); found = true end
            end
            if not found then combo:SetValue("Custom: " .. tostring(newValue)) end
        end
        addHint()
    elseif definition.type == "stringlist" then
        local listEditor
        addChips(function(newValue)
            listEditor:SetValues(newValue)
            update(newValue)
        end)
        listEditor = UI.StringListEditor(host, value, nil, controlTall, function(newValue)
            update(newValue)
        end, editor.options)
        listEditor:DockMargin(0, UI.Spacing.xs, 0, 0)
        applyValue = function(newValue) listEditor:SetValues(newValue) end
    elseif definition.type == "int" or definition.type == "number" then
        local control
        if editor.control == "slider" then
            control = vgui.Create("DNumSlider", host)
            control:SetText("")
            control:SetMinMax(definition.min, definition.max)
            control:SetDecimals(definition.type == "int" and 0 or 2)
            control:SetValue(value)
            control.Label:SetTextColor(UI.Theme.text)
            control.Label:SetVisible(false)
        else
            control = UI.TextEntry(host, "DNumberWang")
            control:SetMinMax(definition.min, definition.max)
            control:SetDecimals(definition.type == "int" and 0 or 2)
            control:SetValue(value)
        end
        control:Dock(TOP)
        control:SetTall(CONTROL_HEIGHT)
        control.OnValueChanged = function(_, raw)
            local number = tonumber(raw)
            local valid = U.IsFiniteNumber(number) and number >= definition.min and number <= definition.max
                and (definition.type ~= "int" or U.IsInteger(number).IsValid())
            if valid then
                update(number)
            else
                markInvalid(definition.key, false, definition.label .. ": value outside the allowed range.")
            end
        end
        applyValue = function(newValue) control:SetValue(newValue) end
        addChips(function(newValue)
            applyValue(newValue)
            update(newValue)
        end)
        addHint()
    elseif definition.type == "string" and editor.control == "model" then
        local modelRow = vgui.Create("DPanel", host)
        modelRow.Paint = function() end
        modelRow:Dock(TOP)
        modelRow:SetTall(CONTROL_HEIGHT)
        local entry = UI.TextEntry(modelRow)
        entry:Dock(FILL)
        entry:SetText(tostring(value or ""))
        entry:SetUpdateOnType(true)
        entry.OnValueChange = function(self) update(self:GetValue()) end
        local browse = UI.Button(modelRow, "Browse...", function()
            UI.OpenModelBrowser(function(path)
                entry:SetText(path)
                update(path)
            end)
        end)
        browse:Dock(RIGHT)
        browse:DockMargin(UI.Spacing.xs, 0, 0, 0)
        browse:SetWide(90)
        browse:SetEnabled(can(Priv.CONFIG_EDIT))
        applyValue = function(newValue) entry:SetText(tostring(newValue or "")) end
        addChips(function(newValue)
            applyValue(newValue)
            update(newValue)
        end)
    elseif definition.type == "string" or definition.type == "text" then
        local entry = UI.TextEntry(host)
        if stacked then
            entry:Dock(FILL)
        else
            entry:Dock(TOP)
            entry:SetTall(CONTROL_HEIGHT)
            entry:SetUpdateOnType(true)
        end
        entry:SetText(tostring(value or ""))
        if definition.type == "text" then entry:SetMultiline(true) end
        entry:SetUpdateOnType(true)
        entry.OnValueChange = function(self)
            local text = self:GetValue()
            if #text >= (definition.min or 0) and #text <= (definition.max or 100000) then
                update(text)
            else
                markInvalid(definition.key, false, definition.label .. ": text length outside the allowed range.")
            end
        end
        applyValue = function(newValue) entry:SetText(tostring(newValue or "")) end
        if not stacked then addChips(function(newValue)
            applyValue(newValue)
            update(newValue)
        end) end
    else
        error("Unknown field type " .. tostring(definition.type) .. " for " .. tostring(definition.key), 0)
    end

    local function refresh()
        local reason = Shared.Admin.invalid[definition.key]
        errorLabel:SetText(reason and U.Truncate(tostring(reason), 120) or "")
        errorLabel:SetTall(reason and ERROR_HEIGHT or 0)
        label:SetTextColor(reason and UI.Theme.danger or UI.Theme.text)
        local active = U.GetPath(Shared.Admin.activePayload, definition.key)
        local changed = not U.DeepEqual(active, U.GetPath(Shared.Admin.payload, definition.key))
        row:SetAccent(changed and UI.Theme.accent or UI.Theme.border)
        row:SetTall(baseTall + (reason and ERROR_HEIGHT or 0))
    end
    Shared.Admin.fieldErrorRefreshers = Shared.Admin.fieldErrorRefreshers or {}
    Shared.Admin.fieldErrorRefreshers[#Shared.Admin.fieldErrorRefreshers + 1] = refresh
    refresh()

    local function setEnabledRecursive(panel, enabled)
        panel:SetEnabled(enabled)
        for _, child in ipairs(panel:GetChildren()) do setEnabledRecursive(child, enabled) end
    end
    local editable = can(Priv.CONFIG_EDIT)
    for _, child in ipairs(host:GetChildren()) do setEnabledRecursive(child, editable) end

    return row
end

local function pocketClasses()
    Shared.Admin.payload.inventory = Shared.Admin.payload.inventory or {}
    local list = Shared.Admin.payload.inventory.pocketable_entities
    if type(list) ~= "table" then
        list = {}
        Shared.Admin.payload.inventory.pocketable_entities = list
    end
    return list
end

local function itemDefinition(id)
    for _, item in ipairs(LifeRP.Catalog.ItemsFromPayload(Shared.Admin.payload or {})) do
        if item.id == id then return item end
    end
    return nil
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Shared.can = can
Shared.markDraftDirty = markDraftDirty
Shared.markInvalid = markInvalid
Shared.createContent = createContent
Shared.addCategory = addCategory
Shared.addField = addField
Shared.pocketClasses = pocketClasses
Shared.itemDefinition = itemDefinition
Shared.Priv = Priv

-- =========================================================================================================
-- Registration
-- =========================================================================================================

AdminPanel.Init(function(ctx)
    ctx.SetService(Shared)
end)
