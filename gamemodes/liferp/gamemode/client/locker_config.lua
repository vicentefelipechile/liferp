-- =========================================================================================================
-- LifeRP / client/locker_config.lua
-- Superadmin weapon-locker package editor (shared by the locker menu, tool and F4 admin panel).
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.LockerConfig = LifeRP.LockerConfig or {}
local LockerConfig = LifeRP.LockerConfig

local TEXT = Color(240, 243, 248, 255)
local MUTED = Color(196, 204, 216, 255)
local ACCENT = Color(255, 178, 72, 255)
local PANEL_BG = Color(24, 27, 35, 250)

local configFrame = nil
local configPackages = nil
local configSelected = 1
local configEditor = nil
local configList = nil
local configEnt = nil

local preview = { yaw = 35, pitch = 18, zoom = 1.0 }
local activeViewers = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function weaponEntry(class)
    return list.Get("Weapon")[class]
end

local function weaponWorldModel(class)
    local entry = weaponEntry(class)
    if entry and entry.WorldModel and entry.WorldModel ~= "" then return entry.WorldModel end
    return nil
end

local function weaponLabel(class)
    local entry = weaponEntry(class)
    if entry and entry.PrintName and entry.PrintName ~= "" then return entry.PrintName end
    return string.gsub(tostring(class or ""), "^tfa_cso_", "")
end

local function addLabel(parent, text, font, color)
    local lbl = vgui.Create("DLabel", parent)
    lbl:SetText(text or "")
    lbl:SetFont(font or "LifeRP.Body")
    lbl:SetTextColor(color or TEXT)
    return lbl
end

local function numericValue(text, fallback, min, max)
    local value = math.floor(tonumber(text) or fallback or 0)
    return math.Clamp(value, min or 0, max or 1000000)
end

