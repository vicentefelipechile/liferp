-- =========================================================================================================
-- LifeRP / shared/catalog/shipment.lua
-- Shipment catalog category: weapons, weapon batches and supply crate deliveries.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core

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
        usable = "none", use_health = 0, sell_price = 400, sellable = true, purchasable = true, enabled = true, sort = 40,
        price = 850, quantity = 1, jobs = { "gun_dealer", "police", "police_chief", "mayor", "criminal", "hitman" },
    },
    {
        id = "crowbar", name = "Crowbar", category = "Weapons", description = "A useful tool.",
        model = "models/weapons/w_crowbar.mdl",
        width = 2, height = 1, stackable = false, max_stack = 1,
        weapon_class = "weapon_crowbar", adapter = "swep", weapon_batch = true,
        usable = "none", use_health = 0, sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 50,
        price = 200, quantity = 1, jobs = {},
    },
    {
        id = "locker_lockpick", name = "Locker Lockpick", category = "Weapons",
        description = "Slowly breaks into a police weapon locker.",
        model = "models/weapons/w_crowbar.mdl",
        width = 2, height = 1, stackable = false, max_stack = 1,
        weapon_class = "liferp_locker_lockpick", adapter = "swep", weapon_batch = false,
        usable = "none", use_health = 0, sell_price = 100, sellable = true, purchasable = true, enabled = true, sort = 210,
        price = 300, quantity = 1, jobs = { "gun_dealer", "police", "police_chief", "mayor", "criminal", "hitman" },
    },
}

local DECLARATION = {
    id = "shipment",
    order = 20,
    title = "Shipments",
    adminTitle = "Shipments",
    subtitle = "Weapons & crates",
    icon = "icon16/money.png",
    description = "Weapon batches delivered in supply crates and direct weapon items.",
    defaultItems = DEFAULT_ITEMS,
    fields = Catalog.ItemFields({}),
    newItem = function()
        return {
            category = "Weapons",
            usable = "none",
            weapon_class = "",
            adapter = "swep",
            weapon_batch = true,
            container_cols = 0,
            container_rows = 0,
            stackable = false,
            max_stack = 1,
        }
    end,
    normalize = function(item)
        if item.weapon_batch == nil and type(item.weapon_class) == "string" and item.weapon_class ~= "" then
            item.weapon_batch = true
        end
    end,
    validate = function(item, ctx)
        if type(item.weapon_class) ~= "string" or item.weapon_class == "" then
            ctx.fail("weapon_class", "Shipment items require a weapon class.")
        end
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
