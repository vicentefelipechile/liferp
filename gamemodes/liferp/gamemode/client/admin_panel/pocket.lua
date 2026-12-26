-- =========================================================================================================
-- LifeRP / client/admin_panel/pocket.lua
-- Pocket & entities tab: searchable entity classes and item definitions.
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

local Pocket = LifeRP.Core.Extend("admin_panel").To("pocket")
local Shared = Pocket.Category().Shared
local Priv = Enums.Privilege

local LIST_WIDTH = 312
local SEARCH_WIDTH = 300
local HELP_WIDTH = 28
local FILTER_ALL_WIDTH = 66
local FILTER_DEFINED_WIDTH = 78
local FILTER_POCKET_WIDTH = 66
local FILTER_UNDEF_WIDTH = 78
local ROW_HEIGHT = 40
local NAME_HEIGHT = 20
local SUB_HEIGHT = 16
local HEADER_HEIGHT = 80
local ICON_SIZE = 60
local TITLE_HEIGHT = 24
local TOGGLE_HEIGHT = 28
local LABEL_HEIGHT = 18
local ENTRY_HEIGHT = 28
local MULTILINE_HEIGHT = 56
local SLIDER_HEIGHT = 26
local CHECK_HEIGHT = 22
local CHECK_SIZE = 18
local COMBO_HEIGHT = 28
local SAVE_WIDTH = 260
local SAVE_HEIGHT = 34
local BROWSE_WIDTH = 110
local MODEL_ROW_HEIGHT = 32
local BROWSER_WIDTH = 800
local BROWSER_HEIGHT = 600
local BROWSER_SEARCH_WIDTH = 560
local COUNT_WIDTH = 120
local CELL_W = 118
local CELL_H = 132
local CELL_CAP = 180
local CELL_ICON = 96
local CELL_LABEL_HEIGHT = 20
local DEFAULT_MODEL = "models/props_junk/cardboard_box004a.mdl"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

