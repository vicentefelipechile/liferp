-- =========================================================================================================
-- LifeRP / client/admin_panel/catalog.lua
-- Catalog tabs: Jobs, catalog category editors, Categories, map positions, Credits and Pocket.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local CatalogTabs = Core.Extend("admin_panel").To("catalog")
local Shared = CatalogTabs.Category().Shared
local Priv = Enums.Privilege

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function addPage(sheet, name)
    local page = vgui.Create("DPanel", sheet)
    page.Paint = function() end
    sheet:AddSheet(name, page, nil)
    return page
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildCatalogTabs(sheet)
    local payload = Shared.Admin.payload
    if not payload then return end
    local editable = Shared.can(Priv.CONFIG_EDIT)
    for _, section in ipairs(UI.CatalogSections(payload)) do
        local page = addPage(sheet, section[2])
        UI.BuildAdminCatalogSection(page, section[1], payload, editable, Shared.markDraftDirty, function()
            Shared.saveDraft(true)
        end)
        if not section[4] then sheet:SetSheetVisible(section[2], false) end
    end
    Shared.buildCreditShop(addPage(sheet, "Credits"))
    Shared.buildPocketTab(addPage(sheet, "Pocket"))
    Shared.Admin.onFieldChanged = function(key, value)
        for _, category in ipairs(LifeRP.Catalog.Categories()) do
            if category.toggleable and category.enabledKey == key then
                sheet:SetSheetVisible(category.adminTitle or category.title, value ~= false)
            end
        end
    end
end

Shared.buildCatalogTabs = buildCatalogTabs

-- =========================================================================================================
-- Registration
-- =========================================================================================================

CatalogTabs.Start(function(ctx)
end)
