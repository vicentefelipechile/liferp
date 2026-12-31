-- =========================================================================================================
-- LifeRP / shared/catalog/entity.lua
-- Entity catalog category: placeable items, consumables, gear, tools and donation jars.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Entity = Core.Extend("catalog").To("entity")
local CatalogRoot = Core.Extend("catalog")
local Catalog = CatalogRoot.Shared

local DONATION_JAR_CLASS = "liferp_donation_jar"

local DEFAULT_ITEMS = {
    {
        id = "bread", name = "Bread", category = "Food", description = "A simple meal.",
        model = "models/props_junk/garbage_takeoutcarton001a.mdl",
        width = 1, height = 1, stackable = true, max_stack = 5,
        weapon_class = "", adapter = "", usable = "heal", use_health = 10, use_sound = "ambient/creatures/pigeon_peck1.wav",
        sell_price = 8, sellable = true, purchasable = true, enabled = true, sort = 10,
        price = 25, quantity = 1, jobs = {},
    },
    {
        id = "water", name = "Water Bottle", category = "Food", description = "Cold water.",
        model = "models/props_junk/garbage_plasticbottle001a.mdl",
        width = 1, height = 1, stackable = true, max_stack = 5,
        weapon_class = "", adapter = "", usable = "heal", use_health = 5, use_sound = "ambient/water/water_splash2.wav",
        sell_price = 5, sellable = true, purchasable = true, enabled = true, sort = 20,
        price = 15, quantity = 1, jobs = {},
    },
    {
        id = "raw_meat", name = "Raw Meat", category = "Food", description = "Cook it in a microwave before eating.",
        model = "models/props_junk/garbage_takeoutcarton001a.mdl",
        width = 1, height = 1, stackable = true, max_stack = 5,
        weapon_class = "", adapter = "",
        usable = "none", use_health = 0,
        sell_price = 10, sellable = true, purchasable = true, enabled = true, sort = 25,
        price = 30, quantity = 1, jobs = {},
    },
    {
        id = "cooked_meat", name = "Cooked Meat", category = "Food", description = "Fresh out of the microwave.",
        model = "models/props_junk/garbage_takeoutcarton001a.mdl",
        width = 1, height = 1, stackable = true, max_stack = 5,
        weapon_class = "", adapter = "", usable = "heal", use_health = 15, use_sound = "ambient/creatures/pigeon_peck1.wav",
        sell_price = 20, sellable = true, purchasable = false, enabled = true, sort = 26,
        price = 0, quantity = 1, jobs = {},
    },
    {
        id = "medkit", name = "Medkit", category = "Medical", description = "Restores health.",
        model = "models/items/healthkit.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "", usable = "heal", use_health = 40, use_sound = "items/battery_pickup.wav",
        sell_price = 60, sellable = true, purchasable = true, enabled = true, sort = 30,
        price = 120, quantity = 1, jobs = {},
    },
    {
        id = "pocket", name = "Pocket", category = "Gear",
        description = "Slot 2 tool: left-click pockets the aimed item and opens your inventory, right-click takes the last one out, R toggles the inventory. Required to access your inventory.",
        model = "models/props_c17/briefcase001a.mdl",
        width = 1, height = 1, stackable = false, max_stack = 1,
        weapon_class = "liferp_pocket", adapter = "swep", weapon_batch = false,
        usable = "none", use_health = 0, sell_price = 0, sellable = false, purchasable = false, enabled = true, sort = 60,
        price = 0, quantity = 1, jobs = {},
    },
    {
        id = "backpack", name = "Backpack", category = "Gear",
        description = "Equip it to carry a second 8x6 grid.",
        model = "models/props_c17/suitcase001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "",
        usable = "none", use_health = 0, sell_price = 750, sellable = true, purchasable = true, enabled = true, sort = 70,
        price = 1500, quantity = 1, jobs = {},
        container_cols = 8, container_rows = 6,
    },
    {
        id = "dirty_money_bag", name = "Dirty Money Bag", category = "Gear",
        description = "Stolen cash from a bank heist. Wash it with a cleaner to receive the money.",
        model = "models/props_c17/BriefCase001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "",
        usable = "none", use_health = 0, sell_price = 0, sellable = false, purchasable = false, enabled = true, sort = 80,
        price = 0, quantity = 1, jobs = {},
    },
    {
        id = "donation_jar", name = "Donation Jar", category = "Gear",
        description = "Place it in the world so other players can donate cash to your wallet.",
        model = "models/props_lab/jar01a.mdl",
        width = 1, height = 1, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "",
        usable = "none", use_health = 0, sell_price = 0, sellable = false, purchasable = true, enabled = true, sort = 90,
        place_class = "liferp_donation_jar", max_owned = 1,
        price = 50, quantity = 1, jobs = {},
    },
    {
        id = "microwave", name = "Microwave", category = "Gear",
        description = "Place it and use it on raw meat to cook a meal.",
        model = "models/props_c17/microwave01a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "",
        usable = "place", use_health = 0, sell_price = 100, sellable = true, purchasable = true, enabled = true, sort = 95,
        place_class = "liferp_microwave", max_owned = 2,
        price = 250, quantity = 1, jobs = {},
    },
    {
        id = "letter", name = "Letter", category = "Gear",
        description = "Write a note and drop the letter in the world for anyone to read.",
        model = "models/props_lab/manual01.mdl",
        width = 1, height = 1, stackable = true, max_stack = 5,
        weapon_class = "", adapter = "",
        usable = "letter", use_health = 0, sell_price = 2, sellable = true, purchasable = true, enabled = true, sort = 96,
        price = 10, quantity = 1, jobs = {},
    },
    {
        id = "billboard", name = "Billboard", category = "Gear",
        description = "Place a signboard and set its message from the owner side.",
        model = "models/props_lab/monitor01a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "",
        usable = "place", use_health = 0, sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 97,
        place_class = "liferp_billboard", max_owned = 2,
        price = 400, quantity = 1, jobs = {},
    },
    {
        id = "money_printer", name = "Money Printer", category = "Devices",
        description = "Prints cash over time. Can overheat; destroying it pays a reward.",
        model = "models/props_c17/computer01_prod1.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 110,
        place_class = "liferp_money_printer",
        price = 500, quantity = 1, jobs = { "criminal", "hitman", "gun_dealer", "trader" },
    },
    {
        id = "drug_lab", name = "Drug Lab", category = "Devices",
        description = "Cooks drug packs over time for resale.",
        model = "models/props_lab/biotank003.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 200, sellable = true, purchasable = true, enabled = true, sort = 120,
        place_class = "liferp_drug_lab",
        price = 750, quantity = 1, jobs = { "criminal", "hitman", "gun_dealer", "trader" },
    },
    {
        id = "gun_lab", name = "Gun Lab", category = "Devices",
        description = "Assembles a pistol for the user, paid to the lab owner.",
        model = "models/props_c17/metalbox001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 250, sellable = true, purchasable = true, enabled = true, sort = 130,
        place_class = "liferp_gun_lab",
        price = 1000, quantity = 1, jobs = { "criminal", "hitman", "gun_dealer", "trader" },
    },
    {
        id = "kevlar_light", name = "Light Kevlar", category = "Gear",
        description = "Light body armor (50 armor).",
        model = "models/props_c17/suitcase001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "", usable = "armor", use_health = 0, use_armor = 50, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 150,
        price = 300, quantity = 1, jobs = { "police", "police_chief", "mayor", "criminal", "hitman", "gun_dealer" },
    },
    {
        id = "kevlar_medium", name = "Medium Kevlar", category = "Gear",
        description = "Medium body armor (100 armor).",
        model = "models/props_c17/suitcase001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "", usable = "armor", use_health = 0, use_armor = 100, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 300, sellable = true, purchasable = true, enabled = true, sort = 160,
        price = 600, quantity = 1, jobs = { "police", "police_chief", "mayor", "criminal", "hitman", "gun_dealer" },
    },
    {
        id = "kevlar_heavy", name = "Heavy Kevlar", category = "Gear",
        description = "Heavy body armor (150 armor).",
        model = "models/props_c17/suitcase001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        weapon_class = "", adapter = "", usable = "armor", use_health = 0, use_armor = 150, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 450, sellable = true, purchasable = true, enabled = true, sort = 170,
        price = 900, quantity = 1, jobs = { "police", "police_chief", "mayor", "criminal", "hitman", "gun_dealer" },
    },
    {
        id = "drugs", name = "Drug Pack", category = "Contraband",
        description = "Contraband produced by a drug lab. Sell it for profit.",
        model = "models/props_junk/garbage_glassbottle003a.mdl",
        width = 1, height = 1, stackable = true, max_stack = 20,
        weapon_class = "", adapter = "", usable = "none", use_health = 0, use_sound = "",
        sell_price = 120, sellable = true, purchasable = false, enabled = true, sort = 140,
        price = 0, quantity = 1, jobs = {},
    },
}

