-- =========================================================================================================
-- LifeRP / entities/entities/liferp_weapon_locker/cl_init.lua
-- Client weapon locker: tabbed armory menu (packages, ammo, armor), in-locker weapon previews,
-- readable front cooldown panel. Package editor lives in client/locker_config.lua.
-- =========================================================================================================

include("shared.lua")

local TEXT = Color(240, 243, 248, 255)
local MUTED = Color(196, 204, 216, 255)
local ACCENT = Color(255, 178, 72, 255)
local PANEL_BG = Color(24, 27, 35, 250)

local menuFrame = nil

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

-- =========================================================================================================
-- Regular locker menu
-- =========================================================================================================

local function addRow(parent, modelPath, title, subtitle, buttonText, disabled, onClick)
    local row = vgui.Create("DPanel", parent)
    row:Dock(TOP)
    row:SetTall(94)
    row:DockMargin(0, 0, 0, 8)
    row.Paint = function(_, w, h)
        draw.RoundedBox(7, 0, 0, w, h, PANEL_BG)
    end

    if modelPath then
        local viewer = vgui.Create("DModelPanel", row)
        viewer:SetSize(120, 78)
        viewer:SetPos(6, 8)
        viewer:SetModel(modelPath)
        viewer:SetFOV(42)
        viewer:SetAmbientLight(Color(150, 150, 150))
        viewer:SetDirectionalLight(BOX_TOP, Color(255, 255, 255))
        viewer:SetDirectionalLight(BOX_FRONT, Color(150, 150, 150))
        local entity = viewer:GetEntity()
        if IsValid(entity) then
            local mins, maxs = entity:GetRenderBounds()
            if not mins or not maxs then mins, maxs = entity:GetModelBounds() end
            local center = (mins + maxs) * 0.5
            local size = math.max(maxs.x - mins.x, maxs.y - mins.y, maxs.z - mins.z, 8)
            viewer:SetCamPos(center + Vector(size * 1.15, -size * 1.35, size * 0.55))
            viewer:SetLookAt(center)
        end
        viewer:SetMouseInputEnabled(false)
    end

    local info = vgui.Create("DPanel", row)
    info:Dock(FILL)
    info:DockMargin(134, 6, 8, 6)
    info.Paint = function() end

    local titleLabel = addLabel(info, title or "", "LifeRP.Subtitle", TEXT)
    titleLabel:Dock(TOP)
    titleLabel:SetTall(22)

    local subtitleLabel = addLabel(info, subtitle or "", "LifeRP.Body", MUTED)
    subtitleLabel:Dock(TOP)
    subtitleLabel:SetWrap(true)
    subtitleLabel:SetAutoStretchVertical(true)

    local button = vgui.Create("DButton", row)
    button:Dock(RIGHT)
    button:SetWide(156)
    button:DockMargin(0, 30, 8, 30)
    button:SetText(buttonText)
    button:SetEnabled(not disabled)
    button.DoClick = onClick
    return row
end

