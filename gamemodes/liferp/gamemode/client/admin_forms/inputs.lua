-- =========================================================================================================
-- LifeRP / client/admin_forms/inputs.lua
-- Typed inputs and list editors for configuration forms.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local UI = LifeRP.UI
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Inputs = LifeRP.Core.Extend("admin_forms").To("inputs")
local Shared = Inputs.Category().Shared
local activeEditor


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function addInput(content, field, value, y, existing, payload)
    local key, title, kind = field[1], field[2], field[3]
    local width = content:GetWide() - 24
    local label = UI.Label(content, title)
    label:SetPos(12, y)
    label:SetSize(width, 24)
    local top = y
    local stacked = kind == "text" or kind == "color" or kind == "capabilities" or kind == "list"
    local inputX = stacked and 12 or math.floor(content:GetWide() * 0.48)
    local inputWidth = stacked and width or content:GetWide() - inputX - 12
    label:SetSize(stacked and width or inputX - 24, 24)
    if stacked then y = y + 28 end
    local control, read
    local height = 32
    if kind == "bool" then
        control = vgui.Create("DCheckBox", content)
        control:SetChecked(value == true or (value == nil and field[1] == "enabled"))
        read = function() return control:GetChecked() end
    elseif kind == "color" then
        height = 180
        control = vgui.Create("DColorMixer", content)
        control:SetPalette(false)
        control:SetAlphaBar(false)
        control:SetWangs(true)
        value = value or { 200, 200, 200 }
        control:SetColor(Color(value[1], value[2], value[3]))
        read = function()
            local color = control:GetColor()
            return { math.floor(color.r + 0.5), math.floor(color.g + 0.5), math.floor(color.b + 0.5) }
        end
    elseif kind == "capabilities" then
        height = 100
        control = UI.StringListEditor(content, value, inputWidth, height, nil, Shared.CAPABILITIES)
        read = function() return control:GetValues() end
    elseif kind == "list" then
        height = 100
        local choices = {}
        local source = field[4]
        if source == "items" then
            for _, item in ipairs(payload.items or {}) do choices[#choices + 1] = { item.id, item.name or item.id } end
        elseif source == "tools" then
            for _, tool in ipairs(Shared.JOB_TOOLS) do choices[#choices + 1] = { tool[1], tool[2] } end
        elseif source == "map_points" then
            local seen, keys = {}, {}
            for _, definitions in pairs((payload.positions and payload.positions.maps) or {}) do
                if type(definitions) == "table" then
                    for key in pairs(definitions) do
                        if type(key) == "string" and not seen[key] then seen[key] = true; keys[#keys + 1] = key end
                    end
                end
            end
            table.sort(keys)
            for _, key in ipairs(keys) do choices[#choices + 1] = { key, key } end
        elseif source == "jobs" then
            for _, job in ipairs(payload.jobs or {}) do choices[#choices + 1] = { job.id, job.name or job.id } end
        elseif source == "weapons" then
            for _, item in ipairs(payload.items or {}) do
                if type(item.weapon_class) == "string" and item.weapon_class ~= "" then
                    choices[#choices + 1] = { item.id, item.name or item.id }
                end
            end
        elseif source == "entities" then
            local seen = {}
            for _, item in ipairs(payload.items or {}) do
                if not (type(item.weapon_class) == "string" and item.weapon_class ~= "") then
                    seen[item.id] = true
                    choices[#choices + 1] = { item.id, item.name or item.id }
                end
            end
            for _, class in ipairs((payload.inventory and payload.inventory.pocketable_entities) or {}) do
                if type(class) == "string" and class ~= "" and not seen[class] then
                    seen[class] = true
                    choices[#choices + 1] = { class, class }
                end
            end
        elseif source == "ranks" then
            choices = nil
        elseif source == "accesses" then
            local seen, keys = {}, {}
            for _, overrides in pairs((payload.doors and payload.doors.overrides) or {}) do
                if type(overrides) == "table" then
                    for key in pairs(overrides) do
                        if type(key) == "string" and not seen[key] then seen[key] = true; keys[#keys + 1] = key end
                    end
                end
            end
            table.sort(keys)
            for _, key in ipairs(keys) do choices[#choices + 1] = { key, key } end
        end
        control = UI.StringListEditor(content, value, inputWidth, height, nil, choices)
        read = function() return control:GetValues() end
    elseif kind == "choice" or kind == "item" or kind == "location" then
        control = UI.ComboBox(content)
        local choices = field[4] or {}
        if kind == "item" then
            choices = {}
            for _, item in ipairs(payload.items) do choices[#choices + 1] = { item.id, item.name } end
        end
        local selected = value
        for _, option in ipairs(choices) do
            control:AddChoice(option[2], option[1])
            if option[1] == value then control:SetValue(option[2]) end
        end
        control.OnSelect = function(_, _, _, data) selected = data end
        control:SetEnabled(not (existing and kind == "location"))
        read = function() return selected end
    else
        control = UI.TextEntry(content)
        if kind == "text" then
            height = 90
            control:SetMultiline(true)
        end
        control:SetText(value == nil and "" or tostring(value))
        control:SetEditable(not (existing and kind == "id"))
        read = function()
            if existing and kind == "id" then return value end
            local raw = control:GetValue()
            return kind == "number" and (tonumber(raw) or (raw == "" and 0 or raw)) or raw
        end
    end
    control:SetPos(inputX, y)
    control:SetSize(kind == "bool" and 24 or inputWidth, kind == "bool" and 24 or height)
    return read, stacked and (y + height + 8) or (top + 36)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.StringListEditor(parent, initial, width, height, onChange, options)
    local panel = UI.Panel(parent, 0, 0, width, height)
    local values = U.Copy(initial or {})
    function panel:GetValues() return U.Copy(values) end
    local function changed()
        if onChange then onChange(U.Copy(values)) end
    end
    if options then
        for index, option in ipairs(options) do
            local check = vgui.Create("DCheckBoxLabel", panel)
            check:SetPos(8, 8 + (index - 1) * 28)
            check:SetSize(width - 16, 24)
            check:SetText(option[2])
            check:SetTextColor(UI.Theme.text)
            local selected = false
            for _, value in ipairs(values) do if value == option[1] then selected = true end end
            check:SetChecked(selected)
            check.OnChange = function(_, enabled)
                for i = #values, 1, -1 do if values[i] == option[1] then table.remove(values, i) end end
                if enabled then values[#values + 1] = option[1] end
                changed()
            end
        end
        return panel
    end
    local list = UI.CreateScroll(panel)
    list:SetPos(8, 8)
    list:SetSize(width - 16, height - 56)
    local function render()
        list:GetCanvas():Clear()
        for index, value in ipairs(values) do
            local row = UI.Panel(list, 0, (index - 1) * 30, width - 32, 26)
            list:AddItem(row)
            local label = UI.Label(row, value)
            label:SetPos(6, 3)
            label:SetSize(width - 130, 20)
            local remove = UI.Button(row, "Remove", function()
                table.remove(values, index)
                changed()
                render()
            end)
            remove:SetPos(width - 110, 2)
            remove:SetSize(72, 22)
        end
    end
    local entry = UI.TextEntry(panel)
    entry:SetPos(8, height - 40)
    entry:SetSize(width - 104, 30)
    entry:SetPlaceholderText("Tool name")
    local add = UI.Button(panel, "Add", function()
        local value = U.Trim(entry:GetValue())
        if value == "" then return end
        for _, existing in ipairs(values) do if existing == value then return end end
        values[#values + 1] = value
        entry:SetText("")
        changed()
        render()
    end)
    add:SetPos(width - 88, height - 40)
    add:SetSize(80, 30)
    render()
    return panel
end
local function openEditor(owner, title, fields, record, existing, payload, apply)
    if IsValid(activeEditor) then activeEditor:Remove() end
    local frame = UI.CreateFrame(title, 600, 700)
    activeEditor = frame
    local scroll = UI.CreateScroll(frame)
    scroll:SetPos(12, 44)
    scroll:SetSize(frame:GetWide() - 24, frame:GetTall() - 190)
    local content = UI.Panel(scroll, 0, 0, frame:GetWide() - 40, 100)
    scroll:AddItem(content)
    local getters, y = {}, 12
    for _, field in ipairs(fields) do
        if not (existing and field[1] == "id") then
            getters[field[1]], y = addInput(content, field, record[field[1]], y, existing, payload)
        end
    end
    content:SetTall(y)
    scroll:SetTall(frame:GetTall() - 104)
    local status = UI.ReadOnlyText(frame, "")
    status:SetPos(12, frame:GetTall() - 134)
    status:SetSize(frame:GetWide() - 24, 72)
    status:SetVisible(false)
    local save = UI.Button(frame, "Apply to draft", function()
        if not IsValid(frame) or not IsValid(owner) then return end
        local value = U.Copy(record)
        for key, getter in pairs(getters) do value[key] = getter() end
        local ok, message = apply(value)
        if not ok then
            status:SetText(message)
            status:SetTextColor(UI.Theme.danger)
            status:SetVisible(true)
            scroll:SetTall(frame:GetTall() - 190)
            return
        end
        frame:Remove()
    end, "primary")
    save:SetPos(12, frame:GetTall() - 50)
    save:SetSize(180, 32)
    local cancel = UI.Button(frame, "Cancel", function() frame:Remove() end)
    cancel:SetPos(204, frame:GetTall() - 50)
    cancel:SetSize(120, 32)
    local think = frame.Think
    frame.Think = function(self)
        if think then think(self) end
        if not IsValid(owner) then self:Remove() end
    end
end

Shared.openEditor = openEditor

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Inputs.Start(function(ctx)
end)