-- Dedicated simple panel: searchable installed entity classes by display
-- name, state filters (all / defined / pocketable / undefined), pocket
-- conversion toggle and the full item definition form (dropdowns and
-- sliders, model preview) saved into the config draft.
local function buildPocketTab(sheet)
    local page = vgui.Create("DPanel", sheet)
    sheet:AddSheet("Pocket & Entities", page, "icon16/magnifier.png")
    page.Paint = function() end
    local editable = Shared.can(Priv.CONFIG_EDIT)
    local entityInfo = {}
    local modelCache = nil
    -- Same recursive enumeration the sandbox spawnmenu uses: file.Find's
    -- second return value lists subfolders; useless models are filtered out.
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
    local selected = nil
    local listFilter = "all"
    local selectClass
    local formHost
    local filterButtons = {}

    local top = UI.Toolbar(page)
    local search = UI.TextEntry(top)
    search:SetWide(SEARCH_WIDTH)
    search:SetPlaceholderText("Search name or class...")
    local lastFilter = ""
    local renderList
    search.Think = function(self)
        local value = self:GetValue()
        if value ~= lastFilter then
            lastFilter = value
            renderList(value)
        end
    end
    search.OnValueChange = function(self) renderList(self:GetValue()) end

    local FILTERS = {
        { "all", "All", FILTER_ALL_WIDTH }, { "defined", "Defined", FILTER_DEFINED_WIDTH },
        { "pocketable", "Pocket", FILTER_POCKET_WIDTH }, { "undefined", "No def.", FILTER_UNDEF_WIDTH },
    }
    for _, filter in ipairs(FILTERS) do
        local key = filter[1]
        local btn = UI.Button(top, filter[2], function()
            listFilter = key
            renderList(search:GetValue())
        end)
        btn:SetWide(filter[3])
        filterButtons[key] = btn
    end

    local helpButton = UI.Button(top, "?", function() end)
    helpButton:SetTooltip("Enable a class so the pocket converts it into the item with the same id. Disabled means nothing external is touched. Placing installed entities with the spawn menu requires the protection bypass.")
    helpButton:SetWide(HELP_WIDTH)

    local columns = vgui.Create("DPanel", page)
    columns:Dock(FILL)
    columns.Paint = function() end

    local left = vgui.Create("DPanel", columns)
    left:Dock(LEFT)
    left:SetWide(LIST_WIDTH)
    left:DockMargin(0, 0, UI.Spacing.sm, 0)
    left.Paint = function() end

    local listScroll = UI.Scroll(left)
    listScroll:Dock(FILL)
    local listPanel = UI.FillScroll(listScroll)

    formHost = vgui.Create("DPanel", columns)
    formHost:Dock(FILL)
    formHost.Paint = function() end

    local function isPocketable(class)
        for _, current in ipairs(Shared.pocketClasses()) do
            if current == class then return true end
        end
        return false
    end

    local function displayOf(class)
        local def = Shared.itemDefinition(class)
        if def and def.name and def.name ~= "" then return def.name end
        local info = entityInfo[class]
        return (info and info.name ~= "" and info.name) or class
    end

    renderList = function(filter)
        for _, child in ipairs(listPanel:GetChildren()) do child:Remove() end
        local ids, seen = {}, {}
        for class in pairs(entityInfo) do
            if not seen[class] then seen[class] = true ids[#ids + 1] = class end
        end
        for _, def in ipairs(Shared.Admin.payload.items or {}) do
            if not seen[def.id] then seen[def.id] = true ids[#ids + 1] = def.id end
        end
        table.sort(ids, function(a, b)
            local da, db = displayOf(a):lower(), displayOf(b):lower()
            if da ~= db then return da < db end
            return a < b
        end)
        local needle = (filter or ""):lower()
        local counts = { all = 0, defined = 0, pocketable = 0, undefined = 0 }
        local shown = 0
        for _, class in ipairs(ids) do
            local def = Shared.itemDefinition(class)
            local pocketable = isPocketable(class)
            counts.all = counts.all + 1
            if def then counts.defined = counts.defined + 1 else counts.undefined = counts.undefined + 1 end
            if pocketable then counts.pocketable = counts.pocketable + 1 end
            local passFilter = listFilter == "all"
                or (listFilter == "defined" and def ~= nil)
                or (listFilter == "pocketable" and pocketable)
                or (listFilter == "undefined" and def == nil)
            local haystack = (displayOf(class) .. " " .. class):lower()
            if passFilter and (needle == "" or haystack:find(needle, 1, true)) then
                shown = shown + 1
                local row = UI.Button(listPanel, "", function() selectClass(class) end)
                row:Dock(TOP)
                row:SetTall(ROW_HEIGHT)
                row:DockMargin(0, 0, 0, UI.Spacing.xs)
                row.LifeRPActive = selected == class
                local nameLabel = UI.Label(row, displayOf(class), "LifeRP.Body")
                nameLabel:Dock(TOP)
                nameLabel:SetTall(NAME_HEIGHT)
                nameLabel:DockMargin(UI.Spacing.sm, UI.Spacing.xs, UI.Spacing.sm, 0)
                nameLabel:SetMouseInputEnabled(false)
                local state = pocketable and "Pocketable" or (def and "Defined" or "No definition")
                local subLabel = UI.Label(row, class .. " · " .. state, "LifeRP.Small",
                    pocketable and UI.Theme.accent or UI.Theme.muted)
                subLabel:Dock(TOP)
                subLabel:SetTall(SUB_HEIGHT)
                subLabel:DockMargin(UI.Spacing.sm, 0, UI.Spacing.sm, 0)
                subLabel:SetMouseInputEnabled(false)
            end
        end
        for key, btn in pairs(filterButtons) do
            for _, filter in ipairs(FILTERS) do
                if filter[1] == key then btn:SetText(filter[2] .. " (" .. counts[key] .. ")") end
            end
            btn.LifeRPActive = listFilter == key
        end
        if shown == 0 then
            local none = UI.Label(listPanel, "No matches.", "LifeRP.Body", UI.Theme.muted)
            none:Dock(TOP)
            none:SetTall(NAME_HEIGHT)
        end
    end

    selectClass = function(class)
        selected = class
        formHost:Clear()
        local info, def = entityInfo[class], Shared.itemDefinition(class)

        local formPanel = UI.Card(formHost)
        formPanel:Dock(TOP)
        formPanel:SetTall(HEADER_HEIGHT)
        formPanel:DockMargin(0, 0, 0, UI.Spacing.sm)
        local icon = UI.ModelIcon(formPanel,
            (def and def.model) or (info and info.worldModel) or "", ICON_SIZE)
        if icon then
            icon:Dock(RIGHT)
            icon:DockMargin(UI.Spacing.sm, 0, 0, 0)
        end
        local title = UI.Label(formPanel, (info and info.name or displayOf(class)) .. "  ·  " .. class, "LifeRP.Title")
        title:Dock(TOP)
        title:SetTall(TITLE_HEIGHT)
        local pocketable = isPocketable(class)
        local toggle = UI.Button(formPanel,
            pocketable and "Pocketable: YES (click to disable)" or "Pocketable: NO (click to allow)",
            function()
                local classes = Shared.pocketClasses()
                if isPocketable(class) then
                    for index, current in ipairs(classes) do
                        if current == class then table.remove(classes, index) break end
                    end
                    UI.Notify(class .. " will no longer be pocketable once published.", "info")
                else
                    classes[#classes + 1] = class
                    if not Shared.itemDefinition(class) then
                        Shared.Admin.payload.items = Shared.Admin.payload.items or {}
                        Shared.Admin.payload.items[#Shared.Admin.payload.items + 1] = {
                            id = class,
                            name = (info and info.name) or (class:gsub("_", " "):gsub("^%l", string.upper)),
                            category = (info and info.category ~= "" and info.category) or "Gear",
                            description = "",
                            model = (info and info.worldModel ~= "" and info.worldModel)
                                or DEFAULT_MODEL,
                            width = 1, height = 1, stackable = false, max_stack = 1,
                            weapon_class = "", adapter = "", usable = "none", use_health = 0,
                            sell_price = 0, sellable = true, enabled = true, sort = 90,
                            container_cols = 0, container_rows = 0,
                        }
                        UI.Notify("Basic definition created for " .. class .. ".", "success")
                    end
                end
                Shared.markInvalid("inventory.pocketable_entities", true)
                Shared.Admin.draftId = nil
                selectClass(class)
            end, pocketable and "primary" or nil)
        toggle:Dock(TOP)
        toggle:SetTall(TOGGLE_HEIGHT)
        toggle:DockMargin(0, UI.Spacing.xs, 0, 0)
        toggle:SetEnabled(editable)

        local formScroll = UI.Scroll(formHost)
        formScroll:Dock(FILL)
        local inner = UI.FillScroll(formScroll)
        local getters = {}

        local function addText(label, key, value, multiline)
            local lab = UI.Label(inner, label, "LifeRP.Body", UI.Theme.muted)
            lab:Dock(TOP)
            lab:SetTall(LABEL_HEIGHT)
            local entry = UI.TextEntry(inner)
            local h = multiline and MULTILINE_HEIGHT or ENTRY_HEIGHT
            entry:Dock(TOP)
            entry:SetTall(h)
            entry:DockMargin(0, 0, 0, UI.Spacing.sm)
            if multiline then entry:SetMultiline(true) end
            entry:SetText(value == nil and "" or tostring(value))
            entry:SetEnabled(editable)
            getters[key] = function() return entry:GetValue() end
            return entry
        end
        local function addSlider(label, key, value, min, max)
            local slider = vgui.Create("DNumSlider", inner)
            slider:Dock(TOP)
            slider:SetTall(SLIDER_HEIGHT)
            slider:DockMargin(0, 0, 0, UI.Spacing.sm)
            slider:SetText(label)
            slider:SetMinMax(min, max)
            slider:SetDecimals(0)
            slider:SetValue(value or min)
            if slider.Label then
                slider.Label:SetTextColor(UI.Theme.text)
                slider.Label:SetFont("LifeRP.Body")
            end
            slider:SetEnabled(editable)
            getters[key] = function() return math.floor(slider:GetValue() + 0.5) end
        end
        local function addCheck(label, key, value)
            local row = vgui.Create("DPanel", inner)
            row:Dock(TOP)
            row:SetTall(CHECK_HEIGHT)
            row:DockMargin(0, 0, 0, UI.Spacing.sm)
            row.Paint = function() end
            local box = vgui.Create("DCheckBox", row)
            box:Dock(LEFT)
            box:SetWide(CHECK_SIZE)
            box:DockMargin(0, 2, UI.Spacing.sm, 2)
            box:SetChecked(value == true)
            box:SetEnabled(editable)
            local lab = UI.Label(row, label, "LifeRP.Body")
            lab:Dock(FILL)
            getters[key] = function() return box:GetChecked() end
        end
        local function addCombo(label, key, options, value)
            local lab = UI.Label(inner, label, "LifeRP.Body", UI.Theme.muted)
            lab:Dock(TOP)
            lab:SetTall(LABEL_HEIGHT)
            local box = UI.ComboBox(inner)
            box:Dock(TOP)
            box:SetTall(COMBO_HEIGHT)
            box:DockMargin(0, 0, 0, UI.Spacing.sm)
            local chosen = value
            for _, option in ipairs(options) do
                box:AddChoice(option[2], option[1])
                if option[1] == value then box:SetValue(option[2]) end
            end
            box.OnSelect = function(_, _, _, data) chosen = data end
            box:SetEnabled(editable)
            getters[key] = function() return chosen end
        end

        addText("Name", "name", def and def.name or (info and info.name) or class)
        local categoryOptions, seenCategories = {}, {}
        for _, category in ipairs({ "Food", "Medical", "Weapons", "Tools", "Gear" }) do
            seenCategories[category] = true
            categoryOptions[#categoryOptions + 1] = { category, category }
        end
        for _, item in ipairs(Shared.Admin.payload.items or {}) do
            if item.category and item.category ~= "" and not seenCategories[item.category] then
                seenCategories[item.category] = true
                categoryOptions[#categoryOptions + 1] = { item.category, item.category }
            end
        end
        if info and info.category ~= "" and not seenCategories[info.category] then
            categoryOptions[#categoryOptions + 1] = { info.category, info.category }
        end
        addCombo("Category", "category", categoryOptions,
            (def and def.category) or (info and info.category ~= "" and info.category) or "Gear")
        addText("Description", "description", def and def.description or "", true)
        local modelLab = UI.Label(inner, "Model (world + icon preview)", "LifeRP.Body", UI.Theme.muted)
        modelLab:Dock(TOP)
        modelLab:SetTall(LABEL_HEIGHT)
        local modelRow = vgui.Create("DPanel", inner)
        modelRow:Dock(TOP)
        modelRow:SetTall(MODEL_ROW_HEIGHT)
        modelRow:DockMargin(0, 0, 0, UI.Spacing.sm)
        modelRow.Paint = function() end
        local modelEntry = UI.TextEntry(modelRow)
        modelEntry:Dock(FILL)
        modelEntry:SetText(def and def.model or (info and info.worldModel) or "")
        modelEntry:SetEnabled(editable)
        getters.model = function() return modelEntry:GetValue() end
        if icon then
            modelEntry.OnValueChange = function(self)
                local model = self:GetValue()
                if model ~= "" and util.IsValidModel(model) then
                    pcall(function() icon:SetModel(model) end)
                end
            end
        end
        local function openModelBrowser()
            local frame = UI.Frame("Select model", BROWSER_WIDTH, BROWSER_HEIGHT)
            local bar = UI.Toolbar(frame)
            local browserSearch = UI.TextEntry(bar)
            browserSearch:SetWide(BROWSER_SEARCH_WIDTH)
            browserSearch:SetPlaceholderText("Search models...")
            local countLabel = UI.Label(bar, "", "LifeRP.Small", UI.Theme.muted)
            countLabel:SetWide(COUNT_WIDTH)
            local grid = UI.Scroll(frame)
            grid:Dock(FILL)
            local panel = vgui.Create("DPanel", grid)
            panel.Paint = function() end
            grid:AddItem(panel)
            local function renderModels()
                for _, child in ipairs(panel:GetChildren()) do child:Remove() end
                local wide = math.max(panel:GetWide(), grid:GetWide() - UI.Spacing.md)
                panel:SetWide(wide)
                local needle = (browserSearch:GetValue() or ""):lower()
                local cols = math.max(1, math.floor(wide / CELL_W))
                local shown = 0
                for _, path in ipairs(allModels()) do
                    if shown >= CELL_CAP then break end
                    if needle == "" or path:lower():find(needle, 1, true) then
                        shown = shown + 1
                        local cx = ((shown - 1) % cols) * CELL_W + 6
                        local cy = math.floor((shown - 1) / cols) * CELL_H + 6
                        local btn = UI.Button(panel, "", function()
                            modelEntry:SetText(path)
                            if icon then pcall(function() icon:SetModel(path) end) end
                            frame:Remove()
                        end)
                        btn:SetPos(cx, cy)
                        btn:SetSize(CELL_W - 8, CELL_H - 8)
                        btn:SetTooltip(path)
                        local cellIcon = UI.ModelIcon(btn, path, CELL_ICON)
                        if cellIcon then
                            cellIcon:SetPos(7, 4)
                        end
                        local short = path:gsub("^models/", ""):gsub("%.mdl$", "")
                        local lab = UI.Label(btn, UI.FitText(short, "LifeRP.Small", CELL_W - 16),
                            "LifeRP.Small", UI.Theme.muted)
                        lab:Dock(BOTTOM)
                        lab:SetTall(CELL_LABEL_HEIGHT)
                        lab:DockMargin(UI.Spacing.xs, 0, UI.Spacing.xs, UI.Spacing.xs)
                        lab:SetMouseInputEnabled(false)
                    end
                end
                local rows = math.max(1, math.ceil(shown / cols))
                panel:SetTall(rows * CELL_H + 12)
                countLabel:SetText(shown .. " shown")
            end
            browserSearch.OnValueChange = function() renderModels() end
            local lastNeedle = ""
            browserSearch.Think = function(self)
                local value = self:GetValue()
                if value ~= lastNeedle then
                    lastNeedle = value
                    renderModels()
                end
            end
            renderModels()
        end
        local browse = UI.Button(modelRow, "Browse...", openModelBrowser)
        browse:Dock(RIGHT)
        browse:SetWide(BROWSE_WIDTH)
        browse:DockMargin(UI.Spacing.sm, 0, 0, 0)
        browse:SetEnabled(editable)
        addSlider("Bag width (cells)", "width", def and def.width or 1, 1, 8)
        addSlider("Bag height (cells)", "height", def and def.height or 1, 1, 8)
        addSlider("Container columns while equipped (0 = none)", "container_cols", def and def.container_cols or 0, 0, 12)
        addSlider("Container rows while equipped (0 = none)", "container_rows", def and def.container_rows or 0, 0, 12)
        addCheck("Stackable", "stackable", def and def.stackable)
        addSlider("Max stack", "max_stack", def and def.max_stack or 1, 1, 100)
        addCombo("Use action", "usable", { { "none", "None" }, { "heal", "Heal" }, { "place", "Place" } }, def and def.usable or "none")
        addSlider("Use health (heal)", "use_health", def and def.use_health or 0, 0, 1000)
        addText("Weapon class (optional)", "weapon_class", def and def.weapon_class or "")
        addCombo("Adapter", "adapter", { { "", "None" }, { "swep", "SWEP" } }, def and def.adapter or "")
        addCheck("Sellable", "sellable", not def or def.sellable ~= false)
        addSlider("Sell price", "sell_price", def and def.sell_price or 0, 0, 100000)
        addCheck("Enabled", "enabled", not def or def.enabled ~= false)
        addSlider("Sort order", "sort", def and def.sort or 90, 0, 1000)

        local save = UI.Button(inner, "Save definition to draft", function()
            local value = U.Copy(def or {})
            for key, getter in pairs(getters) do
                local field = getter()
                if field == nil then
                    UI.Notify("Check the " .. key .. " field.", "error")
                    return
                end
                value[key] = field
            end
            value.id = class
            local candidate = U.Copy(Shared.Admin.payload)
            candidate.items = candidate.items or {}
            local replaced = false
            for index, item in ipairs(candidate.items) do
                if item.id == class then candidate.items[index] = value replaced = true break end
            end
            if not replaced then candidate.items[#candidate.items + 1] = value end
            local result = Schema.Validate(candidate)
            if not result.ok then
                local messages = {}
                for _, issue in ipairs(result.errors or {}) do
                    messages[#messages + 1] = tostring(issue.key) .. ": " .. tostring(issue.message)
                end
                UI.Notify("Could not save: " .. table.concat(messages, " | "), "error")
                return
            end
            Shared.Admin.payload.items = Shared.Admin.payload.items or {}
            local existing = false
            for index, item in ipairs(Shared.Admin.payload.items) do
                if item.id == class then Shared.Admin.payload.items[index] = value existing = true break end
            end
            if not existing then Shared.Admin.payload.items[#Shared.Admin.payload.items + 1] = value end
            Shared.Admin.draftId = nil
            UI.Notify("Definition saved to the draft. Use Save draft and Publish in the footer.", "success")
            selectClass(class)
        end, "primary")
        save:Dock(TOP)
        save:SetTall(SAVE_HEIGHT)
        save:SetWide(SAVE_WIDTH)
        save:SetEnabled(editable)
        renderList(search:GetValue())
    end

    local loading = UI.Label(listPanel, "Loading installed classes...", "LifeRP.Body", UI.Theme.muted)
    loading:Dock(TOP)
    loading:SetTall(NAME_HEIGHT)
    renderList("")
    Core.Request("admin.entityClasses", {}, function(result)
        if not IsValid(page) then return end
        if result.ok then
            for _, entry in ipairs(result.data.classes or {}) do entityInfo[entry.class] = entry end
        else
            UI.Notify(result.error.message or "Could not list installed entities.", "error")
        end
        renderList(search:GetValue())
        if selected then selectClass(selected) end
    end)
end

Shared.buildPocketTab = buildPocketTab

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Pocket.Start(function(ctx)
end)