local function openLockerMenu(ent, data)
    if IsValid(menuFrame) then menuFrame:Remove() end

    local frame = vgui.Create("DFrame")
    frame:SetSize(820, 600)
    frame:Center()
    frame:SetTitle(data.breached and "Locker policial - ABIERTO (robo)" or "Locker policial")
    frame:MakePopup()
    menuFrame = frame

    local lockerId = ent:GetNW2String("LifeRPLockerId", "")
    local isSuperAdmin = data.canConfigure == true

    local sheet = vgui.Create("DPropertySheet", frame)
    sheet:Dock(FILL)
    sheet:DockMargin(8, 8, 8, 8)

    local packagesPanel = vgui.Create("DPanel", sheet)
    packagesPanel.Paint = function() end

    if isSuperAdmin then
        local configButton = vgui.Create("DButton", packagesPanel)
        configButton:Dock(BOTTOM)
        configButton:SetTall(32)
        configButton:DockMargin(0, 0, 0, 0)
        configButton:SetText("Configurar paquetes y armas")
        configButton.DoClick = function()
            if LifeRP.LockerConfig and LifeRP.LockerConfig.Request then
                LifeRP.LockerConfig.Request(ent)
            end
        end
    end

    local packagesList = vgui.Create("DScrollPanel", packagesPanel)
    packagesList:Dock(FILL)
    packagesList:DockMargin(0, 0, 0, isSuperAdmin and 8 or 0)

    for _, pkg in ipairs(data.packages or {}) do
        local weaponLabels = {}
        for _, weapon in ipairs(pkg.weapons or {}) do
            weaponLabels[#weaponLabels + 1] = weaponLabel(weapon.class) or weapon.label or weapon.class or ""
        end
        local first = (pkg.weapons or {})[1]
        local buttonText = "Tomar paquete"
        local disabled = false
        if pkg.stockMax then
            if pkg.stockLeft and pkg.stockLeft <= 0 then
                buttonText = string.format("Agotado · %d:%02d", math.floor((pkg.regenLeft or 0) / 60), math.floor((pkg.regenLeft or 0) % 60))
                disabled = true
            else
                buttonText = string.format("Tomar (%d/%d)", pkg.stockLeft or 0, pkg.stockMax)
            end
        end
        if pkg.lockedLeft and pkg.lockedLeft > 0 then
            buttonText = "BLOQUEADO " .. tostring(math.ceil(pkg.lockedLeft)) .. "s"
            disabled = true
        elseif pkg.cooldownLeft and pkg.cooldownLeft > 0 then
            buttonText = "Espera " .. tostring(math.ceil(pkg.cooldownLeft)) .. "s"
            disabled = true
        end
        local details = {}
        if pkg.size and pkg.size ~= "" then details[#details + 1] = "Tamaño: " .. pkg.size end
        if pkg.stockMax then details[#details + 1] = string.format("Stock: %d/%d", pkg.stockLeft or 0, pkg.stockMax) end
        if #weaponLabels > 0 then details[#details + 1] = "Armas: " .. table.concat(weaponLabels, ", ") end
        addRow(packagesList, first and weaponWorldModel(first.class), pkg.name or pkg.id,
            table.concat(details, " · "), buttonText, disabled, function()
                net.Start("liferp_locker_take")
                net.WriteString(lockerId)
                net.WriteString(pkg.id)
                net.SendToServer()
                frame:Close()
            end)
    end
    sheet:AddSheet("Paquetes", packagesPanel, "icon16/gun.png")

    local ammoPanel = vgui.Create("DPanel", sheet)
    ammoPanel.Paint = function() end
    local ammoList = vgui.Create("DScrollPanel", ammoPanel)
    ammoList:Dock(FILL)
    for _, offer in ipairs(data.ammo or {}) do
        local disabled = offer.cooldownLeft and offer.cooldownLeft > 0 or false
        local buttonText = disabled and ("Espera " .. tostring(math.ceil(offer.cooldownLeft)) .. "s") or "Tomar munición"
        addRow(ammoList, "models/Items/BoxSRounds.mdl", string.upper(offer.type),
            string.format("%d balas", offer.amount), buttonText, disabled, function()
                net.Start("liferp_locker_takeammo")
                net.WriteString(lockerId)
                net.WriteString(offer.type)
                net.SendToServer()
                frame:Close()
            end)
    end
    sheet:AddSheet("Munición", ammoPanel, "icon16/bullet_black.png")

    local armorPanel = vgui.Create("DPanel", sheet)
    armorPanel.Paint = function() end
    local armorList = vgui.Create("DScrollPanel", armorPanel)
    armorList:Dock(FILL)
    for _, item in ipairs(data.armor or {}) do
        local tooGood = data.currentArmor and data.currentArmor >= item.value
        local disabled = (item.cooldownLeft and item.cooldownLeft > 0) or tooGood
        local buttonText = "Tomar armadura"
        if item.cooldownLeft and item.cooldownLeft > 0 then
            buttonText = "Espera " .. tostring(math.ceil(item.cooldownLeft)) .. "s"
        elseif tooGood then
            buttonText = "Ya tienes mejor"
        end
        addRow(armorList, item.model ~= "" and item.model or nil, item.name,
            string.format("Protección: %d", item.value), buttonText, disabled, function()
                net.Start("liferp_locker_takearmor")
                net.WriteString(lockerId)
                net.WriteString(item.id)
                net.SendToServer()
                frame:Close()
            end)
    end
    sheet:AddSheet("Armadura", armorPanel, "icon16/shield.png")
end

net.Receive("liferp_locker_open", function()
    local ent = net.ReadEntity()
    local data = util.JSONToTable(net.ReadString() or "{}")
    if IsValid(ent) and type(data) == "table" then openLockerMenu(ent, data) end
end)

-- =========================================================================================================
local function removePreviews(ent)
    for _, preview in ipairs(ent.LockerPreviews or {}) do
        if IsValid(preview) then preview:Remove() end
    end
    ent.LockerPreviews = {}
end

local function rebuildPreviews(ent, json)
    removePreviews(ent)
    local display = util.JSONToTable(json or "[]")
    if type(display) ~= "table" then return end
    for _, entry in ipairs(display) do
        local model = entry.class and weaponWorldModel(entry.class)
        if model and entry.stockLeft ~= 0 then
            local preview = ClientsideModel(model)
            if IsValid(preview) then
                preview:SetRenderMode(RENDERMODE_TRANSALPHA)
                preview:SetColor(Color(255, 255, 255, 255))
                ent.LockerPreviews[#ent.LockerPreviews + 1] = preview
            end
        end
    end
end

function ENT:Initialize()
    self.LockerPreviews = {}
    self.LockerDisplayJSON = nil
end

function ENT:OnRemove()
    removePreviews(self)
end

local function drawShadowedText(text, font, x, y, color, alignX, alignY)
    draw.SimpleText(text, font, x + 2, y + 2, Color(0, 0, 0, 200), alignX, alignY)
    draw.SimpleText(text, font, x, y, color, alignX, alignY)
end

function ENT:Draw()
    self:DrawModel()

    local json = self:GetNW2String("LifeRPLockerDisplay", "")
    if json ~= self.LockerDisplayJSON then
        self.LockerDisplayJSON = json
        rebuildPreviews(self, json)
    end

    local scale = self:GetModelScale()
    local ang = self:GetAngles()
    local right, up, forward = ang:Right(), ang:Up(), ang:Forward()
    local base = self:GetPos()
    for index, preview in ipairs(self.LockerPreviews or {}) do
        if IsValid(preview) then
            local col = (index - 1) % 3 - 1
            local row = math.floor((index - 1) / 3)
            preview:SetPos(base + right * (col * 26 * scale) - forward * (6 * scale) + up * ((38 + row * 32) * scale))
            preview:SetAngles(Angle(0, ang.y + 90, 0))
            preview:SetModelScale(scale, 0)
            preview:SetNoDraw(false)
        end
    end

    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return end
    if ply:GetPos():Distance(base) > 700 then return end
    local WL = LifeRP.WorldLabels
    if not WL then return end

    local now = os.time()
    local breached = self:GetNW2Bool("LifeRPBreached", false)
    local breachRemaining = math.max(0, math.ceil(self:GetNW2Float("LifeRPBreachedRemaining", 0)))

    local stock = util.JSONToTable(self:GetNW2String("LifeRPLockerStock", "{}")) or {}
    local stockLines, totalCount, totalMax = {}, 0, 0
    for id, entry in pairs(stock) do
        local name = entry.name or id
        local count = tonumber(entry.count) or 0
        local maxCount = tonumber(entry.max) or 0
        totalCount = totalCount + count
        totalMax = totalMax + maxCount
        local left = tonumber(entry.regenLeft) or 0
        local suffix = left > 0 and (" (" .. WL.FormatTime(left) .. ")") or ""
        stockLines[#stockLines + 1] = string.format("%s %d/%d%s", name, count, maxCount, suffix)
    end
    table.sort(stockLines)
    local stockText = #stockLines > 0 and table.concat(stockLines, " · ") or "Sin paquetes"
    if #stockText > 44 then stockText = string.sub(stockText, 1, 42) .. "..." end
    local stockShort = stockText
    if #stockShort > 22 then stockShort = string.sub(stockShort, 1, 20) .. "..." end

    local categories = {
        { label = "Paquete", untilAt = ply:GetNW2Float("LifeRPLockerCdPackageUntil", 0), total = math.max(1, ply:GetNW2Float("LifeRPLockerCdPackageTotal", 30)) },
        { label = "Munición", untilAt = ply:GetNW2Float("LifeRPLockerCdAmmoUntil", 0), total = math.max(1, ply:GetNW2Float("LifeRPLockerCdAmmoTotal", 5)) },
        { label = "Armadura", untilAt = ply:GetNW2Float("LifeRPLockerCdArmorUntil", 0), total = math.max(1, ply:GetNW2Float("LifeRPLockerCdArmorTotal", 15)) },
    }
    local worst, worstRemaining = nil, 0
    for _, category in ipairs(categories) do
        local remaining = category.untilAt - now
        if remaining > worstRemaining then worst, worstRemaining = category, remaining end
    end

    local accent = Color(86, 190, 176, 255)
    local gauge, boxes, footer
    if breached then
        accent = Color(255, 72, 64, 255)
        gauge = { label = "ROBADO", value = WL.FormatTime(breachRemaining), fraction = 1, color = accent }
        boxes = {
            { title = "TIEMPO DE ROBO", value = WL.FormatTime(breachRemaining), big = true },
            { title = "STOCK", value = stockShort },
        }
        footer = "¡LOCKER ROBADO / ABIERTO PARA TODOS!"
    elseif worst and worstRemaining > 0 then
        accent = Color(255, 176, 64, 255)
        gauge = { label = "ENFRIAMIENTO", value = WL.FormatTime(worstRemaining), fraction = worstRemaining / worst.total, color = accent }
        boxes = {
            { title = "CATEGORÍA", value = worst.label, big = true },
            { title = "STOCK ACTUAL", value = stockShort },
        }
        footer = "Podrás volver a usar esa categoría cuando llegue a 0:00"
    else
        local total = math.max(1, totalMax)
        gauge = { label = "STOCK", value = tostring(totalCount) .. "/" .. tostring(totalMax), fraction = totalCount / total, color = accent }
        boxes = {
            { title = "ESTADO", value = "Disponible", big = true },
            { title = "PAQUETES", value = tostring(#stockLines) .. " configurados" },
        }
        footer = "Usa E para abrir el locker policial · " .. stockText
    end

    local pos, panelAngle, panelScale = WL.BillboardPosition(self, ply, 4)
    WL.DrawPanel({
        pos = pos, angle = panelAngle, scale = panelScale, width = 470, height = 290,
        title = "LifeRP Police", subtitle = "ARMERÍA POLICIAL", accent = accent,
        gauge = gauge, boxes = boxes, footer = footer,
    })
end
