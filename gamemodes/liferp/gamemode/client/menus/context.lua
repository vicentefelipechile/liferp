-- =========================================================================================================
-- LifeRP / client/menus/context.lua
-- F4-style main menu: jobs, shop, properties, character, help and admin access.
-- Inventory is not an F4 tab anymore: /inventory and the pocket weapon open it fullscreen.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.UI = LifeRP.UI or {}

Core = LifeRP.Core
UI = LifeRP.UI
U = LifeRP.Internal.Util

function makeScrollContent(scroll, width, height)
    width = scroll.ContentWidth or width
    local content = vgui.Create("DPanel", scroll)
    content:SetSize(width, height)
    content.Paint = function() end
    scroll:AddItem(content)
    content:SetSize(width, height)
    return content
end

function itemIndex()
    local index = {}
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do index[item.id] = item end
    return index
end

function createSheet(sheet, title, icon)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet(title, scroll, icon)
    return scroll
end

