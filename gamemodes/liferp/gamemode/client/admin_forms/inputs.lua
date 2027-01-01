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

local CHECK_HEIGHT = 24
local ROW_HEIGHT = 26
local REMOVE_WIDTH = 72
local ADD_WIDTH = 80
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
local playermodelCache = nil

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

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

local function allPlayermodels()
    if playermodelCache then return playermodelCache end
    local list, seen = {}, {}
    for name, path in pairs(player_manager.AllValidModels()) do
        local normalized = string.lower(path)
        if not seen[normalized] then
            seen[normalized] = true
            list[#list + 1] = { path = normalized, label = tostring(name or normalized) }
        end
    end
    table.sort(list, function(a, b)
        local left, right = string.lower(a.label), string.lower(b.label)
        if left == right then return a.path < b.path end
        return left < right
    end)
    playermodelCache = list
    return list
end

local function modelEntries(mode)
    if mode == "playermodel" then return allPlayermodels(), true end
    local entries = {}
    for _, path in ipairs(allModels()) do
        entries[#entries + 1] = { path = path, label = path:gsub("^models/", ""):gsub("%.mdl$", "") }
    end
    return entries, false
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.OpenModelBrowser(onPick, mode)
    local playermodelMode = mode == "playermodel"
    local frame = UI.Frame(playermodelMode and "Select playermodel" or "Select model", BROWSER_WIDTH, BROWSER_HEIGHT)
    local bar = UI.Toolbar(frame)
    local search = UI.TextEntry(bar)
    search:SetWide(BROWSER_SEARCH_WIDTH)
    search:SetPlaceholderText(playermodelMode and "Search playermodels..." or "Search models...")
    local countLabel = UI.Label(bar, "", "LifeRP.Small", UI.Theme.muted)
    countLabel:SetWide(BROWSER_COUNT_WIDTH)
    local grid = UI.Scroll(frame)
    grid:Dock(FILL)
    local panel = vgui.Create("DPanel", grid)
    panel.Paint = function() end
    grid:AddItem(panel)
    local function renderModels()
        if not IsValid(panel) then return end
        local gridWide = grid:GetWide()
        if gridWide <= 0 then return end
        for _, child in ipairs(panel:GetChildren()) do child:Remove() end
        local wide = math.max(BROWSER_CELL_W + 12, gridWide - UI.Spacing.md)
        panel:SetWide(wide)
        local needle = (search:GetValue() or ""):lower()
        local cols = math.max(1, math.floor(wide / BROWSER_CELL_W))
        local entries, unlimited = modelEntries(mode)
        local shown = 0
        for _, entry in ipairs(entries) do
            if not unlimited and shown >= BROWSER_CELL_CAP then break end
            local haystack = entry.label .. " " .. entry.path
            if needle == "" or haystack:lower():find(needle, 1, true) then
                shown = shown + 1
                local cx = ((shown - 1) % cols) * BROWSER_CELL_W + 6
                local cy = math.floor((shown - 1) / cols) * BROWSER_CELL_H + 6
                local btn = UI.Button(panel, "", function()
                    frame:Remove()
                    onPick(entry.path)
                end)
                btn:SetPos(cx, cy)
                btn:SetSize(BROWSER_CELL_W - 8, BROWSER_CELL_H - 8)
                btn:SetTooltip(entry.path)
                local icon = UI.ModelIcon(btn, entry.path, BROWSER_CELL_ICON)
                if icon then icon:SetPos(7, 4) end
                local label = UI.Label(btn, UI.FitText(entry.label, "LifeRP.Small", BROWSER_CELL_W - 16),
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
    local baseSizeChanged = frame.OnSizeChanged
    frame.OnSizeChanged = function(self, width, height)
        if baseSizeChanged then baseSizeChanged(self, width, height) end
        renderModels()
    end
    renderModels()
    timer.Simple(0, function()
        if IsValid(frame) then renderModels() end
    end)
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
        function panel:SetValues(newValues)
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
    function panel:SetValues(newValues)
        values = U.Copy(newValues or {})
        changed()
        render()
    end
    render()
    return panel
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Inputs.Start(function(ctx)
end)
