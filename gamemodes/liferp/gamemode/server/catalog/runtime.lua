-- =========================================================================================================
-- LifeRP / server/catalog/runtime.lua
-- Server authority for catalog shop queries and per-category purchase listing.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Runtime = Core.Extend("catalog").To("runtime")

Runtime.Requires("Players")

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function catalogItems(ply, categoryId)
    if not IsValid(ply) then return U.Err("invalid_actor", "Invalid player.") end
    if type(categoryId) ~= "string" then return U.Err("invalid_category", "Choose a catalog category.") end
    local catalog = Core.Service("catalog")
    if not catalog.Category(categoryId) then
        return U.Err("invalid_category", "Unknown catalog category.")
    end
    if not catalog.CategoryEnabled(categoryId) then
        return U.Err("category_disabled", "That shop category is disabled.")
    end
    local players = Core.Service("Players")
    local character = players.GetCharacter(ply)
    return U.Ok({ items = catalog.ShopRows(categoryId, character) or {} })
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Runtime.Start(function()
    Runtime.Action("catalog.items", function(ply, data)
        return catalogItems(ply, data and data.categoryId)
    end, { rate = { max = 8, window = 10 } })
end)
