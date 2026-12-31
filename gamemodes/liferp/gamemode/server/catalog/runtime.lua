-- =========================================================================================================
-- LifeRP / server/catalog/runtime.lua
-- Server authority for catalog shop queries, category validation and per-category purchase listing.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin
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

local function registerItems(actor, categoryId, definitions)
    if not A.Can(actor, Enums.Privilege.CONFIG_PUBLISH) then
        return U.Err("not_authorized", "You are not allowed to register catalog items.")
    end
    if type(categoryId) ~= "string" then return U.Err("invalid_category", "Choose a catalog category.") end
    local category = CatalogInternal.Category(categoryId)
    if not category then return U.Err("invalid_category", "Unknown catalog category.") end
    if type(definitions) ~= "table" or #definitions == 0 then
        return U.Err("invalid_item", "At least one item definition is required.")
    end
    if #definitions > 500 then return U.Err("invalid_item", "Too many item definitions (maximum 500).") end

    local payload = LifeRP.Config.GetAll()
    local existingById = {}
    for _, entry in ipairs(CatalogInternal.ItemsWithPaths(payload)) do
        if type(entry.item.id) == "string" then existingById[entry.item.id] = entry.item end
    end
    local incoming = {}
    for index, definition in ipairs(definitions) do
        if type(definition) ~= "table" or type(definition.id) ~= "string"
            or not definition.id:match("^[a-z][a-z0-9_%-]*$") then
            return U.Err("invalid_item", "Item definition #" .. index .. " needs a valid id.")
        end
        if incoming[definition.id] then
            return U.Err("invalid_item", "Duplicate item id in request: " .. definition.id)
        end
        incoming[definition.id] = true
    end

    local bucket = U.GetPath(payload, category.configKey)
    if type(bucket) ~= "table" then
        bucket = {}
        U.SetPath(payload, category.configKey, bucket)
    end
    local added, skipped = {}, {}
    for _, definition in ipairs(definitions) do
        local existing = existingById[definition.id]
        if existing then
            skipped[#skipped + 1] = U.Copy(existing)
        else
            local copy = U.Copy(definition)
            bucket[#bucket + 1] = copy
            added[#added + 1] = copy
            existingById[definition.id] = copy
        end
    end
    if #added == 0 then
        return U.Ok({ items = skipped, categoryId = categoryId, registered = false, count = 0, revision = LifeRP.Config.GetRevision() })
    end

    local draft = LifeRP.Config.SaveDraft(actor, payload, LifeRP.Config.GetRevision())
    if not draft.ok then return draft end
    local published = LifeRP.Config.Publish(actor, draft.data.draftId, draft.data.baseRevision)
    if not published.ok then return published end

    local finalPayload = LifeRP.Config.GetAll()
    local items = {}
    for _, definition in ipairs(definitions) do
        local item = CatalogInternal.FindItemInPayload(finalPayload, definition.id)
        items[#items + 1] = U.Copy(item or definition)
    end
    return U.Ok({
        items = items,
        categoryId = categoryId,
        registered = true,
        count = #added,
        revision = published.data.revision,
    })
end

local function registerItem(actor, categoryId, definition)
    if type(definition) ~= "table" then
        return U.Err("invalid_item", "An item definition table is required.")
    end
    local result = registerItems(actor, categoryId, { definition })
    if not result.ok then return result end
    local first = result.data.items and result.data.items[1] or definition
    return U.Ok({
        item = first,
        categoryId = result.data.categoryId,
        registered = result.data.registered and result.data.count == 1 or false,
        revision = result.data.revision,
    })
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
Runtime.Api("RegisterItem", registerItem)
Runtime.Api("RegisterItems", registerItems)

Runtime.Start(function()
    Runtime.Action("catalog.items", function(ply, data)
        return catalogItems(ply, data and data.categoryId)
    end, { rate = { max = 8, window = 10 } })
end)
