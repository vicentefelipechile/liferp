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

local function makeScrollContent(scroll)
    return UI.FillScroll(scroll)
end

local function itemIndex()
    local index = {}
    for _, item in ipairs(LifeRP.Config.Get("items")) do index[item.id] = item end
    return index
end

local function createSheet(sheet, title, icon)
    local scroll = UI.Scroll(sheet)
    sheet:AddSheet(title, scroll, icon)
    return scroll
end

local function createPage(sheet, title)
    local page = vgui.Create("DPanel", sheet)
    page.Paint = function() end
    sheet:AddSheet(title, page)
    return page
end

local function categoryColor(color)
    color = type(color) == "table" and color or {}
    return Color(color[1] or 160, color[2] or 160, color[3] or 160)
end

local function bindSearch(entry, callback)
    entry:SetUpdateOnType(true)
    local function apply()
        callback(tostring(entry:GetValue() or ""))
    end
    -- Always read the entry: Derma may pass the panel as the first OnValueChange argument.
    entry.OnValueChange = function() apply() end
    entry.OnEnter = function() apply() end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Shared.makeScrollContent = makeScrollContent
Shared.itemIndex = itemIndex
Shared.createSheet = createSheet
Shared.createPage = createPage
Shared.categoryColor = categoryColor
Shared.bindSearch = bindSearch

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Menus.Init(function(ctx)
    ctx.SetService(Shared)
end)
