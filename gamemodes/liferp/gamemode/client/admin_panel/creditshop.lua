-- =========================================================================================================
-- LifeRP / client/admin_panel/creditshop.lua
-- Credits admin tab: catalog editor, online credit management and blocked bodygroups.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Schema = LifeRP.ConfigSchema
local Priv = Enums.Privilege

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local CreditShop = LifeRP.Core.Extend("admin_panel").To("creditshop")
local Shared = CreditShop.Category().Shared

local KINDS = {
    { "playermodel", "Playermodel" },
    { "accessory", "Accessory" },
    { "title", "Title" },
    { "trail", "Trail" },
    { "death_sound", "Death sound" },
    { "kill_card", "Kill card" },
    { "finisher", "Finisher" },
    { "weapon_skin", "Weapon skin" },
    { "special_weapon", "Single-use SWEP" },
    { "permanent_weapon", "Perma SWEP" },
    { "job", "Special job" },
    { "bundle", "Bundle" },
    { "case", "Case" },
}

local SLOTS = {
    { "hat", "Hat" }, { "face", "Facemask" }, { "neck", "Neck" }, { "back", "Back" }, { "pet", "Pet" },
}

local GESTURES = {
    { "ACT_GMOD_GESTURE_AGREE", "Agree" },
    { "ACT_GMOD_GESTURE_DISAGREE", "Disagree" },
    { "ACT_GMOD_GESTURE_BECON", "Beckon" },
    { "ACT_GMOD_TAUNT_CHEER", "Taunt" },
    { "ACT_GMOD_GESTURE_WAVE", "Wave" },
}

local SIDEBAR_WIDTH = 320
local HEADER_TEXT_WIDTH = 560
local FILTER_HEIGHT = 26
local LIST_ROW_HEIGHT = 50
local HEADER_CARD_HEIGHT = 58
local ACTION_BAR_HEIGHT = 40
local FIELD_ROW_HEIGHT = 44
local FIELD_CONTROL_HEIGHT = 28
local FIELD_TEXT_HEIGHT = 68
local FIELD_COLOR_HEIGHT = 140
local FIELD_MODEL_WIDTH = 360
local SUBLIST_ROW_HEIGHT = 34
local PLAYER_RAIL_WIDTH = 300
local PLAYER_ROW_HEIGHT = 52
local CARD_PAD = 8
local PRESET_DELTAS = { 100, 500, 1000, -100, -500 }

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function payload()
    return Shared.Admin.payload
end

local function entries()
    return payload().credit_shop.entries
end

local function kindLabel(kind)
    for _, option in ipairs(KINDS) do
        if option[1] == kind then return option[2] end
    end
    return kind or "Entry"
end

