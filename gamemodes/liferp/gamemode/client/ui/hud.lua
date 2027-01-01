-- =========================================================================================================
-- LifeRP / client/ui/hud.lua
-- HUD rendering: clusters, ammo, crosshair and notifications.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Hud = LifeRP.Core.Extend("ui").To("hud")
local Shared = Hud.Category().Shared
local SHADOW = Color(0, 0, 0, 210)
local WEAPON_HINTS = {
    liferp_pocket = "POCKET  LMB store · RMB take out · R inventory",
    liferp_keys = "KEYS  LMB lock · RMB unlock · R door menu",
}
local OWNER_HINT_RANGE = 200
local OWNER_HINT_RANGE_SQR = OWNER_HINT_RANGE * OWNER_HINT_RANGE
local DOOR_HINT_RANGE = 250
local DOOR_HINT_RANGE_SQR = DOOR_HINT_RANGE * DOOR_HINT_RANGE
local DOOR_HINT_OFFSET = 26
local DOOR_CLASSES = {
    prop_door_rotating = true,
    func_door = true,
    func_door_rotating = true,
}


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function textSize(font, text)
    surface.SetFont(font)
    return surface.GetTextSize(text)
end
local function textHeight(font)
    local _, h = textSize(font, "Ag")
    return h
end
local function hudStyle()
    local styles = Core.Service("hud_styles")
    local style = styles.Get(Shared.hudAnim.styleKey)
    if style then return style end
    local theme = UI.Theme
    return {
        panel = theme.background, border = theme.border, accent = theme.accent, text = theme.text,
        muted = theme.muted, money = theme.good, hpGood = theme.good, hpMid = theme.warning,
        hpLow = theme.danger, armor = Color(110, 170, 230),
    }
end
local function hudPanel(x, y, w, h)
    local p = hudStyle()
    local u = math.Clamp(ScrH() / 1080, 0.85, 1.3)
    if p.drawBack then p.drawBack(p, x, y, w, h, u) end
    surface.SetDrawColor(p.panel)
    surface.DrawRect(x, y, w, h)
    if p.drawFront then p.drawFront(p, x, y, w, h, u) end
    surface.SetDrawColor(p.border)
    surface.DrawOutlinedRect(x, y, w, h, 1)
end
local function bar(x, y, w, h, frac, color)
    surface.SetDrawColor(255, 255, 255, 24)
    surface.DrawRect(x, y, w, h)
    frac = math.Clamp(frac or 0, 0, 1)
    if frac > 0 then
        surface.SetDrawColor(color)
        surface.DrawRect(x, y, math.max(h, w * frac), h)
    end
end
local function weaponName(weapon)
    local name = weapon.GetPrintName and weapon:GetPrintName() or ""
    if string.StartsWith(name, "#") then name = language.GetPhrase(name:sub(2)) or "" end
    if name == "" or name == weapon:GetClass() then
        name = weapon:GetClass():gsub("^weapon_", ""):gsub("_", " ")
    end
    return name
end
local function drawLowHealthVignette(frac)
    if frac > 0.3 then return end
    local danger = hudStyle().hpLow
    local pulse = (0.3 - frac) / 0.3 * (0.65 + 0.35 * math.sin(CurTime() * 6))
    local band = math.ceil(ScrH() * 0.055)
    for i = 1, 5 do
        local alpha = math.floor(140 * pulse * (1 - (i - 1) / 5))
        if alpha <= 0 then break end
        local o = (i - 1) * band
        surface.SetDrawColor(danger.r, danger.g, danger.b, alpha)
        surface.DrawRect(0, o, ScrW(), band)
        surface.DrawRect(0, ScrH() - o - band, ScrW(), band)
        surface.DrawRect(o, 0, band, ScrH())
        surface.DrawRect(ScrW() - o - band, 0, band, ScrH())
    end
