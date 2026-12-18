-- =========================================================================================================
-- LifeRP / client/admin_panel/context.lua
-- CAMI-gated configuration, revisions, modules, audit and maintenance panel.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.UI = LifeRP.UI or {}

Core = LifeRP.Core
UI = LifeRP.UI
U = LifeRP.Internal.Util
Enums = LifeRP.Enums
Schema = LifeRP.ConfigSchema

Priv = Enums.Privilege

Admin = {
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
if Admin.mode ~= "advanced" then Admin.mode = "simple" end

function can(privilege)
    return Admin.caps[privilege] == true
end

function markInvalid(key, valid, reason)
    Admin.draftId = nil
    if valid then
        Admin.invalid[key] = nil
    else
        Admin.invalid[key] = reason or "Invalid value."
    end
    if Admin.refreshFieldErrors then Admin.refreshFieldErrors() end
    if Admin.refreshDiff then Admin.refreshDiff() end
end

function createContent(scroll, width, height)
    width = scroll.ContentWidth or width
    local content = vgui.Create("DPanel", scroll)
    content:SetSize(width, height)
    content.Paint = function() end
    scroll:AddItem(content)
    content:SetSize(width, height)
    return content
end

function addCategory(content, text, y)
    local panel = UI.Panel(content, 4, y, content:GetWide() - 8, 30)
    local label = UI.Label(panel, text, "LifeRP.Subtitle", UI.Theme.text)
    label:SetPos(8, 4)
    label:SetSize(panel:GetWide() - 16, 22)
    return y + 38
end

function addField(content, definition, y)
    local simple = Admin.mode == "simple"
    local editor = definition.editor or {}
    local choices = editor.presets
    local value = U.GetPath(Admin.payload, definition.key)
    if value == nil then value = definition.default end
    if definition.type == "bool" then choices = { { "Enabled", true }, { "Disabled", false } } end
    if definition.type == "enum" then
        choices = {}
        for _, option in ipairs(definition.values or {}) do choices[#choices + 1] = { option, option } end
    end
    if definition.key == "general.default_job" then
        choices = {}
        for _, job in ipairs(Admin.payload.jobs or {}) do choices[#choices + 1] = { job.name, job.id } end
    end
    if simple and not choices then return y end
    local multiline = not simple and (definition.type == "text" or definition.type == "stringlist")
    local height = multiline and 152 or 52
    local row = UI.Panel(content, 4, y, content:GetWide() - 8, height)
    local label = UI.Label(row, definition.label)
    label:SetTooltip(definition.description)
    label:SetPos(8, 7)
    local errorLabel = UI.Label(row, "", "DermaDefault", UI.Theme.danger)
    errorLabel:SetPos(8, multiline and (height - 18) or 32)
    errorLabel:SetSize(row:GetWide() - 16, 18)
    local function refreshError()
        local reason = Admin.invalid[definition.key]
        errorLabel:SetText(reason and U.Truncate(tostring(reason), 120) or "")
        label:SetTextColor(reason and UI.Theme.danger or UI.Theme.text)
    end
    Admin.fieldErrorRefreshers = Admin.fieldErrorRefreshers or {}
    Admin.fieldErrorRefreshers[#Admin.fieldErrorRefreshers + 1] = refreshError
    refreshError()
    local inputWidth = math.min(300, math.floor(row:GetWide() * 0.45))
    label:SetSize(row:GetWide() - inputWidth - 24, 22)
    local function update(newValue)
        U.SetPath(Admin.payload, definition.key, U.Copy(newValue))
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
            and { { "ic", "In character" }, { "ooc", "Out of character" }, { "me", "Actions" } } or nil
        control = UI.StringListEditor(row, value, row:GetWide() - 16, 94, update, options)
    elseif definition.type == "int" or definition.type == "number" then
        if editor.control == "slider" then
            control = vgui.Create("DNumSlider", row)
            control:SetText("")
            control:SetMinMax(definition.min, definition.max)
            control:SetDecimals(definition.type == "int" and 0 or 2)
            control:SetValue(value)
            control.Label:SetTextColor(UI.Theme.text)
            control.Label:SetVisible(false)
        else
            control = UI.TextEntry(row, "DNumberWang")
            control:SetMinMax(definition.min, definition.max)
            control:SetDecimals(definition.type == "int" and 0 or 2)
            control:SetValue(value)
        end
        control.OnValueChanged = function(self, raw)
            local number = tonumber(raw)
            local valid = U.IsFiniteNumber(number) and number >= definition.min and number <= definition.max
                and (definition.type ~= "int" or U.IsInteger(number))
            markInvalid(definition.key, valid, definition.label .. ": value outside the allowed range.")
            if valid then U.SetPath(Admin.payload, definition.key, number) end
        end
    else
        control = UI.TextEntry(row)
        control:SetText(tostring(value or ""))
        control:SetMultiline(definition.type == "text")
        control:SetUpdateOnType(true)
        control.OnValueChange = function(self) update(self:GetValue()) end
    end
    if multiline then
        label:SetSize(row:GetWide() - 16, 22)
        control:SetPos(8, 30)
        control:SetSize(row:GetWide() - 16, height - 58)
    else
        control:SetPos(row:GetWide() - inputWidth - 8, 4)
        control:SetSize(inputWidth, 26)
    end
    control:SetTooltip(definition.description)
    control:SetEnabled(can(Priv.CONFIG_EDIT))
    return y + height + 2
end

function pocketClasses()
    Admin.payload.inventory = Admin.payload.inventory or {}
    local list = Admin.payload.inventory.pocketable_entities
    if type(list) ~= "table" then
        list = {}
        Admin.payload.inventory.pocketable_entities = list
    end
    return list
end

function itemDefinition(id)
    for _, item in ipairs(Admin.payload.items or {}) do
        if item.id == id then return item end
    end
    return nil
end

