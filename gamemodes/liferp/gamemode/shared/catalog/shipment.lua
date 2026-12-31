-- =========================================================================================================
-- LifeRP / shared/catalog/shipment.lua
-- Shipment catalog category: weapons, weapon batches and supply crate deliveries.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Shipment = Core.Extend("catalog").To("shipment")
local CatalogRoot = Core.Extend("catalog")
local Catalog = CatalogRoot.Shared

local DEFAULT_ITEMS = {
    {
        id = "pistol", name = "Pistol", category = "Weapons", description = "A licensed sidearm.",
        model = "models/weapons/w_pistol.mdl",
        width = 2, height = 1, stackable = false, max_stack = 1,
        weapon_class = "weapon_pistol", adapter = "swep", weapon_batch = true,
        sell_price = 400, sellable = true, purchasable = true, enabled = true, sort = 40,
        price = 850, quantity = 1, jobs = { "gun_dealer", "police", "police_chief", "mayor", "criminal", "hitman" },
    },
    {
        id = "crowbar", name = "Crowbar", category = "Weapons", description = "A useful tool.",
        model = "models/weapons/w_crowbar.mdl",
        width = 2, height = 1, stackable = false, max_stack = 1,
        weapon_class = "weapon_crowbar", adapter = "swep", weapon_batch = true,
        sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 50,
        price = 200, quantity = 1, jobs = {},
    },
    {
        id = "locker_lockpick", name = "Locker Lockpick", category = "Weapons",
        description = "Slowly breaks into a police weapon locker.",
        model = "models/weapons/w_crowbar.mdl",
        width = 2, height = 1, stackable = false, max_stack = 1,
        weapon_class = "liferp_locker_lockpick", adapter = "swep", weapon_batch = false,
        sell_price = 100, sellable = true, purchasable = true, enabled = true, sort = 210,
        price = 300, quantity = 1, jobs = { "gun_dealer", "police", "police_chief", "mayor", "criminal", "hitman" },
    },
}

local DEFAULT_BY_ID = {}
for _, item in ipairs(DEFAULT_ITEMS) do DEFAULT_BY_ID[item.id] = item end

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function normalize(item)
    local default = DEFAULT_BY_ID[item.id]
    if default then
        for key, value in pairs(default) do
            if item[key] == nil then item[key] = U.Copy(value) end
        end
    end
    if item.width == nil then item.width = 1 end
    if item.height == nil then item.height = 1 end
    if item.stackable == nil then item.stackable = false end
    if item.max_stack == nil then item.max_stack = 1 end
    if item.weapon_class == nil then item.weapon_class = "" end
    if item.adapter == nil then item.adapter = "swep" end
    if item.weapon_batch == nil then
        item.weapon_batch = type(item.weapon_class) == "string" and item.weapon_class ~= ""
    end
    item.usable = nil
    item.use_health = nil
    item.use_armor = nil
    item.use_sound = nil
    item.place_class = nil
    item.container_cols = nil
    item.container_rows = nil
    item.max_owned = nil
    item.direct_purchase = nil
end

local function validate(item, ctx)
    if not U.IsInteger(item.width).Between(1, 8) then
        ctx.fail("width", "Width must be 1-8.")
    end
    if not U.IsInteger(item.height).Between(1, 8) then
        ctx.fail("height", "Height must be 1-8.")
    end
    if type(item.stackable) ~= "boolean" then
        ctx.fail("stackable", "Stackable must be true or false.")
    end
    local maxStack = U.ToInt(item.max_stack, 1, 999)
    if not maxStack then
        ctx.fail("max_stack", "Max stack must be 1-999.")
    elseif item.stackable == false and maxStack ~= 1 then
        ctx.fail("max_stack", "Non-stackable items must use max_stack 1.")
    end
    if type(item.weapon_class) ~= "string" or item.weapon_class == "" then
        ctx.fail("weapon_class", "Shipment items require a weapon class.")
    elseif ctx.options.hasWeapon and not ctx.options.hasWeapon(item.weapon_class) then
        ctx.fail("weapon_class", "Installed weapon class not found: " .. item.weapon_class)
    end
    if item.adapter ~= nil and type(item.adapter) ~= "string" then
        ctx.fail("adapter", "Adapter must be text.")
    end
    if item.weapon_batch ~= nil and type(item.weapon_batch) ~= "boolean" then
        ctx.fail("weapon_batch", "Weapon batch must be true or false.")
    end
end

local DECLARATION = {
    id = "shipment",
    order = 20,
    title = "Shipments",
    adminTitle = "Shipments",
    subtitle = "Weapons & crates",
    icon = "icon16/money.png",
    description = "Weapon batches delivered in supply crates and direct weapon items.",
    defaultItems = DEFAULT_ITEMS,
    fields = Catalog.ItemFields({
        { "width", "Bag width (cells)", "number", nil, "Width inside the bag grid." },
        { "height", "Bag height (cells)", "number", nil, "Height inside the bag grid." },
        { "stackable", "Allow stacking", "bool", nil, "Whether copies stack into one pile." },
        { "max_stack", "Maximum items per stack (1 if stacking is off)", "number", nil, "Units per stack." },
        { "weapon_class", "Weapon class", "string", nil, "Weapon class delivered by this shipment." },
        { "adapter", "Weapon adapter", "choice", { { "", "None" }, { "swep", "Native / scripted weapon" } }, "How the equipped weapon object is created." },
        { "weapon_batch", "Deliver as a supply crate batch", "bool", nil, "World supply crate the buyer opens for each weapon." },
    }),
    newItem = function()
        return {
            category = "Weapons",
            width = 1, height = 1, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "swep", weapon_batch = true,
        }
    end,
    normalize = normalize,
    validate = validate,
    matchLegacy = function(item)
        return (type(item.weapon_class) == "string" and item.weapon_class ~= "") or item.weapon_batch == true
    end,
    isWeaponBatch = function(item)
        return item.weapon_batch == true
    end,
    weaponClass = function(item)
        return type(item.weapon_class) == "string" and item.weapon_class or ""
    end,
    adapter = function(item)
        return type(item.adapter) == "string" and item.adapter or ""
    end,
    needsBagSpace = function(item)
        return item.weapon_batch ~= true
    end,
    deliver = function(ctx)
        local inventory = Core.Service("Inventory")
        if ctx.item.weapon_batch then
            local crateId = inventory.SpawnWeaponShipment(ctx.characterId, ctx.item, ctx.quantity)
            return { itemIds = { crateId }, crateId = crateId }
        end
        local ids = inventory.DeliverPurchase(ctx.characterId, ctx.item.id, ctx.quantity)
        return { itemIds = ids }
    end,
    afterPurchase = function(ctx)
        Core.Service("Inventory").NotifyCharacter(ctx.characterId)
    end,
    validateServer = function(item, ctx)
        local adapterId = item.adapter
        if adapterId == nil or adapterId == "" then adapterId = "swep" end
        if not ctx.hasAdapter(adapterId) then
            ctx.fail("adapter", "No weapon adapter is registered as " .. tostring(adapterId) .. ".")
        end
        if type(item.weapon_class) == "string" and item.weapon_class ~= "" and not ctx.hasWeapon(item.weapon_class) then
            ctx.fail("weapon_class", "Installed weapon class not found: " .. item.weapon_class)
        end
    end,
}

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Catalog.DeclareCategory(DECLARATION)

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Shipment.Init(function(ctx)
    ctx.SetService(DECLARATION)
end)
