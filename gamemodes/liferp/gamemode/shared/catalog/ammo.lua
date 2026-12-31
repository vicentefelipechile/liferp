-- =========================================================================================================
-- LifeRP / shared/catalog/ammo.lua
-- Ammo catalog category: universal ammo piles, crates and reusable ammo packs.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Ammo = Core.Extend("catalog").To("ammo")
local CatalogRoot = Core.Extend("catalog")
local Catalog = CatalogRoot.Shared

local DEFAULT_ITEMS = {
    {
        id = "universal_ammo", name = "Universal Ammo Pile", category = "Gear",
        description = "Place it and use it to receive 2 magazines of your current weapon's ammo.",
        model = "models/items/ar2ammo.mdl",
        width = 1, height = 1, stackable = false, max_stack = 1,
        place_class = "liferp_universal_ammo", use_sound = "items/ammopickup.wav",
        sell_price = 20, sellable = true, purchasable = true, enabled = true, sort = 180,
        price = 40, quantity = 1, jobs = {},
    },
    {
        id = "universal_ammo_crate", name = "Universal Ammo Crate", category = "Gear",
        description = "Place it and use it to receive 4 magazines of your current weapon's ammo.",
        model = "models/items/item_item_crate.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        place_class = "liferp_universal_ammo_crate", use_sound = "items/ammopickup.wav",
        sell_price = 35, sellable = true, purchasable = true, enabled = true, sort = 190,
        price = 75, quantity = 1, jobs = {},
    },
    {
        id = "ammo_pack", name = "Ammo Pack", category = "Gear",
        description = "Reusable ammo bag: use it to draw 1 magazine of your current weapon (5 uses).",
        model = "models/codbo6/other/ammobag.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        place_class = "liferp_ammo_pack", use_sound = "items/ammopickup.wav",
        sell_price = 75, sellable = true, purchasable = true, enabled = true, sort = 200,
        price = 150, quantity = 1, jobs = {},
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
    if item.place_class == nil then item.place_class = "" end
    if item.use_sound == nil then item.use_sound = "" end
    item.usable = nil
    item.use_health = nil
    item.use_armor = nil
    item.max_owned = nil
    item.direct_purchase = nil
    item.weapon_class = nil
    item.weapon_batch = nil
    item.adapter = nil
    item.container_cols = nil
    item.container_rows = nil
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
    if type(item.place_class) ~= "string" or not item.place_class:match("^[a-z][a-z0-9_]*$") then
        ctx.fail("place_class", "Ammo items require a valid place class.")
    end
    if item.use_sound ~= nil and (type(item.use_sound) ~= "string" or #item.use_sound > 160) then
        ctx.fail("use_sound", "Use sound must be text up to 160 characters.")
    end
end

local function useItem(ctx)
    local inventory = Core.Service("Inventory")
    return inventory.PlaceInventoryItem(ctx.actor, ctx.item, ctx.def.place_class, ctx.requestId, ctx.def.use_sound)
end

local DECLARATION = {
    id = "ammo",
    order = 30,
    title = "Ammo",
    adminTitle = "Ammo",
    subtitle = "Buy ammunition",
    icon = "icon16/box.png",
    description = "Ammunition items placed as world resupply entities.",
    defaultItems = DEFAULT_ITEMS,
    fields = Catalog.ItemFields({
        { "width", "Bag width (cells)", "number", nil, "Width inside the bag grid." },
        { "height", "Bag height (cells)", "number", nil, "Height inside the bag grid." },
        { "stackable", "Allow stacking", "bool", nil, "Whether copies stack into one pile." },
        { "max_stack", "Maximum items per stack (1 if stacking is off)", "number", nil, "Units per stack." },
        { "place_class", "Place class", "string", nil, "Entity class spawned when the ammunition is placed." },
        { "use_sound", "Placement sound (path under sound/, empty for none)", "string", nil, "Sound played when the ammunition is placed." },
    }),
    newItem = function()
        return {
            category = "Gear",
            width = 1, height = 1, stackable = false, max_stack = 1,
            place_class = "", use_sound = "",
        }
    end,
    normalize = normalize,
    validate = validate,
    useItem = useItem,
    canUseItem = function(item)
        return type(item.place_class) == "string" and item.place_class ~= ""
    end,
    canStorePlacedEntity = function(item)
        return type(item.place_class) == "string" and item.place_class ~= ""
    end,
    isWeaponBatch = function()
        return false
    end,
    deliver = function(ctx)
        local inventory = Core.Service("Inventory")
        local ids = inventory.DeliverPurchase(ctx.characterId, ctx.item.id, ctx.quantity)
        return { itemIds = ids }
    end,
    afterPurchase = function(ctx)
        Core.Service("Inventory").NotifyCharacter(ctx.characterId)
    end,
}

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Catalog.DeclareCategory(DECLARATION)

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Ammo.Init(function(ctx)
    ctx.SetService(DECLARATION)
end)