local DECLARATION = {
    id = "entity",
    order = 10,
    title = "Entity",
    adminTitle = "Entity",
    subtitle = "Buy entities",
    icon = "icon16/box.png",
    description = "Placeable items, consumables, gear, tools and donation jars.",
    defaultItems = DEFAULT_ITEMS,
    fields = Catalog.ItemFields({
        { "place_class", "Place class (entities placed on use)", "string", nil, "Entity class spawned when the item is placed." },
        { "max_owned", "Maximum owned placed entities (0 = unlimited)", "number", nil, "Placement limit for this item per character." },
    }),
    newItem = function()
        return {
            category = "Gear",
            usable = "none",
            weapon_class = "",
            adapter = "",
            weapon_batch = false,
            place_class = "",
            max_owned = 0,
            container_cols = 0,
            container_rows = 0,
            stackable = false,
            max_stack = 1,
        }
    end,
    normalize = function(item)
        if item.max_owned == nil then item.max_owned = 0 end
    end,
    validate = function(item, ctx)
        if item.usable == "place" and (type(item.place_class) ~= "string" or item.place_class == "") then
            ctx.fail("place_class", "Placeable items require a place class.")
        end
    end,
    needsBagSpace = function(item)
        return item.place_class ~= DONATION_JAR_CLASS
    end,
    deliver = function(ctx)
        local inventory = Core.Service("Inventory")
        local ids = inventory.DeliverPurchase(ctx.characterId, ctx.item.id, ctx.quantity)
        return { itemIds = ids }
    end,
    purchase = function(ctx)
        if ctx.item.place_class == DONATION_JAR_CLASS then
            local jars = Core.Service("economy.donation_jar")
            local result = jars.PlacePurchased(ctx.actor, ctx.characterId, ctx.item, ctx.price, ctx.requestId)
            if result.ok and result.data then result.data.category = DECLARATION.id end
            return result
        end
        return Catalog.DefaultPurchase(ctx)
    end,
    onReplay = function(data)
        if data.jarId then
            Core.Service("economy.donation_jar").EnsureSpawned(data.jarId)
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

Entity.Init(function(ctx)
    ctx.SetService(DECLARATION)
end)