end
local function shadowText(text, font, x, y, color, ax)
    draw.SimpleText(text, font, x + 1, y + 1, SHADOW, ax)
    return draw.SimpleText(text, font, x, y, color, ax)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function drawHUD()
    local player = LocalPlayer()
    if not IsValid(player) or not player:Alive() then
        Shared.hudAnim.hp, Shared.hudAnim.armor = nil, nil
        return
    end

    local state = UI.State
    local p = hudStyle()
    local u = math.Clamp(ScrH() / 1080, 0.85, 1.3)
    local pad = math.floor(11 * u)
    local margin = math.floor(16 * u)

    -- Arrest pill, top-center. Only shown while jailed.
    if state.police and state.police.arrested then
        local received = state.policeReceivedAt or CurTime()
        local remaining = math.max(0, (state.police.remaining or 0) - (CurTime() - received))
        local text = string.format("ARRESTED  %d:%02d  %s", math.floor(remaining / 60), remaining % 60,
            UI.FitText(state.police.reason or "jailed", "LifeRP.HUDTiny", math.floor(220 * u)))
        local tinyH = textHeight("LifeRP.HUDTiny")
        local tw = textSize("LifeRP.HUDTiny", text)
        local ph, pw = tinyH + math.floor(10 * u), tw + pad * 2
        local px, py = math.floor((ScrW() - pw) / 2), margin
        surface.SetDrawColor(UI.Theme.danger.r, UI.Theme.danger.g, UI.Theme.danger.b, 228)
        surface.DrawRect(px, py, pw, ph)
        shadowText(text, "LifeRP.HUDTiny", px + pw / 2, py + math.floor((ph - tinyH) / 2), p.text, TEXT_ALIGN_CENTER)
    end

    local maxHp = math.max(1, player:GetMaxHealth())
    local hp = player:Health()
    local ease = math.Clamp(FrameTime() * 9, 0, 1)
    Shared.hudAnim.hp = Shared.hudAnim.hp and Shared.hudAnim.hp + (hp - Shared.hudAnim.hp) * ease or hp
    if math.abs(Shared.hudAnim.hp - hp) < 0.05 then Shared.hudAnim.hp = hp end
    local armor = player:Armor()
    Shared.hudAnim.armor = Shared.hudAnim.armor and Shared.hudAnim.armor + (armor - Shared.hudAnim.armor) * ease or armor
    if math.abs(Shared.hudAnim.armor - armor) < 0.05 then Shared.hudAnim.armor = armor end
    drawLowHealthVignette(hp / maxHp)

    if not state.character then
        local text = "No character  |  F4"
        local smallH = textHeight("LifeRP.HUDSmall")
        local tw = textSize("LifeRP.HUDSmall", text)
        local w, h = tw + pad * 2, smallH + pad
        local x, y = margin, ScrH() - h - margin
        hudPanel(x, y, w, h)
        shadowText(text, "LifeRP.HUDSmall", x + pad, y + math.floor((h - smallH) / 2), p.muted)
        return
    end

    local hasArmor = armor > 0
    local width = math.floor(322 * u)
    local nameH, moneyH = textHeight("LifeRP.HUDName"), textHeight("LifeRP.HUD")
    local jobH, numH = textHeight("LifeRP.HUDTiny"), textHeight("LifeRP.HUDBar")
    local topH = math.max(nameH, moneyH)
    local gap1 = math.max(3, math.floor(4 * u))
    local gap2 = math.max(4, math.floor(6 * u))
    local gap3 = math.max(3, math.floor(5 * u))
    local hpBarH = math.max(8, math.floor(11 * u))
    local armorBarH = math.max(6, math.floor(7 * u))
    local hpRowH = math.max(hpBarH, numH)
    local armorRowH = math.max(armorBarH, numH)
    local height = pad + topH + gap1 + jobH + gap2 + hpRowH
        + (hasArmor and (gap3 + armorRowH) or 0) + pad
    local x, y = margin, ScrH() - height - margin
    hudPanel(x, y, width, height)

    local moneyText = UI.Money(state.cash or state.balance or 0)
    local moneyColor = p.money
    if CurTime() - Shared.hudAnim.moneyAt < 2.5 and Shared.hudAnim.moneyDelta < 0 then moneyColor = UI.Theme.danger end
    local moneyW = textSize("LifeRP.HUD", moneyText)
    shadowText(moneyText, "LifeRP.HUD", x + width - pad, y + pad + math.floor((topH - moneyH) / 2),
        moneyColor, TEXT_ALIGN_RIGHT)
    local name = UI.FitText(state.character.name or "Unknown", "LifeRP.HUDName",
        width - pad * 2 - moneyW - math.floor(10 * u))
    shadowText(name, "LifeRP.HUDName", x + pad, y + pad + math.floor((topH - nameH) / 2), p.text)

    local jobLine = state.character.jobName or (state.job and state.job.name) or "Citizen"
    if state.character.title and state.character.title ~= "" then jobLine = jobLine .. " - " .. state.character.title end
    local salary = state.job and tonumber(state.job.salary) or 0
    if salary > 0 then jobLine = jobLine .. "  + " .. UI.Money(salary) end
    if state.credits then jobLine = jobLine .. "  CR " .. tostring(math.floor(state.credits.balance or 0)) end
    if state.idle or state.character.idle then jobLine = jobLine .. "  AFK" end
    local speaking = CurTime() < Shared.hudAnim.voiceUntil
    local voiceTextW = speaking and textSize("LifeRP.HUDTiny", "VOICE") or 0
    local dotW = speaking and (math.max(6, math.floor(8 * u)) + math.floor(5 * u)) or 0
    local jobY = y + pad + topH + gap1
    shadowText(UI.FitText(jobLine, "LifeRP.HUDTiny", width - pad * 2 - voiceTextW - dotW), "LifeRP.HUDTiny",
        x + pad, jobY, p.muted)
    if speaking then
        local dot = math.max(6, math.floor(8 * u))
        surface.SetDrawColor(p.accent)
        surface.DrawRect(x + width - pad - voiceTextW - dotW, jobY + math.floor((jobH - dot) / 2), dot, dot)
        shadowText("VOICE", "LifeRP.HUDTiny", x + width - pad, jobY, p.accent, TEXT_ALIGN_RIGHT)
    end

    local numW = math.max(textSize("LifeRP.HUDBar", tostring(math.floor(hp + 0.5))),
        textSize("LifeRP.HUDBar", tostring(math.floor(armor + 0.5))), math.floor(38 * u))
    local barW = width - pad * 2 - numW - math.floor(6 * u)
    local hpRowY = jobY + jobH + gap2
    local frac = Shared.hudAnim.hp / maxHp
    local hpColor = frac > 0.5 and p.hpGood or (frac > 0.25 and p.hpMid or p.hpLow)
    bar(x + pad, hpRowY + math.floor((hpRowH - hpBarH) / 2), barW, hpBarH, frac, hpColor)
    shadowText(tostring(math.floor(hp + 0.5)), "LifeRP.HUDBar", x + width - pad,
        hpRowY + math.floor((hpRowH - numH) / 2), p.text, TEXT_ALIGN_RIGHT)

    if hasArmor then
        local armorRowY = hpRowY + hpRowH + gap3
        local maxArmor = math.max(1, player:GetMaxArmor())
        bar(x + pad, armorRowY + math.floor((armorRowH - armorBarH) / 2), barW, armorBarH,
            Shared.hudAnim.armor / maxArmor, p.armor)
        shadowText(tostring(math.floor(armor + 0.5)), "LifeRP.HUDBar", x + width - pad,
            armorRowY + math.floor((armorRowH - numH) / 2), p.armor, TEXT_ALIGN_RIGHT)
    end
