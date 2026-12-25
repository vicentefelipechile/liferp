-- =========================================================================================================
-- LifeRP / client/admin_panel/properties.lua
-- Properties tab: every Properties setting except the on/off switch, which stays in Settings.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local UI = LifeRP.UI
local Enums = LifeRP.Enums
local Schema = LifeRP.ConfigSchema

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local PropertiesTab = LifeRP.Core.Extend("admin_panel").To("properties")
local Shared = PropertiesTab.Category().Shared

local PROPERTIES_CATEGORY = "Properties"
local ENABLED_KEY = "properties.enabled"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildPropertiesTab(sheet)
    local scroll = UI.Scroll(sheet)
    sheet:AddSheet("Properties", scroll, "icon16/home.png")

    local content = Shared.createContent(scroll)
    -- addField hides number fields in Simple mode; this dedicated tab builds them as advanced
    -- fields for this build only, then restores the editor mode the owner picked.
    local previousMode = Shared.Admin.mode
    Shared.Admin.mode = Enums.AdminMode.ADVANCED
    for _, definition in ipairs(Schema.entries) do
        if definition.category == PROPERTIES_CATEGORY and definition.key ~= ENABLED_KEY then
            Shared.addField(content, definition)
        end
    end
    Shared.Admin.mode = previousMode
end

Shared.buildPropertiesTab = buildPropertiesTab

-- =========================================================================================================
-- Registration
-- =========================================================================================================

PropertiesTab.Start(function(ctx)
end)
