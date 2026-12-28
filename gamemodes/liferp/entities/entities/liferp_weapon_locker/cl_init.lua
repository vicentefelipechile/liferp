-- =========================================================================================================
-- LifeRP / entities/entities/liferp_weapon_locker/cl_init.lua
-- Client weapon locker: tabbed armory menu (packages, ammo, armor) plus in-locker weapon previews.
-- =========================================================================================================

include("shared.lua")

local menuFrame = nil

local function weaponWorldModel(class)
    local entry = list.Get("Weapon")[class]
    if entry and entry.WorldModel and entry.WorldModel ~= "" then return entry.WorldModel end
    return nil
end

local function addRow(parent, modelPath, title, subtitle, buttonText, disabled, onClick)
    local row = vgui.Create("DPanel", parent)
    row:Dock(TOP)
    row:SetTall(86)
    row:DockMargin(0, 0, 0, 6)

    if modelPath then
        local viewer = vgui.Create("DModelPanel", row)
        viewer:SetSize(120, 76)
        viewer:SetPos(6, 5)
        viewer:SetModel(modelPath)
        viewer:SetFOV(40)
        local entity = viewer:GetEntity()
        if IsValid(entity) then
            local mins, maxs = entity:GetModelBounds()
            local center = (mins + maxs) * 0.5
            local size = math.max(maxs.x - mins.x, maxs.y - mins.y, maxs.z - mins.z, 1)
            viewer:SetCamPos(center + Vector(size * 1.1, -size * 1.1, size * 0.5))
            viewer:SetLookAt(center)
        end
        viewer:SetMouseInputEnabled(false)
    end

    local info = vgui.Create("DLabel", row)
    info:SetText(title .. "\n" .. subtitle)
    info:SetWrap(true)
    info:Dock(FILL)
    info:DockMargin(134, 6, 8, 6)

    local button = vgui.Create("DButton", row)
    button:SetText(buttonText)
    button:SetSize(140, 32)
    button:Dock(RIGHT)
    button:DockMargin(0, 27, 8, 0)
    button:SetEnabled(not disabled)
    button.DoClick = onClick
    return row
end

