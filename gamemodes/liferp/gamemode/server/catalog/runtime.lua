-- =========================================================================================================
-- LifeRP / server/catalog/runtime.lua
-- Server authority for catalog shop queries, category validation and per-category purchase listing.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local CatalogInternal = LifeRP.Internal.Catalog

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Runtime = Core.Extend("catalog").To("runtime")

Runtime.Requires("Players", "Inventory")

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

local function validateConfig(payload)
    local errors = {}
    local inventory = Core.Service("Inventory")
    for _, entry in ipairs(CatalogInternal.ItemsWithPaths(payload)) do
        local item, path, category = entry.item, entry.path, entry.category
        if not util.IsValidModel(item.model) then
            errors[#errors + 1] = {
                key = path .. ".model",
                message = "Installed model not found: " .. tostring(item.model),
            }
        end
        if category.validateServer then
            category.validateServer(item, {
                fail = function(field, message)
                    errors[#errors + 1] = { key = path .. "." .. tostring(field), message = message }
                end,
                hasWeapon = function(class) return U.HasWeaponClass(class) end,
                hasAdapter = function(adapterId) return inventory.HasAdapter(adapterId) end,
            })
        end
    end
    if #errors > 0 then
        return U.Err("invalid_config", "Catalog configuration is invalid.", errors)
    end
    return U.Ok(true)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Runtime.Api("ValidateConfig", validateConfig)

Runtime.Start(function()
    Runtime.Action("catalog.items", function(ply, data)
        return catalogItems(ply, data and data.categoryId)
    end, { rate = { max = 8, window = 10 } })
end)
