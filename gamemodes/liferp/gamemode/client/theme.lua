-- =========================================================================================================
-- LifeRP / client/theme.lua
-- Shared Derma palette, fonts and text/money helpers.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Theme = LifeRP.Core.Extend("theme")

UI.Theme = {
    background = Color(18, 18, 20, 255),
    panel = Color(29, 29, 32, 255),
    panelAlt = Color(40, 40, 45, 255),
    accent = Color(94, 184, 168, 255),
    accentDark = Color(48, 96, 88, 255),
    text = Color(232, 232, 234, 255),
    muted = Color(158, 158, 164, 255),
    good = Color(140, 185, 125, 255),
    warning = Color(211, 176, 108, 255),
    danger = Color(206, 114, 104, 255),
    border = Color(60, 60, 66, 255),
}

local requestCounter = 0

-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.RequestId()
    requestCounter = requestCounter + 1
    return string.format("ui_%d_%d_%d", os.time(), requestCounter, math.random(1000, 9999))
end

function UI.Currency()
    return LifeRP.Config.Get("economy.currency")
end

function UI.Money(value)
    return U.FormatMoney(value or 0, UI.Currency())
end

function UI.FitText(text, font, width)
    surface.SetFont(font)
    if surface.GetTextSize(text) <= width then return text end
    local result = ""
    for character in string.gmatch(text, "[%z\1-\127\194-\244][\128-\191]*") do
        if surface.GetTextSize(result .. character .. "...") > width then break end
        result = result .. character
    end
    return result .. "..."
end

function UI.ItemColor(category)
    local colors = {
        Food = Color(120, 170, 90),
        Medical = Color(210, 95, 95),
        Weapons = Color(190, 145, 75),
        Tools = Color(150, 150, 150),
    }
    return colors[category] or Color(110, 120, 140)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

local function evenSize(value)
    return math.max(2, math.floor(value / 2 + 0.5) * 2)
end

Theme.Init(function(ctx)
    local hudScale = math.Clamp(ScrH() / 1080, 1.0, 1.25)
    surface.CreateFont("LifeRP.HUD", { font = "Roboto", size = 22, weight = 600 })
    surface.CreateFont("LifeRP.HUDSmall", { font = "Roboto", size = 18, weight = 500 })
    surface.CreateFont("LifeRP.HUDName", { font = "Roboto", size = evenSize(22 * hudScale), weight = 700 })
    surface.CreateFont("LifeRP.HUDTiny", { font = "Roboto", size = evenSize(16 * hudScale), weight = 600 })
    surface.CreateFont("LifeRP.HUDBar", { font = "Roboto", size = evenSize(18 * hudScale), weight = 700 })
    surface.CreateFont("LifeRP.HUDAmmo", { font = "Roboto", size = evenSize(36 * hudScale), weight = 700 })
    surface.CreateFont("LifeRP.Title", { font = "Roboto", size = 24, weight = 700 })
    surface.CreateFont("LifeRP.Subtitle", { font = "Roboto", size = 18, weight = 600 })
    surface.CreateFont("LifeRP.Body", { font = "Roboto", size = 16, weight = 500 })
    surface.CreateFont("LifeRP.Small", { font = "Roboto", size = 14, weight = 500 })
    surface.CreateFont("LifeRP.Label", { font = "Roboto", size = 14, weight = 700 })
    surface.CreateFont("LifeRP.WorldTitle", { font = "Roboto", size = 40, weight = 700 })
    surface.CreateFont("LifeRP.WorldBody", { font = "Roboto", size = 24, weight = 600 })
    surface.CreateFont("LifeRP.WorldSmall", { font = "Roboto", size = 20, weight = 500 })
end)
