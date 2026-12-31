-- =========================================================================================================
-- LifeRP / shared/catalog.lua
-- Catalog framework: category registry, shared item contract, payload shaping and purchase routing.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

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
    { "width", "Bag width (cells)", "number", nil, "Width inside the bag grid." },
    { "height", "Bag height (cells)", "number", nil, "Height inside the bag grid." },
    { "container_cols", "Container columns granted while equipped (0 = none)", "number", nil, "Extra storage columns while equipped." },
    { "container_rows", "Container rows granted while equipped (0 = none)", "number", nil, "Extra storage rows while equipped." },
    { "stackable", "Allow stacking", "bool", nil, "Whether copies stack into one pile." },
    { "max_stack", "Maximum items per stack (1 if stacking is off)", "number", nil, "Units per stack." },
    { "weapon_class", "Installed weapon class (optional)", "string", nil, "Weapon class given while equipped (empty = no weapon)." },
    { "weapon_batch", "Deliver and store as a weapon batch", "bool", nil, "Drops as a shipment instead of a loose weapon." },
    { "adapter", "Weapon adapter", "choice", { { "", "None" }, { "swep", "Native / scripted weapon" } }, "How the equipped weapon object is created." },
    { "usable", "Use action", "choice", { { "none", "No use action" }, { "heal", "Restore health" }, { "place", "Place in the world" }, { "armor", "Equip armor" }, { "letter", "Read letter" } }, "Action when the item is used." },
    { "use_health", "Health restored", "number", nil, "Health restored on use (0 = none)." },
    { "use_sound", "Sound played on use (path under sound/, empty for none)", "string", nil, "Sound played when the item is used." },
    { "price", "Shop price", "number", nil, "Price paid in the shop, in server currency." },
    { "quantity", "Shop quantity", "number", nil, "Units delivered per purchase." },
    { "jobs", "Allowed jobs (empty = everyone)", "list", "jobs", "Jobs allowed to buy this item." },
    { "sellable", "Allow selling", "bool", nil, "Whether players can sell it back." },
    { "purchasable", "Allow buying in the shop", "bool", nil, "Whether it appears in the shop." },
    { "sell_price", "Sell value (buyback)", "number", nil, "Paid to the player when selling this item." },
    { "enabled", "Available", "bool", nil, "Whether the item exists in game." },
    { "sort", "Display order", "number", nil, "Lower shows first." },
}

local ERROR_NOT_AVAILABLE = "That item is not available."
local ERROR_NOT_FOR_SALE = "That item is not sold in the shop."
local ERROR_JOB_NOT_ALLOWED = "Your job cannot buy that item."
local ERROR_BAD_PRICE = "That item has an invalid price."

Shared.categories = Shared.categories or {}
Shared.byId = Shared.byId or {}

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
    local jobs = item.jobs
    if type(jobs) ~= "table" or #jobs == 0 then return true end
    local jobId = character and character.jobId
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
    local default = type(item.id) == "string" and findDefaultItem(category, item.id) or nil
    if default then
        for key, value in pairs(default) do
            if item[key] == nil then item[key] = U.Copy(value) end
        end
    end
    if item.price == nil then item.price = 0 end
    if item.quantity == nil then item.quantity = 1 end
    if item.jobs == nil then item.jobs = {} end
    if item.enabled == nil then item.enabled = true end
    if item.sort == nil then item.sort = 100 end
    if item.usable == "" then item.usable = "none" end
    item.shop_tab = nil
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
    Core.Service("Inventory").NotifyCharacter(characterId)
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

