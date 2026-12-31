-- =========================================================================================================
-- LifeRP / client/world_labels.lua
-- Reusable large 3D2D status panels for world entities (vaults, washers, lockers, labs, crates...).
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.WorldLabels = LifeRP.WorldLabels or {}
local WorldLabels = LifeRP.WorldLabels

local DEFAULT_ACCENT = Color(94, 184, 168, 255)

function WorldLabels.FormatTime(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local m = math.floor(seconds / 60)
    local s = seconds % 60
    if m >= 60 then
        return string.format("%d:%02d:%02d", math.floor(m / 60), m % 60, s)
    end
    return string.format("%02d:%02d", m, s)
end

function WorldLabels.FormatMoney(amount, currency)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    local text = tostring(amount)
    local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (currency or "$") .. formatted
end

local function entityWorldBounds(ent)
    local mins, maxs
    local scaled = false
    if ent.GetModelBounds then
        local ok, mn, mx = pcall(ent.GetModelBounds, ent)
        if ok and type(mn) == "table" and type(mx) == "table" then mins, maxs = mn, mx end
    end
    if (not mins or not maxs or ((maxs.x - mins.x) < 1 and (maxs.z - mins.z) < 1)) and ent.GetRenderBounds then
        local ok, mn, mx = pcall(ent.GetRenderBounds, ent)
        if ok and type(mn) == "table" and type(mx) == "table" then
            mins, maxs = mn, mx
            scaled = true
        end
    end
    if not mins or not maxs then
        mins, maxs = ent:OBBMins(), ent:OBBMaxs()
    end
    local scale = 1
    if not scaled and ent.GetModelScale then
        scale = tonumber(ent:GetModelScale()) or 1
        if scale <= 0 then scale = 1 end
    end
    mins = mins * scale
    maxs = maxs * scale
    local center = ent:LocalToWorld((mins + maxs) * 0.5)
    return center, math.max(maxs.x - mins.x, maxs.y - mins.y), math.max(1, maxs.z - mins.z)
end

function WorldLabels.BillboardPosition(ent, ply, offset)
    offset = offset or 0
    local center, boundsWidth, boundsHeight = entityWorldBounds(ent)
    local toPlayer = ply:GetShootPos() - center
    toPlayer.z = 0
    if toPlayer:Length() < 0.001 then
        toPlayer = Vector(1, 0, 0)
    else
        toPlayer:Normalize()
    end
    local radius = boundsWidth * 0.5
    local panelPos = center + toPlayer * (radius + 10 + offset)
    -- Same billboard orientation used by the old working 3D2D labels (roll 90 = vertical panel).
    local panelAngle = Angle(0, ply:EyeAngles().y - 90, 90)
    local desiredWidth = math.Clamp(boundsWidth * 1.15, 72, 165)
    local panelScale = desiredWidth / 450
    return panelPos, panelAngle, panelScale
end

local function fitText(text, font, maxWidth)
    text = tostring(text or "")
    if text == "" or not surface or not surface.GetTextSize then return text end
    surface.SetFont(font)
    local width = surface.GetTextSize(text)
    if width <= maxWidth then return text end
    local cut = text
    while #cut > 1 do
        cut = string.sub(cut, 1, #cut - 1)
        if surface.GetTextSize(cut .. "...") <= maxWidth then break end
    end
    return cut .. "..."
end

local function drawRing(cx, cy, radius, thickness, fraction, color, background)
    local segments = 40
    fraction = math.Clamp(tonumber(fraction) or 0, 0, 1)
    surface.SetDrawColor(background.r, background.g, background.b, background.a or 255)
    for i = 1, segments do
        for t = 0, thickness - 1 do
            local a1 = math.rad((i - 1) / segments * 360 - 90)
            local a2 = math.rad(i / segments * 360 - 90)
            surface.DrawLine(cx + math.cos(a1) * (radius - t), cy + math.sin(a1) * (radius - t),
                cx + math.cos(a2) * (radius - t), cy + math.sin(a2) * (radius - t))
        end
    end
    surface.SetDrawColor(color.r, color.g, color.b, color.a or 255)
    local active = math.floor(segments * fraction + 0.5)
    for i = 1, active do
        for t = 0, thickness - 1 do
            local a1 = math.rad((i - 1) / segments * 360 - 90)
            local a2 = math.rad(i / segments * 360 - 90)
            surface.DrawLine(cx + math.cos(a1) * (radius - t), cy + math.sin(a1) * (radius - t),
                cx + math.cos(a2) * (radius - t), cy + math.sin(a2) * (radius - t))
        end
    end
end

-- Draws a DarkRP-style large status panel in 3D space. Coordinates are centered on opts.pos.
function WorldLabels.DrawPanel(opts)
    if type(opts) ~= "table" or not opts.pos then return end
    local width = opts.width or 440
    local height = opts.height or (opts.gauge and 282 or 224)
    local accent = opts.accent or DEFAULT_ACCENT
    local ox, oy = -width / 2, -height / 2
    local title = fitText(opts.title, "LifeRP.WorldTitle", width - 28)
    local subtitle = fitText(opts.subtitle, "LifeRP.WorldBody", width - 28)
    local footer = opts.footer and fitText(opts.footer, "LifeRP.WorldSmall", width - 28) or nil

    cam.Start3D2D(opts.pos, opts.angle or Angle(0, 0, 0), opts.scale or 0.5)
        draw.RoundedBox(16, math.floor(ox), math.floor(oy), width, height, Color(12, 14, 20, 238))
        surface.SetDrawColor(accent.r, accent.g, accent.b, 255)
        surface.DrawOutlinedRect(math.floor(ox), math.floor(oy), width, height, 3)
        draw.RoundedBox(14, math.floor(ox) + 3, math.floor(oy) + 3, width - 6, 6, Color(accent.r, accent.g, accent.b, 200))

        draw.SimpleText(title, "LifeRP.WorldTitle", 0, math.floor(oy + 12), accent, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
        draw.SimpleText(subtitle, "LifeRP.WorldBody", 0, math.floor(oy + 52), Color(224, 228, 236), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)

        if opts.gauge then
            local g = opts.gauge
            local cx, cy, radius = 0, math.floor(oy + 118), 46
            draw.RoundedBox(40, cx - 38, cy - 38, 76, 76, Color(6, 8, 12, 235))
            drawRing(cx, cy, radius, 6, g.fraction or 0, g.color or accent, Color(255, 255, 255, 45))
            draw.SimpleText(fitText(g.label, "LifeRP.WorldSmall", 140), "LifeRP.WorldSmall", cx, cy - 20, Color(200, 206, 216), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            draw.SimpleText(fitText(g.value, "LifeRP.WorldTitle", 140), "LifeRP.WorldTitle", cx, cy + 12, Color(255, 255, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end

        local boxes = opts.boxes or {}
        local count = math.max(1, #boxes)
        local padding, gap = 18, 10
        local boxY = math.floor(oy + (opts.gauge and 178 or 90))
        local boxH = opts.gauge and 66 or 86
        local boxW = math.floor((width - padding * 2 - gap * (count - 1)) / count)
        for i, box in ipairs(boxes) do
            local x = math.floor(ox + padding + (i - 1) * (boxW + gap))
            draw.RoundedBox(10, x, boxY, boxW, boxH, Color(30, 34, 44, 235))
            surface.SetDrawColor(accent.r, accent.g, accent.b, 80)
            surface.DrawOutlinedRect(x, boxY, boxW, boxH, 1)
            draw.SimpleText(fitText(box.title, "LifeRP.WorldSmall", boxW - 12), "LifeRP.WorldSmall", math.floor(x + boxW / 2), boxY + 6,
                Color(170, 178, 192), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
            local valueFont = box.big and "LifeRP.WorldTitle" or "LifeRP.WorldBody"
            draw.SimpleText(fitText(box.value, valueFont, boxW - 12), valueFont, math.floor(x + boxW / 2), boxY + 26,
                box.color or Color(255, 255, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
        end

        if footer and footer ~= "" then
            draw.SimpleText(footer, "LifeRP.WorldSmall", 0, math.floor(oy + height - 18),
                opts.footerColor or Color(205, 211, 222), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
    cam.End3D2D()
end
