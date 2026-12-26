-- =========================================================================================================
-- LifeRP / client/weapons/panel.lua
-- Weapon balance panel hosted in the spawnmenu (LifeRP tab) with a fallback standalone frame.
-- Built once per container; selections and slider moves only update the affected controls in place.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Panel = LifeRP.Core.Extend("weapons").To("panel")
local Shared = Panel.Category().Shared

local TAB_NAME = "LifeRP"
local ITEM_NAME = "LifeRPWeaponBalance"
local LEFT_WIDTH = 300
local ROW_HEIGHT = 46
local FIELD_ROW_HEIGHT = 48
local CHART_WIDTH = 380
local TOP_BAR_HEIGHT = 40
local BUTTON_WIDTH = 150

local METRICS = {
    { key = "equip_seconds", label = "Time equipped" },
    { key = "damage", label = "Damage" },
    { key = "shots", label = "Shots" },
    { key = "kills", label = "Kills" },
}

local RANGES = {
    { days = 1, label = "Today" },
    { days = 7, label = "7 days" },
    { days = 30, label = "30 days" },
    { days = 0, label = "All" },
}

local PALETTE = {
    Color(216, 124, 42),
    Color(92, 140, 210),
    Color(96, 180, 110),
    Color(180, 110, 190),
    Color(120, 120, 130),
    Color(200, 180, 80),
}

local CAPABILITY_FOR_FIELD = {
    damage_mult = "damage",
    fire_rate_mult = "fireRate",
    spread_mult = "spread",
    recoil_mult = "recoil",
    clip_mult = "clip",
    reload_mult = "reload",
}

local AUTOMATIC_CHOICES = {
    { label = "Unchanged", value = -1 },
    { label = "Force off", value = 0 },
    { label = "Force on", value = 1 },
}

local S = {
    loaded = false,
    enabled = false,
    entries = {},
    entriesByClass = {},
    rowsByClass = {},
    selectedClass = nil,
    pending = {},
    automaticValue = Shared.AUTOMATIC_UNSET,
    metric = "equip_seconds",
    days = 1,
    usage = nil,
    statusText = "",
    suppressSlider = false,
    applying = false,
    refs = nil,
}

local selectWeapon
local buildPanel

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function theme() return UI.Theme end

local function fmtValue(value)
    if value == nil then return "-" end
    if value == math.floor(value) then return string.format("%d", value) end
    if math.abs(value) < 0.01 then return string.format("%.4f", value) end
    return string.format("%g", value)
end

local function formatMetric(metric, value)
    if metric == "equip_seconds" then
        if value < 3600 then return string.format("%dm", math.floor(value / 60)) end
        return string.format("%.1fh", value / 3600)
    end
    if value >= 1000 then
        local text = string.format("%.1fk", value / 1000)
        return text:gsub("%.0k$", "k")
    end
    return string.format("%d", math.floor(value))
end

local function findEntry(class)
    return S.entriesByClass[class]
end

local function selectedEntry()
    return S.selectedClass and S.entriesByClass[S.selectedClass] or nil
end

local function pendingFromEntry(entry)
    local pending = {}
    local tweak = entry.tweak or Shared.DEFAULT_TWEAK
    for _, definition in ipairs(Shared.FIELD_DEFS) do
        pending[definition.key] = tweak[definition.key]
    end
    return pending
end

local function pendingTweak()
    local tweak = {}
    for _, definition in ipairs(Shared.FIELD_DEFS) do
        tweak[definition.key] = S.pending[definition.key] or 1
    end
    tweak.automatic = S.automaticValue
    return tweak
end

local function capabilityFor(definitionKey, capabilities)
    return capabilities[CAPABILITY_FOR_FIELD[definitionKey]]
end