end
local function drawAmmo(player)
    if player:InVehicle() then return end
    local weapon = player:GetActiveWeapon()
    if not IsValid(weapon) then return end
    local hint = WEAPON_HINTS[weapon:GetClass()]
    if hint then
        local u = math.Clamp(ScrH() / 1080, 0.85, 1.3)
        local p = hudStyle()
        local tw, th = textSize("LifeRP.HUDTiny", hint)
        local pad, margin = math.floor(11 * u), math.floor(16 * u)
        local w, h = tw + pad * 2, th + pad * 2
        local x, y = ScrW() - w - margin, ScrH() - h - margin
        hudPanel(x, y, w, h)
        shadowText(hint, "LifeRP.HUDTiny", x + pad, y + pad, p.text)
        return
    end
    local clip = weapon:Clip1()
    if clip < 0 then return end

    local u = math.Clamp(ScrH() / 1080, 0.85, 1.3)
    local pad, margin = math.floor(11 * u), math.floor(16 * u)
    local p = hudStyle()
    local ammoType = weapon:GetPrimaryAmmoType()
    local reserve = ammoType >= 0 and player:GetAmmoCount(ammoType) or nil
    local clipText, reserveText = tostring(clip), reserve and (" / " .. reserve) or ""
    local name = string.upper(weaponName(weapon))

    surface.SetFont("LifeRP.HUDAmmo")
    local clipW = surface.GetTextSize(clipText)
    surface.SetFont("LifeRP.HUDSmall")
    local reserveW = surface.GetTextSize(reserveText)
    surface.SetFont("LifeRP.HUDTiny")
    local nameW = surface.GetTextSize(name)
    local showReload = clip == 0 and reserve and reserve > 0
    local nameH, ammoH, smallH = textHeight("LifeRP.HUDTiny"), textHeight("LifeRP.HUDAmmo"), textHeight("LifeRP.HUDSmall")
    local lineGap = math.max(2, math.floor(3 * u))
    local width = math.max(nameW, clipW + reserveW) + pad * 2
    local height = pad + nameH + lineGap + ammoH + (showReload and (lineGap + nameH) or 0) + pad
    local x, y = ScrW() - width - margin, ScrH() - height - margin
    hudPanel(x, y, width, height)

    shadowText(UI.FitText(name, "LifeRP.HUDTiny", width - pad * 2), "LifeRP.HUDTiny",
        x + width - pad, y + pad, p.muted, TEXT_ALIGN_RIGHT)
    local lineY = y + pad + nameH + lineGap
    local startX = x + width - pad - clipW - reserveW
    shadowText(clipText, "LifeRP.HUDAmmo", startX, lineY,
        clip == 0 and p.hpLow or p.text)
    if reserveText ~= "" then
        shadowText(reserveText, "LifeRP.HUDSmall", startX + clipW, lineY + (ammoH - smallH), p.muted)
    end
    if showReload and CurTime() % 1 < 0.65 then
        shadowText("RELOAD", "LifeRP.HUDTiny", x + width - pad, lineY + ammoH + lineGap,
            p.hpMid, TEXT_ALIGN_RIGHT)
    end