function Shared.NewItem(categoryId)
    local category = Shared.byId[categoryId]
    if not category then return nil end
    local record = category.newItem and category.newItem() or {}
    local defaults = {
        id = "", name = "", category = "Gear", description = "", model = "",
        width = 1, height = 1, container_cols = 0, container_rows = 0,
        stackable = false, max_stack = 1, weapon_class = "", adapter = "",
        weapon_batch = false, usable = "none", use_health = 0, use_armor = 0, use_sound = "",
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

function Shared.CompletePurchase(offer, ctx)
    ctx.decl = offer.decl
    ctx.item = offer.item
    ctx.price = offer.price
    ctx.quantity = offer.quantity
    if offer.decl.purchase then return offer.decl.purchase(ctx) end
    return defaultPurchase(ctx)
end

function Shared.ReplayPurchase(data)
    if type(data) ~= "table" or type(data.category) ~= "string" then return end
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
            local category = type(item.shop_tab) == "string" and Shared.byId[item.shop_tab] or nil
            if not category then
                local defaultCategoryId = type(item.id) == "string" and Shared.DefaultCategoryId(item.id) or nil
                category = defaultCategoryId and Shared.byId[defaultCategoryId] or nil
            end
            if not category then
                local weapon = type(item.weapon_class) == "string" and item.weapon_class ~= ""
                category = Shared.byId[weapon and "shipment" or "entity"] or orderedCategories()[1]
            end
            item.shop_tab = nil
            local bucket = catalog[category.id]
            bucket.items[#bucket.items + 1] = item
        end
    end
    payload.items = nil
    payload.offers = nil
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
                        if not U.IsInteger(item.width) or item.width < 1 or item.width > 8 then
                            failure(errors, prefix .. ".width", "Width must be 1-8.")
                        end
                        if not U.IsInteger(item.height) or item.height < 1 or item.height > 8 then
                            failure(errors, prefix .. ".height", "Height must be 1-8.")
                        end
                        if type(item.stackable) ~= "boolean" then
                            failure(errors, prefix .. ".stackable", "Stackable must be true or false.")
                        end
                        local maxStack = U.ToInt(item.max_stack, 1, 999)
                        if not maxStack then
                            failure(errors, prefix .. ".max_stack", "Max stack must be 1-999.")
                        elseif item.stackable == false and maxStack ~= 1 then
                            failure(errors, prefix .. ".max_stack", "Non-stackable items must use max_stack 1.")
                        end
                        if item.weapon_class ~= nil and type(item.weapon_class) ~= "string" then
                            failure(errors, prefix .. ".weapon_class", "Weapon class must be text.")
                        elseif type(item.weapon_class) == "string" and item.weapon_class ~= "" and options.hasWeapon
                            and not options.hasWeapon(item.weapon_class) then
                            failure(errors, prefix .. ".weapon_class", "Installed weapon class not found: " .. item.weapon_class)
                        end
                        if item.weapon_batch ~= nil and type(item.weapon_batch) ~= "boolean" then
                            failure(errors, prefix .. ".weapon_batch", "Weapon batch must be true or false.")
                        end
                        if item.weapon_batch == true and (type(item.weapon_class) ~= "string" or item.weapon_class == "") then
                            failure(errors, prefix .. ".weapon_batch", "Weapon batches require a weapon class.")
                        end
                        if item.adapter ~= nil and type(item.adapter) ~= "string" then
                            failure(errors, prefix .. ".adapter", "Adapter must be text.")
                        end
                        if item.usable ~= nil and not Enums.Is(Enums.ItemUse, item.usable) then
                            failure(errors, prefix .. ".usable", "Invalid use action.")
                        end
                        if item.use_health ~= nil and (not U.IsInteger(item.use_health) or item.use_health < 0 or item.use_health > 1000) then
                            failure(errors, prefix .. ".use_health", "Healing amount must be 0-1000.")
                        end
                        if item.use_armor ~= nil and (not U.IsInteger(item.use_armor) or item.use_armor < 0 or item.use_armor > 1000) then
                            failure(errors, prefix .. ".use_armor", "Armor amount must be 0-1000.")
                        end
                        if item.use_sound ~= nil and (type(item.use_sound) ~= "string" or #item.use_sound > 160) then
                            failure(errors, prefix .. ".use_sound", "Use sound must be text up to 160 characters.")
                        end
                        if item.sell_price ~= nil and (not U.IsInteger(item.sell_price) or item.sell_price < 0 or item.sell_price > 1000000000) then
                            failure(errors, prefix .. ".sell_price", "Sell price must be a non-negative integer.")
                        end
                        if item.sellable ~= nil and type(item.sellable) ~= "boolean" then
                            failure(errors, prefix .. ".sellable", "Sellable must be true or false.")
                        end
                        if item.purchasable ~= nil and type(item.purchasable) ~= "boolean" then
                            failure(errors, prefix .. ".purchasable", "Purchasable must be true or false.")
                        end
                        if item.place_class ~= nil and (type(item.place_class) ~= "string"
                            or (item.place_class ~= "" and not item.place_class:match("^[a-z][a-z0-9_]*$"))) then
                            failure(errors, prefix .. ".place_class", "Place class must be a lowercase entity class.")
                        end
                        if item.max_owned ~= nil and (not U.IsInteger(item.max_owned) or item.max_owned < 0 or item.max_owned > 99) then
                            failure(errors, prefix .. ".max_owned", "Max owned must be 0-99.")
                        end
                        if item.price ~= nil and (not U.IsInteger(item.price) or item.price < 0 or item.price > 1000000000) then
                            failure(errors, prefix .. ".price", "Shop price must be a non-negative integer.")
                        end
                        if item.quantity ~= nil and (not U.IsInteger(item.quantity) or item.quantity < 1 or item.quantity > 100) then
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
                        if item.enabled ~= nil and type(item.enabled) ~= "boolean" then
                            failure(errors, prefix .. ".enabled", "Enabled must be true or false.")
                        end
                        if item.sort ~= nil and (not U.IsInteger(item.sort) or item.sort < 0 or item.sort > 100000) then
                            failure(errors, prefix .. ".sort", "Sort must be a non-negative integer.")
                        end
                        local containerCols = item.container_cols == nil and 0 or item.container_cols
                        local containerRows = item.container_rows == nil and 0 or item.container_rows
                        if not U.IsInteger(containerCols) or containerCols < 0 or containerCols > 12 then
                            failure(errors, prefix .. ".container_cols", "Container columns must be 0-12 (0 = not a container).")
                        end
                        if not U.IsInteger(containerRows) or containerRows < 0 or containerRows > 12 then
                            failure(errors, prefix .. ".container_rows", "Container rows must be 0-12 (0 = not a container).")
                        end
                        if (containerCols > 0) ~= (containerRows > 0) then
                            failure(errors, prefix .. ".container_cols", "Container columns and rows must both be set or both be 0.")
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

Catalog.Init(function(ctx)
    ctx.SetService(Shared)
end)