local function fieldNowText(key, base, applied, mult)
    if key == "damage_mult" then
        if base.damage == nil then return "Not supported by this weapon" end
        return fmtValue(base.damage) .. " → " .. fmtValue(base.damage * mult)
    end
    if key == "fire_rate_mult" then
        if base.rpm ~= nil then return fmtValue(base.rpm) .. " RPM → " .. fmtValue(applied.rpm) .. " RPM" end
        if base.delay ~= nil then return string.format("%.3fs → %.3fs", base.delay, applied.delay) end
        return "Not supported by this weapon"
    end
    if key == "spread_mult" then
        local original = base.spread ~= nil and base.spread or base.cone
        local now = applied.spread ~= nil and applied.spread or applied.cone
        if original == nil then return "Not supported by this weapon" end
        return fmtValue(original) .. " → " .. fmtValue(now)
    end
    if key == "recoil_mult" then
        local keys = { "recoil", "kickUp", "kickDown", "kickHorizontal" }
        for _, name in ipairs(keys) do
            if base[name] ~= nil then return fmtValue(base[name]) .. " → " .. fmtValue(applied[name]) end
        end
        return "Not supported by this weapon"
    end
    if key == "clip_mult" then
        if base.clipSize == nil then return "Not supported by this weapon" end
        return fmtValue(base.clipSize) .. " → " .. fmtValue(applied.clipSize)
    end
    if key == "reload_mult" then
        local original = base.reloadTime ~= nil and base.reloadTime or base.reload
        local now = applied.reloadTime ~= nil and applied.reloadTime or applied.reload
        if original == nil then return "Not supported by this weapon" end
        return string.format("%.2fs → %.2fs", original, now)
    end
    return ""
end

local function rowSubText(entry)
    local text = entry.class
    if not entry.inCatalog then text = text .. " · no catalog item" end
    if entry.purchasable == false then text = text .. " · not purchasable" end
    if not entry.installed then text = text .. " · not installed" end
    return text
end

local function automaticLabel(value)
    for _, choice in ipairs(AUTOMATIC_CHOICES) do
        if choice.value == value then return choice.label end
    end
    return AUTOMATIC_CHOICES[1].label
end

local function setStatus(text)
    S.statusText = text or ""
    if S.refs and IsValid(S.refs.statusLabel) then
        S.refs.statusLabel:SetText(S.statusText)
    end
end

local function refreshFieldLabels()
    local refs = S.refs
    if not refs then return end
    local entry = selectedEntry()
    if not entry then return end
    local applied = Shared.ComputeApplied(entry.base, pendingTweak())
    for _, definition in ipairs(Shared.FIELD_DEFS) do
        local row = refs.sliderRows[definition.key]
        if row then
            row.nowLabel:SetText(fieldNowText(definition.key, entry.base, applied, S.pending[definition.key] or 1))
        end
    end
end

local function refreshEditor()
    local refs = S.refs
    if not refs then return end
    local entry = selectedEntry()
    if not entry then return end

    refs.headerName:SetText(entry.name)
    local info = entry.class
    if entry.inCatalog then info = info .. " · Catalog item: " .. entry.itemId end
    if entry.purchasable == false then info = info .. " · Not purchasable" end
    if not entry.installed then info = info .. " · Class not installed on this server" end
    refs.headerInfo:SetText(info)

    S.suppressSlider = true
    for _, definition in ipairs(Shared.FIELD_DEFS) do
        local row = refs.sliderRows[definition.key]
        row.slider:SetValue(S.pending[definition.key] or 1)
        row.slider:SetEnabled(S.enabled and entry.installed and capabilityFor(definition.key, entry.capabilities))
    end
    refs.automaticCombo:SetValue(automaticLabel(S.automaticValue))
    refs.automaticCombo:SetEnabled(S.enabled and entry.installed and entry.capabilities.automatic)
    S.suppressSlider = false

    refs.applyButton:SetEnabled(S.enabled and entry.installed)
    refs.resetButton:SetEnabled(S.enabled and entry.modified)
    refs.recaptureButton:SetEnabled(S.enabled and entry.modified)
    refreshFieldLabels()
end

local function refreshEnabled()
    local refs = S.refs
    Shared.clientState.enabled = S.enabled
    if not refs then return end
    refs.toggleButton:SetText(S.enabled and "Module: ON" or "Module: OFF")
    refs.toggleButton:SetTone(S.enabled and "primary" or nil)
    refs.toggleButton.LifeRPActive = S.enabled
    refs.bannerLabel:SetVisible(not S.enabled)
    if not S.enabled then setStatus("Module disabled: weapons use their original values and usage is not tracked.") end
    refreshEditor()
