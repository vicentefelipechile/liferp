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

local LABEL_HEIGHT = 24
local FIELD_HEIGHT = 32
local BOOL_SIZE = 24
local COLOR_HEIGHT = 180
local LIST_HEIGHT = 100
local TEXT_HEIGHT = 90
local CHECK_HEIGHT = 24
local ROW_HEIGHT = 26
local REMOVE_WIDTH = 72
local ADD_WIDTH = 80
local STATUS_HEIGHT = 72
local SAVE_WIDTH = 180
local CANCEL_WIDTH = 120
local EDITOR_WIDTH = 600
local EDITOR_HEIGHT = 700
local DEFAULT_COLOR = { 200, 200, 200 }
local BROWSER_WIDTH = 800
local BROWSER_HEIGHT = 600
local BROWSER_SEARCH_WIDTH = 560
local BROWSER_COUNT_WIDTH = 120
local BROWSER_CELL_W = 118
local BROWSER_CELL_H = 132
local BROWSER_CELL_CAP = 180
local BROWSER_CELL_ICON = 96
local BROWSER_LABEL_HEIGHT = 20
local modelCache = nil

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function addInput(content, field, value, existing, payload)
    local key, title, kind = field[1], field[2], field[3]
    local stacked = kind == "text" or kind == "color" or kind == "capabilities" or kind == "list"
    local block = vgui.Create("DPanel", content)
    block:Dock(TOP)
    block:DockMargin(0, 0, 0, UI.Spacing.sm)
    block.Paint = function() end
    local label = UI.Label(block, title)
    local control, read
    local height = FIELD_HEIGHT
    if kind == "bool" then
        control = vgui.Create("DCheckBox", block)
        control:SetChecked(value == true or (value == nil and field[1] == "enabled"))
        read = function() return control:GetChecked() end
    elseif kind == "color" then
        height = COLOR_HEIGHT
        control = vgui.Create("DColorMixer", block)
        control:SetPalette(false)
        control:SetAlphaBar(false)
        control:SetWangs(true)
        value = value or DEFAULT_COLOR
        control:SetColor(Color(value[1], value[2], value[3]))
        read = function()
            local color = control:GetColor()
            return { math.floor(color.r + 0.5), math.floor(color.g + 0.5), math.floor(color.b + 0.5) }
        end
    elseif kind == "capabilities" then
        height = LIST_HEIGHT
        control = UI.StringListEditor(block, value, nil, height, nil, Shared.CAPABILITIES)
        read = function() return control:GetValues() end
    elseif kind == "list" then
        height = LIST_HEIGHT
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
        elseif source == "ranks" or source == "models" then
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
        control = UI.StringListEditor(block, value, nil, height, nil, choices)
        read = function() return control:GetValues() end
    elseif kind == "choice" or kind == "item" or kind == "location" then
        control = UI.ComboBox(block)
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
        control = UI.TextEntry(block)
        if kind == "text" then
            height = TEXT_HEIGHT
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
    if stacked then
        label:Dock(TOP)
        label:SetTall(LABEL_HEIGHT)
        control:Dock(TOP)
        control:SetTall(kind == "bool" and BOOL_SIZE or height)
        if kind == "bool" then control:SetWide(BOOL_SIZE) end
        block:SetTall(LABEL_HEIGHT + height + UI.Spacing.sm)
    else
        control:Dock(RIGHT)
        control:SetWide(kind == "bool" and BOOL_SIZE or 260)
        control:SetTall(kind == "bool" and BOOL_SIZE or height)
        label:Dock(FILL)
        block:SetTall(FIELD_HEIGHT + UI.Spacing.xs)
    end
    return read
end