local function collectAmmoTypes()
    local seen = { [""] = true }
    local types = { "" }
    local defaults = { "pistol", "smg1", "ar2", "buckshot", "357", "smg1_grenade", "slam", "xbowbolt", "SniperPenetratedRound", "cso_specialammo" }
    for _, ammoType in ipairs(defaults) do
        if not seen[ammoType] then
            seen[ammoType] = true
            types[#types + 1] = ammoType
        end
    end
    for _, wep in pairs(list.Get("Weapon") or {}) do
        for _, slotName in ipairs({ "Primary", "Secondary" }) do
            local slot = wep[slotName]
            local ammoType = type(slot) == "table" and slot.Ammo or nil
            if type(ammoType) == "string" and ammoType ~= "" and not seen[ammoType] then
                seen[ammoType] = true
                types[#types + 1] = ammoType
            end
        end
    end
    table.sort(types, function(a, b)
        if a == "" then return true end
        if b == "" then return false end
        return string.lower(a) < string.lower(b)
    end)
    return types
end

local cachedAmmoTypes = nil
local cachedWeaponClasses = nil

local function getAmmoTypes()
    if not cachedAmmoTypes then cachedAmmoTypes = collectAmmoTypes() end
    return cachedAmmoTypes
end

local function getWeaponClasses()
    if not cachedWeaponClasses then
        cachedWeaponClasses = {}
        for class, wep in pairs(list.Get("Weapon") or {}) do
            if type(class) == "string" and (wep.PrintName and wep.PrintName ~= "" or string.find(class, "^tfa_cso_")) then
                cachedWeaponClasses[#cachedWeaponClasses + 1] = class
            end
        end
        table.sort(cachedWeaponClasses, function(a, b)
            return string.lower(weaponLabel(a)) < string.lower(weaponLabel(b))
        end)
    end
    return cachedWeaponClasses
end

local function applyPreviewCamera(viewer, center, size)
    if not IsValid(viewer) then return end
    local yaw = math.rad(preview.yaw)
    local pitch = math.rad(preview.pitch)
    local distance = math.max(size, 8) * 1.45 * preview.zoom
    local direction = Vector(
        math.cos(pitch) * math.cos(yaw),
        math.cos(pitch) * math.sin(yaw),
        math.sin(pitch)
    )
    viewer:SetCamPos(center + direction * distance)
    viewer:SetLookAt(center)
    viewer:SetFOV(42)
end

local function refreshPreviewCameras()
    for _, entry in ipairs(activeViewers) do
        if IsValid(entry.viewer) then
            applyPreviewCamera(entry.viewer, entry.center, entry.size)
        end
    end
end

-- =========================================================================================================
-- Package / weapon editor (superadmin)
-- =========================================================================================================

local function copyPackages(packages)
    local out = {}
    for _, pkg in ipairs(packages or {}) do
        local copy = {
            id = tostring(pkg.id or ""),
            name = tostring(pkg.name or pkg.id or ""),
            size = tostring(pkg.size or "medium"),
            cooldown = tonumber(pkg.cooldown) or 60,
            stock = tonumber(pkg.stock) or 0,
            regen = tonumber(pkg.regen) or 120,
            weapons = {},
        }
        for _, entry in ipairs(pkg.weapons or {}) do
            if type(entry) == "table" and type(entry.class) == "string" then
                copy.weapons[#copy.weapons + 1] = {
                    class = entry.class,
                    ammo_type = tostring(entry.ammo_type or ""),
                    ammo = tonumber(entry.ammo) or 0,
                    preview_model = tostring(entry.preview_model or entry.model or ""),
                }
            end
        end
        out[#out + 1] = copy
    end
    return out
end

local function currentPackage()
    if type(configPackages) ~= "table" then return nil end
    return configPackages[configSelected]
end

local function refreshPackageList()
    if not IsValid(configList) then return end
    configList:Clear()
    for index, pkg in ipairs(configPackages or {}) do
        local selected = index == configSelected
        local button = vgui.Create("DButton", configList)
        button:Dock(TOP)
        button:DockMargin(0, 0, 0, 6)
        button:SetTall(36)
        button:SetText((selected and "› " or "   ") .. (pkg.name ~= "" and pkg.name or pkg.id))
        button:SetFont(selected and "LifeRP.Subtitle" or "LifeRP.Body")
        button:SetTextColor(selected and Color(135, 62, 0) or Color(24, 28, 36))
        button.DoClick = function()
            configSelected = index
            refreshPackageList()
            rebuildConfigEditor()
        end
    end
end

local function defaultPreviewModel(entry)
    local model = type(entry.preview_model) == "string" and entry.preview_model or ""
    if model == "" then model = weaponWorldModel(entry.class) or "" end
    if model == "" or not util.IsValidModel(model) then
        model = weaponWorldModel(entry.class) or "models/weapons/w_pistol.mdl"
    end
    if not util.IsValidModel(model) then model = "models/weapons/w_pistol.mdl" end
    return model
end

local function setViewerModel(viewer, model)
    if not IsValid(viewer) or type(model) ~= "string" or model == "" or not util.IsValidModel(model) then return false end
    viewer:SetModel(model)
    viewer.LayoutEntity = function() end
    local entity = viewer:GetEntity()
    if not IsValid(entity) then return false end
    local mins, maxs = entity:GetRenderBounds()
    if not mins or not maxs then mins, maxs = entity:GetModelBounds() end
    local center = (mins + maxs) * 0.5
    local size = math.max(maxs.x - mins.x, maxs.y - mins.y, maxs.z - mins.z, 8)
    applyPreviewCamera(viewer, center, size)
    for _, info in ipairs(activeViewers) do
        if info.viewer == viewer then
            info.center = center
            info.size = size
        end
    end
    return true
end

local function renderWeaponRow(parent, pkg, weaponIndex)
    local entry = pkg.weapons[weaponIndex]
    if not entry then return end

    local row = vgui.Create("DPanel", parent)
    row:Dock(TOP)
    row:DockMargin(0, 0, 0, 6)
    row:SetTall(98)
    row.Paint = function(_, w, h)
        draw.RoundedBox(6, 0, 0, w, h, Color(20, 24, 32, 240))
        surface.SetDrawColor(62, 70, 86, 255)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end

    local currentModel = defaultPreviewModel(entry)
    local viewer = vgui.Create("DModelPanel", row)
    viewer:SetPos(5, 5)
    viewer:SetSize(108, 88)
    viewer:SetMouseInputEnabled(false)
    viewer:SetAmbientLight(Color(165, 165, 165))
    viewer:SetDirectionalLight(BOX_TOP, Color(255, 255, 255))
    viewer:SetDirectionalLight(BOX_FRONT, Color(180, 180, 180))
    viewer:SetDirectionalLight(BOX_LEFT, Color(140, 140, 140))
    viewer.LayoutEntity = function() end
    viewer:SetModel(currentModel)
    local viewerInfo = { viewer = viewer, center = Vector(0, 0, 0), size = 32 }
    activeViewers[#activeViewers + 1] = viewerInfo
    setViewerModel(viewer, currentModel)

    local nameLabel = addLabel(row, weaponLabel(entry.class), "LifeRP.Subtitle", TEXT)
    nameLabel:SetPos(120, 8)
    nameLabel:SetSize(220, 20)
    local classLabel = addLabel(row, entry.class, "LifeRP.Body", MUTED)
    classLabel:SetPos(120, 29)
    classLabel:SetSize(220, 18)

    local modelLabel = addLabel(row, "Modelo para ver (vacío = el del arma)", "LifeRP.Subtitle", MUTED)
    modelLabel:SetPos(120, 50)
    modelLabel:SetSize(230, 16)
    local modelEntry = vgui.Create("DTextEntry", row)
    modelEntry:SetPos(120, 68)
    modelEntry:SetSize(230, 23)
    modelEntry:SetText(entry.preview_model or "")
    modelEntry:SetPlaceholderText(weaponWorldModel(entry.class) or "models/weapons/w_pistol.mdl")
    modelEntry:SetUpdateOnType(true)
    modelEntry.OnValueChange = function(_, value)
        entry.preview_model = string.sub(tostring(value or ""), 1, 160)
        local model = defaultPreviewModel(entry)
        if IsValid(modelEntry) then
            if util.IsValidModel(model) and entry.preview_model ~= "" and not util.IsValidModel(entry.preview_model) then
                modelEntry:SetTextColor(Color(190, 70, 60))
            else
                modelEntry:SetTextColor(Color(20, 24, 30))
            end
        end
        setViewerModel(viewer, model)
    end

    local typeLabel = addLabel(row, "Munición", "LifeRP.Subtitle", MUTED)
    typeLabel:SetPos(364, 6)
    typeLabel:SetSize(140, 16)

    local ammoCombo = vgui.Create("DComboBox", row)
    ammoCombo:SetPos(364, 26)
    ammoCombo:SetSize(140, 26)
    for _, ammoType in ipairs(getAmmoTypes()) do
        ammoCombo:AddChoice(ammoType == "" and "(sin munición)" or ammoType, ammoType)
    end
    ammoCombo:SetValue(entry.ammo_type == "" and "(sin munición)" or entry.ammo_type)
    ammoCombo.OnSelect = function(_, _, _, data)
        entry.ammo_type = tostring(data or "")
    end

    local amountLabel = addLabel(row, "Cantidad", "LifeRP.Subtitle", MUTED)
    amountLabel:SetPos(514, 6)
    amountLabel:SetSize(80, 16)

    local ammoEntry = vgui.Create("DTextEntry", row)
    ammoEntry:SetPos(514, 26)
    ammoEntry:SetSize(78, 26)
    ammoEntry:SetNumeric(true)
    ammoEntry:SetText(tostring(entry.ammo or 0))
    ammoEntry:SetUpdateOnType(true)
    ammoEntry.OnValueChange = function(_, value)
        entry.ammo = numericValue(value, entry.ammo, 0, 100000)
    end

    local removeButton = vgui.Create("DButton", row)
    removeButton:SetPos(598, 26)
    removeButton:SetSize(76, 26)
    removeButton:SetText("Quitar")
    removeButton:SetTextColor(Color(24, 28, 36))
    removeButton.DoClick = function()
        table.remove(pkg.weapons, weaponIndex)
        rebuildConfigEditor()
    end
end

function rebuildConfigEditor()
    if not IsValid(configEditor) then return end
    configEditor:Clear()
    activeViewers = {}

    local pkg = currentPackage()
    if not pkg then
        local empty = addLabel(configEditor, "No hay paquetes. Crea uno nuevo para empezar.", "LifeRP.Subtitle", MUTED)
        empty:Dock(TOP)
        empty:DockMargin(10, 10, 10, 0)
        return
    end

    local scroll = vgui.Create("DScrollPanel", configEditor)
    scroll:Dock(FILL)

    local function fieldRow(caption, value, width, numeric, onChange)
        local row = vgui.Create("DPanel", scroll)
        row:Dock(TOP)
        row:DockMargin(0, 0, 0, 6)
        row:SetTall(26)
        row.Paint = function() end
        local lbl = addLabel(row, caption, "LifeRP.Subtitle", MUTED)
        lbl:Dock(LEFT)
        lbl:SetWide(190)
        local entry = vgui.Create("DTextEntry", row)
        entry:Dock(LEFT)
        entry:SetWide(width or 180)
        entry:SetText(tostring(value or ""))
        if numeric then entry:SetNumeric(true) end
        entry:SetUpdateOnType(true)
        entry:SetTextColor(Color(20, 24, 30))
        entry.OnValueChange = function(_, newValue)
            onChange(newValue)
        end
        return entry
    end

    local packageHeader = addLabel(scroll, "Paquete: " .. (pkg.name ~= "" and pkg.name or pkg.id), "LifeRP.Subtitle", ACCENT)
    packageHeader:Dock(TOP)
    packageHeader:DockMargin(0, 0, 0, 8)
    packageHeader:SetTall(20)

    fieldRow("Nombre", pkg.name, 260, false, function(value) pkg.name = string.sub(value or "", 1, 48) end)
    fieldRow("ID (letras/números/_/-)", pkg.id, 220, false, function(value)
        pkg.id = string.lower(string.gsub(tostring(value or ""), "[^%w_%-]", ""))
    end)

    local sizeRow = vgui.Create("DPanel", scroll)
    sizeRow:Dock(TOP)
    sizeRow:DockMargin(0, 0, 0, 6)
    sizeRow:SetTall(26)
    sizeRow.Paint = function() end
    local sizeCaption = addLabel(sizeRow, "Tamaño", "LifeRP.Subtitle", MUTED)
    sizeCaption:Dock(LEFT)
    sizeCaption:SetWide(190)
    local sizeCombo = vgui.Create("DComboBox", sizeRow)
    sizeCombo:Dock(LEFT)
    sizeCombo:SetWide(180)
    sizeCombo:AddChoice("Pequeño", "small")
    sizeCombo:AddChoice("Mediano", "medium")
    sizeCombo:AddChoice("Grande", "large")
    local sizeLabels = { small = "Pequeño", medium = "Mediano", large = "Grande" }
    sizeCombo:SetValue(sizeLabels[pkg.size] or "Mediano")
    sizeCombo.OnSelect = function(_, _, _, data)
        pkg.size = tostring(data or "medium")
    end

    fieldRow("Enfriamiento (s)", pkg.cooldown, 180, true, function(value)
        pkg.cooldown = numericValue(value, pkg.cooldown, 0, 86400)
    end)
    fieldRow("Stock (0 = ilimitado)", pkg.stock, 180, true, function(value)
        pkg.stock = numericValue(value, pkg.stock, 0, 50)
    end)
    fieldRow("Regeneración (s)", pkg.regen, 180, true, function(value)
        pkg.regen = numericValue(value, pkg.regen, 0, 86400)
    end)

    local header = addLabel(scroll, "Armas obtenibles (" .. tostring(#pkg.weapons) .. "/8)", "LifeRP.Subtitle", ACCENT)
    header:Dock(TOP)
    header:DockMargin(0, 10, 0, 4)
    header:SetTall(20)

    -- Weapon model preview controls: rotate/zoom to inspect any weapon model.
    local previewRow = vgui.Create("DPanel", scroll)
    previewRow:Dock(TOP)
    previewRow:DockMargin(0, 0, 0, 8)
    previewRow:SetTall(28)
    previewRow.Paint = function() end
    local previewLabel = addLabel(previewRow, "Vista del modelo:", "LifeRP.Subtitle", MUTED)
    previewLabel:Dock(LEFT)
    previewLabel:SetWide(120)

    local previewInfo = addLabel(previewRow, "", "LifeRP.Body", TEXT)
    previewInfo:Dock(LEFT)
    previewInfo:SetWide(150)
    local function updatePreviewInfo()
        previewInfo:SetText(string.format("Giro %d° · Altura %d° · Zoom %.1fx", preview.yaw, preview.pitch, preview.zoom))
    end
    updatePreviewInfo()

    local function previewButton(text, width, callback)
        local button = vgui.Create("DButton", previewRow)
        button:Dock(LEFT)
        button:SetWide(width or 34)
        button:DockMargin(3, 0, 0, 0)
        button:SetText(text)
        button:SetTextColor(Color(24, 28, 36))
        button.DoClick = function()
            callback()
            refreshPreviewCameras()
            updatePreviewInfo()
        end
    end
    previewButton("<<", 36, function() preview.yaw = preview.yaw - 30 end)
    previewButton(">>", 36, function() preview.yaw = preview.yaw + 30 end)
    previewButton("Subir", 54, function() preview.pitch = math.Clamp(preview.pitch + 12, -80, 80) end)
    previewButton("Bajar", 54, function() preview.pitch = math.Clamp(preview.pitch - 12, -80, 80) end)
    previewButton("-", 32, function() preview.zoom = math.Clamp(preview.zoom - 0.15, 0.5, 2.5) end)
    previewButton("+", 32, function() preview.zoom = math.Clamp(preview.zoom + 0.15, 0.5, 2.5) end)
    previewButton("Centrar", 64, function() preview.yaw, preview.pitch, preview.zoom = 35, 18, 1.0 end)

    for index = 1, #pkg.weapons do
        renderWeaponRow(scroll, pkg, index)
    end

    local addRow = vgui.Create("DPanel", scroll)
    addRow:Dock(TOP)
    addRow:DockMargin(0, 6, 0, 0)
    addRow:SetTall(30)
    addRow.Paint = function() end

    local filterEntry = vgui.Create("DTextEntry", addRow)
    filterEntry:SetPos(0, 2)
    filterEntry:SetSize(170, 26)
    filterEntry:SetPlaceholderText("Buscar arma...")
    filterEntry:SetUpdateOnType(true)

    local weaponCombo = vgui.Create("DComboBox", addRow)
    weaponCombo:SetPos(176, 2)
    weaponCombo:SetSize(300, 26)

    local addButton = vgui.Create("DButton", addRow)
    addButton:SetPos(482, 1)
    addButton:SetSize(100, 27)
    addButton:SetText("Añadir arma")
    addButton:SetTextColor(Color(24, 28, 36))

    local function rebuildCombo()
        weaponCombo:Clear()
        local filter = string.lower(string.Trim(filterEntry:GetText() or ""))
        local shown = 0
        for _, className in ipairs(getWeaponClasses()) do
            local labelText = weaponLabel(className)
            if filter == "" or string.find(string.lower(labelText), filter, 1, true)
                or string.find(string.lower(className), filter, 1, true) then
                weaponCombo:AddChoice(labelText .. "  [" .. className .. "]", className)
                shown = shown + 1
                if shown >= 200 then break end
            end
        end
        if shown > 0 then weaponCombo:ChooseOptionID(1) end
    end

    filterEntry.OnValueChange = function() rebuildCombo() end
    rebuildCombo()

    addButton.DoClick = function()
        if #pkg.weapons >= 8 then
            chat.AddText(ACCENT, "[Locker] ", TEXT, "Máximo 8 armas por paquete.")
            return
        end
        local _, className = weaponCombo:GetSelected()
        if type(className) ~= "string" or className == "" then
            chat.AddText(ACCENT, "[Locker] ", TEXT, "Selecciona un arma primero.")
            return
        end
        for _, existing in ipairs(pkg.weapons) do
            if existing.class == className then
                chat.AddText(ACCENT, "[Locker] ", TEXT, "Esa arma ya está en el paquete.")
                return
            end
        end
        local def = weaponEntry(className)
        local ammoType = type(def) == "table" and type(def.Primary) == "table" and def.Primary.Ammo or ""
        local clip = type(def) == "table" and type(def.Primary) == "table" and tonumber(def.Primary.ClipSize) or 0
        local ammo = clip and clip > 0 and math.min(240, clip * 3) or 60
        pkg.weapons[#pkg.weapons + 1] = { class = className, ammo_type = tostring(ammoType or ""), ammo = ammo }
        rebuildConfigEditor()
    end
end

local function openLockerConfig(ent, packages)
    if IsValid(configFrame) then configFrame:Remove() end
    configEnt = ent
    configPackages = copyPackages(packages)
    configSelected = 1

    local frame = vgui.Create("DFrame")
    frame:SetSize(980, 680)
    frame:Center()
    frame:SetTitle("Configurar armas del locker")
    frame:MakePopup()
    configFrame = frame

    local help = addLabel(frame, "Edita los paquetes y las armas que entrega este locker. Los cambios se guardan en la base de datos del servidor.", "LifeRP.Body", MUTED)
    help:Dock(TOP)
    help:DockMargin(10, 6, 10, 4)
    help:SetTall(18)

    local bottom = vgui.Create("DPanel", frame)
    bottom:Dock(BOTTOM)
    bottom:SetTall(42)
    bottom:DockMargin(8, 4, 8, 8)
    bottom.Paint = function() end

    local newButton = vgui.Create("DButton", bottom)
    newButton:Dock(LEFT)
    newButton:SetWide(150)
    newButton:SetText("Nuevo paquete")
    newButton:SetTextColor(Color(24, 28, 36))
    newButton.DoClick = function()
        if #configPackages >= 12 then
            chat.AddText(ACCENT, "[Locker] ", TEXT, "Máximo 12 paquetes.")
            return
        end
        local id = "package_" .. tostring(math.random(1000, 9999))
        local cooldown = math.floor(tonumber(LifeRP.Config.Get("locker.package_cooldown")) or 30)
        local stock = math.floor(tonumber(LifeRP.Config.Get("locker.default_stock")) or 3)
        local regen = math.floor(tonumber(LifeRP.Config.Get("locker.default_regen")) or 120)
        configPackages[#configPackages + 1] = {
            id = id, name = "Nuevo paquete", size = "medium", cooldown = cooldown, stock = stock, regen = regen, weapons = {},
        }
        configSelected = #configPackages
        refreshPackageList()
        rebuildConfigEditor()
    end

    local deleteButton = vgui.Create("DButton", bottom)
    deleteButton:Dock(LEFT)
    deleteButton:SetWide(170)
    deleteButton:DockMargin(6, 0, 0, 0)
    deleteButton:SetText("Eliminar paquete")
    deleteButton:SetTextColor(Color(24, 28, 36))
    deleteButton.DoClick = function()
        if not currentPackage() then return end
        table.remove(configPackages, configSelected)
        configSelected = math.Clamp(configSelected, 1, math.max(1, #configPackages))
        refreshPackageList()
        rebuildConfigEditor()
    end

    local closeButton = vgui.Create("DButton", bottom)
    closeButton:Dock(RIGHT)
    closeButton:SetWide(120)
    closeButton:SetText("Cerrar")
    closeButton:SetTextColor(Color(24, 28, 36))
    closeButton.DoClick = function() frame:Close() end

    local saveButton = vgui.Create("DButton", bottom)
    saveButton:Dock(RIGHT)
    saveButton:SetWide(150)
    saveButton:DockMargin(0, 0, 6, 0)
    saveButton:SetText("Guardar cambios")
    saveButton:SetTextColor(Color(24, 28, 36))
    saveButton.DoClick = function()
        local clean = {}
        for _, pkg in ipairs(configPackages) do
            local id = string.lower(string.gsub(tostring(pkg.id or ""), "[^%w_%-]", ""))
            if id == "" then id = "package_" .. tostring(#clean + 1) end
            local weapons = {}
            for _, entry in ipairs(pkg.weapons or {}) do
                if type(entry) == "table" and type(entry.class) == "string" and string.match(entry.class, "^[a-z0-9_%-]+$") then
                    weapons[#weapons + 1] = {
                        class = entry.class,
                        ammo_type = tostring(entry.ammo_type or ""),
                        ammo = math.max(0, math.floor(tonumber(entry.ammo) or 0)),
                        preview_model = string.sub(tostring(entry.preview_model or ""), 1, 160),
                    }
                end
            end
            if #weapons > 0 then
                clean[#clean + 1] = {
                    id = id,
                    name = string.sub(tostring(pkg.name or id), 1, 48),
                    size = (pkg.size == "small" or pkg.size == "large") and pkg.size or "medium",
                    cooldown = math.Clamp(math.floor(tonumber(pkg.cooldown) or 60), 0, 86400),
                    stock = math.Clamp(math.floor(tonumber(pkg.stock) or 0), 0, 50),
                    regen = math.Clamp(math.floor(tonumber(pkg.regen) or 120), 0, 86400),
                    weapons = weapons,
                }
            end
        end
        if #clean == 0 then
            chat.AddText(ACCENT, "[Locker] ", TEXT, "Cada paquete debe tener al menos un arma válida.")
            return
        end
        net.Start("liferp_locker_setpackages")
        net.WriteEntity(IsValid(configEnt) and configEnt or Entity(0))
        net.WriteString(util.TableToJSON(clean))
        net.SendToServer()
        frame:Close()
    end

    local left = vgui.Create("DPanel", frame)
    left:Dock(LEFT)
    left:SetWide(232)
    left:DockMargin(8, 0, 4, 0)
    left.Paint = function(_, w, h)
        draw.RoundedBox(6, 0, 0, w, h, PANEL_BG)
    end

    local leftTitle = addLabel(left, "Paquetes", "LifeRP.Subtitle", ACCENT)
    leftTitle:Dock(TOP)
    leftTitle:DockMargin(8, 6, 8, 6)
    leftTitle:SetTall(20)

    local listScroll = vgui.Create("DScrollPanel", left)
    listScroll:Dock(FILL)
    listScroll:DockMargin(6, 0, 6, 6)
    configList = listScroll

    configEditor = vgui.Create("DPanel", frame)
    configEditor:Dock(FILL)
    configEditor:DockMargin(4, 0, 8, 0)
    configEditor.Paint = function(_, w, h)
        draw.RoundedBox(6, 0, 0, w, h, PANEL_BG)
    end

    refreshPackageList()
    rebuildConfigEditor()
end

function LockerConfig.Request(ent)
    net.Start("liferp_locker_getpackages")
    net.WriteEntity(IsValid(ent) and ent or Entity(0))
    net.SendToServer()
end

function LockerConfig.Open(ent, packages)
    openLockerConfig(IsValid(ent) and ent or nil, packages)
end

net.Receive("liferp_locker_packages", function()
    local ent = net.ReadEntity()
    local packages = util.JSONToTable(net.ReadString() or "[]")
    if type(packages) == "table" then
        LockerConfig.Open(ent, packages)
    end
end)