end
local function isWorldOwnedProp(ent)
    if ent:IsVehicle() then return true end
    local class = string.lower(ent:GetClass())
    if DOOR_CLASSES[class] then return false end
    return string.sub(class, 1, 5) == "prop_" or string.sub(class, 1, 5) == "seat_"
end

local function drawOwnerHint(ply)
    if not ply:Alive() or ply:InVehicle() then return end
    if gui.IsGameUIVisible() or vgui.GetKeyboardFocus() then return end
    local trace = ply:GetEyeTrace()
    local ent = trace.Entity
    if not IsValid(ent) or ent:IsWorld() or ent:IsPlayer() or ent:IsNPC() or ent:IsWeapon() then return end
    if DOOR_CLASSES[string.lower(ent:GetClass())] then return end
    if ply:EyePos():DistToSqr(trace.HitPos) > OWNER_HINT_RANGE_SQR then return end

    local ownership = Core.Service("ownership")
    local owner = ownership.GetOwner(ent)
    if not owner and not isWorldOwnedProp(ent) then return end

    local u = math.Clamp(ScrH() / 1080, 0.85, 1.3)
    local p = hudStyle()
    local text, color
    if owner then
        local ownerPly = player.GetBySteamID64(owner.steamid)
        if IsValid(ownerPly) then
            text = "Owner: " .. owner.name
            color = p.text
        else
            text = "Owner: " .. owner.name .. " (Disconnected)"
            color = p.hpMid
        end
    else
        text = "Owner: World"
        color = p.muted
    end
    local pad, margin = math.floor(11 * u), math.floor(16 * u)
    local tw, th = textSize("LifeRP.HUDSmall", text)
    local w, h = tw + pad * 2, th + pad * 2
    local x = margin
    local y = math.floor((ScrH() - h) / 2)
    hudPanel(x, y, w, h)
    shadowText(text, "LifeRP.HUDSmall", x + pad, y + pad, color)
end

local function drawDoorHint(ply)
    if not ply:Alive() or ply:InVehicle() then return end
    if gui.IsGameUIVisible() or vgui.GetKeyboardFocus() then return end
    local trace = ply:GetEyeTrace()
    local ent = trace.Entity
    if not IsValid(ent) or not DOOR_CLASSES[string.lower(ent:GetClass())] then return end
    if ply:GetPos():DistToSqr(ent:GetPos()) > DOOR_HINT_RANGE_SQR then return end

    local ownership = Core.Service("ownership")
    local owner = ownership.GetDoorOwner(ent)
    local u = math.Clamp(ScrH() / 1080, 0.85, 1.3)
    local p = hudStyle()
    local lines
    if owner then
        local ownerPly = player.GetBySteamID64(owner.steamid)
        if IsValid(ownerPly) then
            lines = {
                { "Owned by", p.muted },
                { owner.name, p.text },
            }
        else
            lines = {
                { "Owned by", p.muted },
                { owner.name .. " (Disconnected)", p.hpMid },
            }
        end
    else
        lines = {
            { "Unowned", p.warning },
            { "Press F2 or R with Keys to buy — " .. UI.Money(LifeRP.Config.Get("doors.price")), p.text },
        }
    end

    local pad, gap = math.floor(11 * u), math.max(2, math.floor(3 * u))
    local lineH = textHeight("LifeRP.HUDSmall")
    local width = 0
    for _, line in ipairs(lines) do
        width = math.max(width, textSize("LifeRP.HUDSmall", line[1]))
    end
    width = width + pad * 2
    local height = pad * 2 + #lines * lineH + (#lines - 1) * gap
    local x = math.floor((ScrW() - width) / 2)
    local y = math.floor(ScrH() / 2 + DOOR_HINT_OFFSET * u)
    hudPanel(x, y, width, height)
    for index, line in ipairs(lines) do
        shadowText(line[1], "LifeRP.HUDSmall", x + width / 2,
            y + pad + (index - 1) * (lineH + gap), line[2], TEXT_ALIGN_CENTER)
    end
