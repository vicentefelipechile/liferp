-- =========================================================================================================
-- LifeRP / client/inventory_panel/bodygroups.lua
-- Appearance section of the inventory: bodygroup choices for the worn playermodel (job or credit shop).
-- =========================================================================================================
-- =========================================================================================================
-- Imports
-- =========================================================================================================
local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local Bodygroups = LifeRP.Core.Extend("inventory_panel").To("bodygroups")
local Shared = Bodygroups.Category().Shared

local GROUP_BLOCK_H = 48
local BUTTON_H = 28
local COLLAPSED_H = 40
local PANEL_MAX_H = 212
local PANEL_PAD = 8

local combosByGroup = {}
local headerButton = nil
local bodyHost = nil
local groupCount = 0

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function stateSignature(data)
    local parts = { data.model or "" }
    for _, group in ipairs(data.groups or {}) do
        local options = {}
        for _, option in ipairs(group.options or {}) do options[#options + 1] = tostring(option.id) end
        parts[#parts + 1] = tostring(group.id) .. ":" .. table.concat(options, ",")
    end
    return table.concat(parts, "|")
end

local function syncSelection()
    local data = Shared.Inv.bodygroupsState
    if type(data) ~= "table" then return end
    for _, group in ipairs(data.groups or {}) do
        local combo = combosByGroup[group.id]
        if IsValid(combo) then
            local text = nil
            for _, option in ipairs(group.options or {}) do
                if option.id == group.current then text = option.name end
            end
            if not text and group.options and group.options[1] then text = group.options[1].name end
            if text then combo:SetValue(text) end
        end
    end
end

local function chooseBodygroup(groupId, subId)
    local modelPanel = Shared.Inv.model
    if IsValid(modelPanel) and IsValid(modelPanel.Entity) then
        modelPanel.Entity:SetBodygroup(groupId, subId)
    end
    Core.Request("credits.bodygroupSet", { group = groupId, sub = subId }, function(result)
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not change that bodygroup.", "error")
            Shared.RequestBodygroups()
            return
        end
        Shared.Inv.bodygroupsState = result.data
        syncSelection()
    end)
end

local function panelTallFor()
    if not Shared.Inv.bodygroupExpanded then return COLLAPSED_H end
    return math.min(COLLAPSED_H + groupCount * GROUP_BLOCK_H, PANEL_MAX_H)
end

local function applyExpanded()
    local expanded = Shared.Inv.bodygroupExpanded == true
    if IsValid(headerButton) then
        headerButton:SetText(expanded and "Appearance  -" or "Appearance  +")
    end
    if IsValid(bodyHost) then bodyHost:SetVisible(expanded) end
    local panel = Shared.Inv.bodygroupPanel
    if IsValid(panel) then
        panel:SetTall(panelTallFor())
        panel:InvalidateLayout(true)
        local parent = panel:GetParent()
        if IsValid(parent) then parent:InvalidateLayout(true) end
    end
end

local function buildSection()
    local panel = Shared.Inv.bodygroupPanel
    if not IsValid(panel) then return end
    panel:Clear()
    combosByGroup = {}
    headerButton = nil
    bodyHost = nil
    groupCount = 0

    local data = Shared.Inv.bodygroupsState
    local groups = type(data) == "table" and (data.groups or {}) or {}
    if #groups == 0 then
        panel:SetVisible(false)
        panel:SetTall(0)
        return
    end
    groupCount = #groups

    panel:SetVisible(true)
    headerButton = UI.Button(panel, "Appearance  +", function()
        Shared.Inv.bodygroupExpanded = not (Shared.Inv.bodygroupExpanded == true)
        applyExpanded()
    end)
    headerButton:Dock(TOP)
    headerButton:SetTall(BUTTON_H)
    headerButton:DockMargin(PANEL_PAD, PANEL_PAD / 2, PANEL_PAD, UI.Spacing.xs)

    bodyHost = vgui.Create("DPanel", panel)
    bodyHost:Dock(FILL)
    bodyHost:DockMargin(PANEL_PAD, 0, PANEL_PAD, PANEL_PAD)
    bodyHost.Paint = function() end

    local scroll = UI.Scroll(bodyHost)
    scroll:Dock(FILL)
    local content = UI.FillScroll(scroll)

    for _, group in ipairs(groups) do
        local host = vgui.Create("DPanel", content)
        host:Dock(TOP)
        host:SetTall(GROUP_BLOCK_H)
        host:DockMargin(0, 0, 0, UI.Spacing.xs)
        host.Paint = function() end

        local label = UI.Label(host, group.name or ("Group " .. tostring(group.id)), "LifeRP.Small", UI.Theme.muted)
        label:Dock(TOP)
        label:SetTall(16)

        local combo = UI.ComboBox(host)
        combo:Dock(TOP)
        combo:SetTall(26)
        for _, option in ipairs(group.options or {}) do
            combo:AddChoice(option.name, option.id)
        end
        local groupId = group.id
        combo.OnSelect = function(_, _, _, subId)
            chooseBodygroup(groupId, subId)
        end
        combosByGroup[group.id] = combo
    end

    syncSelection()
    applyExpanded()
end

local function refreshBodygroups()
    local data = Shared.Inv.bodygroupsState
    if type(data) ~= "table" then
        Shared.RequestBodygroups()
        return
    end
    local signature = stateSignature(data)
    if signature ~= Shared.Inv.bodygroupKey then
        Shared.Inv.bodygroupKey = signature
        buildSection()
    else
        syncSelection()
    end
end

local function requestBodygroups()
    Core.Request("credits.bodygroups", {}, function(result)
        if not result.ok or type(result.data) ~= "table" then return end
        Shared.Inv.bodygroupsState = result.data
        if IsValid(Shared.Inv.frame) then
            local ply = LocalPlayer()
            if IsValid(ply) and IsValid(Shared.Inv.model) and Shared.Inv.model:GetModel() ~= ply:GetModel() then
                Shared.ApplyPlayerModel(Shared.Inv.model)
            end
            refreshBodygroups()
        end
    end)
end

Shared.RefreshBodygroups = refreshBodygroups
Shared.RequestBodygroups = requestBodygroups

-- =========================================================================================================
-- Registration
-- =========================================================================================================
Bodygroups.Start(function()
    Bodygroups.OnPush("credits.bodygroups", function(data)
        if type(data) ~= "table" then return end
        Shared.Inv.bodygroupsState = data
        if not IsValid(Shared.Inv.frame) then return end
        local ply = LocalPlayer()
        if IsValid(ply) and IsValid(Shared.Inv.model) and Shared.Inv.model:GetModel() ~= ply:GetModel() then
            Shared.ApplyPlayerModel(Shared.Inv.model)
        end
        refreshBodygroups()
    end)

    Bodygroups.OnCleanup(function()
        Shared.Inv.bodygroupsState = nil
        Shared.Inv.bodygroupKey = nil
        Shared.Inv.bodygroupExpanded = false
        combosByGroup = {}
        headerButton = nil
        bodyHost = nil
        groupCount = 0
    end)
end)
