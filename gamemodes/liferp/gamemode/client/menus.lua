-- =========================================================================================================
-- LifeRP / client/menus.lua
-- Menus category root: shared sheet/content helpers for F4 tabs and work panels.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Menus = LifeRP.Core.Extend("menus")
local Shared = Menus.Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================



local function makeScrollContent(scroll, width, height)
    width = scroll.ContentWidth or width
    local content = vgui.Create("DPanel", scroll)
    content:SetSize(width, height)
    content.Paint = function() end
    scroll:AddItem(content)
    content:SetSize(width, height)
    return content
end

local function itemIndex()
    local index = {}
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do index[item.id] = item end
    return index
end

local function createSheet(sheet, title, icon)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet(title, scroll, icon)
    return scroll
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Shared.makeScrollContent = makeScrollContent
Shared.itemIndex = itemIndex
Shared.createSheet = createSheet

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Menus.Init(function(ctx)
    ctx.SetService(Shared)
end)
