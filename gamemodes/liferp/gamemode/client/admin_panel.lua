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
Enums.Define("AdminMode", { "simple", "advanced" })

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local AdminPanel = LifeRP.Core.Extend("admin_panel")
local Shared = AdminPanel.Shared

local Priv = Enums.Privilege

local FIELD_HEIGHT = 56
local MULTILINE_HEIGHT = 152
local CONTROL_WIDTH = 300
local STRINGLIST_HEIGHT = 94
local LABEL_HEIGHT = 22
local ERROR_HEIGHT = 18
local SLIDER_HEIGHT = 32

Shared.Admin = Shared.Admin or {
    frame = nil,
    caps = {},
    cami = false,
    payload = nil,
    revision = 0,
    draftId = nil,
    health = nil,
    history = nil,
    audit = nil,
    invalid = {},
    importFrame = nil,
    mode = cookie.GetString("liferp.admin.editor", "simple"),
}
if Shared.Admin.mode ~= "advanced" then Shared.Admin.mode = "simple" end

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function can(privilege)
    return Shared.Admin.caps[privilege] == true
end

local function markInvalid(key, valid, reason)
    Shared.Admin.draftId = nil
    if valid then
        Shared.Admin.invalid[key] = nil
    else
        Shared.Admin.invalid[key] = reason or "Invalid value."
    end
    if Shared.Admin.refreshFieldErrors then Shared.Admin.refreshFieldErrors() end
    if Shared.Admin.refreshDiff then Shared.Admin.refreshDiff() end
end

local function createContent(scroll)
    return UI.FillScroll(scroll)
end

local function addCategory(content, text)
    UI.Heading(content, text, "")
end

local function addField(content, definition)
    local simple = Shared.Admin.mode == Enums.AdminMode.SIMPLE
    local editor = definition.editor or {}
    local choices = editor.presets
    local value = U.GetPath(Shared.Admin.payload, definition.key)
    if value == nil then value = definition.default end
    if definition.type == "bool" then choices = { { "Enabled", true }, { "Disabled", false } } end
    if definition.type == "enum" then
        choices = {}
        for _, option in ipairs(definition.values or {}) do choices[#choices + 1] = { option, option } end
    end
    if definition.key == "general.default_job" then
        choices = {}
        for _, job in ipairs(Shared.Admin.payload.jobs or {}) do choices[#choices + 1] = { job.name, job.id } end
    end
    if simple and not choices then return end
    local multiline = not simple and (definition.type == "text" or definition.type == "stringlist")
    local row = UI.Card(content)
    row:Dock(TOP)
    row:DockMargin(0, 0, 0, UI.Spacing.sm)
    row:SetTall(multiline and MULTILINE_HEIGHT or FIELD_HEIGHT)
    local label = UI.Label(row, definition.label)
    label:SetTooltip(definition.description)
    local errorLabel = UI.Label(row, "", "DermaDefault", UI.Theme.danger)
    errorLabel:SetTall(ERROR_HEIGHT)
    local function refreshError()
        local reason = Shared.Admin.invalid[definition.key]
        errorLabel:SetText(reason and U.Truncate(tostring(reason), 120) or "")
        errorLabel:SetTall(reason and ERROR_HEIGHT or 0)
        label:SetTextColor(reason and UI.Theme.danger or UI.Theme.text)
        row:SetTall((multiline and MULTILINE_HEIGHT or FIELD_HEIGHT) + (reason and ERROR_HEIGHT or 0))
    end
    Shared.Admin.fieldErrorRefreshers = Shared.Admin.fieldErrorRefreshers or {}
    Shared.Admin.fieldErrorRefreshers[#Shared.Admin.fieldErrorRefreshers + 1] = refreshError
    refreshError()
    local function update(newValue)
        U.SetPath(Shared.Admin.payload, definition.key, U.Copy(newValue))
        markInvalid(definition.key, true)
    end
    local control
    if choices and (simple or definition.type == "bool" or definition.type == "enum" or definition.key == "general.default_job") then
        control = UI.ComboBox(row)
        local matched = false
        for index, option in ipairs(choices) do
            control:AddChoice(option[1], index)
            if U.DeepEqual(option[2], value) then control:SetValue(option[1]); matched = true end
        end
        if not matched then control:AddChoice("Custom", 0); control:SetValue("Custom") end
        control.OnSelect = function(_, _, _, index)
            if choices[index] then update(choices[index][2]) end
        end
    elseif definition.type == "stringlist" then
        local options = definition.key == "chat.enabled_channels"
            and { { "ic", "In character" }, { "ooc", "Out of character" }, { "me", "Actions" }, { "ano", "Anonymous" } } or nil
        control = UI.StringListEditor(row, value, CONTROL_WIDTH, STRINGLIST_HEIGHT, update, options)
    elseif definition.type == "int" or definition.type == "number" then
        if editor.control == "slider" then
            control = vgui.Create("DNumSlider", row)
            control:SetText("")
            control:SetMinMax(definition.min, definition.max)
            control:SetDecimals(definition.type == "int" and 0 or 2)
            control:SetValue(value)
            control:SetTall(SLIDER_HEIGHT)
            control.Label:SetTextColor(UI.Theme.text)
            control.Label:SetVisible(false)
        else
            control = UI.TextEntry(row, "DNumberWang")
            control:SetMinMax(definition.min, definition.max)
            control:SetDecimals(definition.type == "int" and 0 or 2)
            control:SetValue(value)
            control:SetTall(SLIDER_HEIGHT)
        end
        control.OnValueChanged = function(self, raw)
            local number = tonumber(raw)
            local valid = U.IsFiniteNumber(number) and number >= definition.min and number <= definition.max
                and (definition.type ~= "int" or U.IsInteger(number))
            markInvalid(definition.key, valid, definition.label .. ": value outside the allowed range.")
            if valid then U.SetPath(Shared.Admin.payload, definition.key, number) end
        end
    else
        control = UI.TextEntry(row)
        control:SetText(tostring(value or ""))
        control:SetMultiline(definition.type == "text")
        control:SetUpdateOnType(true)
        control.OnValueChange = function(self) update(self:GetValue()) end
    end
    if multiline then
        label:Dock(TOP)
        label:SetTall(LABEL_HEIGHT)
        errorLabel:Dock(BOTTOM)
        control:Dock(FILL)
        control:DockMargin(0, UI.Spacing.xs, 0, UI.Spacing.xs)
    else
        control:Dock(RIGHT)
        control:SetWide(CONTROL_WIDTH)
        control:DockMargin(UI.Spacing.sm, 0, 0, 0)
        errorLabel:Dock(BOTTOM)
        label:Dock(FILL)
    end
    control:SetTooltip(definition.description)
    control:SetEnabled(can(Priv.CONFIG_EDIT))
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
    for _, item in ipairs(Shared.Admin.payload.items or {}) do
        if item.id == id then return item end
    end
    return nil
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Shared.can = can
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
