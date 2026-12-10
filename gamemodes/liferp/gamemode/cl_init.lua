-- =========================================================================================================
-- LifeRP / gamemodes/liferp/cl_init.lua
-- Client bootstrap. The server is authoritative for every gameplay decision.
-- =========================================================================================================

LifeRP = LifeRP or {}

include("shared.lua")
if LifeRP._clientIncluded then return end

-- The server-side init.lua is not executed on the client. Shared modules must
-- be included here as well before any client module that uses LifeRP.Core,
-- LifeRP.Enums or LifeRP.ConfigSchema.
local sharedFiles = {
    "shared/util.lua",
    "shared/enums.lua",
    "shared/grid.lua",
    "shared/admin.lua",
    "shared/core.lua",
    "shared/config_schema.lua",
}

local clientFiles = {
    "client/config.lua",
    "client/theme.lua",
    "client/hud_styles.lua",
    "client/ui.lua",
    "client/inventory_panel.lua",
    "client/menus.lua",
    "client/character.lua",
    "client/admin_forms.lua",
    "client/admin_panel.lua",
}

for _, path in ipairs(sharedFiles) do
    include(path)
end

for _, path in ipairs(clientFiles) do
    include(path)
end

LifeRP.Core.Boot()
LifeRP._clientIncluded = true