end

local function drawCrosshair(player)
    if not player:Alive() or player:InVehicle() then return end
    if gui.IsGameUIVisible() or vgui.GetKeyboardFocus() then return end
    local weapon = player:GetActiveWeapon()
    if IsValid(weapon) and Shared.NO_CROSSHAIR[weapon:GetClass()] then return end

    local u = math.Clamp(ScrH() / 1080, 0.85, 1.3)
    local gap = math.max(4, math.floor((player:KeyDown(IN_ATTACK) and 10 or 6) * u))
    local len = math.max(6, math.floor(9 * u))
    local thick = math.max(2, math.floor(2 * u))
    local cx, cy = ScrW() / 2, ScrH() / 2
    local rects = {
        { cx - thick / 2, cy - gap - len, thick, len },
        { cx - thick / 2, cy + gap, thick, len },
        { cx - gap - len, cy - thick / 2, len, thick },
        { cx + gap, cy - thick / 2, len, thick },
    }
    for _, pass in ipairs({ { 0, 0, 0, 150 }, { 255, 255, 255, 220 } }) do
        surface.SetDrawColor(pass[1], pass[2], pass[3], pass[4])
        for _, r in ipairs(rects) do surface.DrawRect(r[1], r[2], r[3], r[4]) end
    end
end
local function drawNotifications()
    local p = hudStyle()
    local current = CurTime()
    local u = math.Clamp(ScrH() / 1080, 0.85, 1.3)
    local width = math.floor(300 * u)
    local pad = math.floor(9 * u)
    local lineH = textHeight("LifeRP.HUDSmall") + math.max(2, math.floor(3 * u))
    local y = Shared.NOTIFICATION_MARGIN
    for index = #UI.Notifications, 1, -1 do
        local notification = UI.Notifications[index]
        if current - notification.createdAt > Shared.NOTIFICATION_LIFETIME then
            table.remove(UI.Notifications, index)
        end
    end

    local shown = 0
    for _, notification in ipairs(UI.Notifications) do
        if shown >= 4 then break end
        local age = current - notification.createdAt
        local alpha = 255
        if age > Shared.NOTIFICATION_LIFETIME - 0.8 then
            alpha = math.floor(255 * math.max(0, (Shared.NOTIFICATION_LIFETIME - age) / 0.8))
        end
        local lines = Shared.wrapLines(notification.message, width - pad * 2 - 4, "LifeRP.HUDSmall")
        local height = #lines * lineH + pad * 2
        if y + height > ScrH() - Shared.NOTIFICATION_MARGIN then break end
        local slide = age < 0.25 and math.floor(24 * u * (0.25 - age) / 0.25) or 0
        local x = ScrW() - width - Shared.NOTIFICATION_MARGIN + slide
        local bgAlpha = math.floor(p.panel.a * alpha / 255)

        surface.SetDrawColor(p.panel.r, p.panel.g, p.panel.b, bgAlpha)
        surface.DrawRect(x, y, width, height)
        local color = Shared.notificationColor(notification.kind)
        surface.SetDrawColor(color.r, color.g, color.b, alpha)
        surface.DrawRect(x, y, 3, height)

        surface.SetFont("LifeRP.HUDSmall")
        surface.SetTextColor(p.text.r, p.text.g, p.text.b, alpha)
        for lineIndex, line in ipairs(lines) do
            surface.SetTextPos(x + pad + 3, y + pad + (lineIndex - 1) * lineH)
            surface.DrawText(line)
        end
        y = y + height + math.floor(6 * u)
        shown = shown + 1
    end
end

Shared.drawHUD = drawHUD
Shared.drawAmmo = drawAmmo
Shared.drawOwnerHint = drawOwnerHint
Shared.drawDoorHint = drawDoorHint
Shared.drawCrosshair = drawCrosshair
Shared.drawNotifications = drawNotifications

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Hud.Start(function(ctx)
end)
