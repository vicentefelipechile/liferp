-- =========================================================================================================
-- LifeRP / shared/catalog.lua
-- Catalog framework: category registry, shared item contract, payload shaping and purchase routing.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Catalog = Core.Extend("catalog")
local Shared = Catalog.Shared

LifeRP.Internal.Catalog = Shared

Catalog.Requires("Config")

local BASE_ITEM_FIELDS = {
    { "id", "Stable identifier", "id", nil, "Identifier used everywhere this item is referenced." },
    { "name", "Name", "string", nil, "Display name shown to players." },
    { "category", "Category", "string", nil, "Shop grouping label for this item." },
    { "description", "Description", "text", nil, "Text shown to players in menus." },
    { "model", "World model", "string", nil, "World model path (.mdl) of the item." },
    { "price", "Shop price", "number", nil, "Price paid in the shop, in server currency." },
    { "quantity", "Shop quantity", "number", nil, "Units delivered per purchase." },
    { "jobs", "Allowed jobs (empty = everyone)", "list", "jobs", "Jobs allowed to buy this item." },
    { "sellable", "Allow selling", "bool", nil, "Whether players can sell it back." },
    { "sell_price", "Sell value (buyback)", "number", nil, "Paid to the player when selling this item." },
    { "purchasable", "Allow buying in the shop", "bool", nil, "Whether it appears in the shop." },
    { "enabled", "Available", "bool", nil, "Whether the item exists in game." },
    { "sort", "Display order", "number", nil, "Lower shows first." },
}

local ERROR_NOT_AVAILABLE = "That item is not available."
local ERROR_NOT_FOR_SALE = "That item is not sold in the shop."
local ERROR_JOB_NOT_ALLOWED = "Your job cannot buy that item."
local ERROR_BAD_PRICE = "That item has an invalid price."

