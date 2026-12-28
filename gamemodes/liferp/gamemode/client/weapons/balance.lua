-- =========================================================================================================
-- LifeRP / client/weapons/balance.lua
-- Weapon balance page for the spawnmenu LifeRP tab, built with the sandbox control panel helpers (DForm):
-- convar-driven NumSliders, combo, checkbox and buttons inside the tool control panel.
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

local Balance = LifeRP.Core.Extend("weapons").To("balance")
local Shared = Balance.Category().Shared

local TAB_NAME = "LifeRP"
local ITEM_NAME = "LifeRPWeaponBalance"
local LIST_HEIGHT = 220
local CONTROL_HEIGHT = 24

local CVAR_PREFIX = "liferp_wb_"
local CVAR_AUTOMATIC = CVAR_PREFIX .. "automatic"
local CVAR_ENABLED = CVAR_PREFIX .. "enabled"
local CVAR_AMMO = CVAR_PREFIX .. "ammo"
local CVAR_SECONDARY_AMMO = CVAR_PREFIX .. "secondary_ammo"
local AMMO_KEEP_LABEL = "Keep original"

local CAPABILITY_FOR_FIELD = {
    damage_mult = "damage",
    fire_rate_mult = "fireRate",
    spread_mult = "spread",
    recoil_mult = "recoil",
    clip_mult = "clip",
    reload_mult = "reload",
    secondary_damage_mult = "secondaryDamage",
    force_mult = "force",
    pellets_mult = "pellets",
    range_mult = "range",
    special_mult = "special",
    cso_damage_mult = "csoDamage",
    blast_damage_mult = "blastDamage",
    blast_radius_mult = "blastRadius",
    cso_secondary_mult = "csoSecondary",
    special_cost_mult = "specialCost",
    ammo = "ammo",
    secondary_ammo = "secondaryAmmo",
}

local AUTOMATIC_CHOICES = {
    { label = "Unchanged", value = -1 },
    { label = "Force off", value = 0 },
    { label = "Force on", value = 1 },
}

local CVAR = {}