local function openLockerMenu(ent, data)
    if IsValid(menuFrame) then menuFrame:Remove() end

    local frame = vgui.Create("DFrame")
    frame:SetSize(700, 540)
    frame:Center()
    frame:SetTitle(data.breached and "Weapon Locker - BREACHED" or "Weapon Locker")
    frame:MakePopup()
    menuFrame = frame

    local lockerId = ent:GetNW2String("LifeRPLockerId", "")

    local sheet = vgui.Create("DPropertySheet", frame)
    sheet:Dock(FILL)
    sheet:DockMargin(8, 8, 8, 8)

    local packagesPanel = vgui.Create("DPanel", sheet)
    local packagesList = vgui.Create("DScrollPanel", packagesPanel)
    packagesList:Dock(FILL)
    for _, pkg in ipairs(data.packages or {}) do
        local weaponLabels = {}
        for _, weapon in ipairs(pkg.weapons or {}) do
            weaponLabels[#weaponLabels + 1] = weapon.label or weapon.class or ""
        end
        local first = (pkg.weapons or {})[1]
        local buttonText = "Take package"
        local disabled = false
        local stockText = ""
        if pkg.stockMax then
            stockText = string.format("\nStock: %d/%d", pkg.stockLeft or 0, pkg.stockMax)
            if pkg.stockLeft and pkg.stockLeft <= 0 then
                buttonText = string.format("Out of stock · %d:%02d", math.floor((pkg.regenLeft or 0) / 60), math.floor((pkg.regenLeft or 0) % 60))
                disabled = true
            end
        end
        if pkg.lockedLeft and pkg.lockedLeft > 0 then
            buttonText = "LOCKED " .. tostring(math.ceil(pkg.lockedLeft)) .. "s"
            disabled = true
        elseif pkg.cooldownLeft and pkg.cooldownLeft > 0 then
            buttonText = "Cooldown " .. tostring(math.ceil(pkg.cooldownLeft)) .. "s"
            disabled = true
        end
        addRow(packagesList, first and weaponWorldModel(first.class), pkg.name or pkg.id,
            string.format("Size: %s\nWeapons: %s%s", pkg.size or "", table.concat(weaponLabels, ", "), stockText),
            buttonText, disabled, function()
                net.Start("liferp_locker_take")
                net.WriteString(lockerId)
                net.WriteString(pkg.id)
                net.SendToServer()
                frame:Close()
            end)
    end
    sheet:AddSheet("Packages", packagesPanel, "icon16/gun.png")

    local ammoPanel = vgui.Create("DPanel", sheet)
    local ammoList = vgui.Create("DScrollPanel", ammoPanel)
    ammoList:Dock(FILL)
    for _, offer in ipairs(data.ammo or {}) do
        local disabled = offer.cooldownLeft and offer.cooldownLeft > 0 or false
        local buttonText = disabled and ("Cooldown " .. tostring(math.ceil(offer.cooldownLeft)) .. "s") or "Take ammo"
        addRow(ammoList, "models/Items/BoxSRounds.mdl", string.upper(offer.type),
            string.format("%d rounds", offer.amount), buttonText, disabled, function()
                net.Start("liferp_locker_takeammo")
                net.WriteString(lockerId)
                net.WriteString(offer.type)
                net.SendToServer()
                frame:Close()
            end)
    end
    sheet:AddSheet("Ammo", ammoPanel, "icon16/bullet_black.png")

    local armorPanel = vgui.Create("DPanel", sheet)
    local armorList = vgui.Create("DScrollPanel", armorPanel)
    armorList:Dock(FILL)
    for _, item in ipairs(data.armor or {}) do
        local tooGood = data.currentArmor and data.currentArmor >= item.value
        local disabled = (item.cooldownLeft and item.cooldownLeft > 0) or tooGood
        local buttonText = "Take armor"
        if item.cooldownLeft and item.cooldownLeft > 0 then
            buttonText = "Cooldown " .. tostring(math.ceil(item.cooldownLeft)) .. "s"
        elseif tooGood then
            buttonText = "Armor equipped"
        end
        addRow(armorList, item.model ~= "" and item.model or nil, item.name,
            string.format("Armor value: %d", item.value), buttonText, disabled, function()
                net.Start("liferp_locker_takearmor")
                net.WriteString(lockerId)
                net.WriteString(item.id)
                net.SendToServer()
                frame:Close()
            end)
    end
    sheet:AddSheet("Armor", armorPanel, "icon16/shield.png")
end

net.Receive("liferp_locker_open", function()
    local ent = net.ReadEntity()
    local data = util.JSONToTable(net.ReadString() or "{}")
    if IsValid(ent) and type(data) == "table" then openLockerMenu(ent, data) end
end)

-- Front-of-locker panel data: the player's longest cooldown plus the soonest stock refill.
local function frontPanelState(ent, ply)
    local now = os.time()
    local categories = {
        { label = "Munición", untilAt = ply:GetNW2Float("LifeRPLockerCdAmmoUntil", 0), total = ply:GetNW2Float("LifeRPLockerCdAmmoTotal", 5) },
        { label = "Armadura", untilAt = ply:GetNW2Float("LifeRPLockerCdArmorUntil", 0), total = ply:GetNW2Float("LifeRPLockerCdArmorTotal", 15) },
        { label = "Paquete", untilAt = ply:GetNW2Float("LifeRPLockerCdPackageUntil", 0), total = ply:GetNW2Float("LifeRPLockerCdPackageTotal", 30) },
    }
    local worst, worstRemaining = nil, 0
    for _, category in ipairs(categories) do
        local remaining = category.untilAt - now
        if remaining > worstRemaining then
            worst, worstRemaining = category, remaining
        end
    end

    local stock = util.JSONToTable(ent:GetNW2String("LifeRPLockerStock", "{}"))
    local regenRemaining, regenPackage = 0, nil
    if type(stock) == "table" then
        for packageId, entry in pairs(stock) do
            if entry.count and entry.count <= 0 and entry.regenEnds and entry.regenEnds > now then
                local remaining = entry.regenEnds - now
                if regenRemaining == 0 or remaining < regenRemaining then
                    regenRemaining, regenPackage = remaining, packageId
                end
            end
        end
    end

    if worst and worstRemaining > 0 then
        return { kind = "cooldown", label = worst.label, remaining = worstRemaining, total = math.max(1, worst.total) }
    end
    if regenPackage then
        return { kind = "regen", label = regenPackage, remaining = regenRemaining, total = regenRemaining }
    end
    return nil
end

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

    -- Front panel: shown only while this locker is aimed at and something is still regenerating.
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return end
    if ply:GetEyeTrace().Entity ~= self then return end
    local state = frontPanelState(self, ply)
    if not state then return end

    local toPlayer = (ply:GetShootPos() - base)
    toPlayer.z = 0
    if toPlayer:IsLengthZero() then return end
    local panelPos = base + up * (92 * scale) + toPlayer:GetNormalized() * (20 * scale)
    local billboardAng = Angle(0, (ply:GetShootPos() - panelPos):Angle().y, 0)
    local minutes = math.floor(state.remaining / 60)
    local seconds = state.remaining % 60
    local title = state.kind == "cooldown" and "En enfriamiento" or "Reponiendo stock"
    local fraction = state.kind == "cooldown" and math.Clamp(state.remaining / state.total, 0, 1) or 1

    cam.Start3D2D(panelPos, billboardAng, 0.18)
        draw.RoundedBox(8, -180, -62, 360, 124, Color(12, 14, 18, 235))
        surface.SetDrawColor(255, 170, 60)
        surface.DrawOutlinedRect(-180, -62, 360, 124, 2)

        local cx, cy, radius = -118, 0, 38
        local segments = 36
        surface.SetDrawColor(255, 255, 255, 70)
        for i = 1, segments do
            local a1 = math.rad((i - 1) / segments * 360 - 90)
            local a2 = math.rad(i / segments * 360 - 90)
            surface.DrawLine(cx + math.cos(a1) * radius, cy + math.sin(a1) * radius, cx + math.cos(a2) * radius, cy + math.sin(a2) * radius)
        end
        surface.SetDrawColor(255, 170, 60, 255)
        local active = math.max(1, math.floor(segments * fraction))
        for thickness = 0, 2 do
            for i = 1, active do
                local a1 = math.rad((i - 1) / segments * 360 - 90)
                local a2 = math.rad(i / segments * 360 - 90)
                surface.DrawLine(cx + math.cos(a1) * radius, cy + thickness + math.sin(a1) * radius, cx + math.cos(a2) * radius, cy + thickness + math.sin(a2) * radius)
            end
        end

        draw.SimpleText(title, "DermaLarge", -52, -42, Color(255, 200, 120), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
        draw.SimpleText(string.format("%d:%02d", minutes, seconds), "DermaLarge", -52, -4, Color(255, 255, 255), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
        draw.SimpleText(state.label, "DermaDefault", -52, 32, Color(200, 200, 200), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP)
    cam.End3D2D()
end