Shared.categories = Shared.categories or {}
Shared.byId = Shared.byId or {}
Shared.purchaseInterceptors = Shared.purchaseInterceptors or {}
Shared.itemCategories = Shared.itemCategories or {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function failure(errors, key, message)
    errors[#errors + 1] = { key = key, message = message }
end

local function orderedCategories()
    local list = {}
    for index, category in ipairs(Shared.categories) do list[index] = category end
    table.sort(list, function(a, b)
        local left, right = tonumber(a.order) or 0, tonumber(b.order) or 0
        if left == right then return tostring(a.id) < tostring(b.id) end
        return left < right
    end)
    return list
end

local function findDefaultItem(category, itemId)
    for _, item in ipairs(category.defaultItems or {}) do
        if type(item) == "table" and item.id == itemId then return item end
    end
    return nil
end

local function runtimeCategoryItems(category)
    local list = LifeRP.Config.Get(category.configKey)
    if type(list) ~= "table" then return {} end
    return list
end

local function canBuyItem(item, character)
    local jobId = character and character.jobId
    if jobId and Core.Service("categories").IsAdminJobId(jobId) then return true end
    local jobs = item.jobs
    if type(jobs) ~= "table" or #jobs == 0 then return true end
    for _, allowed in ipairs(jobs) do
        if allowed == jobId then return true end
    end
    return false
end

local function baseShopRow(category, item)
    local row = {
        itemId = item.id,
        name = item.name,
        description = item.description,
        model = item.model,
        price = math.floor(tonumber(item.price) or 0),
        quantity = tonumber(item.quantity) or 1,
        sort = tonumber(item.sort) or 0,
        category = item.category,
    }
    if category.shopRow then
        local extra = category.shopRow(item)
        if type(extra) == "table" then
            for key, value in pairs(extra) do row[key] = value end
        end
    end
    return row
end

local function normalizeItem(category, item, payload)
    if item.price == nil then item.price = 0 end
    if item.quantity == nil then item.quantity = 1 end
    if item.jobs == nil then item.jobs = {} end
    if item.enabled == nil then item.enabled = true end
    if item.sort == nil then item.sort = 100 end
    if item.shop_tab ~= nil then item.shop_tab = nil end
    if category.normalize then category.normalize(item, { category = category, payload = payload }) end
end

local function defaultPurchase(ctx)
    local storage = Core.Service("Storage")
    local economy = Core.Service("economy")
    local category = ctx.decl
    local item = ctx.item
    local actor = ctx.actor
    local characterId = ctx.characterId
    local price = ctx.price
    local quantity = ctx.quantity
    local requestId = ctx.requestId
    local kind = ctx.kind or "economy.purchase"
    local stored

    storage.Transaction(function()
        local balance = economy.balanceOf(characterId)
        if balance == nil then economy.throw("account_not_found", "Your character has no account.") end
        if balance < price then economy.throw("insufficient_funds", "You do not have enough money.") end
        economy.setBalance(characterId, balance - price)
        local delivered = category.deliver({
            actor = actor,
            character = ctx.character,
            characterId = characterId,
            item = item,
            price = price,
            quantity = quantity,
            requestId = requestId,
            kind = kind,
        })
        local result = {}
        if type(delivered) == "table" then
            for key, value in pairs(delivered) do result[key] = value end
        end
        result.category = category.id
        result.itemId = item.id
        result.quantity = quantity
        result.price = price
        result.balance = balance - price
        economy.ledger(actor, characterId, "system:commerce", price, "Purchase:" .. item.id, requestId)
        economy.storeRequest(requestId, kind, actor, characterId, result)
        stored = result
    end)

    economy.notifyCharacter(characterId)
    if category.afterPurchase then category.afterPurchase(ctx, stored) end
    return U.Ok(stored)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function Shared.DeclareCategory(definition)
    if type(definition) ~= "table" or type(definition.id) ~= "string" then
        error("DeclareCategory requires a category table with an id", 2)
    end
    if Shared.byId[definition.id] then
        error("duplicate catalog category: " .. definition.id, 2)
    end
    definition.configKey = definition.configKey or ("catalog." .. definition.id .. ".items")
    definition.enabledKey = definition.enabledKey or ("catalog." .. definition.id .. ".enabled")
    definition.order = definition.order or ((#Shared.categories + 1) * 10)
    definition.defaultItems = type(definition.defaultItems) == "table" and definition.defaultItems or {}
    definition.fields = type(definition.fields) == "table" and definition.fields or {}
    Shared.categories[#Shared.categories + 1] = definition
    Shared.byId[definition.id] = definition
    return definition
end

function Shared.BaseItemFields()
    local fields = {}
    for index, field in ipairs(BASE_ITEM_FIELDS) do fields[index] = field end
    return fields
end

function Shared.ItemFields(extraFields)
    local fields = Shared.BaseItemFields()
    for _, field in ipairs(extraFields or {}) do fields[#fields + 1] = field end
    return fields
end

function Shared.Categories()
    return orderedCategories()
end

function Shared.Category(categoryId)
    return Shared.byId[categoryId]
end

function Shared.CategoryEnabled(categoryId, payload)
    local category = Shared.byId[categoryId]
    if not category then return false end
    if category.isEnabled then
        local value = category.isEnabled(payload)
        if value ~= nil then return value ~= false end
    end
    if category.toggleable then
        local value
        if type(payload) == "table" then
            value = U.GetPath(payload, category.enabledKey)
        else
            value = LifeRP.Config.Get(category.enabledKey)
        end
        return value ~= false
    end
    return true
end

function Shared.DefaultItems(categoryId)
    local category = Shared.byId[categoryId]
    if not category then return {} end
    return U.Copy(category.defaultItems)
end

function Shared.DefaultItemsList()
    local list = {}
    for _, category in ipairs(orderedCategories()) do
        for _, item in ipairs(category.defaultItems) do list[#list + 1] = item end
    end
    return list
end

function Shared.DefaultItem(itemId)
    for _, category in ipairs(orderedCategories()) do
        local found = findDefaultItem(category, itemId)
        if found then return U.Copy(found) end
    end
    return nil
end

function Shared.DefaultCategoryId(itemId)
    for _, category in ipairs(orderedCategories()) do
        if findDefaultItem(category, itemId) then return category.id end
    end
    return nil
end

function Shared.LegacyCategoryId(item)
    if type(item) ~= "table" then return nil end
    if type(item.shop_tab) == "string" and Shared.byId[item.shop_tab] then return item.shop_tab end
    local defaultCategory = type(item.id) == "string" and Shared.DefaultCategoryId(item.id) or nil
    if defaultCategory then return defaultCategory end
    for _, category in ipairs(orderedCategories()) do
        if not category.legacyFallback and category.matchLegacy and category.matchLegacy(item) then
            return category.id
        end
    end
    for _, category in ipairs(orderedCategories()) do
        if category.legacyFallback and category.matchLegacy and category.matchLegacy(item) then
            return category.id
        end
    end
    for _, category in ipairs(orderedCategories()) do
        if category.legacyFallback then return category.id end
    end
    local categories = orderedCategories()
    return categories[1] and categories[1].id or nil
end

function Shared.NewItem(categoryId)
    local category = Shared.byId[categoryId]
    if not category then return nil end
    local record = category.newItem and category.newItem() or {}
    local defaults = {
        id = "", name = "", category = "", description = "", model = "",
        price = 0, quantity = 1, jobs = {}, sellable = true, sell_price = 0,
        purchasable = true, enabled = true, sort = 100,
    }
    for key, value in pairs(defaults) do
        if record[key] == nil then record[key] = U.Copy(value) end
    end
    return record
end

function Shared.ItemsForCategory(payload, categoryId)
    local category = Shared.byId[categoryId]
    if not category or type(payload) ~= "table" then return {} end
    local list = U.GetPath(payload, category.configKey)
    if type(list) ~= "table" then return {} end
    return list
end

function Shared.ItemsFromPayload(payload)
    local items = {}
    if type(payload) ~= "table" then return items end
    for _, category in ipairs(orderedCategories()) do
        local list = U.GetPath(payload, category.configKey)
        if type(list) == "table" then
            for _, item in ipairs(list) do
                if type(item) == "table" then items[#items + 1] = item end
            end
        end
    end
    return items
end

function Shared.ItemsWithPaths(payload)
    local entries = {}
    if type(payload) ~= "table" then return entries end
    for _, category in ipairs(orderedCategories()) do
        local list = U.GetPath(payload, category.configKey)
        if type(list) == "table" then
            for index, item in ipairs(list) do
                if type(item) == "table" then
                    entries[#entries + 1] = {
                        item = item,
                        category = category,
                        index = index,
                        path = category.configKey .. "[" .. index .. "]",
                    }
                end
            end
        end
    end
    return entries
end

function Shared.FindItemInPayload(payload, itemId)
    if type(payload) ~= "table" then return nil end
    for _, category in ipairs(orderedCategories()) do
        local list = U.GetPath(payload, category.configKey)
        if type(list) == "table" then
            for _, item in ipairs(list) do
                if type(item) == "table" and item.id == itemId then return item, category end
            end
        end
    end
    return nil
end

function Shared.Items()
    local items = {}
    for _, category in ipairs(orderedCategories()) do
        local list = runtimeCategoryItems(category)
        for _, item in ipairs(list) do
            if type(item) == "table" then items[#items + 1] = item end
        end
    end
    return items
end

function Shared.ItemIndex()
    local index = {}
    for _, item in ipairs(Shared.Items()) do
        if item.id then index[item.id] = item end
    end
    return index
end

function Shared.FindItem(itemId)
    for _, category in ipairs(orderedCategories()) do
        for _, item in ipairs(runtimeCategoryItems(category)) do
            if type(item) == "table" and item.id == itemId then return item, category end
        end
    end
    return nil
end

function Shared.CategoryOfItem(item, payload)
    local itemId = type(item) == "table" and item.id or item
    if type(itemId) ~= "string" then return nil end
    if type(payload) == "table" then
        local _, declared = Shared.FindItemInPayload(payload, itemId)
        if declared then return declared end
    end
    local category = Shared.itemCategories[itemId]
    if category then return category end
    for _, candidate in ipairs(orderedCategories()) do
        for _, entry in ipairs(runtimeCategoryItems(candidate)) do
            if type(entry) == "table" and entry.id == itemId then
                Shared.itemCategories[itemId] = candidate
                return candidate
            end
        end
    end
    return nil
end

local function resolveItemArgument(item, payload)
    if type(item) ~= "string" then return item end
    if type(payload) == "table" then
        local found = Shared.FindItemInPayload(payload, item)
        if found then return found end
    end
    return Shared.FindItem(item) or item
end

function Shared.WeaponClass(item, payload)
    local category = Shared.CategoryOfItem(item, payload)
    if category and category.weaponClass then return category.weaponClass(resolveItemArgument(item, payload)) or "" end
    return ""
end

function Shared.Adapter(item, payload)
    local category = Shared.CategoryOfItem(item, payload)
    if category and category.adapter then return category.adapter(resolveItemArgument(item, payload)) or "" end
    return ""
end

function Shared.IsWeaponBatch(item, payload)
    local category = Shared.CategoryOfItem(item, payload)
    if category and category.isWeaponBatch then return category.isWeaponBatch(resolveItemArgument(item, payload)) == true end
    return false
end

function Shared.CanUseItem(item, payload)
    local category = Shared.CategoryOfItem(item, payload)
    if category and category.canUseItem then return category.canUseItem(resolveItemArgument(item, payload)) == true end
    return false
end

function Shared.ArmorValue(item, payload)
    local category = Shared.CategoryOfItem(item, payload)
    if category and category.armorValue then return tonumber(category.armorValue(resolveItemArgument(item, payload))) or 0 end
    return 0
end

function Shared.CanStorePlacedEntity(item, payload)
    local category = Shared.CategoryOfItem(item, payload)
    if category and category.canStorePlacedEntity then
        return category.canStorePlacedEntity(resolveItemArgument(item, payload)) == true
    end
    return false
end

function Shared.CanBuyItem(item, character)
    return canBuyItem(item, character)
end

function Shared.NeedsBagSpace(categoryId, item)
    if type(item) == "string" then item = Shared.FindItem(item) or {} end
    local category = Shared.byId[categoryId]
    if category and category.needsBagSpace then return category.needsBagSpace(item) == true end
    return true
end

function Shared.ShopRows(categoryId, character)
    local category = Shared.byId[categoryId]
    if not category then return nil end
    local rows = {}
    for _, item in ipairs(runtimeCategoryItems(category)) do
        if type(item) == "table" and item.enabled ~= false and item.purchasable ~= false then
            if Shared.CategoryEnabled(category.id) and canBuyItem(item, character) then
                local price = tonumber(item.price)
                if price and price >= 0 then rows[#rows + 1] = baseShopRow(category, item) end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.sort == b.sort then return tostring(a.itemId) < tostring(b.itemId) end
        return a.sort < b.sort
    end)
    return rows
end

function Shared.ResolvePurchase(itemId, character)
    local item, category = Shared.FindItem(itemId)
    if not item then return nil, "item_unavailable", ERROR_NOT_AVAILABLE end
    if not Shared.CategoryEnabled(category.id) then
        return nil, "category_disabled", "That shop category is disabled."
    end
    if item.enabled == false then return nil, "item_unavailable", ERROR_NOT_AVAILABLE end
    if item.purchasable == false then return nil, "not_for_sale", ERROR_NOT_FOR_SALE end
    local allowed, code, message = canBuyItem(item, character), nil, nil
    if category.canBuy then
        allowed, code, message = category.canBuy(item, character)
    end
    if not allowed then
        return nil, code or "job_not_allowed", message or ERROR_JOB_NOT_ALLOWED
    end
    if category.validatePurchase then
        local ok, purchaseCode, purchaseMessage = category.validatePurchase(item, character)
        if not ok then
            return nil, purchaseCode or "purchase_blocked", purchaseMessage or ERROR_NOT_AVAILABLE
        end
    end
    local price = U.ToInt(item.price, 0, 1000000000)
    if not price then return nil, "invalid_price", ERROR_BAD_PRICE end
    local quantity = U.ToInt(item.quantity, 1, 100)
    if not quantity then return nil, "invalid_price", ERROR_BAD_PRICE end
    return { item = item, decl = category, price = price, quantity = quantity }
end

function Shared.RegisterPurchaseInterceptor(itemId, interceptor)
    if type(itemId) ~= "string" or itemId == "" then error("RegisterPurchaseInterceptor requires an item id", 2) end
    if type(interceptor) ~= "table" then error("RegisterPurchaseInterceptor requires a handler table", 2) end
    Shared.purchaseInterceptors[itemId] = interceptor
end

function Shared.UnregisterPurchaseInterceptor(itemId)
    Shared.purchaseInterceptors[itemId] = nil
end

function Shared.CompletePurchase(offer, ctx)
    ctx.decl = offer.decl
    ctx.item = offer.item
    ctx.price = offer.price
    ctx.quantity = offer.quantity
    local interceptor = Shared.purchaseInterceptors[offer.item.id]
    local result
    if interceptor and interceptor.purchase then
        result = interceptor.purchase(ctx)
    elseif offer.decl.purchase then
        result = offer.decl.purchase(ctx)
    else
        result = defaultPurchase(ctx)
    end
    if type(result) == "table" and result.ok and type(result.data) == "table" then
        result.data.category = offer.decl.id
    end
    return result
end

function Shared.ReplayPurchase(data)
    if type(data) ~= "table" then return end
    if type(data.itemId) == "string" then
        local interceptor = Shared.purchaseInterceptors[data.itemId]
        if interceptor and interceptor.replay then
            interceptor.replay(data)
            return
        end
    end
    if type(data.category) ~= "string" then return end
    local category = Shared.byId[data.category]
    if category and category.onReplay then category.onReplay(data) end
end

function Shared.DefaultPurchase(ctx)
    return defaultPurchase(ctx)
end

function Shared.MigrateLegacyItems(payload)
    local catalog = type(payload.catalog) == "table" and payload.catalog or {}
    payload.catalog = catalog
    for _, category in ipairs(orderedCategories()) do
        local bucket = type(catalog[category.id]) == "table" and catalog[category.id] or {}
        catalog[category.id] = bucket
        bucket.items = {}
    end
    local legacy = type(payload.items) == "table" and payload.items or {}
    for _, item in ipairs(legacy) do
        if type(item) == "table" then
            local categoryId = Shared.LegacyCategoryId(item)
            local category = categoryId and Shared.byId[categoryId] or orderedCategories()[1]
            item.shop_tab = nil
            if category then
                local bucket = catalog[category.id]
                bucket.items[#bucket.items + 1] = item
            end
        end
    end
    payload.items = nil
    payload.offers = nil
    return payload
end

function Shared.MigratePayload(payload)
    for _, category in ipairs(orderedCategories()) do
        if category.migrate then category.migrate(payload, category) end
    end
    return payload
end

function Shared.NormalizePayload(payload)
    local catalog = type(payload.catalog) == "table" and payload.catalog or {}
    payload.catalog = catalog
    for _, category in ipairs(orderedCategories()) do
        local bucket = type(catalog[category.id]) == "table" and catalog[category.id] or {}
        catalog[category.id] = bucket
        local list = type(bucket.items) == "table" and bucket.items or {}
        bucket.items = list
        for _, item in ipairs(list) do
            if type(item) == "table" then normalizeItem(category, item, payload) end
        end
    end
    return payload
end

function Shared.ValidatePayload(payload, errors, options)
    options = options or {}
    local catalog = type(payload) == "table" and payload.catalog or nil
    if type(catalog) ~= "table" then
        failure(errors, "catalog", "Catalog must be a table.")
        return
    end
    local jobSet = {}
    for _, job in ipairs(type(payload.jobs) == "table" and payload.jobs or {}) do
        if type(job) == "table" and type(job.id) == "string" then jobSet[job.id] = true end
    end
    local globalSeen = {}
    for _, category in ipairs(orderedCategories()) do
        local bucket = catalog[category.id]
        if type(bucket) ~= "table" then
            failure(errors, category.configKey, "Catalog category must be a table.")
        else
            local items = bucket.items
            if type(items) ~= "table" then
                failure(errors, category.configKey, "Items must be a list.")
            else
                if #items > 500 then failure(errors, category.configKey, "Too many items (maximum 500).") end
                for index, item in ipairs(items) do
                    local prefix = category.configKey .. "[" .. index .. "]"
                    if type(item) ~= "table" then
                        failure(errors, prefix, "Item must be a table.")
                    else
                        if type(item.id) ~= "string" or not item.id:match("^[a-z][a-z0-9_%-]*$") then
                            failure(errors, prefix .. ".id", "Use lowercase letters, digits, _ or -.")
                        elseif globalSeen[item.id] then
                            failure(errors, prefix .. ".id", "Duplicate item id: " .. item.id)
                        else
                            globalSeen[item.id] = true
                        end
                        if type(item.name) ~= "string" or #U.Trim(item.name) < 1 or #item.name > 64 then
                            failure(errors, prefix .. ".name", "Name must be 1-64 characters.")
                        end
                        if type(item.category) ~= "string" or #item.category < 1 or #item.category > 32 then
                            failure(errors, prefix .. ".category", "Category must be 1-32 characters.")
                        end
                        if item.description ~= nil and (type(item.description) ~= "string" or #item.description > 256) then
                            failure(errors, prefix .. ".description", "Description must be text (maximum 256).")
                        end
                        if type(item.model) ~= "string" or item.model == "" or #item.model > 256 then
                            failure(errors, prefix .. ".model", "Model path is required.")
                        end
                        if item.price == nil or not U.IsInteger(item.price).Between(0, 1000000000) then
                            failure(errors, prefix .. ".price", "Shop price must be a non-negative integer.")
                        end
                        if item.quantity == nil or not U.IsInteger(item.quantity).Between(1, 100) then
                            failure(errors, prefix .. ".quantity", "Shop quantity must be an integer from 1 to 100.")
                        end
                        if item.jobs ~= nil then
                            if type(item.jobs) ~= "table" then
                                failure(errors, prefix .. ".jobs", "Allowed jobs must be a list.")
                            else
                                local seenJobs = {}
                                for jobIndex, jobId in ipairs(item.jobs) do
                                    local jobPrefix = prefix .. ".jobs[" .. jobIndex .. "]"
                                    if type(jobId) ~= "string" or jobId == "" then
                                        failure(errors, jobPrefix, "Allowed job must be a non-empty job id.")
                                    elseif seenJobs[jobId] then
                                        failure(errors, jobPrefix, "Duplicate allowed job: " .. jobId)
                                    elseif not jobSet[jobId] then
                                        failure(errors, jobPrefix, "Unknown job: " .. jobId)
                                    else
                                        seenJobs[jobId] = true
                                    end
                                end
                            end
                        end
                        if item.sell_price ~= nil and not U.IsInteger(item.sell_price).Between(0, 1000000000) then
                            failure(errors, prefix .. ".sell_price", "Sell price must be a non-negative integer.")
                        end
                        if item.sellable ~= nil and type(item.sellable) ~= "boolean" then
                            failure(errors, prefix .. ".sellable", "Sellable must be true or false.")
                        end
                        if item.purchasable ~= nil and type(item.purchasable) ~= "boolean" then
                            failure(errors, prefix .. ".purchasable", "Purchasable must be true or false.")
                        end
                        if item.enabled ~= nil and type(item.enabled) ~= "boolean" then
                            failure(errors, prefix .. ".enabled", "Enabled must be true or false.")
                        end
                        if item.sort ~= nil and not U.IsInteger(item.sort).Between(0, 100000) then
                            failure(errors, prefix .. ".sort", "Sort must be a non-negative integer.")
                        end
                        if category.validate then
                            category.validate(item, {
                                prefix = prefix,
                                category = category,
                                payload = payload,
                                options = options,
                                fail = function(field, message) failure(errors, prefix .. "." .. field, message) end,
                            })
                        end
                    end
                end
            end
        end
    end
end

local function refreshItemCategories()
    local index = {}
    for _, category in ipairs(orderedCategories()) do
        local list = LifeRP.Config.Get(category.configKey)
        if type(list) == "table" then
            for _, item in ipairs(list) do
                if type(item) == "table" and type(item.id) == "string" then index[item.id] = category end
            end
        end
    end
    Shared.itemCategories = index
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Catalog.RawApi("Categories")
Catalog.Api("Categories", Shared.Categories)
Catalog.RawApi("Category")
Catalog.Api("Category", Shared.Category)
Catalog.RawApi("CategoryEnabled")
Catalog.Api("CategoryEnabled", Shared.CategoryEnabled)
Catalog.RawApi("Items")
Catalog.Api("Items", Shared.Items)
Catalog.RawApi("ItemIndex")
Catalog.Api("ItemIndex", Shared.ItemIndex)
Catalog.RawApi("FindItem")
Catalog.Api("FindItem", Shared.FindItem)
Catalog.RawApi("ItemsFromPayload")
Catalog.Api("ItemsFromPayload", Shared.ItemsFromPayload)
Catalog.RawApi("ItemsForCategory")
Catalog.Api("ItemsForCategory", Shared.ItemsForCategory)
Catalog.RawApi("NewItem")
Catalog.Api("NewItem", Shared.NewItem)
Catalog.RawApi("DefaultItems")
Catalog.Api("DefaultItems", Shared.DefaultItems)
Catalog.RawApi("DefaultItem")
Catalog.Api("DefaultItem", Shared.DefaultItem)
Catalog.RawApi("NeedsBagSpace")
Catalog.Api("NeedsBagSpace", Shared.NeedsBagSpace)
Catalog.RawApi("WeaponClass")
Catalog.Api("WeaponClass", Shared.WeaponClass)
Catalog.RawApi("Adapter")
Catalog.Api("Adapter", Shared.Adapter)
Catalog.RawApi("IsWeaponBatch")
Catalog.Api("IsWeaponBatch", Shared.IsWeaponBatch)
Catalog.RawApi("CanUseItem")
Catalog.Api("CanUseItem", Shared.CanUseItem)
Catalog.RawApi("CanStorePlacedEntity")
Catalog.Api("CanStorePlacedEntity", Shared.CanStorePlacedEntity)
Catalog.RawApi("ArmorValue")
Catalog.Api("ArmorValue", Shared.ArmorValue)

Catalog.Init(function(ctx)
    ctx.SetService(Shared)
end)

Catalog.Start(function(ctx)
    refreshItemCategories()
    LifeRP.Config.OnChange("catalog.item_categories", refreshItemCategories)
    ctx.OnCleanup(function()
        LifeRP.Config.OnChange("catalog.item_categories", nil)
    end)
end)
