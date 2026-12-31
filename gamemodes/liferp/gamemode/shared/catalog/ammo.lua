-- =========================================================================================================
-- LifeRP / shared/catalog/ammo.lua
-- Ammo catalog category: universal ammo piles, crates and reusable ammo packs.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core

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
        weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "items/ammopickup.wav",
        place_class = "liferp_universal_ammo",
        sell_price = 20, sellable = true, purchasable = true, enabled = true, sort = 180,
        price = 40, quantity = 1, jobs = {},
    },
    {
        id = "universal_ammo_crate", name = "Universal Ammo Crate", category = "Gear",
        description = "Place it and use it to receive 4 magazines of your current weapon's ammo.",
        model = "models/items/item_item_crate.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "items/ammopickup.wav",
        place_class = "liferp_universal_ammo_crate",
        sell_price = 35, sellable = true, purchasable = true, enabled = true, sort = 190,
        price = 75, quantity = 1, jobs = {},
    },
    {
        id = "ammo_pack", name = "Ammo Pack", category = "Gear",
        description = "Reusable ammo bag: use it to draw 1 magazine of your current weapon (5 uses).",
        model = "models/codbo6/other/ammobag.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "items/ammopickup.wav",
        place_class = "liferp_ammo_pack",
        sell_price = 75, sellable = true, purchasable = true, enabled = true, sort = 200,
        price = 150, quantity = 1, jobs = {},
    },
}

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
        { "place_class", "Place class (entities placed on use)", "string", nil, "Entity class spawned when the ammunition is placed." },
    }),
    newItem = function()
        return {
            category = "Gear",
            usable = "place",
            weapon_class = "",
            adapter = "",
            weapon_batch = false,
            place_class = "",
            container_cols = 0,
            container_rows = 0,
            stackable = false,
            max_stack = 1,
        }
    end,
    validate = function(item, ctx)
        if item.usable ~= "place" then
            ctx.fail("usable", "Ammo items must use the place action.")
        end
        if type(item.place_class) ~= "string" or item.place_class == "" then
            ctx.fail("place_class", "Ammo items require a place class.")
        end
    end,
    deliver = function(ctx)
        local inventory = Core.Service("Inventory")
        local ids = inventory.DeliverPurchase(ctx.characterId, ctx.item.id, ctx.quantity)
        return { itemIds = ids }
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
