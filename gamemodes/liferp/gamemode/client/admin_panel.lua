-- =========================================================================================================
-- LifeRP / client/admin_panel.lua
-- CAMI-gated configuration, revisions, modules, audit and maintenance panel.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.UI = LifeRP.UI or {}

local Core = LifeRP.Core
local UI = LifeRP.UI
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Schema = LifeRP.ConfigSchema

local Priv = Enums.Privilege

local Admin = {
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
local buildPanel
if Admin.mode ~= "advanced" then Admin.mode = "simple" end

local function can(privilege)
    return Admin.caps[privilege] == true
end

local function markInvalid(key, valid, reason)
    Admin.draftId = nil
    if valid then
        Admin.invalid[key] = nil
    else
        Admin.invalid[key] = reason or "Invalid value."
    end
end

local function createContent(scroll, width, height)
    width = scroll.ContentWidth or width
    local content = vgui.Create("DPanel", scroll)
    content:SetSize(width, height)
    content.Paint = function() end
    scroll:AddItem(content)
    content:SetSize(width, height)
    return content
end

local function addCategory(content, text, y)
    local panel = UI.Panel(content, 4, y, content:GetWide() - 8, 30)
    local label = UI.Label(panel, text, "LifeRP.Subtitle", UI.Theme.text)
    label:SetPos(8, 4)
    label:SetSize(panel:GetWide() - 16, 22)
    return y + 38
end

local function addField(content, definition, y)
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
    local height = multiline and 130 or 34
    local row = UI.Panel(content, 4, y, content:GetWide() - 8, height)
    local label = UI.Label(row, definition.label)
    label:SetTooltip(definition.description)
    label:SetPos(8, 7)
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
        if not matched then control:AddChoice("Personalizado", 0); control:SetValue("Personalizado") end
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
        control:SetSize(row:GetWide() - 16, height - 38)
    else
        control:SetPos(row:GetWide() - inputWidth - 8, 4)
        control:SetSize(inputWidth, 26)
    end
    control:SetTooltip(definition.description)
    control:SetEnabled(can(Priv.CONFIG_EDIT))
    return y + height + 2
end

local function pocketClasses()
    Admin.payload.inventory = Admin.payload.inventory or {}
    local list = Admin.payload.inventory.pocketable_entities
    if type(list) ~= "table" then
        list = {}
        Admin.payload.inventory.pocketable_entities = list
    end
    return list
end

local function itemDefinition(id)
    for _, item in ipairs(Admin.payload.items or {}) do
        if item.id == id then return item end
    end
    return nil
end

-- Dedicated simple panel: searchable installed entity classes by display
-- name, state filters (all / defined / pocketable / undefined), pocket
-- conversion toggle and the full item definition form (dropdowns and
-- sliders, model preview) saved into the config draft.
local function buildPocketTab(sheet)
    local page = vgui.Create("DPanel", sheet)
    sheet:AddSheet("Pocket & Entities", page, "icon16/magnifier.png")
    page.Paint = function() end
    local editable = can(Priv.CONFIG_EDIT)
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
    helpButton:SetTooltip("Activa una clase para que el bolsillo la convierta en el ítem con el mismo id. Sin activar, nada externo se toca. Colocar entidades instaladas con el spawn menu requiere el bypass de protección.")
    helpButton:SetPos(page:GetWide() - 40, 8)
    helpButton:SetSize(28, 26)

    local search = UI.TextEntry(page)
    search:SetPos(12, 10)
    search:SetSize(300, 30)
    search:SetPlaceholderText("Buscar nombre o clase...")
    local lastFilter = ""
    search.Think = function(self)
        local value = self:GetValue()
        if value ~= lastFilter then
            lastFilter = value
            renderList(value)
        end
    end
    search.OnValueChange = function(self) renderList(self:GetValue()) end

    local FILTERS = {
        { "all", "Todas", 66 }, { "defined", "Definidas", 78 },
        { "pocketable", "Pocket", 66 }, { "undefined", "Sin def.", 78 },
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
        for _, current in ipairs(pocketClasses()) do
            if current == class then return true end
        end
        return false
    end

    local function displayOf(class)
        local def = itemDefinition(class)
        if def and def.name and def.name ~= "" then return def.name end
        local info = entityInfo[class]
        return (info and info.name ~= "" and info.name) or class
    end

    local function renderList(filter)
        for _, child in ipairs(listPanel:GetChildren()) do child:Remove() end
        local ids, seen = {}, {}
        for class in pairs(entityInfo) do
            if not seen[class] then seen[class] = true ids[#ids + 1] = class end
        end
        for _, def in ipairs(Admin.payload.items or {}) do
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
            local def = itemDefinition(class)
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
                local state = pocketable and "Pocketable" or (def and "Definida" or "Sin definición")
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
            local none = UI.Label(listPanel, "Sin coincidencias.", "LifeRP.Body", UI.Theme.muted)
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
        local info, def = entityInfo[class], itemDefinition(class)
        local x = 324
        local w = page:GetWide() - x - 12

        formPanel = UI.Panel(page, x, 10, w, 72)
        local title = UI.Label(formPanel, (info and info.name or displayOf(class)) .. "  ·  " .. class, "LifeRP.Title")
        title:SetPos(10, 6)
        title:SetSize(w - 90, 24)
        local pocketable = isPocketable(class)
        local toggle = UI.Button(formPanel,
            pocketable and "Pocketable: SÍ (clic para quitar)" or "Pocketable: NO (clic para permitir)",
            function()
                local classes = pocketClasses()
                if isPocketable(class) then
                    for index, current in ipairs(classes) do
                        if current == class then table.remove(classes, index) break end
                    end
                    UI.Notify(class .. " ya no será pocketable al publicar.", "info")
                else
                    classes[#classes + 1] = class
                    if not itemDefinition(class) then
                        Admin.payload.items = Admin.payload.items or {}
                        Admin.payload.items[#Admin.payload.items + 1] = {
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
                        UI.Notify("Definición básica creada para " .. class .. ".", "success")
                    end
                end
                markInvalid("inventory.pocketable_entities", true)
                Admin.draftId = nil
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
        for _, item in ipairs(Admin.payload.items or {}) do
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
        addCombo("Use action", "usable", { { "none", "None" }, { "heal", "Heal" } }, def and def.usable or "none")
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
                    UI.Notify("Revisa los campos de " .. key .. ".", "error")
                    return
                end
                value[key] = field
            end
            value.id = class
            local candidate = U.Copy(Admin.payload)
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
                UI.Notify("No se pudo guardar: " .. table.concat(messages, " | "), "error")
                return
            end
            Admin.payload.items = Admin.payload.items or {}
            local existing = false
            for index, item in ipairs(Admin.payload.items) do
                if item.id == class then Admin.payload.items[index] = value existing = true break end
            end
            if not existing then Admin.payload.items[#Admin.payload.items + 1] = value end
            Admin.draftId = nil
            UI.Notify("Definición guardada en el borrador. Usa Save draft y Publish en el pie.", "success")
            selectClass(class)
        end, "primary")
        save:SetPos(8, y)
        save:SetSize(260, 34)
        save:SetEnabled(editable)
        y = y + 44
        inner:SetTall(y + 8)
        renderList(search:GetValue())
    end

    local loading = UI.Label(listPanel, "Cargando clases instaladas...", "LifeRP.Body", UI.Theme.muted)
    loading:SetPos(8, 8)
    loading:SetSize(listPanel:GetWide() - 16, 20)
    renderList("")
    Core.Request("admin.entityClasses", {}, function(result)
        if not IsValid(page) then return end
        if result.ok then
            for _, entry in ipairs(result.data.classes or {}) do entityInfo[entry.class] = entry end
        else
            UI.Notify(result.error.message or "No se pudieron listar las entidades instaladas.", "error")
        end
        renderList(search:GetValue())
        if selected then selectClass(selected) end
    end)
end

local function buildSettings(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Settings", scroll, "icon16/cog.png")

    local content = createContent(scroll, 900, 1000)
    local categories, order = {}, {}
    for _, definition in ipairs(Schema.entries) do
        if definition.type ~= "jobs" and definition.type ~= "items" and definition.type ~= "offers"
            and definition.type ~= "doors" and definition.type ~= "positions"
            and definition.key ~= "inventory.pocketable_entities" then
            if not categories[definition.category] then
                categories[definition.category] = {}
                order[#order + 1] = definition.category
            end
            local fields = categories[definition.category]
            fields[#fields + 1] = definition
        end
    end
    for _, category in ipairs(order) do
        local body = UI.Panel(content, 0, 0, content:GetWide(), 100)
        local y = 4
        for _, definition in ipairs(categories[category]) do y = addField(body, definition, y) end
        body:SetTall(y + 2)
        UI.Collapsible(content, category, "settings." .. category, content:GetWide(), body, category == "General")
    end
    content.PerformLayout = function(self) self:SizeToChildren(false, true) end
end

local function buildCatalog(sheet)
    UI.BuildAdminCatalog(sheet, Admin.payload, can(Priv.CONFIG_EDIT), function()
        Admin.draftId = nil
    end)
end

local function saveDraft()
    if not Admin.payload then
        UI.Notify("There is no configuration loaded.", "error")
        return
    end
    if next(Admin.invalid) then
        local first = next(Admin.invalid)
        UI.Notify("Cannot save: " .. tostring(Admin.invalid[first]), "error")
        return
    end
    Core.Request("config.saveDraft", {
        payload = Admin.payload,
        baseRevision = Admin.revision,
    }, function(result)
        if not result.ok then
            local message = result.error.message or "Could not save the draft."
            local fields = result.error.fields
            if type(fields) == "table" and fields[1] then
                message = message .. " " .. tostring(fields[1].message or "")
            end
            UI.Notify(message, "error")
            return
        end
        Admin.draftId = result.data.draftId
        Admin.revision = result.data.revision or Admin.revision
        UI.Notify(string.format("Draft saved with %d change(s).", #(result.data.changes or {})), "success")
    end)
end

local function publishDraft()
    if not Admin.draftId then
        UI.Notify("Save a draft before publishing.", "warning")
        return
    end
    UI.ConfirmRequest(Admin.frame, "Publish this saved draft to the running server?", "config.publish", {
        draftId = Admin.draftId,
        expectedRevision = Admin.revision,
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
    UI.ConfirmRequest(Admin.frame, "Discard your saved draft and unsaved edits?", "config.discardDraft", {}, function(result)
        if not result.ok then
            UI.Notify(result.error.message or "Could not discard the draft.", "error")
            return
        end
        Admin.draftId = nil
        UI.Notify("Draft discarded.", "success")
        UI.OpenAdminPanel(true)
    end)
end

local function exportConfig()
    if not Admin.payload then
        UI.Notify("There is no configuration to export.", "error")
        return
    end
    file.CreateDir("liferp")
    local path = string.format("liferp/config_export_%d.json", Admin.revision)
    local ok = file.Write(path, util.TableToJSON(Admin.payload, true))
    if ok then
        UI.Notify("Exported to data/" .. path, "success")
    else
        UI.Notify("Could not write the export file.", "error")
    end
end

local function openImport()
    if IsValid(Admin.importFrame) then Admin.importFrame:Remove() end
    local frame = UI.CreateFrame("Import saved configuration", 620, 240)
    Admin.importFrame = frame

    local label = UI.Label(frame, "Choose a saved export. Import creates a draft; it does not activate it.",
        "DermaDefault", UI.Theme.muted)
    label:SetPos(18, 42)
    label:SetSize(584, 36)

    local files = file.Find("liferp/*.json", "DATA") or {}
    local selected
    local picker = UI.ComboBox(frame)
    picker:SetPos(18, 84)
    picker:SetSize(frame:GetWide() - 36, 32)
    for index, name in ipairs(files) do
        picker:AddChoice(name, index)
    end
    picker:SetValue(#files > 0 and "Select an export" or "No saved exports")
    picker.OnSelect = function(_, _, _, index) selected = files[index] end

    local load = UI.Button(frame, "Validate and save draft", function()
        if not selected then UI.Notify("Select a saved export first.", "warning"); return end
        local parsed = util.JSONToTable(file.Read("liferp/" .. selected, "DATA") or "")
        if type(parsed) ~= "table" then
            UI.Notify("That saved export could not be read.", "error")
            return
        end
        UI.ConfirmRequest(frame, "Replace your saved draft with this imported configuration?", "config.importDraft", {
            payload = parsed,
            baseRevision = Admin.revision,
        }, function(result)
            if not result.ok then
                local message = result.error.message or "The imported configuration was rejected."
                local fields = result.error.fields
                if type(fields) == "table" and fields[1] then message = message .. " " .. tostring(fields[1].message or "") end
                UI.Notify(message, "error")
                return
            end
            UI.Notify("Imported configuration saved as a draft.", "success")
            if IsValid(Admin.importFrame) then Admin.importFrame:Remove() end
            Admin.importFrame = nil
            UI.OpenAdminPanel(true)
        end)
    end)
    load:SetPos(18, 164)
    load:SetSize(220, 32)
end

local function buildHistory(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("History", scroll, "icon16/time.png")
    local content = createContent(scroll, 900, 100)
    local y = 8

    if not Admin.history or #Admin.history == 0 then
        local label = UI.Label(content, "No revisions yet.", "DermaDefault", UI.Theme.muted)
        label:SetPos(12, y)
        label:SetSize(content:GetWide() - 24, 24)
        content:SetTall(50)
        return
    end

    for _, revision in ipairs(Admin.history) do
        local row = UI.Panel(content, 4, y, content:GetWide() - 8, 76,
            revision.status == "active" and UI.Theme.accent or UI.Theme.border)
        local label = UI.Label(row, string.format("#%d | %s | %s | %s", revision.revision, revision.status,
            revision.author, U.DateStamp(revision.timestamp)), "DermaDefault", UI.Theme.text)
        label:SetPos(10, 7)
        label:SetSize(content:GetWide() - 148, 42)
        local note = UI.Label(row, U.Truncate(revision.note or "", 90), "DermaDefault", UI.Theme.muted)
        note:SetPos(10, 50)
        note:SetSize(content:GetWide() - 148, 22)

        if can(Priv.CONFIG_PUBLISH) and revision.status ~= "active" then
            local revert = UI.Button(row, "Revert", function()
                UI.ConfirmRequest(content, "Activate revision #" .. tostring(revision.revision) .. " as a new revision?",
                    "config.revert", {
                        revision = revision.revision,
                        expectedRevision = Admin.revision,
                    }, function(result)
                        if not result.ok then
                            UI.Notify(result.error.message or "Could not revert.", "error")
                            return
                        end
                        UI.Notify("Reverted in a new revision.", "success")
                        UI.OpenAdminPanel(true)
                    end)
            end)
            revert:SetPos(content:GetWide() - 120, 22)
            revert:SetSize(100, 28)
        end
        y = y + 88
    end
    content:SetTall(y + 20)
end

local function buildModules(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Modules", scroll, "icon16/plugin.png")
    local content = createContent(scroll, 900, 100)
    local health = Admin.health
    if health then
        for _, module in ipairs(health.modules or {}) do
            local row = UI.Panel(content, 0, 0, content:GetWide(), 40)
            local label = UI.Label(row, "Version " .. tostring(module.version), "DermaDefault", UI.Theme.muted)
            label:SetPos(8, 10)
            label:SetSize(content:GetWide() - 130, 22)
            label:SetTooltip("Reload count: " .. tostring(module.generation))
            if can(Priv.MODULE_RELOAD) and module.reloadable and not module.protected then
                local reload = UI.Button(row, "Reload", function()
                    UI.ConfirmRequest(content, "Reload module " .. module.id .. " on the running server?",
                        "admin.reload", { moduleId = module.id }, function(result)
                        if not result.ok then
                            UI.Notify(result.error.message or "Reload failed.", "error")
                            return
                        end
                        UI.Notify("Module reloaded.", "success")
                        UI.OpenAdminPanel(true)
                    end)
                end)
                reload:SetPos(content:GetWide() - 108, 6)
                reload:SetSize(90, 28)
            end
            UI.Collapsible(content, module.id .. (module.status == "running" and " - Running" or " - Unavailable"),
                "modules." .. module.id, content:GetWide(), row, false)
        end

        if health.diagnostics and #health.diagnostics > 0 then
            local body = UI.Panel(content, 0, 0, content:GetWide(), #health.diagnostics * 42)
            for index, entry in ipairs(health.diagnostics) do
                local label = UI.Label(body, string.format("%s: %s (%d)", entry.module, entry.message, entry.count),
                    "DermaDefault", UI.Theme.warning)
                label:SetPos(8, (index - 1) * 42 + 4)
                label:SetSize(content:GetWide() - 16, 34)
            end
            UI.Collapsible(content, "Problems", "modules.problems", content:GetWide(), body, true)
        end
    else
        local label = UI.Label(content, "Health data unavailable.", "DermaDefault", UI.Theme.muted)
        label:SetPos(12, 8)
        label:SetSize(content:GetWide() - 24, 24)
    end
    content.PerformLayout = function(self) self:SizeToChildren(false, true) end
end

local function buildAudit(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Audit", scroll, "icon16/book.png")
    local content = createContent(scroll, 900, 100)
    if not Admin.audit or #Admin.audit == 0 then
        local label = UI.Label(content, "No audit entries.", "DermaDefault", UI.Theme.muted)
        label:SetPos(12, 8)
        label:SetSize(content:GetWide() - 24, 24)
        content:SetTall(50)
        return
    end
    for index, entry in ipairs(Admin.audit) do
        local row = UI.Panel(content, 0, 0, content:GetWide(), 112)
        local label = UI.Label(row, U.DateStamp(entry.timestamp) .. " | " .. tostring(entry.actor), "LifeRP.Small", UI.Theme.muted)
        label:SetPos(8, 4)
        label:SetSize(row:GetWide() - 16, 22)
        label:SetTooltip(U.DateStamp(entry.timestamp) .. " | " .. tostring(entry.actor))
        local details = UI.ReadOnlyText(row, UI.AdminDetailText(entry.details))
        details:SetPos(8, 30)
        details:SetSize(row:GetWide() - 16, 74)
        UI.Collapsible(content, UI.AdminAuditTitle(entry), "audit." .. tostring(entry.id or index),
            content:GetWide(), row, false)
    end
    content.PerformLayout = function(self) self:SizeToChildren(false, true) end
end

local function buildMaintenance(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Maintenance", scroll, "icon16/wrench.png")
    local content = createContent(scroll, 900, 800)
    local y = 12

    y = addCategory(content, "Inventory", y)
    local itemEntry = UI.TextEntry(content)
    itemEntry:SetPos(12, y)
    itemEntry:SetSize(360, 26)
    itemEntry:SetPlaceholderText("Item instance id")
    y = y + 34

    local inspectResult = UI.TextEntry(content)
    inspectResult:SetMultiline(true)
    inspectResult:SetEditable(false)
    inspectResult:SetPlaceholderText("Inspect an item to view its stored state.")
    inspectResult:SetPos(12, y)
    inspectResult:SetSize(content:GetWide() - 24, 140)
    y = y + 148

    if can(Priv.INVENTORY_INSPECT) then
        local inspect = UI.Button(content, "Inspect item", function()
            Core.Request("admin.inspectItem", { itemId = itemEntry:GetValue() }, function(result)
                if not IsValid(inspectResult) then return end
                if not result.ok then
                    inspectResult:SetText(result.error.message or "Could not inspect the item.")
                    inspectResult:SetTextColor(UI.Theme.danger)
                    return
                end
                inspectResult:SetText(UI.AdminItemText(result.data))
                inspectResult:SetTextColor(UI.Theme.text)
            end)
        end)
        inspect:SetPos(12, y)
        inspect:SetSize(120, 34)
    end

    if can(Priv.INVENTORY_REPAIR) then
        local returnButton = UI.Button(content, "Return item to bag", function()
            UI.ConfirmRequest(content, "Return item " .. itemEntry:GetValue() .. " to its owner's bag?",
                "admin.returnItem", { itemId = itemEntry:GetValue() }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not return the item.", "error")
                    return
                end
                UI.Notify("Item returned to the owner's bag.", "success")
            end)
        end)
        returnButton:SetPos(144, y)
        returnButton:SetSize(180, 34)

        local reconcile = UI.Button(content, "Reconcile pending operations", function()
            UI.ConfirmRequest(content, "Retry all pending inventory operations?", "admin.reconcile", {}, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Reconciliation failed.", "error")
                    return
                end
                UI.Notify("Reconciliation completed.", "success")
            end)
        end)
        reconcile:SetPos(12, y + 44)
        reconcile:SetSize(270, 34)
    end
    y = y + 94

    if can(Priv.ECONOMY_ADJUST) then
        y = addCategory(content, "Economy adjustment", y + 10)
        local characterEntry = UI.TextEntry(content)
        characterEntry:SetPos(12, y)
        characterEntry:SetSize(300, 26)
        characterEntry:SetPlaceholderText("Character id")
        local deltaEntry = UI.TextEntry(content)
        deltaEntry:SetPos(324, y)
        deltaEntry:SetSize(100, 26)
        deltaEntry:SetPlaceholderText("Delta")
        local reasonEntry = UI.TextEntry(content)
        reasonEntry:SetPos(12, y + 40)
        reasonEntry:SetSize(300, 32)
        reasonEntry:SetPlaceholderText("Reason")
        local apply = UI.Button(content, "Apply", function()
            UI.ConfirmRequest(content, string.format("Adjust character %s by %s?\nReason: %s",
                characterEntry:GetValue(), deltaEntry:GetValue(), reasonEntry:GetValue()), "admin.economyAdjust", {
                characterId = characterEntry:GetValue(),
                delta = tonumber(deltaEntry:GetValue()),
                reason = reasonEntry:GetValue(),
                requestId = UI.RequestId(),
            }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not adjust the balance.", "error")
                    return
                end
                UI.Notify("Balance adjusted.", "success")
            end)
        end)
        apply:SetPos(324, y + 40)
        apply:SetSize(100, 32)
        y = y + 92
    end

    if can(Priv.POLICE_MANAGE) then
        y = addCategory(content, "Police release", y + 10)
        local characterEntry = UI.TextEntry(content)
        characterEntry:SetPos(12, y)
        characterEntry:SetSize(300, 26)
        characterEntry:SetPlaceholderText("Character id")
        local reasonEntry = UI.TextEntry(content)
        reasonEntry:SetPos(12, y + 40)
        reasonEntry:SetSize(300, 32)
        reasonEntry:SetPlaceholderText("Reason")
        local release = UI.Button(content, "Release", function()
            UI.ConfirmRequest(content, "Release character " .. characterEntry:GetValue() .. " from arrest?",
                "admin.policeRelease", {
                characterId = characterEntry:GetValue(),
                reason = reasonEntry:GetValue(),
                requestId = UI.RequestId(),
            }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not release the character.", "error")
                    return
                end
                UI.Notify("Character released.", "success")
            end)
        end)
        release:SetPos(324, y + 40)
        release:SetSize(120, 32)
        y = y + 92
    end

    if can(Priv.PROPERTIES_MANAGE) then
        y = addCategory(content, "Property release", y + 10)
        local propertyEntry = UI.TextEntry(content)
        propertyEntry:SetPos(12, y)
        propertyEntry:SetSize(300, 26)
        propertyEntry:SetPlaceholderText("Property id")
        local release = UI.Button(content, "Release property", function()
            UI.ConfirmRequest(content, "Release property " .. propertyEntry:GetValue() .. "? Its ownership and access will be removed.",
                "admin.releaseProperty", { propertyId = tonumber(propertyEntry:GetValue()) }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not release the property.", "error")
                    return
                end
                UI.Notify("Property released.", "success")
            end)
        end)
        release:SetPos(324, y)
        release:SetSize(150, 26)
        y = y + 40
    end

    content:SetTall(y + 20)
end

buildPanel = function()
    if IsValid(Admin.frame) then Admin.frame:Remove() end

    local frame = UI.CreateFrame("LifeRP Administration", 1000, 700)
    Admin.frame = frame
    frame.OnRemove = function(self)
        if Admin.frame == self then Admin.frame = nil end
    end

    local headerPanel = UI.Panel(frame, 12, 40, frame:GetWide() - 24, 36)

    local cami = UI.Label(headerPanel, string.format("Revision %d  /  %s  /  Permissions checked on every action",
        Admin.revision, Admin.draftId and "Saved draft loaded" or "Published configuration"), "LifeRP.Small", UI.Theme.muted)
    cami:SetPos(8, 8)
    cami:SetSize(headerPanel:GetWide() - 210, 20)
    cami.Think = function(self)
        local errors = U.Count(Admin.invalid)
        self:SetText(string.format("Revision %d | %s%s", Admin.revision,
            Admin.draftId and "Draft saved" or "Draft not saved", errors > 0 and (" | " .. errors .. " invalid fields") or ""))
    end
    local mode = UI.ComboBox(headerPanel)
    mode:SetPos(headerPanel:GetWide() - 188, 4)
    mode:SetSize(180, 28)
    mode:AddChoice("Simple", "simple")
    mode:AddChoice("Advanced", "advanced")
    mode:SetValue(Admin.mode == "simple" and "Simple" or "Advanced")
    mode.OnSelect = function(_, _, _, selected)
        if selected ~= "simple" and selected ~= "advanced" then return end
        Admin.mode = selected
        cookie.Set("liferp.admin.editor", selected)
        buildPanel()
    end

    local sheet = UI.CreateTabs(frame, frame:GetWide() - 24, frame:GetTall() - 140)
    sheet:SetPos(12, 84)
    sheet.OnTabChanged = function(tab)
        for _, item in ipairs(sheet.Items) do
            if item.Tab == tab then Admin.tab = item.Name end
        end
    end
    local previousTab = Admin.tab

    if can(Priv.CONFIG_VIEW) and Admin.payload then
        buildSettings(sheet)
        if Admin.mode == "advanced" then buildCatalog(sheet) end
        buildPocketTab(sheet)
        buildHistory(sheet)
    end
    if can(Priv.PANEL_VIEW) then buildModules(sheet) end
    if can(Priv.INVENTORY_INSPECT) or can(Priv.INVENTORY_REPAIR) or can(Priv.ECONOMY_ADJUST)
        or can(Priv.POLICE_MANAGE) or can(Priv.PROPERTIES_MANAGE) then
        buildMaintenance(sheet)
    end
    if can(Priv.AUDIT_VIEW) then buildAudit(sheet) end
    for _, item in ipairs(sheet.Items) do
        if item.Name == previousTab then sheet:SetActiveTab(item.Tab) end
    end

    local footerIndex = 0
    local footerCount = 2 + (can(Priv.CONFIG_EDIT) and 2 or 0) + (can(Priv.CONFIG_PUBLISH) and 1 or 0)
        + (can(Priv.CONFIG_VIEW) and 1 or 0) + (can(Priv.CONFIG_IMPORT) and 1 or 0)
    local function footerButton(text, x, callback, enabled)
        local button = UI.Button(frame, text, callback,
            text == "Publish" and "primary" or (text == "Discard" and "danger" or nil))
        local width = math.floor((frame:GetWide() - 24) / footerCount)
        button:SetPos(12 + footerIndex * width, frame:GetTall() - 44)
        button:SetSize(width - 8, 32)
        footerIndex = footerIndex + 1
        if text == "Publish" then
            button.Think = function(self) self:SetEnabled(Admin.draftId ~= nil and next(Admin.invalid) == nil) end
        end
        if enabled == false then button:SetEnabled(false) end
        return button
    end

    if can(Priv.CONFIG_EDIT) then
        footerButton("Save draft", 18, saveDraft)
    end
    if can(Priv.CONFIG_PUBLISH) then
        footerButton("Publish", 146, publishDraft)
    end
    if can(Priv.CONFIG_EDIT) then
        footerButton("Discard", 274, discardDraft)
    end
    if can(Priv.CONFIG_VIEW) then
        footerButton("Export", 402, exportConfig)
    end
    if can(Priv.CONFIG_IMPORT) then
        footerButton("Import", 530, openImport)
    end
    footerButton("Reload", 658, function() UI.OpenAdminPanel(true) end)
    footerButton("Close", 850, function() frame:Remove() end)
end

local function loadPanelData()
    Admin.invalid = {}
    local steps = {}

    if can(Priv.CONFIG_VIEW) then
        table.insert(steps, function(nextStep)
            Core.Request("config.panel", {}, function(result)
                if result.ok then
                    Admin.revision = tonumber(result.data.revision) or 0
                    Admin.payload = U.Copy(result.data.payload)
                    Admin.draftId = nil
                    local draft = result.data.draft
                    if draft and type(draft.payload) == "table" then
                        if tonumber(draft.baseRevision) == Admin.revision then
                            Admin.payload = U.Copy(draft.payload)
                            Admin.draftId = draft.id
                            UI.Notify("Loaded the saved configuration draft.", "info")
                        else
                            UI.Notify("A stale draft exists; load a fresh draft before publishing.", "warning")
                        end
                    end
                else
                    UI.Notify(result.error.message or "Could not load configuration.", "error")
                end
                nextStep()
            end)
        end)

        table.insert(steps, function(nextStep)
            Core.Request("config.history", {}, function(result)
                if result.ok then Admin.history = result.data end
                nextStep()
            end)
        end)
    end

    if can(Priv.AUDIT_VIEW) then
        table.insert(steps, function(nextStep)
            Core.Request("admin.audit", { limit = 50 }, function(result)
                if result.ok then Admin.audit = result.data end
                nextStep()
            end)
        end)
    end

    table.insert(steps, function(nextStep)
        Core.Request("admin.health", {}, function(result)
            if result.ok then Admin.health = result.data end
            nextStep()
        end)
    end)

    local function nextStep()
        local step = table.remove(steps, 1)
        if step then
            step(nextStep)
        else
            buildPanel()
        end
    end
    nextStep()
end

function UI.OpenAdminPanel(force)
    if IsValid(Admin.frame) and not force then
        Admin.frame:MakePopup()
        Admin.frame:Center()
        return
    end

    Core.Request("admin.open", {}, function(result)
        if not result.ok then
            UI.Notify(result.error.message or "You are not allowed to open the administration panel.", "error")
            return
        end
        Admin.caps = result.data.privileges or {}
        Admin.cami = result.data.cami == true
        loadPanelData()
    end)
end