end

local function refreshRowPaints()
    for _, rowInfo in pairs(S.rowsByClass) do
        if IsValid(rowInfo.row) then rowInfo.row:InvalidateLayout(true) end
    end
end

local function refreshRow(entry)
    local rowInfo = S.rowsByClass[entry.class]
    if rowInfo then
        rowInfo.subLabel:SetText(rowSubText(entry))
        rowInfo.row:InvalidateLayout(true)
    end
end

local function sortedUsageWeapons()
    local weapons = {}
    if S.usage then
        for _, weapon in ipairs(S.usage.weapons) do weapons[#weapons + 1] = weapon end
    end
    local metric = S.metric
    table.sort(weapons, function(a, b) return (a.totals[metric] or 0) > (b.totals[metric] or 0) end)
    return weapons
end

local function findUsageWeapon(class)
    if not S.usage then return nil end
    for _, weapon in ipairs(S.usage.weapons) do
        if weapon.class == class then return weapon end
    end
    return nil
end

local function refreshChart()
    local refs = S.refs
    if not refs or not IsValid(refs.chart) or not S.usage then return end
    local series = {}
    local selected = S.selectedClass and findUsageWeapon(S.selectedClass) or nil
    if selected then
        series[#series + 1] = {
            label = selected.name,
            color = PALETTE[1],
            primary = true,
            points = selected.series[S.metric],
        }
    end
    local taken = 0
    for _, weapon in ipairs(sortedUsageWeapons()) do
        if weapon.class ~= S.selectedClass and taken < #PALETTE - 1 then
            taken = taken + 1
            series[#series + 1] = {
                label = weapon.name,
                color = PALETTE[taken + 1],
                points = weapon.series[S.metric],
            }
        end
    end
    local metric = S.metric
    refs.chart:SetValueFormatter(function(value) return formatMetric(metric, value) end)
    refs.chart:SetChartData(S.usage.labels, series)
end

local function refreshRanking()
    local refs = S.refs
    if not refs or not IsValid(refs.rankingList) then return end
    refs.rankingList:Clear()
    local weapons = sortedUsageWeapons()
    local total = 0
    local maxValue = 0
    for _, weapon in ipairs(weapons) do
        local value = weapon.totals[S.metric] or 0
        total = total + value
        if value > maxValue then maxValue = value end
    end
    for _, weapon in ipairs(weapons) do
        local value = weapon.totals[S.metric] or 0
        local isSelected = weapon.class == S.selectedClass
        local row = vgui.Create("DPanel", refs.rankingList)
        row:Dock(TOP)
        row:SetTall(26)
        row:DockMargin(0, 0, 0, UI.Spacing.xs)
        row.Paint = function(_, w, h)
            local fill = isSelected and theme().accentDark or theme().panel
            surface.SetDrawColor(fill)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(theme().border)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
            if maxValue > 0 then
                local barColor = isSelected and PALETTE[1] or theme().muted
                surface.SetDrawColor(barColor.r, barColor.g, barColor.b, 160)
                surface.DrawRect(1, h - 5, math.max(1, (w - 2) * value / maxValue), 3)
            end
        end
        local nameLabel = UI.Label(row, weapon.name, "LifeRP.Body")
        nameLabel:Dock(LEFT)
        nameLabel:SetWide(140)
        nameLabel:SetMouseInputEnabled(false)
        local valueText = formatMetric(S.metric, value)
        if total > 0 then
            valueText = valueText .. " · " .. string.format("%.0f%%", value / total * 100)
        end
        local valueLabel = UI.Label(row, valueText, "LifeRP.Body", theme().muted)
        valueLabel:Dock(RIGHT)
        valueLabel:SetWide(110)
        valueLabel:SetMouseInputEnabled(false)
        local class = weapon.class
        row.DoClick = function() selectWeapon(class) end
    end
    refs.rankingList:InvalidateLayout(true)
end

local function refreshChips()
    local refs = S.refs
    if not refs then return end
    for key, button in pairs(refs.metricButtons) do
        button.LifeRPActive = key == S.metric
        button:InvalidateLayout(true)
    end
    for days, button in pairs(refs.rangeButtons) do
        button.LifeRPActive = days == S.days
        button:InvalidateLayout(true)
    end
end

selectWeapon = function(class)
    local entry = findEntry(class)
    if not entry then return end
    S.selectedClass = class
    S.pending = pendingFromEntry(entry)
    if entry.tweak then
        S.automaticValue = entry.tweak.automatic
    else
        S.automaticValue = Shared.AUTOMATIC_UNSET
    end
    setStatus(entry.modified and "Modified. Original values are kept for reset." or "Using original values.")
    refreshRowPaints()
    refreshEditor()
    refreshChart()
    refreshRanking()
end

local function replaceEntry(entry)
    S.entriesByClass[entry.class] = entry
    for index, existing in ipairs(S.entries) do
        if existing.class == entry.class then
            S.entries[index] = entry
            return
        end
    end
    S.entries[#S.entries + 1] = entry
end

local function rebuildListRows()
    local refs = S.refs
    if not refs or not IsValid(refs.list) then return end
    refs.list:Clear()
    S.rowsByClass = {}
    for _, entry in ipairs(S.entries) do
        local captured = entry.class
        local row = vgui.Create("DPanel", refs.list)
        row:Dock(TOP)
        row:SetTall(ROW_HEIGHT)
        row:DockMargin(0, 0, 0, UI.Spacing.xs)
        row.Paint = function(_, w, h)
            local current = findEntry(captured)
            local fill = captured == S.selectedClass and theme().accentDark or theme().panel
            surface.SetDrawColor(fill)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(theme().border)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
            if current and current.modified then
                surface.SetDrawColor(PALETTE[1])
                surface.DrawRect(0, 0, 4, h)
            end
        end
        local nameLabel = UI.Label(row, entry.name, "LifeRP.Subtitle")
        nameLabel:Dock(TOP)
        nameLabel:SetTall(22)
        nameLabel:SetMouseInputEnabled(false)
        local subLabel = UI.Label(row, rowSubText(entry), "LifeRP.Body", theme().muted)
        subLabel:Dock(FILL)
        subLabel:SetMouseInputEnabled(false)
        row.DoClick = function() selectWeapon(captured) end
        S.rowsByClass[captured] = { row = row, subLabel = subLabel }
    end
    refs.list:InvalidateLayout(true)
end

local function requestUsage()
    Core.Request("weapons.usage", { days = S.days }, function(result)
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not load weapon usage.", "error")
            return
        end
        S.usage = result.data
        refreshChart()
        refreshRanking()
    end)
end

local function requestSnapshot()
    Core.Request("weapons.snapshot", {}, function(result)
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not load weapons.", "error")
            return
        end
        S.enabled = result.data.enabled
        Shared.clientState.enabled = S.enabled
        S.entries = result.data.weapons
        S.entriesByClass = {}
        for _, entry in ipairs(S.entries) do S.entriesByClass[entry.class] = entry end
        S.loaded = true
        rebuildListRows()
        if not S.selectedClass or not S.entriesByClass[S.selectedClass] then
            local first = S.entries[1]
            if first then
                selectWeapon(first.class)
            end
        else
            selectWeapon(S.selectedClass)
        end
        refreshEnabled()
        requestUsage()
    end)
end

local function applyEntryResult(result, successText)
    if not result.ok then
        setStatus(result.error and result.error.message or "The change was not applied.")
        UI.Notify(result.error and result.error.message or "The change was not applied.", "error")
        return
    end
    local entry = result.data.entry
    replaceEntry(entry)
    refreshRow(entry)
    if entry.class == S.selectedClass then
        selectWeapon(entry.class)
    end
    setStatus(successText)
    UI.Notify(successText, "success")
end

local function sendApply()
    if S.applying then return end
    local entry = selectedEntry()
    if not entry then return end
    local tweak = pendingTweak()
    S.applying = true
    Core.Request("weapons.apply", {
        weaponClass = entry.class,
        damageMult = tweak.damage_mult,
        fireRateMult = tweak.fire_rate_mult,
        spreadMult = tweak.spread_mult,
        recoilMult = tweak.recoil_mult,
        clipMult = tweak.clip_mult,
        reloadMult = tweak.reload_mult,
        automatic = tweak.automatic,
    }, function(result)
        S.applying = false
        applyEntryResult(result, "Applied to " .. entry.name .. ".")
    end)
end

local function openStandalone()
    if S.standaloneFrame and IsValid(S.standaloneFrame) then S.standaloneFrame:Remove() end
    local frame = UI.Frame("Weapon balance", 1150, 660)
    S.standaloneFrame = frame
    buildPanel(frame)
end

buildPanel = function(container)
    local refs = {}
    S.refs = refs

    local root = vgui.Create("DPanel", container)
    root:Dock(FILL)
    root.Paint = function() end
    refs.root = root

    local top = vgui.Create("DPanel", root)
    top:Dock(TOP)
    top:SetTall(TOP_BAR_HEIGHT)
    top:DockMargin(0, 0, 0, UI.Spacing.sm)
    top.Paint = function(_, w, h)
        surface.SetDrawColor(theme().panel)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(theme().border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end

    local toggleButton = UI.Button(top, "Module: ON", function()
        local nextValue = not S.enabled
        Core.Request("weapons.settings", { enabled = nextValue }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not change the module state.", "error")
                return
            end
            S.enabled = result.data.enabled
            setStatus(S.enabled and "Module enabled: tweaks and tracking are live." or "")
            refreshEnabled()
            UI.Notify(S.enabled and "Weapon balance module enabled." or "Weapon balance module disabled.", "success")
        end)
    end, "primary")
    toggleButton:Dock(LEFT)
    toggleButton:SetWide(BUTTON_WIDTH)
    refs.toggleButton = toggleButton

    local banner = UI.Label(top, "Module disabled: weapons use their original values and usage is not tracked.", "LifeRP.Body", theme().danger)
    banner:Dock(FILL)
    banner:DockMargin(UI.Spacing.sm, 0, UI.Spacing.sm, 0)
    refs.bannerLabel = banner

    local resetStatsButton = UI.Button(top, "Reset stats", function()
        UI.ConfirmAction(root, "Reset all weapon usage statistics? This cannot be undone.", function()
            Core.Request("weapons.resetUsage", {}, function(result)
                if not result.ok then
                    UI.Notify(result.error and result.error.message or "Could not reset statistics.", "error")
                    return
                end
                UI.Notify("Weapon statistics reset.", "success")
                requestUsage()
            end)
        end, { title = "Reset statistics", confirm = "Reset", danger = true })
    end, "danger")
    resetStatsButton:Dock(RIGHT)
    resetStatsButton:SetWide(BUTTON_WIDTH)
    refs.resetStatsButton = resetStatsButton

    local body = vgui.Create("DPanel", root)
    body:Dock(FILL)
    body.Paint = function() end

    local left = vgui.Create("DPanel", body)
    left:Dock(LEFT)
    left:SetWide(LEFT_WIDTH)
    left:DockMargin(0, 0, UI.Spacing.sm, 0)
    left.Paint = function() end

    local search = UI.TextEntry(left)
    search:Dock(TOP)
    search:SetTall(32)
    search:DockMargin(0, 0, 0, UI.Spacing.sm)
    search:SetPlaceholderText("Search weapons...")
    search.OnTextChanged = function(self)
        local text = string.lower(self:GetValue() or "")
        for class, rowInfo in pairs(S.rowsByClass) do
            local entry = findEntry(class)
            local haystack = string.lower((entry and entry.name or "") .. " " .. class)
            rowInfo.row:SetVisible(text == "" or string.find(haystack, text, 1, true) ~= nil)
        end
    end

    local scroll = UI.Scroll(left)
    scroll:Dock(FILL)
    refs.list = UI.FillScroll(scroll)

    local right = vgui.Create("DPanel", body)
    right:Dock(FILL)
    right.Paint = function() end

    local headerName = UI.Label(right, "", "LifeRP.Subtitle")
    headerName:Dock(TOP)
    headerName:SetTall(24)
    refs.headerName = headerName

    local headerInfo = UI.Label(right, "", "LifeRP.Body", theme().muted)
    headerInfo:Dock(TOP)
    headerInfo:SetTall(18)
    headerInfo:DockMargin(0, 0, 0, UI.Spacing.sm)
    refs.headerInfo = headerInfo

    local slidersCard = vgui.Create("LifeRP.Card", right)
    slidersCard:Dock(TOP)
    slidersCard:SetTall(#Shared.FIELD_DEFS * FIELD_ROW_HEIGHT + 44)
    slidersCard:DockMargin(0, 0, 0, UI.Spacing.sm)
    refs.sliderRows = {}

    for _, definition in ipairs(Shared.FIELD_DEFS) do
        local key = definition.key
        local rowPanel = vgui.Create("DPanel", slidersCard)
        rowPanel:Dock(TOP)
        rowPanel:SetTall(FIELD_ROW_HEIGHT)
        rowPanel.Paint = function() end

        local titleLabel = UI.Label(rowPanel, definition.label, "LifeRP.Body")
        titleLabel:Dock(TOP)
        titleLabel:SetTall(18)
        titleLabel:SetMouseInputEnabled(false)

        local nowLabel = UI.Label(rowPanel, "", "LifeRP.Body", theme().muted)
        nowLabel:Dock(RIGHT)
        nowLabel:SetWide(230)
        nowLabel:SetMouseInputEnabled(false)

        local slider = vgui.Create("DNumSlider", rowPanel)
        slider:Dock(FILL)
        slider:SetText("")
        slider:SetMinMax(definition.min, definition.max)
        slider:SetDecimals(definition.decimals)
        slider:SetValue(1)
        slider.OnValueChanged = function(_, value)
            if S.suppressSlider then return end
            S.pending[key] = value
            refreshFieldLabels()
        end
        if slider.Label then slider.Label:SetVisible(false) end
        refs.sliderRows[key] = { slider = slider, nowLabel = nowLabel, titleLabel = titleLabel }
    end

    local automaticRow = vgui.Create("DPanel", slidersCard)
    automaticRow:Dock(TOP)
    automaticRow:SetTall(36)
    automaticRow.Paint = function() end
    local automaticLabel = UI.Label(automaticRow, "Automatic", "LifeRP.Body")
    automaticLabel:Dock(LEFT)
    automaticLabel:SetWide(120)
    automaticLabel:SetMouseInputEnabled(false)
    local automaticCombo = UI.ComboBox(automaticRow)
    automaticCombo:Dock(FILL)
    for _, choice in ipairs(AUTOMATIC_CHOICES) do
        automaticCombo:AddChoice(choice.label, choice.value)
    end
    automaticCombo:SetValue(AUTOMATIC_CHOICES[1].label)
    automaticCombo.OnSelect = function(_, _, _, value)
        S.automaticValue = value
    end
    refs.automaticCombo = automaticCombo

    local buttons = UI.Toolbar(right)
    buttons:DockMargin(0, 0, 0, UI.Spacing.xs)
    local applyButton = UI.Button(buttons, "Apply", sendApply, "primary")
    applyButton:SetWide(BUTTON_WIDTH)
    refs.applyButton = applyButton
    local resetButton = UI.Button(buttons, "Reset weapon", function()
        local entry = selectedEntry()
        if not entry then return end
        UI.ConfirmAction(root, "Reset " .. entry.name .. " to its original values?", function()
            Core.Request("weapons.reset", { weaponClass = entry.class }, function(result)
                applyEntryResult(result, entry.name .. " reset to original values.")
            end)
        end, { title = "Reset weapon", confirm = "Reset", danger = true })
    end)
    resetButton:SetWide(BUTTON_WIDTH)
    refs.resetButton = resetButton
    local recaptureButton = UI.Button(buttons, "Recapture base", function()
        local entry = selectedEntry()
        if not entry then return end
        Core.Request("weapons.recapture", { weaponClass = entry.class }, function(result)
            applyEntryResult(result, "Base values recaptured for " .. entry.name .. ".")
        end)
    end)
    recaptureButton:SetWide(BUTTON_WIDTH)
    refs.recaptureButton = recaptureButton

    local statusLabel = UI.Label(right, "", "LifeRP.Body", theme().muted)
    statusLabel:Dock(TOP)
    statusLabel:SetTall(20)
    refs.statusLabel = statusLabel

    local chartCard = vgui.Create("LifeRP.Card", right)
    chartCard:Dock(FILL)
    chartCard.Paint = function(panel, w, h)
        surface.SetDrawColor(theme().panel)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(theme().border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end

    local chips = vgui.Create("DPanel", chartCard)
    chips:Dock(TOP)
    chips:SetTall(32)
    chips.Paint = function() end

    refs.metricButtons = {}
    for _, metric in ipairs(METRICS) do
        local key = metric.key
        local button = UI.Button(chips, metric.label, function()
            S.metric = key
            refreshChips()
            refreshChart()
            refreshRanking()
        end)
        button:SetWide(24 + string.len(metric.label) * 8)
        refs.metricButtons[key] = button
    end

    refs.rangeButtons = {}
    for _, range in ipairs(RANGES) do
        local days = range.days
        local button = UI.Button(chips, range.label, function()
            S.days = days
            refreshChips()
            requestUsage()
        end)
        button:Dock(RIGHT)
        button:DockMargin(UI.Spacing.xs, 0, 0, 0)
        button:SetWide(24 + string.len(range.label) * 8)
        refs.rangeButtons[days] = button
    end

    local chartArea = vgui.Create("DPanel", chartCard)
    chartArea:Dock(FILL)
    chartArea.Paint = function() end

    local chart = vgui.Create("LifeRP.WeaponChart", chartArea)
    chart:Dock(LEFT)
    chart:SetWide(CHART_WIDTH)
    chart:DockMargin(0, 0, UI.Spacing.sm, 0)
    refs.chart = chart

    local rankingScroll = UI.Scroll(chartArea)
    rankingScroll:Dock(FILL)
    refs.rankingList = UI.FillScroll(rankingScroll)

    if S.loaded then
        rebuildListRows()
        if S.selectedClass and findEntry(S.selectedClass) then
            selectWeapon(S.selectedClass)
        end
        refreshEnabled()
        refreshChips()
        refreshChart()
        refreshRanking()
    else
        refreshEnabled()
        requestSnapshot()
    end
end

local function adminLocal()
    local ply = LocalPlayer()
    return IsValid(ply) and (ply:IsAdmin() or ply:IsSuperAdmin())
end

local function alreadyAdded()
    for _, tab in ipairs(spawnmenu.GetTools()) do
        for _, category in ipairs(tab.Items) do
            for _, item in ipairs(category) do
                if item.ItemName == ITEM_NAME then return true end
            end
        end
    end
    return false
end

local function populateSpawnMenu()
    if not adminLocal() then return end
    if alreadyAdded() then return end
    spawnmenu.AddToolTab(TAB_NAME, TAB_NAME, "icon16/wrench.png")
    spawnmenu.AddToolMenuOption(TAB_NAME, "Admin", ITEM_NAME, "Weapon balance", "", "", function(pnl)
        buildPanel(pnl)
    end)
end

local function onChanged(data)
    if data.enabled ~= nil then
        S.enabled = data.enabled
        Shared.clientState.enabled = S.enabled
        refreshEnabled()
    end
    if data.entry then
        replaceEntry(data.entry)
        refreshRow(data.entry)
        if data.entry.class == S.selectedClass then
            selectWeapon(data.entry.class)
        end
    end
    if data.usageReset then
        requestUsage()
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Panel.Start(function()
    Panel.Hook("PopulateToolMenu", populateSpawnMenu)
    -- If the spawnmenu was already created before this module started, populate it now and rebuild once.
    if IsValid(g_SpawnMenu) then
        populateSpawnMenu()
        RunConsoleCommand("spawnmenu_reload")
    end
    Panel.Hook("SpawnMenuOpened", function()
        if adminLocal() then spawnmenu.ActivateTool(ITEM_NAME) end
    end)
    Panel.OnPush("weapons.changed", onChanged)
    Panel.OnPush("weapons.open", function()
        openStandalone()
    end)
end)
