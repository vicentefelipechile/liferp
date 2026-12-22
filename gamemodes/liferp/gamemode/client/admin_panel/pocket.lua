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
local Schema = LifeRP.ConfigSchema

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Pocket = LifeRP.Core.Extend("admin_panel").To("pocket")
local Shared = Pocket.Category().Shared
local Priv = Enums.Privilege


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
                        if fileName:sub(-4) == ".mdl" then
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
    local formPanel, formScroll = nil, nil
    local filterButtons = {}

    local helpButton = UI.Button(page, "?", function() end)
    helpButton:SetTooltip("Enable a class so the pocket converts it into the item with the same id. Disabled means nothing external is touched. Placing installed entities with the spawn menu requires the protection bypass.")
    helpButton:SetPos(page:GetWide() - 40, 8)
    helpButton:SetSize(28, 26)

    local search = UI.TextEntry(page)
    search:SetPos(12, 10)
    search:SetSize(300, 30)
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
        { "all", "All", 66 }, { "defined", "Defined", 78 },
        { "pocketable", "Pocket", 66 }, { "undefined", "No def.", 78 },
    }
    local fx = 12
    for _, filter in ipairs(FILTERS) do
        local key = filter[1]
        local btn = UI.Button(page, filter[2], function()
            listFilter = key
            renderList(search:GetValue())
        end)
        btn:SetPos(fx, 48)
        btn:SetSize(filter[3], 26)
        filterButtons[key] = btn
        fx = fx + filter[3] + 4
    end

    local listScroll = UI.CreateScroll(page)
    listScroll:SetPos(12, 82)
    listScroll:SetSize(300, page:GetTall() - 94)
    local listPanel = UI.Panel(listScroll, 0, 0, 288, 100)
    listScroll:AddItem(listPanel)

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
        local y, shown = 6, 0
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
                row:SetPos(6, y)
                row:SetSize(listPanel:GetWide() - 12, 40)
                row.LifeRPActive = selected == class
                local nameLabel = UI.Label(row, displayOf(class), "LifeRP.Body")
                nameLabel:SetPos(8, 3)
                nameLabel:SetSize(row:GetWide() - 16, 20)
                nameLabel:SetMouseInputEnabled(false)
                local state = pocketable and "Pocketable" or (def and "Defined" or "No definition")
                local subLabel = UI.Label(row, class .. " · " .. state, "LifeRP.Small",
                    pocketable and UI.Theme.accent or UI.Theme.muted)
                subLabel:SetPos(8, 22)
                subLabel:SetSize(row:GetWide() - 16, 16)
                subLabel:SetMouseInputEnabled(false)
                y = y + 44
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
            none:SetPos(8, y)
            none:SetSize(listPanel:GetWide() - 16, 20)
            y = y + 24
        end
        listPanel:SetTall(y + 6)
    end

    selectClass = function(class)
        selected = class
        if IsValid(formPanel) then formPanel:Remove() end
        if IsValid(formScroll) then formScroll:Remove() end
        local info, def = entityInfo[class], Shared.itemDefinition(class)
        local x = 324
        local w = page:GetWide() - x - 12

        formPanel = UI.Panel(page, x, 10, w, 72)
        local title = UI.Label(formPanel, (info and info.name or displayOf(class)) .. "  ·  " .. class, "LifeRP.Title")
        title:SetPos(10, 6)
        title:SetSize(w - 90, 24)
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
                                or "models/props_junk/cardboard_box004a.mdl",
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
        toggle:SetPos(10, 38)
        toggle:SetSize(w - 90, 28)
        toggle:SetEnabled(editable)
        local icon = UI.ModelIcon(formPanel,
            (def and def.model) or (info and info.worldModel) or "", w - 68, 4, 60)

        formScroll = UI.CreateScroll(page)
        formScroll:SetPos(x, 90)
        formScroll:SetSize(w, page:GetTall() - 102)
        local inner = UI.Panel(formScroll, 0, 0, w - 12, 100)
        formScroll:AddItem(inner)
        local iw = w - 28
        local y = 10
        local getters = {}

        local function addText(label, key, value, multiline)
            local lab = UI.Label(inner, label, "LifeRP.Body", UI.Theme.muted)
            lab:SetPos(8, y)
            lab:SetSize(iw, 18)
            local entry = UI.TextEntry(inner)
            local h = multiline and 56 or 28
            entry:SetPos(8, y + 20)
            entry:SetSize(iw, h)
            if multiline then entry:SetMultiline(true) end
            entry:SetText(value == nil and "" or tostring(value))
            entry:SetEnabled(editable)
            getters[key] = function() return entry:GetValue() end
            y = y + 20 + h + 10
            return entry
        end
        local function addSlider(label, key, value, min, max)
            local slider = vgui.Create("DNumSlider", inner)
            slider:SetPos(8, y)
            slider:SetSize(iw, 26)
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
            y = y + 34
        end
        local function addCheck(label, key, value)
            local box = vgui.Create("DCheckBox", inner)
            box:SetPos(8, y + 2)
            box:SetSize(18, 18)
            box:SetChecked(value == true)
            box:SetEnabled(editable)
            local lab = UI.Label(inner, label, "LifeRP.Body")
            lab:SetPos(32, y)
            lab:SetSize(iw - 32, 22)
            getters[key] = function() return box:GetChecked() end
            y = y + 30
        end
        local function addCombo(label, key, options, value)
            local lab = UI.Label(inner, label, "LifeRP.Body", UI.Theme.muted)
            lab:SetPos(8, y)
            lab:SetSize(iw, 18)
            local box = UI.ComboBox(inner)
            box:SetPos(8, y + 20)
            box:SetSize(iw, 28)
            local chosen = value
            for _, option in ipairs(options) do
                box:AddChoice(option[2], option[1])
                if option[1] == value then box:SetValue(option[2]) end
            end
            box.OnSelect = function(_, _, _, data) chosen = data end
            box:SetEnabled(editable)
            getters[key] = function() return chosen end
            y = y + 56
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
        local modelEntry = addText("Model (world + icon preview)", "model",
            def and def.model or (info and info.worldModel) or "")
        if icon then
            modelEntry.OnValueChange = function(self)
                local model = self:GetValue()
                if model ~= "" and util.IsValidModel(model) then
                    pcall(function() icon:SetModel(model) end)
                end
            end
        end
        local function openModelBrowser()
            local frame = UI.CreateFrame("Select model", 800, 600)
            local countLabel = UI.Label(frame, "", "LifeRP.Small", UI.Theme.muted)
            countLabel:SetPos(frame:GetWide() - 190, 52)
            countLabel:SetSize(178, 18)
            local browserSearch = UI.TextEntry(frame)
            browserSearch:SetPos(12, 44)
            browserSearch:SetSize(frame:GetWide() - 214, 30)
            browserSearch:SetPlaceholderText("Search models...")
            local grid = UI.CreateScroll(frame)
            grid:SetPos(12, 84)
            grid:SetSize(frame:GetWide() - 24, frame:GetTall() - 96)
            local panel = UI.Panel(grid, 0, 0, grid:GetWide() - 12, 100)
            grid:AddItem(panel)
            local function renderModels()
                for _, child in ipairs(panel:GetChildren()) do child:Remove() end
                local needle = (browserSearch:GetValue() or ""):lower()
                local cellW, cellH, cap = 118, 132, 180
                local cols = math.max(1, math.floor(panel:GetWide() / cellW))
                local shown = 0
                for _, path in ipairs(allModels()) do
                    if shown >= cap then break end
                    if needle == "" or path:lower():find(needle, 1, true) then
                        shown = shown + 1
                        local cx = ((shown - 1) % cols) * cellW + 6
                        local cy = math.floor((shown - 1) / cols) * cellH + 6
                        local btn = UI.Button(panel, "", function()
                            modelEntry:SetText(path)
                            if icon then pcall(function() icon:SetModel(path) end) end
                            frame:Remove()
                        end)
                        btn:SetPos(cx, cy)
                        btn:SetSize(cellW - 8, cellH - 8)
                        btn:SetTooltip(path)
                        UI.ModelIcon(btn, path, 7, 4, 96)
                        local short = path:gsub("^models/", ""):gsub("%.mdl$", "")
                        local lab = UI.Label(btn, UI.FitText(short, "LifeRP.Small", cellW - 16),
                            "LifeRP.Small", UI.Theme.muted)
                        lab:SetPos(6, 102)
                        lab:SetSize(cellW - 16, 20)
                        lab:SetMouseInputEnabled(false)
                    end
                end
                local rows = math.max(1, math.ceil(shown / cols))
                panel:SetTall(rows * cellH + 12)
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
        modelEntry:SetSize(iw - 118, 28)
        local browse = UI.Button(inner, "Browse...", openModelBrowser)
        browse:SetPos(8 + iw - 110, modelEntry:GetY())
        browse:SetSize(110, 28)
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
        save:SetPos(8, y)
        save:SetSize(260, 34)
        save:SetEnabled(editable)
        y = y + 44
        inner:SetTall(y + 8)
        renderList(search:GetValue())
    end

    local loading = UI.Label(listPanel, "Loading installed classes...", "LifeRP.Body", UI.Theme.muted)
    loading:SetPos(8, 8)
    loading:SetSize(listPanel:GetWide() - 16, 20)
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
