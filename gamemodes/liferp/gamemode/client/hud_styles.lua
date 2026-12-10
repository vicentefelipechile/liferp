-- =========================================================================================================
-- LifeRP / client/hud_styles.lua
-- Registrable HUD style catalog. UI draws decor behind the style panel veil.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.UI = LifeRP.UI or {}

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Registry
-- =========================================================================================================

local SERVICE = {}
local STYLES = {}
local BY_KEY = {}

SERVICE.Register = function(id, spec)
    if type(id) ~= "string" or id == "" or type(spec) ~= "table" then return false end
    if type(spec.panel) ~= "table" or type(spec.border) ~= "table" or type(spec.text) ~= "table" then
        return false
    end
    spec.id = id
    if BY_KEY[id] then
        for i, existing in ipairs(STYLES) do
            if existing.id == id then STYLES[i] = spec break end
        end
    else
        STYLES[#STYLES + 1] = spec
    end
    BY_KEY[id] = spec
    return true
end

SERVICE.Get = function(id)
    return BY_KEY[id] or BY_KEY.neutral or STYLES[1]
end

SERVICE.List = function()
    local ids = {}
    for i, spec in ipairs(STYLES) do ids[i] = spec.id end
    return ids
end

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function lerpColor(a, b, t, alpha)
    return Color(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, alpha)
end

local function hash01(n)
    local v = math.sin(n * 127.1) * 43758.5453
    return v - math.floor(v)
end

-- =========================================================================================================
-- Decor. drawBack runs behind the translucent panel color; drawFront runs on
-- the panel but outside text rows. Keep alphas low so data stays readable.
-- =========================================================================================================

local function synthwaveBack(p, x, y, w, h, u)
    local t = CurTime()
    local spacing = math.max(10, math.floor(22 * u))
    surface.SetDrawColor(90, 220, 255, 26)
    for lx = x - spacing + (t * 36 % spacing), x + w, spacing do surface.DrawRect(lx, y, 1, h) end
    local hSpacing = math.max(8, math.floor(14 * u))
    surface.SetDrawColor(255, 110, 220, 22)
    for ly = y - hSpacing + (t * 28 % hSpacing), y + h, hSpacing do surface.DrawRect(x, ly, w, 1) end

    local cx, cy = x + w / 2, y + h / 2 + math.sin(t * 0.8) * 2 * u
    local r = math.min(w, h) * 0.46
    local cTop, cBottom = Color(255, 210, 90), Color(255, 70, 170)
    for row = -r, r, 2 do
        local halfW = math.sqrt(math.max(0, r * r - row * row))
        surface.SetDrawColor(lerpColor(cTop, cBottom, row / r * 0.5 + 0.5, 105))
        surface.DrawRect(cx - halfW, cy + row, halfW * 2, 2)
    end
    surface.SetDrawColor(18, 8, 34, 255)
    local slatY, slatGap, slatThick = cy + r * 0.15, math.max(2, math.floor(4 * u)), 1
    while slatY < cy + r do
        surface.DrawRect(cx - r, slatY, r * 2, slatThick)
        slatY, slatThick = slatY + slatGap + slatThick, slatThick + 1
    end
end

local function tacticalBack(p, x, y, w, h, u)
    local sweepW = math.floor(34 * u)
    local sx = x - sweepW + (CurTime() * 70 % (w + sweepW * 2))
    surface.SetDrawColor(p.accent.r, p.accent.g, p.accent.b, 20)
    surface.DrawRect(sx, y, sweepW * 0.6, h)
    surface.SetDrawColor(p.accent.r, p.accent.g, p.accent.b, 10)
    surface.DrawRect(sx + sweepW * 0.6, y, sweepW * 0.4, h)
end

local function tacticalFront(p, x, y, w, h, u)
    local stripH = math.max(4, math.floor(5 * u))
    surface.SetDrawColor(p.accent.r, p.accent.g, p.accent.b, 150)
    local off = CurTime() * 40 % 12
    for sx = x - 12 + off, x + w, 12 do
        if sx >= x and sx + stripH <= x + w then surface.DrawLine(sx, y + stripH, sx + stripH, y) end
    end
    local len, thick = math.max(8, math.floor(10 * u)), 2
    surface.SetDrawColor(p.accent.r, p.accent.g, p.accent.b, 210)
    surface.DrawRect(x, y, len, thick)
    surface.DrawRect(x, y, thick, len)
    surface.DrawRect(x + w - len, y, len, thick)
    surface.DrawRect(x + w - thick, y, thick, len)
    surface.DrawRect(x, y + h - thick, len, thick)
    surface.DrawRect(x, y + h - len, thick, len)
    surface.DrawRect(x + w - len, y + h - thick, len, thick)
    surface.DrawRect(x + w - thick, y + h - len, thick, len)
end

local function arcticBack(p, x, y, w, h, u)
    local t = CurTime()
    local bands = { Color(90, 255, 200), Color(110, 220, 255), Color(190, 140, 255) }
    for i, c in ipairs(bands) do
        local bh = h * 0.2
        local by = y + h * (0.1 + 0.26 * (i - 1)) + math.sin(t * 0.6 + i * 1.7) * 3 * u
        surface.SetDrawColor(c.r, c.g, c.b, 40)
        surface.DrawRect(x, by, w, bh)
    end
    surface.SetDrawColor(255, 255, 255, 110)
    for i = 1, 16 do
        local px = x + (hash01(i) * w + t * (hash01(i * 7) - 0.5) * 10 * u) % w
        local py = y + (hash01(i * 5) * h + t * (hash01(i * 3) * 14 + 10) * u) % h
        local size = i % 3 == 0 and 3 or 2
        surface.DrawRect(px, py, size, size)
    end
end

local function neutralFront(p, x, y, w, h, u)
    surface.SetDrawColor(p.accent.r, p.accent.g, p.accent.b, 70)
    surface.DrawRect(x, y, w, 2)
end

-- =========================================================================================================
-- Built-in styles. Other client files may register more via Service("HUDStyles").Register(id, spec).
-- =========================================================================================================

local BUILTINS = {
    {
        id = "neutral",
        panel = Color(12, 12, 14, 238), border = Color(255, 255, 255, 110), accent = Color(190, 190, 190),
        text = Color(230, 230, 230), muted = Color(163, 163, 163), money = Color(140, 185, 125),
        hpGood = Color(140, 185, 125), hpMid = Color(211, 176, 108), hpLow = Color(206, 114, 104),
        armor = Color(110, 170, 230),
        drawFront = neutralFront,
    },
    {
        id = "synthwave",
        panel = Color(18, 8, 34, 196), border = Color(90, 220, 255, 160), accent = Color(255, 110, 220),
        text = Color(245, 240, 255), muted = Color(185, 175, 225), money = Color(255, 210, 90),
        hpGood = Color(90, 230, 255), hpMid = Color(255, 210, 90), hpLow = Color(255, 90, 160),
        armor = Color(165, 140, 255),
        drawBack = synthwaveBack,
    },
    {
        id = "tactical",
        panel = Color(18, 22, 16, 208), border = Color(170, 190, 140, 170), accent = Color(170, 200, 130),
        text = Color(235, 240, 225), muted = Color(192, 202, 182), money = Color(190, 220, 140),
        hpGood = Color(150, 200, 120), hpMid = Color(230, 190, 100), hpLow = Color(230, 110, 90),
        armor = Color(205, 210, 170),
        drawBack = tacticalBack,
        drawFront = tacticalFront,
    },
    {
        id = "arctic",
        panel = Color(10, 20, 30, 208), border = Color(150, 220, 255, 170), accent = Color(130, 220, 255),
        text = Color(240, 250, 255), muted = Color(170, 200, 220), money = Color(140, 255, 210),
        hpGood = Color(110, 240, 190), hpMid = Color(255, 220, 120), hpLow = Color(255, 110, 130),
        armor = Color(200, 230, 255),
        drawBack = arcticBack,
    },
}

-- =========================================================================================================
-- Module
-- =========================================================================================================

LifeRP.Core.Module("HUDStyles", {
    version = "0.1.0",
    realm = Enums.Realm.CLIENT,
    dependencies = {},
    api = { "Register", "Get", "List" },
    rawApi = { "Register", "Get", "List" },
    reload = "client/hud_styles.lua",
    description = "Registrable HUD style catalog: palettes and animated panel decor.",

    init = function(ctx)
        for _, name in ipairs({ "Register", "Get", "List" }) do
            ctx.Api[name] = SERVICE[name]
        end
        ctx.SetService(SERVICE)
        for _, spec in ipairs(BUILTINS) do SERVICE.Register(spec.id, spec) end
    end,
})
