-- =========================================================================================================
-- LifeRP / client/ui/context.lua
-- HUD, notifications, key bindings and client state cache. Presentation only.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.UI = LifeRP.UI or {}

-- =========================================================================================================
-- Imports
-- =========================================================================================================

Core = LifeRP.Core
UI = LifeRP.UI
U = LifeRP.Internal.Util
Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

NOTIFICATION_LIFETIME = 5
NOTIFICATION_MARGIN = 18
HIDDEN_HUD = { CHudHealth = true, CHudAmmo = true, CHudCrosshair = true, CHudSecondaryAmmo = true, CHudBattery = true }
NO_CROSSHAIR = { weapon_physgun = true, weapon_toolgun = true, weapon_camera = true }
hudAnim = { hp = nil, armor = nil, lastBalance = nil, moneyDelta = 0, moneyAt = -10, voiceUntil = 0, styleKey = "neutral" }
CHAT_PREFIX_COLOR = Color(150, 150, 150)
CHAT_NAME_COLOR = Color(120, 190, 255)
CHAT_ACTION_COLOR = Color(235, 200, 120)
CHAT_TEXT_COLOR = Color(235, 235, 235)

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
    collectionNodes = nil,
    collectionMap = nil,
    collectionServerTime = 0,
    collectionProgress = nil,
    collectionRequestId = nil,
    buyers = nil,
    buyersMap = nil,
    sellSnapshot = nil,
    lastReceipt = nil,
    firstIncome = nil,
    zonesActive = nil,
    zonesPreviewEnabled = false,
    zonePreviewZones = nil,
}
UI.Notifications = UI.Notifications or {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

function addNotification(message, kind)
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

function UI.Open(menu, data)
    local custom = UI.Menus and UI.Menus[menu]
    if custom then
        custom(data or {})
        return
    end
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

function notificationColor(kind)
    if kind == "success" then return UI.Theme.good end
    if kind == "warning" then return UI.Theme.warning end
    if kind == "error" then return UI.Theme.danger end
    return UI.Theme.accent
end

function wrapLines(text, maxWidth, font)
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

