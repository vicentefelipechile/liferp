-- =========================================================================================================
-- LifeRP / client/ui.lua
-- HUD, notifications, key bindings and client state cache. Presentation only.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.UI = LifeRP.UI or {}

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local NOTIFICATION_LIFETIME = 5
local NOTIFICATION_MARGIN = 18
local HIDDEN_HUD = { CHudHealth = true, CHudAmmo = true, CHudCrosshair = true, CHudSecondaryAmmo = true, CHudBattery = true }
local NO_CROSSHAIR = { weapon_physgun = true, weapon_toolgun = true, weapon_camera = true }
local hudAnim = { hp = nil, armor = nil, lastBalance = nil, moneyDelta = 0, moneyAt = -10, voiceUntil = 0, styleKey = "neutral" }
local CHAT_PREFIX_COLOR = Color(150, 150, 150)
local CHAT_NAME_COLOR = Color(120, 190, 255)
local CHAT_ACTION_COLOR = Color(235, 200, 120)
local CHAT_TEXT_COLOR = Color(235, 235, 235)

-- =========================================================================================================
-- State
-- =========================================================================================================

UI.State = UI.State or {
    character = nil,
    balance = nil,
    currency = "$",
    job = nil,
    police = nil,
    policeReceivedAt = 0,
    adminCaps = nil,
}
UI.Notifications = UI.Notifications or {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function addNotification(message, kind)
    if type(message) ~= "string" or message == "" then return end
    table.insert(UI.Notifications, {
        message = U.Truncate(message, 240),
        kind = kind or "info",
        createdAt = CurTime(),
    })
    while #UI.Notifications > 5 do table.remove(UI.Notifications, 1) end
end

function UI.Notify(message, kind)
    addNotification(message, kind)
end

function UI.Open(menu)
    if menu == "inventory" and UI.OpenInventory then
        UI.OpenInventory()
    elseif menu == "characters" and UI.OpenCharacters then
        UI.OpenCharacters()
    elseif menu == "admin" and UI.OpenAdminPanel then
        UI.OpenAdminPanel()
    elseif menu == "help" and UI.OpenMain then
        UI.OpenMain("help")
    elseif UI.OpenMain then
        UI.OpenMain(menu)
    end
end

function UI.Refresh()
    local mainOpen = IsValid(UI.MainFrame)
    if mainOpen and UI.OpenMain then
        local tab = UI.CurrentMainTab
        UI.OpenMain(tab)
    end
    if not mainOpen and UI.RefreshInventory then UI.RefreshInventory() end
end

local function notificationColor(kind)
    if kind == "success" then return UI.Theme.good end
    if kind == "warning" then return UI.Theme.warning end
    if kind == "error" then return UI.Theme.danger end
    return UI.Theme.accent
end

local function wrapLines(text, maxWidth, font)
    surface.SetFont(font)
    local lines = {}
    local current = ""
    for word in string.gmatch(text, "%S+") do
        if surface.GetTextSize(word) > maxWidth then
            if current ~= "" then lines[#lines + 1] = current end
            current = ""
            for character in string.gmatch(word, "[%z\1-\127\194-\244][\128-\191]*") do
                if surface.GetTextSize(current .. character) > maxWidth and current ~= "" then
                    lines[#lines + 1] = current
                    current = ""
                end
                current = current .. character
            end
        else
            local candidate = current == "" and word or (current .. " " .. word)
            if surface.GetTextSize(candidate) > maxWidth and current ~= "" then
                lines[#lines + 1] = current
                current = word
            else
                current = candidate
            end
        end
    end
    if current ~= "" then lines[#lines + 1] = current end
    return lines
end

-- =========================================================================================================
-- HUD
-- =========================================================================================================

local SHADOW = Color(0, 0, 0, 210)
local function shadowText(text, font, x, y, color, ax)
    draw.SimpleText(text, font, x + 1, y + 1, SHADOW, ax)
    return draw.SimpleText(text, font, x, y, color, ax)
end

local function textSize(font, text)
    surface.SetFont(font)
    return surface.GetTextSize(text)
end

local function textHeight(font)
    local _, h = textSize(font, "Ag")
    return h
end

local function hudStyle()
    local styles = Core.Service("HUDStyles")
    local style = styles and styles.Get and styles.Get(hudAnim.styleKey)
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
    if name:sub(1, 1) == "#" then name = language.GetPhrase(name:sub(2)) or "" end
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

local function drawHUD()
    local player = LocalPlayer()
    if not IsValid(player) or not player:Alive() then
        hudAnim.hp, hudAnim.armor = nil, nil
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
    hudAnim.hp = hudAnim.hp and hudAnim.hp + (hp - hudAnim.hp) * ease or hp
    if math.abs(hudAnim.hp - hp) < 0.05 then hudAnim.hp = hp end
    local armor = player:Armor()
    hudAnim.armor = hudAnim.armor and hudAnim.armor + (armor - hudAnim.armor) * ease or armor
    if math.abs(hudAnim.armor - armor) < 0.05 then hudAnim.armor = armor end
    drawLowHealthVignette(hp / maxHp)

    if not state.character then
        local text = "No character  |  F2"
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

    local moneyText = UI.Money(state.balance or 0)
    local moneyColor = p.money
    if CurTime() - hudAnim.moneyAt < 2.5 and hudAnim.moneyDelta < 0 then moneyColor = UI.Theme.danger end
    local moneyW = textSize("LifeRP.HUD", moneyText)
    shadowText(moneyText, "LifeRP.HUD", x + width - pad, y + pad + math.floor((topH - moneyH) / 2),
        moneyColor, TEXT_ALIGN_RIGHT)
    local name = UI.FitText(state.character.name or "Unknown", "LifeRP.HUDName",
        width - pad * 2 - moneyW - math.floor(10 * u))
    shadowText(name, "LifeRP.HUDName", x + pad, y + pad + math.floor((topH - nameH) / 2), p.text)

    local jobLine = state.character.jobName or (state.job and state.job.name) or "Citizen"
    local salary = state.job and tonumber(state.job.salary) or 0
    if salary > 0 then jobLine = jobLine .. "  + " .. UI.Money(salary) end
    local speaking = CurTime() < hudAnim.voiceUntil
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
    local frac = hudAnim.hp / maxHp
    local hpColor = frac > 0.5 and p.hpGood or (frac > 0.25 and p.hpMid or p.hpLow)
    bar(x + pad, hpRowY + math.floor((hpRowH - hpBarH) / 2), barW, hpBarH, frac, hpColor)
    shadowText(tostring(math.floor(hp + 0.5)), "LifeRP.HUDBar", x + width - pad,
        hpRowY + math.floor((hpRowH - numH) / 2), p.text, TEXT_ALIGN_RIGHT)

    if hasArmor then
        local armorRowY = hpRowY + hpRowH + gap3
        local maxArmor = math.max(1, player:GetMaxArmor())
        bar(x + pad, armorRowY + math.floor((armorRowH - armorBarH) / 2), barW, armorBarH,
            hudAnim.armor / maxArmor, p.armor)
        shadowText(tostring(math.floor(armor + 0.5)), "LifeRP.HUDBar", x + width - pad,
            armorRowY + math.floor((armorRowH - numH) / 2), p.armor, TEXT_ALIGN_RIGHT)
    end
end

local function drawAmmo(player)
    if player:InVehicle() then return end
    local weapon = player:GetActiveWeapon()
    if not IsValid(weapon) then return end
    if weapon:GetClass() == "liferp_pocket" then
        local u = math.Clamp(ScrH() / 1080, 0.85, 1.3)
        local p = hudStyle()
        local hint = "POCKET  LMB store · RMB take out · R inventory"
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

local function drawCrosshair(player)
    if not player:Alive() or player:InVehicle() then return end
    if gui.IsGameUIVisible() or vgui.GetKeyboardFocus() then return end
    local weapon = player:GetActiveWeapon()
    if IsValid(weapon) and NO_CROSSHAIR[weapon:GetClass()] then return end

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
    local y = NOTIFICATION_MARGIN
    for index = #UI.Notifications, 1, -1 do
        local notification = UI.Notifications[index]
        if current - notification.createdAt > NOTIFICATION_LIFETIME then
            table.remove(UI.Notifications, index)
        end
    end

    local shown = 0
    for _, notification in ipairs(UI.Notifications) do
        if shown >= 4 then break end
        local age = current - notification.createdAt
        local alpha = 255
        if age > NOTIFICATION_LIFETIME - 0.8 then
            alpha = math.floor(255 * math.max(0, (NOTIFICATION_LIFETIME - age) / 0.8))
        end
        local lines = wrapLines(notification.message, width - pad * 2 - 4, "LifeRP.HUDSmall")
        local height = #lines * lineH + pad * 2
        if y + height > ScrH() - NOTIFICATION_MARGIN then break end
        local slide = age < 0.25 and math.floor(24 * u * (0.25 - age) / 0.25) or 0
        local x = ScrW() - width - NOTIFICATION_MARGIN + slide
        local bgAlpha = math.floor(p.panel.a * alpha / 255)

        surface.SetDrawColor(p.panel.r, p.panel.g, p.panel.b, bgAlpha)
        surface.DrawRect(x, y, width, height)
        local color = notificationColor(notification.kind)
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

-- =========================================================================================================
-- Module
-- =========================================================================================================

LifeRP.Core.Module("UI", {
    version = "0.1.0",
    realm = Enums.Realm.CLIENT,
    dependencies = { "Config", "HUDStyles" },
    api = { "Open", "Notify", "Refresh" },
    rawApi = { "Open", "Notify", "Refresh" },
    description = "HUD, notifications, menus and client presentation state.",
    reload = "client/ui.lua",

    init = function(ctx)
        ctx.Api.Open = UI.Open
        ctx.Api.Notify = UI.Notify
        ctx.Api.Refresh = UI.Refresh
        ctx.SetService(UI)
    end,

    start = function(ctx)
        ctx.OnPush("chat.message", function(data)
            if type(data) ~= "table" or type(data.name) ~= "string" or type(data.text) ~= "string" then return end
            if data.channel == Enums.ChatChannel.IC then
                chat.AddText(CHAT_PREFIX_COLOR, "[IC] ", CHAT_NAME_COLOR, data.name, CHAT_PREFIX_COLOR, ": ", CHAT_TEXT_COLOR, data.text)
            elseif data.channel == Enums.ChatChannel.OOC then
                chat.AddText(CHAT_PREFIX_COLOR, "[OOC] ", CHAT_NAME_COLOR, data.name, CHAT_PREFIX_COLOR, ": ", CHAT_TEXT_COLOR, data.text)
            elseif data.channel == Enums.ChatChannel.ME then
                chat.AddText(CHAT_ACTION_COLOR, "* ", CHAT_NAME_COLOR, data.name, " ", CHAT_TEXT_COLOR, data.text)
            end
        end)

        ctx.OnPush("core.notify", function(data)
            if type(data) == "table" then UI.Notify(data.message, data.kind) end
        end)

        ctx.OnPush("ui.open", function(data)
            if type(data) == "table" and type(data.menu) == "string" then UI.Open(data.menu) end
        end)

        ctx.OnPush("players.state", function(data)
            UI.State.character = type(data) == "table" and data.character or nil
        end)

        ctx.OnPush("economy.state", function(data)
            if type(data) ~= "table" then return end
            local balance = tonumber(data.balance)
            if balance ~= nil then
                if hudAnim.lastBalance ~= nil and balance ~= hudAnim.lastBalance then
                    hudAnim.moneyDelta = balance - hudAnim.lastBalance
                    hudAnim.moneyAt = CurTime()
                end
                hudAnim.lastBalance = balance
            end
            UI.State.balance = data.balance
            UI.State.currency = data.currency or UI.State.currency
        end)

        ctx.OnPush("jobs.state", function(data)
            if type(data) ~= "table" then return end
            UI.State.job = data.job
            if UI.State.character and data.job then UI.State.character.jobName = data.job.name end
        end)

        ctx.OnPush("police.state", function(data)
            UI.State.police = type(data) == "table" and data or nil
            UI.State.policeReceivedAt = CurTime()
        end)

        ctx.OnPush("core.module_reloaded", function(data)
            if type(data) == "table" then
                UI.Notify(string.format("Module %s reloaded (generation %d).", tostring(data.module), tonumber(data.generation) or 0), "success")
                UI.Refresh()
            end
        end)

        CreateClientConVar("liferp_hud_style", "neutral", true, true,
            "LifeRP HUD style id (see HUDStyles.List): neutral, synthwave, tactical, arctic.")
        hudAnim.styleKey = GetConVar("liferp_hud_style"):GetString()
        cvars.AddChangeCallback("liferp_hud_style", function(_, _, value)
            hudAnim.styleKey = value
        end, "LifeRP.HUDStyle")

        ctx.Hook("HUDShouldDraw", function(name)
            if HIDDEN_HUD[name] then return false end
        end)

        ctx.Hook("PlayerStartVoice", function(ply)
            if ply == LocalPlayer() then hudAnim.voiceUntil = CurTime() + 0.4 end
        end)

        ctx.Hook("PlayerEndVoice", function(ply)
            if ply == LocalPlayer() then hudAnim.voiceUntil = CurTime() + 0.4 end
        end)

        ctx.Hook("HUDPaint", function()
            local player = LocalPlayer()
            if IsValid(player) and player:Alive() then
                drawHUD()
                drawAmmo(player)
                drawCrosshair(player)
            else
                drawHUD()
            end
            drawNotifications()
        end)

        ctx.Hook("PlayerBindPress", function(ply, bind, pressed)
            if not pressed then return end
            if bind == "gm_showhelp" then
                if UI.OpenMain then UI.OpenMain("help") end
                return true
            elseif bind == "gm_showspare2" then
                if UI.OpenMain then UI.OpenMain(UI.CurrentMainTab or "jobs") end
                return true
            elseif bind == "gm_showteam" then
                if UI.OpenCharacters then UI.OpenCharacters() end
                return true
            end
        end)

        concommand.Add("liferp_menu", function(_, _, args)
            if UI.OpenMain then UI.OpenMain(args[1] or "jobs") end
        end)
        concommand.Add("liferp_inventory", function()
            if UI.ToggleInventory then UI.ToggleInventory()
            elseif UI.OpenInventory then UI.OpenInventory() end
        end)
        concommand.Add("liferp_character", function()
            if UI.OpenCharacters then UI.OpenCharacters() end
        end)
        concommand.Add("liferp_admin", function()
            if UI.OpenAdminPanel then UI.OpenAdminPanel() end
        end)

        timer.Simple(1, function()
            Core.Request("players.characters", {}, function(result)
                if result.ok and type(result.data) == "table" then
                    if UI.OnCharacters then UI.OnCharacters(result.data) end
                end
            end)
        end)
    end,
})