local function validateCandidate(candidate)
    local result = Schema.Validate(candidate)
    if result.ok then return true, result.payload end
    local messages = {}
    for index, issue in ipairs(result.errors) do
        if index > 4 then
            messages[#messages + 1] = "..."
            break
        end
        messages[#messages + 1] = tostring(issue.key) .. ": " .. tostring(issue.message)
    end
    return false, table.concat(messages, " · ")
end

local function summaryFor(entry)
    local parts = {
        kindLabel(entry.kind),
        string.format("%d credits", entry.price or 0),
        entry.rarity or "common",
        entry.enabled == false and "Disabled" or "Enabled",
    }
    return table.concat(parts, " · ")
end

local function normalizeEntryId(value)
    local text = string.lower(string.Trim(tostring(value or "")))
    text = text:gsub("%s+", "_")
    text = text:gsub("[^a-z0-9_%-]", "")
    if text ~= "" and not text:match("^[a-z]") then text = "entry_" .. text end
    return text
end

local function itemChoices()
    local choices = {}
    for _, item in ipairs(LifeRP.Catalog.ItemsFromPayload(payload())) do
        choices[#choices + 1] = { item.id, item.name or item.id }
    end
    return choices
end

local function weaponClassChoices()
    local choices, seen = {}, {}
    for _, item in ipairs(LifeRP.Catalog.ItemsFromPayload(payload())) do
        local class = LifeRP.Catalog.WeaponClass(item, payload())
        if class ~= "" and not seen[class] then
            seen[class] = true
            choices[#choices + 1] = { class, (item.name or class) .. " (" .. class .. ")" }
        end
    end
    return choices
end

local function specialWeaponChoices()
    local choices = {}
    for _, item in ipairs(LifeRP.Catalog.ItemsFromPayload(payload())) do
        local class = LifeRP.Catalog.WeaponClass(item, payload())
        if item.purchasable == false and class ~= "" and class ~= "liferp_pocket" then
            choices[#choices + 1] = { item.id, item.name or item.id }
        end
    end
    return choices
end

local function jobChoices()
    local choices = {}
    for _, job in ipairs(payload().jobs or {}) do
        choices[#choices + 1] = { job.id, job.name or job.id }
    end
    return choices
end

local function firstChoiceId(choices)
    return choices[1] and choices[1][1] or ""
end

local function firstEligibleItemId()
    return firstChoiceId(specialWeaponChoices())
end

local function firstWeaponClass()
    return firstChoiceId(weaponClassChoices())
end

local function blankEntry(kind)
    local entry = {
        id = "",
        name = "",
        description = "",
        kind = kind,
        price = 100,
        promo_percent = 0,
        rarity = "common",
        sort = 10,
        enabled = true,
        color = { 255, 255, 255 },
    }
    if kind == "playermodel" then
        entry.model = "models/player/Group01/male_07.mdl"
    elseif kind == "accessory" then
        entry.slot = "hat"
        entry.model = "models/props_c17/briefcase001a.mdl"
        entry.bone = "ValveBiped.Bip01_Head1"
        entry.attachment = ""
        entry.off_x, entry.off_y, entry.off_z = 0, 0, 0
        entry.ang_p, entry.ang_y, entry.ang_r = 0, 0, 0
        entry.scale = 1
        entry.sequence = ""
    elseif kind == "title" then
        entry.text = "Title"
        entry.mode = "solid"
    elseif kind == "trail" then
        entry.material = "particle/particle_smoke.vmt"
    elseif kind == "death_sound" then
        entry.sound = "ambient/water/water_splash2.wav"
    elseif kind == "kill_card" then
        entry.material = ""
    elseif kind == "finisher" then
        entry.gesture = "ACT_GMOD_GESTURE_AGREE"
        entry.effect = ""
        entry.sound = ""
    elseif kind == "weapon_skin" then
        entry.weapon_class = firstWeaponClass()
        entry.material = ""
    elseif kind == "special_weapon" or kind == "permanent_weapon" then
        entry.item_id = firstEligibleItemId()
        if kind == "permanent_weapon" then entry.exclusive_group = "" end
    elseif kind == "job" then
        entry.job_id = firstChoiceId(jobChoices())
    elseif kind == "bundle" then
        entry.contents = {}
    elseif kind == "case" then
        entry.drops = {}
    end
    return entry
end

local function setEnabledRecursive(panel, enabled)
    panel:SetEnabled(enabled)
    for _, child in ipairs(panel:GetChildren()) do setEnabledRecursive(child, enabled) end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildCatalogTab(page, editable)
    local state = {
        selectedId = nil,
        isNew = false,
        dirty = false,
        kind = "playermodel",
        original = nil,
        controls = {},
        filterStatus = "all",
        filterKind = "",
        query = "",
        newKind = "playermodel",
    }
    local rowsById = {}
    local statusButtons = {}
    local finalPriceLabel = nil
    local applyList, selectEntry, buildControl, updateHeader, updateActionBar, updateFinalPrice

    local function findEntry(id)
        for _, entry in ipairs(entries()) do
            if entry.id == id then return entry end
        end
        return nil
    end

    local function makeUniqueId(name)
        local base = normalizeEntryId(name)
        if base == "" then base = "entry" end
        local used = {}
        for _, entry in ipairs(entries()) do used[entry.id] = true end
        local candidate = base
        local suffix = 2
        while used[candidate] do
            candidate = base .. "_" .. tostring(suffix)
            suffix = suffix + 1
        end
        return candidate
    end

    local function finalPriceOf(price, promo)
        return math.floor(price * (100 - promo) / 100 + 0.5)
    end

    local sidebar = vgui.Create("DPanel", page)
    sidebar:Dock(LEFT)
    sidebar:SetWide(SIDEBAR_WIDTH)
    sidebar:DockMargin(0, 0, UI.Spacing.sm, 0)
    sidebar.Paint = function() end

    local search = UI.TextEntry(sidebar)
    search:Dock(TOP)
    search:SetTall(30)
    search:DockMargin(0, 0, 0, UI.Spacing.xs)
    search:SetPlaceholderText("Search entries...")
    search:SetUpdateOnType(true)

    local statusBar = vgui.Create("DPanel", sidebar)
    statusBar:Dock(TOP)
    statusBar:SetTall(FILTER_HEIGHT)
    statusBar:DockMargin(0, 0, 0, UI.Spacing.xs)
    statusBar.Paint = function() end
    local statusWidth = math.floor((SIDEBAR_WIDTH - UI.Spacing.xs * 2) / 3)
    for index, option in ipairs({ { "all", "All" }, { "enabled", "Enabled" }, { "disabled", "Disabled" } }) do
        local button = UI.Button(statusBar, option[2], function()
            state.filterStatus = option[1]
            applyList()
        end)
        button:SetPos((index - 1) * (statusWidth + UI.Spacing.xs), 0)
        button:SetSize(statusWidth, FILTER_HEIGHT)
        statusButtons[option[1]] = button
    end

    local kindFilter = UI.ComboBox(sidebar)
    kindFilter:Dock(TOP)
    kindFilter:SetTall(28)
    kindFilter:DockMargin(0, 0, 0, UI.Spacing.xs)
    kindFilter:AddChoice("All types", "")
    for _, option in ipairs(KINDS) do kindFilter:AddChoice(option[2], option[1]) end
    kindFilter:SetValue("All types")
    kindFilter.OnSelect = function(_, _, _, value)
        state.filterKind = value or ""
        applyList()
    end

    local newButton = UI.Button(sidebar, "New " .. kindLabel(state.newKind), function() end, "primary")
    newButton:Dock(BOTTOM)
    newButton:SetTall(30)
    newButton:DockMargin(0, UI.Spacing.xs, 0, 0)
    newButton:SetEnabled(editable)

    local newKindCombo = UI.ComboBox(sidebar)
    newKindCombo:Dock(BOTTOM)
    newKindCombo:SetTall(28)
    newKindCombo:SetEnabled(editable)
    for index, option in ipairs(KINDS) do
        newKindCombo:AddChoice(option[2], option[1])
        if index == 1 then newKindCombo:SetValue(option[2]) end
    end
    newKindCombo.OnSelect = function(_, _, _, value)
        state.newKind = value or "playermodel"
        newButton:SetText("New " .. kindLabel(state.newKind))
    end

    local listScroll = UI.Scroll(sidebar)
    listScroll:Dock(FILL)
    local listCanvas = vgui.Create("DPanel", listScroll)
    listScroll:AddItem(listCanvas)
    listCanvas:Dock(TOP)
    listCanvas.Paint = function() end
    listCanvas.PerformLayout = function(self) self:SizeToChildren(false, true) end
    local listEmpty = UI.Label(listCanvas, "No entries match.", "LifeRP.Body", UI.Theme.muted)
    listEmpty:Dock(TOP)
    listEmpty:SetTall(24)
    listEmpty:DockMargin(UI.Spacing.xs, UI.Spacing.xs, 0, 0)
    listEmpty:SetVisible(false)

    local detail = vgui.Create("DPanel", page)
    detail:Dock(FILL)
    detail.Paint = function() end

    local headerCard = UI.Card(detail)
    headerCard:Dock(TOP)
    headerCard:SetTall(HEADER_CARD_HEIGHT)
    headerCard:DockMargin(0, 0, 0, UI.Spacing.xs)
    local headerTitle = UI.Label(headerCard, "", "LifeRP.Subtitle")
    headerTitle:Dock(TOP)
    headerTitle:SetTall(22)
    local headerDetail = UI.Label(headerCard, "", "LifeRP.Small", UI.Theme.muted)
    headerDetail:Dock(FILL)

    local actionBar = vgui.Create("DPanel", detail)
    actionBar:Dock(BOTTOM)
    actionBar:SetTall(ACTION_BAR_HEIGHT)
    actionBar:DockMargin(0, UI.Spacing.xs, 0, 0)
    actionBar.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end

    local primary = UI.Button(actionBar, "Save changes", function() end, "primary")
    primary:Dock(RIGHT)
    primary:DockMargin(UI.Spacing.xs, 4, 0, 4)
    primary:SetWide(150)
    local revertButton = UI.Button(actionBar, "Revert", function() end)
    revertButton:Dock(RIGHT)
    revertButton:DockMargin(UI.Spacing.xs, 4, 0, 4)
    revertButton:SetWide(100)
    local duplicateButton = UI.Button(actionBar, "Duplicate", function() end)
    duplicateButton:Dock(RIGHT)
    duplicateButton:DockMargin(UI.Spacing.xs, 4, 0, 4)
    duplicateButton:SetWide(100)
    local removeButton = UI.Button(actionBar, "Remove", function() end, "danger")
    removeButton:Dock(RIGHT)
    removeButton:DockMargin(UI.Spacing.xs, 4, 0, 4)
    removeButton:SetWide(100)
    local statusLabel = UI.Label(actionBar, "", "LifeRP.Small", UI.Theme.muted)
    statusLabel:Dock(FILL)
    statusLabel:DockMargin(UI.Spacing.sm, 0, UI.Spacing.sm, 0)
    statusLabel:SetContentAlignment(4)

    local detailScroll = UI.Scroll(detail)
    detailScroll:Dock(FILL)
    local content = UI.FillScroll(detailScroll)

    local function controlsEditable()
        for _, control in pairs(state.controls) do control.setEditable(editable) end
    end

    local function markChanged(key)
        state.dirty = true
        if key == "price" or key == "promo_percent" then updateFinalPrice() end
        updateHeader()
        updateActionBar()
    end

    local function addField(sectionBody, def, value)
        def.kind = def.kind or "string"
        local row = vgui.Create("DPanel", sectionBody)
        row:Dock(TOP)
        row.Paint = function(_, w, h)
            surface.SetDrawColor(UI.Theme.border)
            surface.DrawRect(0, h - 1, w, 1)
        end
        local stacked = def.kind == "text" or def.kind == "color"
        local rowHeight
        if stacked then
            local controlHeight = FIELD_ROW_HEIGHT
            if def.kind == "text" then controlHeight = FIELD_TEXT_HEIGHT end
            if def.kind == "color" then controlHeight = FIELD_COLOR_HEIGHT end
            rowHeight = 18 + (def.hint and 14 or 0) + UI.Spacing.xs + controlHeight + UI.Spacing.sm
        else
            rowHeight = def.hint and 56 or FIELD_ROW_HEIGHT
        end
        row:SetTall(rowHeight)

        if stacked then
            local label = UI.Label(row, def.label, "LifeRP.Body")
            label:Dock(TOP)
            label:SetTall(18)
            label:SetTooltip(def.hint or def.label)
            if def.hint then
                local hint = UI.Label(row, def.hint, "LifeRP.Small", UI.Theme.muted)
                hint:Dock(TOP)
                hint:SetTall(14)
                hint:SetMouseInputEnabled(false)
            end
            local host = vgui.Create("DPanel", row)
            host:Dock(FILL)
            host:DockMargin(0, UI.Spacing.xs, 0, UI.Spacing.sm)
            host.Paint = function() end
            local control = buildControl(host, def, value, 0)
            state.controls[def.key] = control
            controlsEditable()
            return
        end

        local host = vgui.Create("DPanel", row)
        host:Dock(RIGHT)
        host:SetWide(def.width or 280)
        host:DockMargin(UI.Spacing.sm, 0, 0, 0)
        host.Paint = function() end
        local control = buildControl(host, def, value, math.floor((rowHeight - FIELD_CONTROL_HEIGHT) / 2))
        state.controls[def.key] = control

        local left = vgui.Create("DPanel", row)
        left:Dock(FILL)
        left.Paint = function() end
        left:DockMargin(0, def.hint and 12 or 13, 0, 0)
        local label = UI.Label(left, def.label, "LifeRP.Body")
        label:Dock(TOP)
        label:SetTall(18)
        label:SetTooltip(def.hint or def.label)
        if def.hint then
            local hint = UI.Label(left, def.hint, "LifeRP.Small", UI.Theme.muted)
            hint:Dock(TOP)
            hint:SetTall(14)
            hint:SetMouseInputEnabled(false)
        end
        controlsEditable()
    end

    buildControl = function(host, def, value, topMargin)
        local kind = def.kind
        local loading = false
        if kind == "text" or kind == "string" then
            local entry = UI.TextEntry(host)
            entry:Dock(TOP)
            entry:SetTall(kind == "text" and FIELD_TEXT_HEIGHT or FIELD_CONTROL_HEIGHT)
            entry:DockMargin(0, topMargin, 0, 0)
            if kind == "text" then entry:SetMultiline(true) end
            entry:SetUpdateOnType(true)
            entry:SetText(value == nil and "" or tostring(value))
            entry.OnValueChange = function()
                if loading then return end
                markChanged(def.key)
            end
            return {
                setEditable = function(enabled) entry:SetEditable(enabled); entry:SetEnabled(enabled) end,
                get = function() return entry:GetValue() end,
            }
        elseif kind == "number" then
            local entry = UI.TextEntry(host, "DNumberWang")
            entry:Dock(TOP)
            entry:SetTall(FIELD_CONTROL_HEIGHT)
            entry:DockMargin(0, topMargin, 0, 0)
            entry:SetMinMax(def.min or -1000000000, def.max or 1000000000)
            entry:SetDecimals(def.decimals or 0)
            entry:SetValue(tonumber(value) or 0)
            entry.OnValueChanged = function()
                if loading then return end
                markChanged(def.key)
            end
            return {
                setEditable = function(enabled) entry:SetEnabled(enabled) end,
                get = function() return tonumber(entry:GetValue()) or 0 end,
            }
        elseif kind == "bool" then
            local check = vgui.Create("DCheckBoxLabel", host)
            check:Dock(TOP)
            check:SetTall(24)
            check:DockMargin(0, topMargin, 0, 0)
            check:SetFont("LifeRP.Body")
            check:SetTextColor(UI.Theme.text)
            check:SetText(value and "Enabled" or "Disabled")
            check:SetChecked(value == true)
            check.OnChange = function(_, checked)
                check:SetText(checked and "Enabled" or "Disabled")
                if loading then return end
                markChanged(def.key)
            end
            return {
                setEditable = function(enabled) check:SetEnabled(enabled) end,
                get = function() return check:GetChecked() end,
            }
        elseif kind == "choice" then
            local combo = UI.ComboBox(host)
            combo:Dock(TOP)
            combo:SetTall(FIELD_CONTROL_HEIGHT)
            combo:DockMargin(0, topMargin, 0, 0)
            local choices = def.options()
            local chosen = value
            local found = false
            for _, option in ipairs(choices) do
                combo:AddChoice(tostring(option[2]), option[1])
                if option[1] == value then
                    combo:SetValue(tostring(option[2]))
                    found = true
                end
            end
            if not found and value ~= nil and value ~= "" then
                combo:AddChoice(tostring(value), value)
                combo:SetValue(tostring(value))
            elseif not found and choices[1] then
                chosen = choices[1][1]
                combo:SetValue(tostring(choices[1][2]))
            end
            combo.OnSelect = function(_, _, _, data)
                if loading then return end
                chosen = data
                markChanged(def.key)
            end
            return {
                setEditable = function(enabled) combo:SetEnabled(enabled) end,
                get = function() return chosen end,
            }
        elseif kind == "color" then
            local mixer = vgui.Create("DColorMixer", host)
            mixer:Dock(FILL)
            mixer:SetPalette(false)
            mixer:SetAlphaBar(false)
            mixer:SetWangs(true)
            local color = value or { 255, 255, 255 }
            mixer:SetColor(Color(color[1] or 255, color[2] or 255, color[3] or 255))
            mixer.ValueChanged = function()
                if loading then return end
                markChanged(def.key)
            end
            return {
                setEditable = function(enabled) mixer:SetEnabled(enabled) end,
                get = function()
                    local picked = mixer:GetColor()
                    return { math.floor(picked.r + 0.5), math.floor(picked.g + 0.5), math.floor(picked.b + 0.5) }
                end,
            }
        elseif kind == "model" then
            local container = vgui.Create("DPanel", host)
            container:Dock(TOP)
            container:SetTall(FIELD_CONTROL_HEIGHT)
            container:DockMargin(0, topMargin, 0, 0)
            container.Paint = function() end
            local entry = UI.TextEntry(container)
            entry:Dock(FILL)
            entry:SetUpdateOnType(true)
            entry:SetText(value == nil and "" or tostring(value))
            local browse = UI.Button(container, "Browse...", function()
                UI.OpenModelBrowser(function(path)
                    entry:SetText(path)
                    if loading then return end
                    markChanged(def.key)
                end, def.browser == "playermodel" and "playermodel" or nil)
            end)
            browse:Dock(RIGHT)
            browse:SetWide(78)
            browse:DockMargin(UI.Spacing.xs, 0, 0, 0)
            entry.OnValueChange = function()
                if loading then return end
                markChanged(def.key)
            end
            return {
                setEditable = function(enabled)
                    entry:SetEditable(enabled)
                    entry:SetEnabled(enabled)
                    browse:SetEnabled(enabled)
                end,
                get = function() return entry:GetValue() end,
            }
        end
        error("Unknown credit field kind " .. tostring(kind), 0)
    end

    local function buildEntryListSection(sectionBody, key, isCase, items, recordId)
        local toolbar = vgui.Create("DPanel", sectionBody)
        toolbar:Dock(TOP)
        toolbar:SetTall(32)
        toolbar:DockMargin(UI.Spacing.xs, 0, UI.Spacing.xs, UI.Spacing.xs)
        toolbar.Paint = function() end
        local addButton = UI.Button(toolbar, isCase and "Add drop" or "Add item", function()
            local choices = {}
            for _, entry in ipairs(entries()) do
                if entry.kind ~= "bundle" and entry.kind ~= "case" and entry.id ~= recordId then
                    choices[#choices + 1] = entry.id
                end
            end
            if #choices == 0 then
                UI.Notify("Create another entry first.", "warning")
                return
            end
            local row = { entry_id = choices[1], quantity = 1 }
            if isCase then row.weight = 1 end
            items[#items + 1] = row
            renderRows()
            markChanged(key)
        end)
        addButton:Dock(LEFT)
        addButton:SetWide(110)
        addButton:SetEnabled(editable)

        local rowsHost = vgui.Create("DPanel", sectionBody)
        rowsHost:Dock(TOP)
        rowsHost.Paint = function() end
        rowsHost.PerformLayout = function(self) self:SizeToChildren(false, true) end

        local oddsLabels = {}
        local function updateOdds()
            if not isCase then return end
            local total = 0
            for _, item in ipairs(items) do total = total + (tonumber(item.weight) or 0) end
            for index, label in ipairs(oddsLabels) do
                local item = items[index]
                local weight = tonumber(item and item.weight) or 0
                label:SetText(total > 0 and string.format("%.1f%%", weight / total * 100) or "0.0%")
            end
        end

        local function choicesForRow(selected)
            local choices, seen = {}, {}
            for _, entry in ipairs(entries()) do
                if entry.kind ~= "bundle" and entry.kind ~= "case" and entry.id ~= recordId then
                    seen[entry.id] = true
                    choices[#choices + 1] = { entry.id, entry.name or entry.id }
                end
            end
            if selected and selected ~= "" and not seen[selected] then
                choices[#choices + 1] = { selected, tostring(selected) .. " (missing)" }
            end
            return choices
        end

        local function renderRows()
            rowsHost:Clear()
            oddsLabels = {}
            if #items == 0 then
                local empty = UI.Label(rowsHost, isCase and "No drops yet." or "No items yet.", "LifeRP.Small", UI.Theme.muted)
                empty:Dock(TOP)
                empty:SetTall(22)
                empty:SetMouseInputEnabled(false)
            end
            for index, item in ipairs(items) do
                local row = vgui.Create("DPanel", rowsHost)
                row:Dock(TOP)
                row:SetTall(SUBLIST_ROW_HEIGHT)
                row:DockMargin(0, 0, 0, UI.Spacing.xs)
                row.Paint = function() end

                local remove = UI.Button(row, "Remove", function()
                    table.remove(items, index)
                    renderRows()
                    markChanged(key)
                end, "danger")
                remove:Dock(RIGHT)
                remove:SetWide(76)
                remove:DockMargin(0, 3, 0, 3)
                remove:SetEnabled(editable)

                local combo = UI.ComboBox(row)
                combo:Dock(LEFT)
                combo:SetWide(300)
                combo:DockMargin(0, 3, UI.Spacing.xs, 3)
                combo:SetEnabled(editable)
                local selected = item.entry_id
                for _, option in ipairs(choicesForRow(selected)) do
                    combo:AddChoice(tostring(option[2]), option[1])
                    if option[1] == selected then combo:SetValue(tostring(option[2])) end
                end
                combo.OnSelect = function(_, _, _, data)
                    item.entry_id = data
                    markChanged(key)
                end

                local qty = UI.TextEntry(row, "DNumberWang")
                qty:Dock(LEFT)
                qty:SetWide(64)
                qty:DockMargin(0, 3, UI.Spacing.xs, 3)
                qty:SetMinMax(1, 99)
                qty:SetDecimals(0)
                qty:SetValue(tonumber(item.quantity) or 1)
                qty:SetEnabled(editable)
                qty.OnValueChanged = function()
                    item.quantity = tonumber(qty:GetValue()) or 1
                    markChanged(key)
                end

                if isCase then
                    local weight = UI.TextEntry(row, "DNumberWang")
                    weight:Dock(LEFT)
                    weight:SetWide(74)
                    weight:DockMargin(0, 3, UI.Spacing.xs, 3)
                    weight:SetMinMax(1, 100000)
                    weight:SetDecimals(0)
                    weight:SetValue(tonumber(item.weight) or 1)
                    weight:SetEnabled(editable)
                    weight.OnValueChanged = function()
                        item.weight = tonumber(weight:GetValue()) or 1
                        updateOdds()
                        markChanged(key)
                    end
                    local odds = UI.Label(row, "0.0%", "LifeRP.Small", UI.Theme.muted)
                    odds:Dock(LEFT)
                    odds:SetWide(70)
                    odds:SetContentAlignment(5)
                    oddsLabels[index] = odds
                end
            end
            rowsHost:InvalidateLayout(true)
            if IsValid(sectionBody) then sectionBody:InvalidateLayout(true) end
            local category = sectionBody:GetParent()
            if IsValid(category) then category:InvalidateLayout(true) end
            if IsValid(content) then content:InvalidateLayout(true) end
            updateOdds()
        end

        renderRows()
        state.controls[key] = {
            setEditable = function(enabled)
                setEnabledRecursive(rowsHost, enabled)
                addButton:SetEnabled(enabled)
            end,
            get = function()
                local result = {}
                for _, item in ipairs(items) do
                    local copy = { entry_id = item.entry_id, quantity = tonumber(item.quantity) or 1 }
                    if isCase then copy.weight = tonumber(item.weight) or 1 end
                    result[#result + 1] = copy
                end
                return result
            end,
        }
        controlsEditable()
        return renderRows
    end

    local function collectRecord()
        local data = U.Copy(state.original or {})
        data.kind = state.kind
        for key, control in pairs(state.controls) do data[key] = control.get() end
        if state.isNew then
            data.id = makeUniqueId(data.name)
        else
            data.id = state.original.id
        end
        if data.exclusive_group == "" then data.exclusive_group = nil end
        return data
    end

    local function showEmpty()
        state.selectedId = nil
        state.isNew = false
        state.dirty = false
        state.original = nil
        state.controls = {}
        headerCard:SetVisible(false)
        actionBar:SetVisible(false)
        content:Clear()
        UI.Empty(content, "No entry selected", "Pick an entry from the list or create a new one below.")
        detailScroll:InvalidateLayout(true)
    end

    local function buildForm(record, isNew)
        content:Clear()
        state.controls = {}
        finalPriceLabel = nil
        local function section(title)
            local category = UI.Category(content, title)
            local body = category:GetBody()
            body:DockPadding(UI.Spacing.xs, 0, UI.Spacing.xs, 0)
            return body
        end

        local identity = section("Identity")
        local infoRow = vgui.Create("DPanel", identity)
        infoRow:Dock(TOP)
        infoRow:SetTall(FIELD_ROW_HEIGHT)
        infoRow.Paint = function(_, w, h)
            surface.SetDrawColor(UI.Theme.border)
            surface.DrawRect(0, h - 1, w, 1)
        end
        local typeLabel = UI.Label(infoRow, "Type", "LifeRP.Body")
        typeLabel:Dock(FILL)
        typeLabel:DockMargin(0, 12, 0, 0)
        local typeValue = UI.Label(infoRow, kindLabel(record.kind), "LifeRP.Body", UI.Theme.muted)
        typeValue:Dock(RIGHT)
        typeValue:SetWide(280)
        typeValue:DockMargin(UI.Spacing.sm, 12, 0, 0)

        addField(identity, { key = "name", label = "Name" }, record.name or "")
        addField(identity, { key = "description", label = "Description", kind = "text" }, record.description or "")
        addField(identity, { key = "rarity", label = "Rarity", hint = "For example common, rare, epic, legendary, mythical or heavenly." }, record.rarity or "common")
        addField(identity, { key = "sort", label = "Display order", kind = "number", min = 0, max = 100000, decimals = 0 }, record.sort or 0)
        addField(identity, { key = "enabled", label = "Enabled (for sale)", kind = "bool" }, record.enabled ~= false)

        local pricing = section("Pricing")
        addField(pricing, { key = "price", label = "Price in credits", kind = "number", min = 0, max = 1000000000, decimals = 0 }, record.price or 0)
        addField(pricing, { key = "promo_percent", label = "Promotion percent (0-90)", kind = "number", min = 0, max = 90, decimals = 0 }, record.promo_percent or 0)
        local priceRow = vgui.Create("DPanel", pricing)
        priceRow:Dock(TOP)
        priceRow:SetTall(FIELD_ROW_HEIGHT)
        priceRow.Paint = function(_, w, h)
            surface.SetDrawColor(UI.Theme.border)
            surface.DrawRect(0, h - 1, w, 1)
        end
        local priceLabel = UI.Label(priceRow, "Final price", "LifeRP.Body")
        priceLabel:Dock(FILL)
        priceLabel:DockMargin(0, 12, 0, 0)
        finalPriceLabel = UI.Label(priceRow, "", "LifeRP.Body", UI.Theme.accent)
        finalPriceLabel:Dock(RIGHT)
        finalPriceLabel:SetWide(280)
        finalPriceLabel:DockMargin(UI.Spacing.sm, 12, 0, 0)

        local kind = record.kind
        local specific = section("Details")
        if kind == "playermodel" then
            addField(specific, { key = "model", label = "Playermodel path (.mdl)", kind = "model", browser = "playermodel", width = FIELD_MODEL_WIDTH }, record.model or "")
        elseif kind == "accessory" then
            addField(specific, { key = "slot", label = "Slot", kind = "choice", options = function() return SLOTS end }, record.slot or "hat")
            addField(specific, { key = "model", label = "Model path (.mdl)", kind = "model", browser = "model", width = FIELD_MODEL_WIDTH }, record.model or "")
            addField(specific, { key = "bone", label = "Bone name", hint = "Empty uses the slot default." }, record.bone or "")
            addField(specific, { key = "attachment", label = "Attachment name (optional)" }, record.attachment or "")
            addField(specific, { key = "sequence", label = "Model sequence (optional)" }, record.sequence or "")
            addField(specific, { key = "off_x", label = "Offset X (forward)", kind = "number", decimals = 2 }, record.off_x or 0)
            addField(specific, { key = "off_y", label = "Offset Y (right)", kind = "number", decimals = 2 }, record.off_y or 0)
            addField(specific, { key = "off_z", label = "Offset Z (up)", kind = "number", decimals = 2 }, record.off_z or 0)
            addField(specific, { key = "ang_p", label = "Angle pitch", kind = "number", decimals = 2 }, record.ang_p or 0)
            addField(specific, { key = "ang_y", label = "Angle yaw", kind = "number", decimals = 2 }, record.ang_y or 0)
            addField(specific, { key = "ang_r", label = "Angle roll", kind = "number", decimals = 2 }, record.ang_r or 0)
            addField(specific, { key = "scale", label = "Scale", kind = "number", decimals = 2, min = 0.01, max = 10 }, record.scale or 1)
            addField(specific, { key = "color", label = "Color", kind = "color" }, record.color)
        elseif kind == "title" then
            addField(specific, { key = "text", label = "Title text" }, record.text or "")
            addField(specific, { key = "mode", label = "Mode", kind = "choice", options = function()
                return { { "solid", "Solid color" }, { "rainbow", "Rainbow" } }
            end }, record.mode or "solid")
            addField(specific, { key = "color", label = "Color", kind = "color" }, record.color)
        elseif kind == "trail" then
            addField(specific, { key = "material", label = "Trail material path" }, record.material or "")
            addField(specific, { key = "color", label = "Trail color", kind = "color" }, record.color)
        elseif kind == "death_sound" then
            addField(specific, { key = "sound", label = "Death sound path (under sound/)" }, record.sound or "")
        elseif kind == "kill_card" then
            addField(specific, { key = "material", label = "Kill card material path" }, record.material or "")
        elseif kind == "finisher" then
            addField(specific, { key = "gesture", label = "Gesture on kill", kind = "choice", options = function() return GESTURES end }, record.gesture or "ACT_GMOD_GESTURE_AGREE")
            addField(specific, { key = "effect", label = "Particle effect name (optional)" }, record.effect or "")
            addField(specific, { key = "sound", label = "Sound on kill (optional)" }, record.sound or "")
        elseif kind == "weapon_skin" then
            addField(specific, { key = "weapon_class", label = "Weapon class", kind = "choice", options = weaponClassChoices }, record.weapon_class or firstWeaponClass())
            addField(specific, { key = "material", label = "Skin material path" }, record.material or "")
        elseif kind == "special_weapon" then
            addField(specific, { key = "item_id", label = "Weapon item", kind = "choice", options = specialWeaponChoices, hint = "Only weapon items with 'purchasable' turned off are eligible." }, record.item_id or firstEligibleItemId())
        elseif kind == "permanent_weapon" then
            addField(specific, { key = "item_id", label = "Weapon item", kind = "choice", options = specialWeaponChoices, hint = "Only weapon items with 'purchasable' turned off are eligible." }, record.item_id or firstEligibleItemId())
            addField(specific, { key = "exclusive_group", label = "Shared equip slot (optional)", hint = "Equipped permanent weapons sharing this slot replace each other." }, record.exclusive_group or "")
        elseif kind == "job" then
            addField(specific, { key = "job_id", label = "Special job", kind = "choice", options = jobChoices }, record.job_id or firstChoiceId(jobChoices()))
        elseif kind == "bundle" then
            local items = U.Copy(record.contents or {})
            buildEntryListSection(specific, "contents", false, items, record.id)
        elseif kind == "case" then
            local drops = U.Copy(record.drops or {})
            buildEntryListSection(specific, "drops", true, drops, record.id)
        end
        content:InvalidateLayout(true)
        local bar = detailScroll:GetVBar()
        if IsValid(bar) then bar:SetScroll(0) end
    end

    local function refreshDerived()
        if not IsValid(finalPriceLabel) then return end
        local price = state.controls.price and state.controls.price.get() or 0
        local promo = state.controls.promo_percent and state.controls.promo_percent.get() or 0
        local final = finalPriceOf(price, promo)
        if promo > 0 then
            finalPriceLabel:SetText(string.format("%d credits (was %d)", final, price))
        else
            finalPriceLabel:SetText(string.format("%d credits", final))
        end
    end

    local function refreshHeader()
        if not state.original and not state.isNew then return end
        local name = state.controls.name and state.controls.name.get() or ""
        if name == "" then name = state.isNew and "New entry" or (state.original.name or state.original.id or "Entry") end
        local price = state.controls.price and state.controls.price.get() or 0
        local promo = state.controls.promo_percent and state.controls.promo_percent.get() or 0
        local rarity = state.controls.rarity and state.controls.rarity.get() or "common"
        local enabled = state.controls.enabled and state.controls.enabled.get() or false
        local parts = {
            kindLabel(state.kind),
            string.format("%d credits", finalPriceOf(price, promo)),
            tostring(rarity),
            enabled and "Enabled" or "Disabled",
        }
        if state.isNew then
            parts[#parts + 1] = "Not added to the draft yet"
        end
        headerTitle:SetText(UI.FitText(name, "LifeRP.Subtitle", HEADER_TEXT_WIDTH))
        headerTitle:SetTooltip(name)
        headerDetail:SetText(table.concat(parts, " · "))
    end

    local function refreshActions()
        if not state.original and not state.isNew then return end
        local hasChanges = state.dirty or state.isNew
        primary:SetText(state.isNew and "Add entry" or "Save changes")
        primary:SetWide(150)
        primary:SetEnabled(editable and hasChanges)
        revertButton:SetText(state.isNew and "Cancel" or "Revert")
        revertButton:SetVisible(true)
        revertButton:SetEnabled(editable and hasChanges)
        duplicateButton:SetVisible(not state.isNew)
        duplicateButton:SetEnabled(editable and not state.isNew)
        removeButton:SetVisible(not state.isNew)
        removeButton:SetEnabled(editable and not state.isNew)
        local text, color
        if not editable then
            text, color = "Read-only", UI.Theme.muted
        elseif state.isNew then
            text, color = state.dirty and "New entry · unsaved" or "New entry", UI.Theme.warning
        elseif state.dirty then
            text, color = "Unsaved changes", UI.Theme.warning
        else
            text, color = "Saved in draft", UI.Theme.muted
        end
        statusLabel:SetText(text)
        statusLabel:SetTextColor(color)
        actionBar:InvalidateLayout(true)
    end

    updateHeader = refreshHeader
    updateActionBar = refreshActions
    updateFinalPrice = refreshDerived

    local function loadRecord(record, isNew)
        state.selectedId = isNew and nil or record.id
        state.isNew = isNew == true
        state.kind = record.kind
        state.original = U.Copy(record)
        state.dirty = false
        headerCard:SetVisible(true)
        actionBar:SetVisible(true)
        buildForm(state.original, state.isNew)
        refreshDerived()
        refreshHeader()
        refreshActions()
        applyList()
    end

    local function clearNew()
        state.isNew = false
        state.dirty = false
        state.original = nil
        state.controls = {}
        state.selectedId = nil
        local first = entries()[1]
        if first then
            loadRecord(first, false)
        else
            showEmpty()
            applyList()
        end
    end

    local function confirmDiscard(action)
        if not state.dirty and not state.isNew then
            action()
            return
        end
        UI.ConfirmAction(page, "Discard unsaved changes?", action, {
            title = "Unsaved changes", confirm = "Discard", danger = true,
        })
    end

    selectEntry = function(id, skipConfirm)
        if state.selectedId == id and not state.isNew and not state.dirty then return end
        local record = findEntry(id)
        if not record then return end
        if skipConfirm then
            loadRecord(record, false)
            return
        end
        confirmDiscard(function() loadRecord(record, false) end)
    end

    newButton.DoClick = function()
        if not editable then return end
        confirmDiscard(function()
            local record = blankEntry(state.newKind)
            loadRecord(record, true)
            state.dirty = true
            refreshActions()
        end)
    end

    primary.DoClick = function()
        local data = collectRecord()
        if state.isNew then
            if string.Trim(tostring(data.name or "")) == "" then
                UI.Notify("Write a name for this entry.", "error")
                return
            end
        else
            data.id = state.original.id
        end
        local candidate = U.Copy(payload())
        local list = candidate.credit_shop.entries
        if state.isNew then
            list[#list + 1] = data
        else
            local index
            for i, entry in ipairs(list) do
                if entry.id == state.original.id then index = i break end
            end
            if not index then
                UI.Notify("This entry changed. Select it again before saving.", "error")
                return
            end
            list[index] = data
        end
        local ok, result = validateCandidate(candidate)
        if not ok then
            UI.Notify(result, "error")
            return
        end
        payload().credit_shop.entries = result.credit_shop.entries
        Shared.markDraftDirty()
        Shared.saveDraft(true)
        local saved = findEntry(data.id)
        if saved then
            loadRecord(saved, false)
        else
            applyList()
        end
        UI.Notify("Entry saved to draft.", "success")
    end

    revertButton.DoClick = function()
        if state.isNew then
            if state.dirty then
                UI.ConfirmAction(page, "Discard this new entry?", clearNew, {
                    title = "Discard new entry", confirm = "Discard", danger = true,
                })
            else
                clearNew()
            end
            return
        end
        local saved = state.original and findEntry(state.original.id)
        if saved then loadRecord(saved, false) else showEmpty() end
    end

    duplicateButton.DoClick = function()
        if not editable or state.isNew then return end
        local source = collectRecord()
        local used = {}
        for _, entry in ipairs(entries()) do used[entry.id] = true end
        local base = tostring(source.id or "entry") .. "_copy"
        local newId, suffix = base, 2
        while used[newId] do
            newId = base .. tostring(suffix)
            suffix = suffix + 1
        end
        source.id = newId
        source.name = tostring(source.name or newId) .. " (copy)"
        source.enabled = true
        local candidate = U.Copy(payload())
        candidate.credit_shop.entries[#candidate.credit_shop.entries + 1] = source
        local ok, result = validateCandidate(candidate)
        if not ok then
            UI.Notify(result, "error")
            return
        end
        payload().credit_shop.entries = result.credit_shop.entries
        Shared.markDraftDirty()
        Shared.saveDraft(true)
        local saved = findEntry(newId)
        if saved then loadRecord(saved, false) else applyList() end
        UI.Notify("Entry duplicated in draft.", "success")
    end

    removeButton.DoClick = function()
        if not editable or state.isNew then return end
        local id = state.original.id
        local title = state.original.name or id
        UI.ConfirmAction(page, "Remove " .. tostring(title) .. " from the draft?", function()
            local candidate = U.Copy(payload())
            local kept = {}
            for _, entry in ipairs(candidate.credit_shop.entries) do
                if entry.id ~= id then kept[#kept + 1] = entry end
            end
            if #kept == #candidate.credit_shop.entries then
                UI.Notify("That entry no longer exists.", "error")
                return
            end
            candidate.credit_shop.entries = kept
            local ok, result = validateCandidate(candidate)
            if not ok then
                UI.Notify(result, "error")
                return
            end
            payload().credit_shop.entries = result.credit_shop.entries
            Shared.markDraftDirty()
            Shared.saveDraft(true)
            state.dirty = false
            state.isNew = false
            state.original = nil
            state.controls = {}
            state.selectedId = nil
            applyList()
            local first = entries()[1]
            if first then loadRecord(first, false) else showEmpty() end
            UI.Notify("Entry removed from the draft.", "success")
        end, { title = "Remove entry", confirm = "Remove", danger = true })
    end

    local function makeRow(entry)
        local row = UI.Button(listCanvas, "", function()
            selectEntry(entry.id)
        end)
        row:Dock(TOP)
        row:SetTall(LIST_ROW_HEIGHT)
        row:DockMargin(0, 0, 0, UI.Spacing.xs)
        row.titleText = entry.name or entry.id
        row.detailText = summaryFor(entry)
        row.Paint = function(button, w, h)
            local active = button.LifeRPActive
            local hovered = button:IsHovered()
            surface.SetDrawColor(active and UI.Theme.accentDark or (hovered and UI.Theme.panelAlt or UI.Theme.panel))
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(active and UI.Theme.accent or UI.Theme.border)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
            if active then
                surface.SetDrawColor(UI.Theme.accent)
                surface.DrawRect(0, 0, 3, h)
            end
            draw.SimpleText(UI.FitText(button.titleText, "LifeRP.Body", w - 20), "LifeRP.Body", 10, h * 0.36,
                UI.Theme.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            draw.SimpleText(UI.FitText(button.detailText, "LifeRP.Small", w - 20), "LifeRP.Small", 10, h * 0.68,
                UI.Theme.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            return true
        end
        return { panel = row }
    end

    applyList = function()
        local list = entries()
        local wanted = {}
        for _, entry in ipairs(list) do wanted[entry.id] = true end
        for id, row in pairs(rowsById) do
            if not wanted[id] then
                row.panel:Remove()
                rowsById[id] = nil
            end
        end
        for _, entry in ipairs(list) do
            if not rowsById[entry.id] then rowsById[entry.id] = makeRow(entry) end
        end
        local counts = { all = 0, enabled = 0, disabled = 0 }
        local shown = 0
        local query = string.lower(string.Trim(state.query or ""))
        for _, entry in ipairs(list) do
            local row = rowsById[entry.id]
            local enabled = entry.enabled ~= false
            counts.all = counts.all + 1
            if enabled then counts.enabled = counts.enabled + 1 else counts.disabled = counts.disabled + 1 end
            local title = entry.name or entry.id
            local detail = summaryFor(entry)
            row.panel.titleText = tostring(title)
            row.panel.detailText = detail
            local kindMatch = state.filterKind == "" or entry.kind == state.filterKind
            local statusMatch = state.filterStatus == "all"
                or (state.filterStatus == "enabled" and enabled)
                or (state.filterStatus == "disabled" and not enabled)
            local haystack = string.lower((entry.name or "") .. " " .. kindLabel(entry.kind) .. " " .. (entry.description or ""))
            local visible = kindMatch and statusMatch and (query == "" or string.find(haystack, query, 1, true) ~= nil)
            row.panel:SetVisible(visible)
            row.panel.LifeRPActive = state.selectedId == entry.id and not state.isNew
            if visible then shown = shown + 1 end
        end
        for id, button in pairs(statusButtons) do
            local label = id == "all" and "All" or (id == "enabled" and "Enabled" or "Disabled")
            button:SetText(string.format("%s (%d)", label, counts[id]))
            button.LifeRPActive = state.filterStatus == id
        end
        listEmpty:SetText(#list == 0 and "No entries yet." or "No entries match.")
        listEmpty:SetVisible(shown == 0)
        listCanvas:InvalidateLayout(true)
        listScroll:InvalidateLayout(true)
    end

    search.OnValueChange = function()
        state.query = search:GetValue() or ""
        applyList()
    end

    local first = entries()[1]
    if first then
        loadRecord(first, false)
    else
        showEmpty()
        applyList()
    end
end

local function buildPlayersTab(page, editable)
    local selectedSteam = nil
    local selectedPlayer = nil
    local accountInfo = nil
    local playerRows = {}

    local rail = vgui.Create("DPanel", page)
    rail:Dock(LEFT)
    rail:SetWide(PLAYER_RAIL_WIDTH)
    rail:DockMargin(0, 0, UI.Spacing.sm, 0)
    rail.Paint = function() end

    local railHeader = UI.Label(rail, "Online players", "LifeRP.Subtitle")
    railHeader:Dock(TOP)
    railHeader:SetTall(24)

    local refreshPlayersButton = UI.Button(rail, "Refresh players", function() end)
    refreshPlayersButton:Dock(BOTTOM)
    refreshPlayersButton:SetTall(30)
    refreshPlayersButton:DockMargin(0, UI.Spacing.xs, 0, 0)

    local playerScroll = UI.Scroll(rail)
    playerScroll:Dock(FILL)
    local playerCanvas = vgui.Create("DPanel", playerScroll)
    playerScroll:AddItem(playerCanvas)
    playerCanvas:Dock(TOP)
    playerCanvas.Paint = function() end
    playerCanvas.PerformLayout = function(self) self:SizeToChildren(false, true) end
    local playerEmpty = UI.Label(playerCanvas, "No players online.", "LifeRP.Body", UI.Theme.muted)
    playerEmpty:Dock(TOP)
    playerEmpty:SetTall(24)
    playerEmpty:DockMargin(UI.Spacing.xs, UI.Spacing.xs, 0, 0)

    local detail = vgui.Create("DPanel", page)
    detail:Dock(FILL)
    detail.Paint = function() end

    local emptyPanel = vgui.Create("DPanel", detail)
    emptyPanel:Dock(FILL)
    emptyPanel.Paint = function() end
    local emptyLabel = UI.Empty(emptyPanel, "No player selected", "Pick an online player on the left to manage their credits and entries.")
    emptyLabel:DockMargin(0, 0, 0, 0)
    local emptyHost = vgui.Create("DPanel", emptyPanel)
    emptyHost:Dock(FILL)
    emptyHost.Paint = function() end

    local playerPanel = vgui.Create("DPanel", detail)
    playerPanel:Dock(FILL)
    playerPanel.Paint = function() end
    playerPanel:SetVisible(false)

    local playerHeader = UI.Card(playerPanel)
    playerHeader:Dock(TOP)
    playerHeader:SetTall(HEADER_CARD_HEIGHT)
    playerHeader:DockMargin(0, 0, 0, UI.Spacing.xs)
    local playerNameLabel = UI.Label(playerHeader, "", "LifeRP.Subtitle")
    playerNameLabel:Dock(TOP)
    playerNameLabel:SetTall(22)
    local playerDetailLabel = UI.Label(playerHeader, "", "LifeRP.Small", UI.Theme.muted)
    playerDetailLabel:Dock(FILL)
    local balanceLabel = UI.Label(playerHeader, "", "LifeRP.Subtitle", UI.Theme.accent)
    balanceLabel:Dock(RIGHT)
    balanceLabel:SetWide(260)
    balanceLabel:SetContentAlignment(6)

    local playerBody = vgui.Create("DPanel", playerPanel)
    playerBody:Dock(FILL)
    playerBody.Paint = function() end

    local adjustCard = UI.Card(playerBody)
    adjustCard:Dock(TOP)
    adjustCard:SetTall(146)
    adjustCard:DockMargin(0, 0, 0, UI.Spacing.sm)
    local adjustTitle = UI.Label(adjustCard, "Adjust credits", "LifeRP.Subtitle")
    adjustTitle:Dock(TOP)
    adjustTitle:SetTall(22)
    local adjustHint = UI.Label(adjustCard, "Add or remove credits. Positive values add and negative values remove.", "LifeRP.Small", UI.Theme.muted)
    adjustHint:Dock(TOP)
    adjustHint:SetTall(18)
    adjustHint:DockMargin(0, 2, 0, UI.Spacing.xs)
    local adjustRow = vgui.Create("DPanel", adjustCard)
    adjustRow:Dock(TOP)
    adjustRow:SetTall(32)
    adjustRow.Paint = function() end
    local adjustButton = UI.Button(adjustRow, "Adjust credits", function() end, "primary")
    adjustButton:Dock(RIGHT)
    adjustButton:SetWide(140)
    local deltaEntry = UI.TextEntry(adjustRow)
    deltaEntry:Dock(LEFT)
    deltaEntry:SetWide(130)
    deltaEntry:SetPlaceholderText("Delta (+/-)")
    local reasonEntry = UI.TextEntry(adjustRow)
    reasonEntry:Dock(FILL)
    reasonEntry:SetPlaceholderText("Reason")
    reasonEntry:DockMargin(UI.Spacing.xs, 0, UI.Spacing.xs, 0)
    local presetRow = vgui.Create("DPanel", adjustCard)
    presetRow:Dock(TOP)
    presetRow:SetTall(28)
    presetRow:DockMargin(0, UI.Spacing.xs, 0, 0)
    presetRow.Paint = function() end
    for _, amount in ipairs(PRESET_DELTAS) do
        local button = UI.Button(presetRow, (amount > 0 and "+" or "") .. tostring(amount), function()
            deltaEntry:SetText((amount > 0 and "+" or "") .. tostring(amount))
        end)
        button:Dock(LEFT)
        button:SetWide(64)
        button:DockMargin(0, 0, UI.Spacing.xs, 0)
    end
    local presetHint = UI.Label(presetRow, "Quick deltas", "LifeRP.Small", UI.Theme.muted)
    presetHint:Dock(FILL)
    presetHint:SetContentAlignment(7)
    presetHint:SetMouseInputEnabled(false)

    local grantCard = UI.Card(playerBody)
    grantCard:Dock(TOP)
    grantCard:SetTall(118)
    local grantTitle = UI.Label(grantCard, "Owned entries", "LifeRP.Subtitle")
    grantTitle:Dock(TOP)
    grantTitle:SetTall(22)
    local grantHint = UI.Label(grantCard, "Grant or revoke a catalog entry for this player.", "LifeRP.Small", UI.Theme.muted)
    grantHint:Dock(TOP)
    grantHint:SetTall(18)
    grantHint:DockMargin(0, 2, 0, UI.Spacing.xs)
    local grantRow = vgui.Create("DPanel", grantCard)
    grantRow:Dock(TOP)
    grantRow:SetTall(32)
    grantRow.Paint = function() end
    local revokeButton = UI.Button(grantRow, "Revoke", function() end, "danger")
    revokeButton:Dock(RIGHT)
    revokeButton:SetWide(100)
    revokeButton:DockMargin(UI.Spacing.xs, 0, 0, 0)
    local grantButton = UI.Button(grantRow, "Grant", function() end, "primary")
    grantButton:Dock(RIGHT)
    grantButton:SetWide(100)
    grantButton:DockMargin(UI.Spacing.xs, 0, 0, 0)
    local qtyEntry = UI.TextEntry(grantRow, "DNumberWang")
    qtyEntry:Dock(RIGHT)
    qtyEntry:SetWide(70)
    qtyEntry:SetMinMax(1, 99)
    qtyEntry:SetDecimals(0)
    qtyEntry:SetValue(1)
    qtyEntry:DockMargin(0, 0, UI.Spacing.xs, 0)
    local entryCombo = UI.ComboBox(grantRow)
    entryCombo:Dock(FILL)
    local selectedEntryId = nil
    local function refreshEntryChoices()
        entryCombo:Clear()
        selectedEntryId = nil
        for _, entry in ipairs(entries()) do
            entryCombo:AddChoice(entry.name or entry.id, entry.id)
            if not selectedEntryId then
                selectedEntryId = entry.id
                entryCombo:SetValue(entry.name or entry.id)
            end
        end
        if not selectedEntryId then entryCombo:SetValue("No entries available") end
    end
    refreshEntryChoices()
    entryCombo.OnSelect = function(_, _, _, data) selectedEntryId = data end

    local function setControlsEnabled(enabled)
        local active = enabled and selectedSteam ~= nil
        adjustButton:SetEnabled(active and editable)
        deltaEntry:SetEnabled(active and editable)
        reasonEntry:SetEnabled(active and editable)
        for _, child in ipairs(presetRow:GetChildren()) do
            if child ~= presetHint then child:SetEnabled(active and editable) end
        end
        grantButton:SetEnabled(active and editable and selectedEntryId ~= nil)
        revokeButton:SetEnabled(active and editable and selectedEntryId ~= nil)
        qtyEntry:SetEnabled(active and editable)
        entryCombo:SetEnabled(active and editable and #entries() > 0)
    end

    local function updatePlayerHeader()
        if not selectedPlayer then return end
        playerNameLabel:SetText(selectedPlayer:Nick())
        playerDetailLabel:SetText(selectedPlayer:IsBot() and "Bot" or "Online player")
        if accountInfo then
            balanceLabel:SetText(string.format("Credits: %d · Owned: %d", accountInfo.balance or 0, #(accountInfo.owned or {})))
        else
            balanceLabel:SetText("Loading account...")
        end
    end

    local function requestAccount(steam)
        balanceLabel:SetText("Loading account...")
        Core.Request("credits.adminState", { steamid = steam }, function(result)
            if selectedSteam ~= steam then return end
            if not result.ok then
                balanceLabel:SetText("Account unavailable")
                UI.Notify(result.error.message or "Could not load that account.", "error")
                return
            end
            accountInfo = result.data
            updatePlayerHeader()
        end)
    end

    local function selectPlayer(ply)
        selectedPlayer = ply
        selectedSteam = ply and tostring(ply:SteamID64()) or nil
        accountInfo = nil
        for steam, row in pairs(playerRows) do
            row.LifeRPActive = steam == selectedSteam
        end
        if not selectedSteam then
            playerPanel:SetVisible(false)
            emptyPanel:SetVisible(true)
            setControlsEnabled(false)
            return
        end
        emptyPanel:SetVisible(false)
        playerPanel:SetVisible(true)
        refreshEntryChoices()
        updatePlayerHeader()
        setControlsEnabled(true)
        requestAccount(selectedSteam)
    end

    local function refreshPlayers()
        for _, row in pairs(playerRows) do row:Remove() end
        playerRows = {}
        local list = {}
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) then list[#list + 1] = ply end
        end
        table.sort(list, function(a, b)
            return string.lower(a:Nick()) < string.lower(b:Nick())
        end)
        local previous = selectedSteam
        selectedPlayer = nil
        selectedSteam = nil
        for _, ply in ipairs(list) do
            local steam = tostring(ply:SteamID64())
            local row = UI.Button(playerCanvas, "", function() selectPlayer(ply) end)
            row:Dock(TOP)
            row:SetTall(PLAYER_ROW_HEIGHT)
            row:DockMargin(0, 0, 0, UI.Spacing.xs)
            row.titleText = ply:Nick()
            row.detailText = ply:IsBot() and "Bot" or "Online"
            row.Paint = function(button, w, h)
                local active = button.LifeRPActive
                local hovered = button:IsHovered()
                surface.SetDrawColor(active and UI.Theme.accentDark or (hovered and UI.Theme.panelAlt or UI.Theme.panel))
                surface.DrawRect(0, 0, w, h)
                surface.SetDrawColor(active and UI.Theme.accent or UI.Theme.border)
                surface.DrawOutlinedRect(0, 0, w, h, 1)
                if active then
                    surface.SetDrawColor(UI.Theme.accent)
                    surface.DrawRect(0, 0, 3, h)
                end
                draw.SimpleText(UI.FitText(button.titleText, "LifeRP.Body", w - 20), "LifeRP.Body", 10, h * 0.36,
                    UI.Theme.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
                draw.SimpleText(UI.FitText(button.detailText, "LifeRP.Small", w - 20), "LifeRP.Small", 10, h * 0.68,
                    UI.Theme.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
                return true
            end
            playerRows[steam] = row
            if steam == previous then
                selectedPlayer = ply
                selectedSteam = steam
            end
        end
        playerEmpty:SetVisible(#list == 0)
        playerCanvas:InvalidateLayout(true)
        playerScroll:InvalidateLayout(true)
        if selectedPlayer then
            selectPlayer(selectedPlayer)
        else
            emptyPanel:SetVisible(true)
            playerPanel:SetVisible(false)
            setControlsEnabled(false)
        end
    end

    refreshPlayersButton.DoClick = refreshPlayers

    adjustButton.DoClick = function()
        if not selectedSteam then return end
        local delta = tonumber(deltaEntry:GetValue())
        if not delta or delta ~= math.floor(delta) or delta == 0 then
            UI.Notify("Enter a non-zero integer credit delta.", "error")
            return
        end
        adjustButton:SetEnabled(false)
        Core.Request("credits.adminAdjust", {
            steamid = selectedSteam,
            delta = delta,
            reason = reasonEntry:GetValue(),
            requestId = UI.RequestId(),
        }, function(result)
            setControlsEnabled(true)
            if not result.ok then
                UI.Notify(result.error.message or "Could not adjust credits.", "error")
                return
            end
            if selectedSteam then
                accountInfo = accountInfo or { balance = result.data.balance, owned = {} }
                accountInfo.balance = result.data.balance
                updatePlayerHeader()
            end
            deltaEntry:SetText("")
            reasonEntry:SetText("")
            UI.Notify(string.format("Credits adjusted. Balance: %d.", result.data.balance or 0), "success")
        end)
    end

    grantButton.DoClick = function()
        if not selectedSteam or not selectedEntryId then return end
        grantButton:SetEnabled(false)
        Core.Request("credits.adminGrant", {
            steamid = selectedSteam,
            entryId = selectedEntryId,
            quantity = tonumber(qtyEntry:GetValue()) or 1,
        }, function(result)
            setControlsEnabled(true)
            if not result.ok then
                UI.Notify(result.error.message or "Could not grant that entry.", "error")
                return
            end
            UI.Notify("Entry granted.", "success")
            if selectedSteam then requestAccount(selectedSteam) end
        end)
    end

    revokeButton.DoClick = function()
        if not selectedSteam or not selectedEntryId then return end
        revokeButton:SetEnabled(false)
        Core.Request("credits.adminRevoke", { steamid = selectedSteam, entryId = selectedEntryId }, function(result)
            setControlsEnabled(true)
            if not result.ok then
                UI.Notify(result.error.message or "Could not revoke that entry.", "error")
                return
            end
            UI.Notify("Entry revoked.", "success")
            if selectedSteam then requestAccount(selectedSteam) end
        end)
    end

    emptyPanel:SetVisible(true)
    playerPanel:SetVisible(false)
    setControlsEnabled(false)
    refreshPlayers()
end

local function buildBodygroupsTab(page, editable)
    local blocked = {}
    local rows = {}
    local renderRows, applySearch

    local addCard = UI.Card(page)
    addCard:Dock(TOP)
    addCard:SetTall(116)
    addCard:DockMargin(0, 0, 0, UI.Spacing.sm)
    local addTitle = UI.Label(addCard, "Block a bodygroup", "LifeRP.Subtitle")
    addTitle:Dock(TOP)
    addTitle:SetTall(22)
    local addHint = UI.Label(addCard, "Hide a bodygroup or a specific submodel on a playermodel.", "LifeRP.Small", UI.Theme.muted)
    addHint:Dock(TOP)
    addHint:SetTall(18)
    addHint:DockMargin(0, 2, 0, UI.Spacing.xs)

    local addRow = vgui.Create("DPanel", addCard)
    addRow:Dock(TOP)
    addRow:SetTall(32)
    addRow.Paint = function() end
    local blockButton = UI.Button(addRow, "Block", function() end, "danger")
    blockButton:Dock(RIGHT)
    blockButton:SetWide(110)
    local modelEntry = UI.TextEntry(addRow)
    modelEntry:Dock(LEFT)
    modelEntry:SetWide(340)
    modelEntry:SetPlaceholderText("Playermodel (.mdl)")
    local groupEntry = UI.TextEntry(addRow)
    groupEntry:Dock(LEFT)
    groupEntry:SetWide(150)
    groupEntry:DockMargin(UI.Spacing.xs, 0, 0, 0)
    groupEntry:SetPlaceholderText("Group name or id")
    local subEntry = UI.TextEntry(addRow)
    subEntry:Dock(FILL)
    subEntry:DockMargin(UI.Spacing.xs, 0, UI.Spacing.xs, 0)
    subEntry:SetPlaceholderText("Submodel (optional = whole group)")
    blockButton:SetEnabled(editable)
    modelEntry:SetEnabled(editable)
    groupEntry:SetEnabled(editable)
    subEntry:SetEnabled(editable)

    local listCard = UI.Card(page)
    listCard:Dock(FILL)
    local listToolbar = vgui.Create("DPanel", listCard)
    listToolbar:Dock(TOP)
    listToolbar:SetTall(30)
    listToolbar:DockMargin(0, 0, 0, UI.Spacing.xs)
    listToolbar.Paint = function() end
    local listTitle = UI.Label(listToolbar, "Blocked bodygroups", "LifeRP.Subtitle")
    listTitle:Dock(LEFT)
    listTitle:SetWide(220)
    local listCount = UI.Label(listToolbar, "0", "LifeRP.Small", UI.Theme.muted)
    listCount:Dock(LEFT)
    listCount:SetWide(40)
    local search = UI.TextEntry(listToolbar)
    search:Dock(RIGHT)
    search:SetWide(260)
    search:SetPlaceholderText("Search blocked bodygroups...")
    search:SetUpdateOnType(true)

    local listScroll = UI.Scroll(listCard)
    listScroll:Dock(FILL)
    local listHost = UI.FillScroll(listScroll)
    local empty = UI.Empty(listHost, "No blocked bodygroups", "Players can use every bodygroup option on every model.")
    empty:SetVisible(false)

    local function blockedValue(raw)
        local text = U.Trim(raw or "")
        if text == "" then return nil end
        local number = tonumber(text)
        if number ~= nil and number == math.floor(number) then return number end
        return text
    end

    renderRows = function()
        for _, row in ipairs(rows) do
            if IsValid(row.panel) then row.panel:Remove() end
        end
        rows = {}
        for index, entry in ipairs(blocked) do
            local row = UI.ItemRow(listHost)
            row:SetTall(52)
            row:SetLeadWidth(0)
            row:SetTitle(entry.model or "")
            local groupText = "Group " .. tostring(entry.group)
            if entry.sub ~= nil then groupText = groupText .. " · submodel " .. tostring(entry.sub) else groupText = groupText .. " · whole group" end
            row:SetDetail(groupText)
            local remove = UI.Button(row, "Remove", function()
                UI.ConfirmAction(page, "Stop blocking this bodygroup?", function()
                    Core.Request("credits.adminBodygroupUnblock", { index = index }, function(result)
                        if not result.ok then
                            UI.Notify(result.error.message or "Could not unblock that bodygroup.", "error")
                            return
                        end
                        blocked = result.data.blocked or {}
                        renderRows()
                        applySearch()
                        UI.Notify("Bodygroup unblocked.", "success")
                    end)
                end, { title = "Unblock bodygroup", confirm = "Remove", danger = true })
            end, "danger")
            row:AddAction(remove, 100)
            remove:SetEnabled(editable)
            local haystack = string.lower(tostring(entry.model or "") .. " " .. tostring(entry.group or "") .. " " .. tostring(entry.sub or ""))
            rows[#rows + 1] = { panel = row, haystack = haystack }
        end
        listHost:InvalidateLayout(true)
        listScroll:InvalidateLayout(true)
    end

    applySearch = function()
        local query = string.lower(U.Trim(search:GetValue() or ""))
        local shown = 0
        for _, row in ipairs(rows) do
            local visible = query == "" or string.find(row.haystack, query, 1, true) ~= nil
            row.panel:SetVisible(visible)
            if visible then shown = shown + 1 end
        end
        listCount:SetText(tostring(#blocked))
        empty:SetVisible(shown == 0)
        if #blocked == 0 then
            empty:SetEmpty("No blocked bodygroups", "Players can use every bodygroup option on every model.")
        else
            empty:SetEmpty("No matches", "Try another search.")
        end
        listHost:InvalidateLayout(true)
        listScroll:InvalidateLayout(true)
    end

    search.OnValueChange = function() applySearch() end

    blockButton.DoClick = function()
        local model = U.Trim(modelEntry:GetValue() or "")
        local group = blockedValue(groupEntry:GetValue())
        if model == "" or group == nil then
            UI.Notify("Enter a playermodel path and a bodygroup name or id.", "error")
            return
        end
        blockButton:SetEnabled(false)
        Core.Request("credits.adminBodygroupBlock", {
            model = model,
            group = group,
            sub = blockedValue(subEntry:GetValue()),
        }, function(result)
            blockButton:SetEnabled(editable)
            if not result.ok then
                UI.Notify(result.error.message or "Could not block that bodygroup.", "error")
                return
            end
            blocked = result.data.blocked or {}
            renderRows()
            applySearch()
            groupEntry:SetText("")
            subEntry:SetText("")
            UI.Notify("Bodygroup blocked for every player.", "success")
        end)
    end

    renderRows()
    applySearch()

    Core.Request("credits.adminBodygroups", {}, function(result)
        if result.ok and type(result.data) == "table" then
            blocked = result.data.blocked or {}
            renderRows()
            applySearch()
        else
            UI.Notify(result.error and result.error.message or "Could not load blocked bodygroups.", "error")
        end
    end)
end

local function buildCreditShop(page)
    local editable = Shared.can(Priv.CONFIG_EDIT)
    local tabs = UI.Tabs(page)
    tabs:Dock(FILL)

    local catalogPage = vgui.Create("DPanel", tabs)
    catalogPage.Paint = function() end
    tabs:AddSheet("Catalog", catalogPage)

    local playersPage = vgui.Create("DPanel", tabs)
    playersPage.Paint = function() end
    tabs:AddSheet("Players", playersPage)

    local bodygroupsPage = vgui.Create("DPanel", tabs)
    bodygroupsPage.Paint = function() end
    tabs:AddSheet("Bodygroups", bodygroupsPage)

    buildCatalogTab(catalogPage, editable)
    buildPlayersTab(playersPage, editable)
    buildBodygroupsTab(bodygroupsPage, editable)
end

Shared.buildCreditShop = buildCreditShop

-- =========================================================================================================
-- Registration
-- =========================================================================================================

CreditShop.Start(function()
end)