-- Same recursive enumeration the sandbox spawnmenu uses: file.Find's second
-- return value lists subfolders; useless models are filtered out.
local function allModels()
    if modelCache then return modelCache end
    local list, seen = {}, {}
    local stack, visited = { "models/" }, {}
    while #stack > 0 do
        local folder = table.remove(stack)
        if not visited[folder] then
            visited[folder] = true
            local files, folders = file.Find(folder .. "*", "GAME")
            if files then
                for _, fileName in ipairs(files) do
                    if string.EndsWith(fileName, ".mdl") then
                        local path = (folder .. fileName):lower()
                        if not seen[path] and not IsUselessModel(path) then
                            seen[path] = true
                            list[#list + 1] = path
                        end
                    end
                end
            end
            if folders then
                for _, sub in ipairs(folders) do stack[#stack + 1] = folder .. sub .. "/" end
            end
        end
    end
    table.sort(list)
    modelCache = list
    return list
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.OpenModelBrowser(onPick)
    local frame = UI.Frame("Select model", BROWSER_WIDTH, BROWSER_HEIGHT)
    local bar = UI.Toolbar(frame)
    local search = UI.TextEntry(bar)
    search:SetWide(BROWSER_SEARCH_WIDTH)
    search:SetPlaceholderText("Search models...")
    local countLabel = UI.Label(bar, "", "LifeRP.Small", UI.Theme.muted)
    countLabel:SetWide(BROWSER_COUNT_WIDTH)
    local grid = UI.Scroll(frame)
    grid:Dock(FILL)
    local panel = vgui.Create("DPanel", grid)
    panel.Paint = function() end
    grid:AddItem(panel)
    local function renderModels()
        if not IsValid(panel) then return end
        for _, child in ipairs(panel:GetChildren()) do child:Remove() end
        local wide = math.max(panel:GetWide(), grid:GetWide() - UI.Spacing.md)
        panel:SetWide(wide)
        local needle = (search:GetValue() or ""):lower()
        local cols = math.max(1, math.floor(wide / BROWSER_CELL_W))
        local shown = 0
        for _, path in ipairs(allModels()) do
            if shown >= BROWSER_CELL_CAP then break end
            if needle == "" or path:lower():find(needle, 1, true) then
                shown = shown + 1
                local cx = ((shown - 1) % cols) * BROWSER_CELL_W + 6
                local cy = math.floor((shown - 1) / cols) * BROWSER_CELL_H + 6
                local btn = UI.Button(panel, "", function()
                    frame:Remove()
                    onPick(path)
                end)
                btn:SetPos(cx, cy)
                btn:SetSize(BROWSER_CELL_W - 8, BROWSER_CELL_H - 8)
                btn:SetTooltip(path)
                local icon = UI.ModelIcon(btn, path, BROWSER_CELL_ICON)
                if icon then icon:SetPos(7, 4) end
                local short = path:gsub("^models/", ""):gsub("%.mdl$", "")
                local label = UI.Label(btn, UI.FitText(short, "LifeRP.Small", BROWSER_CELL_W - 16),
                    "LifeRP.Small", UI.Theme.muted)
                label:Dock(BOTTOM)
                label:SetTall(BROWSER_LABEL_HEIGHT)
                label:SetMouseInputEnabled(false)
            end
        end
        local rows = math.max(1, math.ceil(shown / cols))
        panel:SetTall(rows * BROWSER_CELL_H + 12)
        countLabel:SetText(shown .. " shown")
    end
    search.OnValueChange = function() renderModels() end
    renderModels()
end

function UI.StringListEditor(parent, initial, width, height, onChange, options)
    local panel = UI.Card(parent)
    panel:Dock(TOP)
    if height then panel:SetTall(height) end
    if width then panel:SetWide(width) end
    local values = U.Copy(initial or {})
    function panel:GetValues() return U.Copy(values) end
    local function changed()
        if onChange then onChange(U.Copy(values)) end
    end
    if options then
        local checks = {}
        for _, option in ipairs(options) do
            local check = vgui.Create("DCheckBoxLabel", panel)
            check:Dock(TOP)
            check:SetTall(CHECK_HEIGHT)
            check:DockMargin(0, 0, 0, UI.Spacing.xs)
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
            checks[#checks + 1] = { value = option[1], check = check }
        end
        panel.SetValues = function(newValues)
            values = U.Copy(newValues or {})
            for _, entry in ipairs(checks) do
                local selected = false
                for _, value in ipairs(values) do if value == entry.value then selected = true end end
                entry.check:SetChecked(selected)
            end
            changed()
        end
        return panel
    end
    local addBar = UI.Toolbar(panel)
    addBar:Dock(BOTTOM)
    addBar:DockMargin(0, UI.Spacing.sm, 0, 0)
    local entry = UI.TextEntry(addBar)
    entry:Dock(FILL)
    entry:SetPlaceholderText("New value")
    local list = UI.Scroll(panel)
    list:Dock(FILL)
    local rows = UI.FillScroll(list)
    local render
    local add = UI.Button(addBar, "Add", function()
        local value = U.Trim(entry:GetValue())
        if value == "" then return end
        for _, existing in ipairs(values) do if existing == value then return end end
        values[#values + 1] = value
        entry:SetText("")
        changed()
        render()
    end)
    add:SetWide(ADD_WIDTH)
    render = function()
        rows:Clear()
        for index, value in ipairs(values) do
            local row = UI.Card(rows)
            row:Dock(TOP)
            row:SetTall(ROW_HEIGHT)
            row:DockMargin(0, 0, 0, UI.Spacing.xs)
            local remove = UI.Button(row, "Remove", function()
                table.remove(values, index)
                changed()
                render()
            end)
            remove:Dock(RIGHT)
            remove:SetWide(REMOVE_WIDTH)
            local label = UI.Label(row, value)
            label:Dock(FILL)
        end
    end
    panel.SetValues = function(newValues)
        values = U.Copy(newValues or {})
        changed()
        render()
    end
    render()
    return panel
end
local function openEditor(owner, title, fields, record, existing, payload, apply)
    if IsValid(activeEditor) then activeEditor:Remove() end
    local frame = UI.Frame(title, EDITOR_WIDTH, EDITOR_HEIGHT)
    activeEditor = frame
    local actions = UI.Toolbar(frame)
    actions:Dock(BOTTOM)
    actions:DockMargin(0, UI.Spacing.sm, 0, 0)
    local status = UI.ReadOnlyText(frame, "")
    status:Dock(BOTTOM)
    status:SetTall(0)
    status:SetVisible(false)
    local scroll = UI.Scroll(frame)
    scroll:Dock(FILL)
    local content = UI.FillScroll(scroll)
    local getters = {}
    for _, field in ipairs(fields) do
        if not (existing and field[1] == "id") then
            getters[field[1]] = addInput(content, field, record[field[1]], existing, payload)
        end
    end
    local save = UI.Button(actions, "Apply to draft", function()
        if not IsValid(frame) or not IsValid(owner) then return end
        local value = U.Copy(record)
        for key, getter in pairs(getters) do value[key] = getter() end
        local ok, message = apply(value)
        if not ok then
            status:SetText(message)
            status:SetTextColor(UI.Theme.danger)
            status:SetVisible(true)
            status:SetTall(STATUS_HEIGHT)
            status:DockMargin(0, UI.Spacing.sm, 0, 0)
            return
        end
        frame:Remove()
    end, "primary")
    save:SetWide(SAVE_WIDTH)
    local cancel = UI.Button(actions, "Cancel", function() frame:Remove() end)
    cancel:SetWide(CANCEL_WIDTH)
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