local S = {
    loaded = false,
    enabled = false,
    entries = {},
    entriesByClass = {},
    linesByClass = {},
    selectedClass = nil,
    ammoTypes = {},
    ammoCombosFilled = false,
    pendingClass = nil,
    suppressHeldOnce = false,
    applying = false,
    refs = nil,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function adminLocal()
    local ply = LocalPlayer()
    return IsValid(ply) and (ply:IsAdmin() or ply:IsSuperAdmin())
end

local function findEntry(class)
    return S.entriesByClass[class]
end

local function selectedEntry()
    if not S.selectedClass then return nil end
    return findEntry(S.selectedClass)
end

local function capabilityFor(definitionKey, capabilities)
    return capabilities[CAPABILITY_FOR_FIELD[definitionKey]]
end

local function fmtValue(value)
    if value == nil then return "-" end
    if value == math.floor(value) then return string.format("%d", value) end
    if math.abs(value) < 0.01 then return string.format("%.4f", value) end
    return string.format("%g", value)
end

local function baseValuesText(base)
    local parts = {}
    if base.damage ~= nil then parts[#parts + 1] = "Damage: " .. fmtValue(base.damage) end
    if base.rpm ~= nil then
        parts[#parts + 1] = "RPM: " .. fmtValue(base.rpm)
    elseif base.delay ~= nil then
        parts[#parts + 1] = "Delay: " .. string.format("%.3fs", base.delay)
    end
    if base.clipSize ~= nil then parts[#parts + 1] = "Clip: " .. fmtValue(base.clipSize) end
    local spread = base.spread ~= nil and base.spread or base.cone
    if spread ~= nil then parts[#parts + 1] = "Spread: " .. fmtValue(spread) end
    local reload = base.reloadTime ~= nil and base.reloadTime or base.reload
    if reload ~= nil then parts[#parts + 1] = "Reload: " .. string.format("%.2fs", reload) end
    if base.ammo ~= nil then parts[#parts + 1] = "Ammo: " .. base.ammo end
    if #parts == 0 then return "No base values probed for this class" end
    return "Base values — " .. table.concat(parts, " · ")
end

local function setStatus(text)
    if S.refs and IsValid(S.refs.statusLabel) then
        S.refs.statusLabel:SetText(text or "")
    end
end

local function setSliderEnabled(slider, enabled)
    slider:SetEnabled(enabled)
    slider.Slider:SetEnabled(enabled)
    slider.Scratch:SetEnabled(enabled)
    slider.TextArea:SetEnabled(enabled)
end

local function syncEnabledConvar()
    CVAR.enabled:SetInt(S.enabled and 1 or 0)
end

local function refreshEnabledStates()
    local refs = S.refs
    if not refs then return end
    local entry = selectedEntry()

    local canEdit = false
    if S.enabled and entry and entry.installed then canEdit = true end

    for _, definition in ipairs(Shared.FIELD_DEFS) do
        setSliderEnabled(refs.sliders[definition.key], canEdit and capabilityFor(definition.key, entry.capabilities))
    end
    refs.combo:SetEnabled(canEdit and entry.capabilities.automatic)
    refs.ammoCombo:SetEnabled(canEdit and capabilityFor("ammo", entry.capabilities))
    refs.secondaryAmmoCombo:SetEnabled(canEdit and capabilityFor("secondary_ammo", entry.capabilities))
    refs.applyButton:SetEnabled(canEdit)
    refs.resetButton:SetEnabled(S.enabled and entry ~= nil and entry.modified)
    refs.recaptureButton:SetEnabled(S.enabled and entry ~= nil and entry.modified)
end

local function loadEntry(entry)
    local tweak = entry.tweak or Shared.DEFAULT_TWEAK
    for _, definition in ipairs(Shared.FIELD_DEFS) do
        CVAR[definition.key]:SetFloat(tweak[definition.key] or 1)
    end
    CVAR.automatic:SetString(tostring(entry.tweak and entry.tweak.automatic or Shared.AUTOMATIC_UNSET))
    CVAR.ammo:SetString(tweak.ammo)
    CVAR.secondary_ammo:SetString(tweak.secondary_ammo)

    local refs = S.refs
    if not refs then return end
    refs.headerLabel:SetText(entry.name .. " (" .. entry.class .. ")")
    refs.valuesLabel:SetText(baseValuesText(entry.base))
    if not entry.installed then
        refs.infoLabel:SetText("Class not installed on this server")
    elseif entry.modified then
        refs.infoLabel:SetText("Modified")
    else
        refs.infoLabel:SetText("Using original values")
    end
end

local function selectWeapon(class)
    local entry = findEntry(class)
    if not entry then return end
    S.selectedClass = class
    loadEntry(entry)
    for lineClass, line in pairs(S.linesByClass) do
        if IsValid(line) then line:SetSelected(lineClass == class) end
    end
    setStatus(entry.modified and "Modified. Original values are kept for reset." or "Using original values.")
    refreshEnabledStates()
end

local function heldWeaponClass()
    local ply = LocalPlayer()
    if not IsValid(ply) then return nil end
    local weapon = ply:GetActiveWeapon()
    if not IsValid(weapon) then return nil end
    return weapon:GetClass()
end

local function firstInstalledClass()
    for _, entry in ipairs(S.entries) do
        if entry.installed then return entry.class end
    end
    return nil
end

-- A class queued by the spawnmenu weapon icon menu wins first; then the
-- weapon currently held; then the previous selection and the default entry.
local function pickInitialClass()
    if S.pendingClass then
        local pending = S.pendingClass
        S.pendingClass = nil
        S.suppressHeldOnce = false
        if findEntry(pending) then return pending end
        UI.Notify("That weapon is not in the balance list.", "error")
    end
    local held = heldWeaponClass()
    if held and held ~= S.selectedClass and findEntry(held) then return held end
    if S.selectedClass and findEntry(S.selectedClass) then return S.selectedClass end
    local first = firstInstalledClass()
    if not first and S.entries[1] then first = S.entries[1].class end
    return first
end

local function fillAmmoCombos()
    local refs = S.refs
    if not refs or S.ammoCombosFilled then return end
    S.ammoCombosFilled = true
    for _, name in ipairs(S.ammoTypes) do
        refs.ammoCombo:AddChoice(name, name)
        refs.secondaryAmmoCombo:AddChoice(name, name)
    end
end

local function fillList()
    local refs = S.refs
    if not refs then return end
    refs.list:Clear()
    S.linesByClass = {}
    for _, entry in ipairs(S.entries) do
        local line = refs.list:AddLine(entry.name, entry.class, entry.modified and "modified" or "")
        line.WeaponClass = entry.class
        S.linesByClass[entry.class] = line
    end
end

local function replaceEntry(entry)
    S.entriesByClass[entry.class] = entry
    local found = false
    for index, existing in ipairs(S.entries) do
        if existing.class == entry.class then
            S.entries[index] = entry
            found = true
            break
        end
    end
    if not found then S.entries[#S.entries + 1] = entry end
    local line = S.linesByClass[entry.class]
    if IsValid(line) then line:SetValue(3, entry.modified and "modified" or "") end
end

local function requestSnapshot()
    Core.Request("weapons.snapshot", {}, function(result)
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not load weapons.", "error")
            return
        end
        S.enabled = result.data.enabled
        S.entries = result.data.weapons
        S.ammoTypes = result.data.ammoTypes
        S.entriesByClass = {}
        for _, entry in ipairs(S.entries) do S.entriesByClass[entry.class] = entry end
        S.loaded = true
        fillList()
        fillAmmoCombos()
        local first = pickInitialClass()
        if first then selectWeapon(first) end
        syncEnabledConvar()
        refreshEnabledStates()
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
    if entry.class == S.selectedClass then selectWeapon(entry.class) end
    setStatus(successText)
    UI.Notify(successText, "success")
end

local function sendApply()
    if S.applying then return end
    local entry = selectedEntry()
    if not entry then return end
    local payload = {
        weaponClass = entry.class,
        automatic = tonumber(CVAR.automatic:GetString()),
        ammo = CVAR.ammo:GetString(),
        secondaryAmmo = CVAR.secondary_ammo:GetString(),
    }
    for _, mapping in ipairs(Shared.FIELD_CLIENT_KEYS) do
        payload[mapping.client] = CVAR[mapping.key]:GetFloat()
    end
    S.applying = true
    Core.Request("weapons.apply", payload, function(result)
        S.applying = false
        applyEntryResult(result, "Applied to " .. entry.name .. ".")
    end)
end

local function toggleModuleFromCheck(want)
    if want == S.enabled then return end
    local text = want
        and "Enable the module? Stored tweaks and usage tracking become active on all weapons."
        or "Disable the module? All weapons return to their original values and usage tracking stops."
    Derma_Query(text, want and "Enable module" or "Disable module", want and "Enable" or "Disable", function()
        Core.Request("weapons.settings", { enabled = want }, function(result)
            if not result.ok then
                syncEnabledConvar()
                UI.Notify(result.error and result.error.message or "Could not change the module state.", "error")
                return
            end
            S.enabled = result.data.enabled
            syncEnabledConvar()
            refreshEnabledStates()
            UI.Notify(S.enabled and "Weapon balance module enabled." or "Weapon balance module disabled.", "success")
        end)
    end, "Cancel", function()
        syncEnabledConvar()
    end)
end

local function onChanged(data)
    if data.enabled ~= nil then
        S.enabled = data.enabled
        syncEnabledConvar()
        refreshEnabledStates()
    end
    if data.entry then
        replaceEntry(data.entry)
        if data.entry.class == S.selectedClass then selectWeapon(data.entry.class) end
    end
end

-- Queued by the weapon icon context menu: pickInitialClass consumes the
-- pending class when the snapshot or the built panel resolves the selection.
local function openAndSelect(class)
    S.pendingClass = class
    S.suppressHeldOnce = true
    if IsValid(g_SpawnMenu) and not g_SpawnMenu:IsVisible() then
        hook.Call("OnSpawnMenuOpen", GAMEMODE)
    end
    spawnmenu.ActivateTool(ITEM_NAME)
    if S.loaded then
        timer.Simple(0, function()
            S.suppressHeldOnce = false
            if S.pendingClass and findEntry(S.pendingClass) then
                local pending = S.pendingClass
                S.pendingClass = nil
                selectWeapon(pending)
            end
        end)
    end
end

-- On menu open the panel follows the weapon in hand, unless this open came
-- from the explicit Editar arma action (suppressHeldOnce).
local function trySelectHeld()
    if S.suppressHeldOnce then
        S.suppressHeldOnce = false
        return
    end
    local refs = S.refs
    if not refs or not IsValid(refs.container) then return end
    if spawnmenu.ActiveControlPanel() ~= refs.container then return end
    local held = heldWeaponClass()
    if not held or held == S.selectedClass then return end
    if findEntry(held) then selectWeapon(held) end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildPanel(container)
    if not adminLocal() then
        local denied = vgui.Create("DLabel")
        denied:SetText("Weapon balance is available to admins only.")
        container:AddPanel(denied)
        return
    end

    local refs = {}
    S.refs = refs
    refs.container = container
    refs.sliders = {}

    refs.headerLabel = container:Help("Select a weapon to edit its balance multipliers.")

    local filter = vgui.Create("DTextEntry")
    filter:Dock(TOP)
    filter:SetTall(CONTROL_HEIGHT)
    filter:SetPlaceholderText("Filter weapons...")
    filter.OnTextChanged = function(self)
        local text = string.lower(self:GetValue() or "")
        for class, line in pairs(S.linesByClass) do
            local entry = findEntry(class)
            local haystack = string.lower((entry and entry.name or "") .. " " .. class)
            line:SetVisible(text == "" or string.find(haystack, text, 1, true) ~= nil)
        end
    end
    container:AddPanel(filter)
    refs.filter = filter

    local list = vgui.Create("DListView")
    list:Dock(TOP)
    list:SetTall(LIST_HEIGHT)
    list:SetMultiSelect(false)
    list:AddColumn("Weapon")
    list:AddColumn("Class")
    list:AddColumn("State")
    list.OnRowSelected = function(_, _, line)
        selectWeapon(line.WeaponClass)
    end
    container:AddPanel(list)
    refs.list = list

    refs.infoLabel = container:Help("")
    refs.valuesLabel = container:Help("")

    for _, definition in ipairs(Shared.FIELD_DEFS) do
        local slider = container:NumSlider(definition.label, CVAR_PREFIX .. definition.key, definition.min, definition.max, definition.decimals)
        refs.sliders[definition.key] = slider
    end

    local combo = container:ComboBox("Automatic", CVAR_AUTOMATIC)
    for _, choice in ipairs(AUTOMATIC_CHOICES) do
        combo:AddChoice(choice.label, choice.value)
    end
    combo:SetValue(AUTOMATIC_CHOICES[1].label)
    refs.combo = combo

    local ammoCombo = container:ComboBox("Ammo type", CVAR_AMMO)
    ammoCombo:AddChoice(AMMO_KEEP_LABEL, "")
    ammoCombo:SetValue(AMMO_KEEP_LABEL)
    refs.ammoCombo = ammoCombo

    local secondaryAmmoCombo = container:ComboBox("Secondary ammo type", CVAR_SECONDARY_AMMO)
    secondaryAmmoCombo:AddChoice(AMMO_KEEP_LABEL, "")
    secondaryAmmoCombo:SetValue(AMMO_KEEP_LABEL)
    refs.secondaryAmmoCombo = secondaryAmmoCombo

    -- Apply is the primary action; reset and recapture sit below it and confirm first.
    refs.applyButton = container:Button("Apply")
    refs.applyButton.DoClick = sendApply

    refs.resetButton = container:Button("Reset weapon")
    refs.resetButton.DoClick = function()
        local entry = selectedEntry()
        if not entry then return end
        Derma_Query("Reset " .. entry.name .. " to its original values?", "Reset weapon", "Reset", function()
            Core.Request("weapons.reset", { weaponClass = entry.class }, function(result)
                applyEntryResult(result, entry.name .. " reset to original values.")
            end)
        end, "Cancel")
    end

    refs.recaptureButton = container:Button("Recapture base")
    refs.recaptureButton.DoClick = function()
        local entry = selectedEntry()
        if not entry then return end
        Derma_Query("Recapture the base values of " .. entry.name .. " from the current SWEP? Stored originals will be replaced.", "Recapture base", "Recapture", function()
            Core.Request("weapons.recapture", { weaponClass = entry.class }, function(result)
                applyEntryResult(result, "Base values recaptured for " .. entry.name .. ".")
            end)
        end, "Cancel")
    end

    refs.statusLabel = container:Help("")

    -- Global switch last, set apart from the per-weapon actions above.
    local enabledCheck = container:CheckBox("Enable weapon balance module", CVAR_ENABLED)
    enabledCheck.OnChange = function(_, value)
        toggleModuleFromCheck(value)
    end
    refs.enabledCheck = enabledCheck

    if S.loaded then
        fillList()
        fillAmmoCombos()
        local first = pickInitialClass()
        if first then selectWeapon(first) end
        syncEnabledConvar()
        refreshEnabledStates()
    else
        syncEnabledConvar()
        refreshEnabledStates()
        requestSnapshot()
    end

    container:InvalidateLayout(true)
end

-- The tab is always created: these hooks run while the gamemode loads, before
-- LocalPlayer exists, so gating on admin here would lose the tab for the session.
-- The server revalidates admin on every weapons action; buildPanel only hides
-- the editor from non-admins.
local function addToolTab()
    spawnmenu.AddToolTab(TAB_NAME, TAB_NAME, "icon16/wrench.png")
end

local function populateToolMenu()
    spawnmenu.AddToolMenuOption(TAB_NAME, "Admin", ITEM_NAME, "Weapon balance", "", "", function(pnl)
        buildPanel(pnl)
    end)
end

local function createConvars()
    for _, definition in ipairs(Shared.FIELD_DEFS) do
        local name = CVAR_PREFIX .. definition.key
        CVAR[definition.key] = GetConVar(name) or CreateClientConVar(name, "1", false, false)
    end
    CVAR.automatic = GetConVar(CVAR_AUTOMATIC) or CreateClientConVar(CVAR_AUTOMATIC, tostring(Shared.AUTOMATIC_UNSET), false, false)
    CVAR.enabled = GetConVar(CVAR_ENABLED) or CreateClientConVar(CVAR_ENABLED, "0", false, false)
    CVAR.ammo = GetConVar(CVAR_AMMO) or CreateClientConVar(CVAR_AMMO, "", false, false)
    CVAR.secondary_ammo = GetConVar(CVAR_SECONDARY_AMMO) or CreateClientConVar(CVAR_SECONDARY_AMMO, "", false, false)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Balance.Start(function()
    createConvars()
    Balance.Hook("AddToolMenuTabs", addToolTab)
    Balance.Hook("PopulateToolMenu", populateToolMenu)
    local function onMenuOpened()
        timer.Simple(0, trySelectHeld)
    end
    Balance.Hook("SpawnMenuOpened", onMenuOpened)
    Balance.Hook("ContextMenuOpened", onMenuOpened)
    Balance.Hook("SpawnmenuIconMenuOpen", function(menu, icon, contentType)
        if contentType ~= "weapon" or not adminLocal() then return end
        local class = icon:GetSpawnName()
        menu:AddOption("Editar arma", function()
            openAndSelect(class)
        end):SetIcon("icon16/wrench.png")
    end)
    -- If the spawnmenu was already created before this module started, rebuild
    -- it once so the hooks above repopulate the menus including this panel.
    if IsValid(g_SpawnMenu) then
        RunConsoleCommand("spawnmenu_reload")
    end
    Balance.OnPush("weapons.changed", onChanged)
end)
