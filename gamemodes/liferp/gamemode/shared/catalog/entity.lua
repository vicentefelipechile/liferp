-- =========================================================================================================
-- LifeRP / shared/catalog/entity.lua
-- Entity catalog category: placeable items, consumables, gear, tools and equippable items.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Entity = Core.Extend("catalog").To("entity")
local CatalogRoot = Core.Extend("catalog")
local Catalog = CatalogRoot.Shared

local ACTIONS = {
    none = true, heal = true, place = true, armor = true, letter = true,
}

local DEFAULT_ITEMS = {
    {
        id = "bread", name = "Bread", category = "Food", description = "A simple meal.",
        model = "models/props_junk/garbage_takeoutcarton001a.mdl",
        width = 1, height = 1, stackable = true, max_stack = 5,
        usable = "heal", use_health = 10, use_sound = "ambient/creatures/pigeon_peck1.wav",
        sell_price = 8, sellable = true, purchasable = true, enabled = true, sort = 10,
        price = 25, quantity = 1, jobs = {},
    },
    {
        id = "water", name = "Water Bottle", category = "Food", description = "Cold water.",
        model = "models/props_junk/garbage_plasticbottle001a.mdl",
        width = 1, height = 1, stackable = true, max_stack = 5,
        usable = "heal", use_health = 5, use_sound = "ambient/water/water_splash2.wav",
        sell_price = 5, sellable = true, purchasable = true, enabled = true, sort = 20,
        price = 15, quantity = 1, jobs = {},
    },
    {
        id = "raw_meat", name = "Raw Meat", category = "Food", description = "Cook it in a microwave before eating.",
        model = "models/props_junk/garbage_takeoutcarton001a.mdl",
        width = 1, height = 1, stackable = true, max_stack = 5,
        usable = "none", use_health = 0,
        sell_price = 10, sellable = true, purchasable = true, enabled = true, sort = 25,
        price = 30, quantity = 1, jobs = {},
    },
    {
        id = "cooked_meat", name = "Cooked Meat", category = "Food", description = "Fresh out of the microwave.",
        model = "models/props_junk/garbage_takeoutcarton001a.mdl",
        width = 1, height = 1, stackable = true, max_stack = 5,
        usable = "heal", use_health = 15, use_sound = "ambient/creatures/pigeon_peck1.wav",
        sell_price = 20, sellable = true, purchasable = false, enabled = true, sort = 26,
        price = 0, quantity = 1, jobs = {},
    },
    {
        id = "medkit", name = "Medkit", category = "Medical", description = "Restores health.",
        model = "models/items/healthkit.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        usable = "heal", use_health = 40, use_sound = "items/battery_pickup.wav",
        sell_price = 60, sellable = true, purchasable = true, enabled = true, sort = 30,
        price = 120, quantity = 1, jobs = {},
    },
    {
        id = "pocket", name = "Pocket", category = "Gear",
        description = "Slot 2 tool: left-click pockets the aimed item and opens your inventory, right-click takes the last one out, R toggles the inventory. Required to access your inventory.",
        model = "models/props_c17/briefcase001a.mdl",
        width = 1, height = 1, stackable = false, max_stack = 1,
        weapon_class = "liferp_pocket", adapter = "swep",
        usable = "none", use_health = 0, sell_price = 0, sellable = false, purchasable = false, enabled = true, sort = 60,
        price = 0, quantity = 1, jobs = {},
    },
    {
        id = "backpack", name = "Backpack", category = "Gear",
        description = "Equip it to carry a second 8x6 grid.",
        model = "models/props_c17/suitcase001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        usable = "none", use_health = 0, sell_price = 750, sellable = true, purchasable = true, enabled = true, sort = 70,
        price = 1500, quantity = 1, jobs = {},
        container_cols = 8, container_rows = 6,
    },
    {
        id = "dirty_money_bag", name = "Dirty Money Bag", category = "Gear",
        description = "Stolen cash from a bank heist. Wash it with a cleaner to receive the money.",
        model = "models/props_c17/BriefCase001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        usable = "none", use_health = 0, sell_price = 0, sellable = false, purchasable = false, enabled = true, sort = 80,
        price = 0, quantity = 1, jobs = {},
    },
    {
        id = "donation_jar", name = "Donation Jar", category = "Gear",
        description = "Place it in the world so other players can donate cash to your wallet.",
        model = "models/props_lab/jar01a.mdl",
        width = 1, height = 1, stackable = false, max_stack = 1,
        usable = "none", use_health = 0, sell_price = 0, sellable = false, purchasable = true, enabled = true, sort = 90,
        max_owned = 1, direct_purchase = true,
        price = 50, quantity = 1, jobs = {},
    },
    {
        id = "microwave", name = "Microwave", category = "Gear",
        description = "Place it and use it on raw meat to cook a meal.",
        model = "models/props_c17/microwave01a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        usable = "place", use_health = 0, sell_price = 100, sellable = true, purchasable = true, enabled = true, sort = 95,
        place_class = "liferp_microwave", max_owned = 2,
        price = 250, quantity = 1, jobs = {},
    },
    {
        id = "letter", name = "Letter", category = "Gear",
        description = "Write a note and drop the letter in the world for anyone to read.",
        model = "models/props_lab/manual01.mdl",
        width = 1, height = 1, stackable = true, max_stack = 5,
        usable = "letter", use_health = 0, sell_price = 2, sellable = true, purchasable = true, enabled = true, sort = 96,
        price = 10, quantity = 1, jobs = {},
    },
    {
        id = "billboard", name = "Billboard", category = "Gear",
        description = "Place a signboard and set its message from the owner side.",
        model = "models/props_lab/monitor01a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        usable = "place", use_health = 0, sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 97,
        place_class = "liferp_billboard", max_owned = 2,
        price = 400, quantity = 1, jobs = {},
    },
    {
        id = "money_printer", name = "Money Printer", category = "Devices",
        description = "Prints cash over time. Can overheat; destroying it pays a reward.",
        model = "models/props_c17/computer01_prod1.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        usable = "place", use_health = 0, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 110,
        place_class = "liferp_money_printer",
        price = 500, quantity = 1, jobs = { "criminal", "hitman", "gun_dealer", "trader" },
    },
    {
        id = "drug_lab", name = "Drug Lab", category = "Devices",
        description = "Cooks drug packs over time for resale.",
        model = "models/props_lab/biotank003.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        usable = "place", use_health = 0, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 200, sellable = true, purchasable = true, enabled = true, sort = 120,
        place_class = "liferp_drug_lab",
        price = 750, quantity = 1, jobs = { "criminal", "hitman", "gun_dealer", "trader" },
    },
    {
        id = "gun_lab", name = "Gun Lab", category = "Devices",
        description = "Assembles a pistol for the user, paid to the lab owner.",
        model = "models/props_c17/metalbox001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        usable = "place", use_health = 0, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 250, sellable = true, purchasable = true, enabled = true, sort = 130,
        place_class = "liferp_gun_lab",
        price = 1000, quantity = 1, jobs = { "criminal", "hitman", "gun_dealer", "trader" },
    },
    {
        id = "kevlar_light", name = "Light Kevlar", category = "Gear",
        description = "Light body armor (50 armor).",
        model = "models/props_c17/suitcase001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        usable = "armor", use_health = 0, use_armor = 50, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 150,
        price = 300, quantity = 1, jobs = { "police", "police_chief", "mayor", "criminal", "hitman", "gun_dealer" },
    },
    {
        id = "kevlar_medium", name = "Medium Kevlar", category = "Gear",
        description = "Medium body armor (100 armor).",
        model = "models/props_c17/suitcase001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        usable = "armor", use_health = 0, use_armor = 100, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 300, sellable = true, purchasable = true, enabled = true, sort = 160,
        price = 600, quantity = 1, jobs = { "police", "police_chief", "mayor", "criminal", "hitman", "gun_dealer" },
    },
    {
        id = "kevlar_heavy", name = "Heavy Kevlar", category = "Gear",
        description = "Heavy body armor (150 armor).",
        model = "models/props_c17/suitcase001a.mdl",
        width = 2, height = 2, stackable = false, max_stack = 1,
        usable = "armor", use_health = 0, use_armor = 150, use_sound = "ui/buttonclickrelease.wav",
        sell_price = 450, sellable = true, purchasable = true, enabled = true, sort = 170,
        price = 900, quantity = 1, jobs = { "police", "police_chief", "mayor", "criminal", "hitman", "gun_dealer" },
    },
    {
        id = "drugs", name = "Drug Pack", category = "Contraband",
        description = "Contraband produced by a drug lab. Sell it for profit.",
        model = "models/props_junk/garbage_glassbottle003a.mdl",
        width = 1, height = 1, stackable = true, max_stack = 20,
        usable = "none", use_health = 0, use_sound = "",
        sell_price = 120, sellable = true, purchasable = false, enabled = true, sort = 140,
        price = 0, quantity = 1, jobs = {},
    },
}

local DEFAULT_BY_ID = {}
for _, item in ipairs(DEFAULT_ITEMS) do DEFAULT_BY_ID[item.id] = item end

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function reject(code, message)
    error(U.Thrown(code, message), 0)
end

local function playUseSound(actor, def)
    if type(def) == "table" and type(def.use_sound) == "string" and def.use_sound ~= "" then
        actor:EmitSound(def.use_sound)
    end
end

local function normalize(item)
    local default = DEFAULT_BY_ID[item.id]
    if default then
        for key, value in pairs(default) do
            if item[key] == nil then item[key] = U.Copy(value) end
        end
    end
    if item.width == nil then item.width = 1 end
    if item.height == nil then item.height = 1 end
    if item.container_cols == nil then item.container_cols = 0 end
    if item.container_rows == nil then item.container_rows = 0 end
    if item.stackable == nil then item.stackable = false end
    if item.max_stack == nil then item.max_stack = 1 end
    if item.weapon_class == nil then item.weapon_class = "" end
    if item.adapter == nil then item.adapter = "" end
    if item.usable == nil or item.usable == "" then item.usable = "none" end
    if item.use_health == nil then item.use_health = 0 end
    if item.use_armor == nil then item.use_armor = 0 end
    if item.use_sound == nil then item.use_sound = "" end
    if item.place_class == nil then item.place_class = "" end
    if item.max_owned == nil then item.max_owned = 0 end
    if item.direct_purchase == nil then item.direct_purchase = false end
    item.weapon_batch = nil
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
    local containers = item.container_cols or 0
    local containerRows = item.container_rows or 0
    if not U.IsInteger(containers).Between(0, 12) then
        ctx.fail("container_cols", "Container columns must be 0-12 (0 = not a container).")
    end
    if not U.IsInteger(containerRows).Between(0, 12) then
        ctx.fail("container_rows", "Container rows must be 0-12 (0 = not a container).")
    end
    if (containers > 0) ~= (containerRows > 0) then
        ctx.fail("container_cols", "Container columns and rows must both be set or both be 0.")
    end
    if type(item.weapon_class) ~= "string" then
        ctx.fail("weapon_class", "Weapon class must be text.")
    elseif item.weapon_class ~= "" and ctx.options.hasWeapon and not ctx.options.hasWeapon(item.weapon_class) then
        ctx.fail("weapon_class", "Installed weapon class not found: " .. item.weapon_class)
    end
    if type(item.adapter) ~= "string" then
        ctx.fail("adapter", "Adapter must be text.")
    end
    if type(item.usable) ~= "string" or not ACTIONS[item.usable] then
        ctx.fail("usable", "Invalid use action.")
    end
    if item.use_health ~= nil and not U.IsInteger(item.use_health).Between(0, 1000) then
        ctx.fail("use_health", "Healing amount must be 0-1000.")
    end
    if item.use_armor ~= nil and not U.IsInteger(item.use_armor).Between(0, 1000) then
        ctx.fail("use_armor", "Armor amount must be 0-1000.")
    end
    if item.use_sound ~= nil and (type(item.use_sound) ~= "string" or #item.use_sound > 160) then
        ctx.fail("use_sound", "Use sound must be text up to 160 characters.")
    end
    if type(item.place_class) ~= "string"
        or (item.place_class ~= "" and not item.place_class:match("^[a-z][a-z0-9_]*$")) then
        ctx.fail("place_class", "Place class must be a lowercase entity class.")
    end
    if item.usable == "place" and item.place_class == "" then
        ctx.fail("place_class", "Placeable items require a place class.")
    end
    if item.max_owned ~= nil and not U.IsInteger(item.max_owned).Between(0, 99) then
        ctx.fail("max_owned", "Max owned must be 0-99.")
    end
    if item.direct_purchase ~= nil and type(item.direct_purchase) ~= "boolean" then
        ctx.fail("direct_purchase", "Direct purchase must be true or false.")
    end
end

local function useItem(ctx)
    local def = ctx.def
    local item = ctx.item
    local actor = ctx.actor
    local characterId = ctx.characterId
    local requestId = ctx.requestId
    local inventory = Core.Service("Inventory")

    if def.usable == "place" then
        if type(def.place_class) ~= "string" or def.place_class == "" then
            reject("not_usable", "That item cannot be placed.")
        end
        return inventory.PlaceInventoryItem(actor, item, def.place_class, requestId, def.use_sound)
    end

    if def.usable == "armor" then
        local armorValue = math.max(0, tonumber(def.use_armor) or 0)
        if armorValue <= 0 then reject("not_usable", "That item cannot be used.") end
        if actor:Armor() >= armorValue then reject("armor_full", "You already have better armor.") end
        inventory.Storage.Transaction(function()
            inventory.takeFromBagTx(characterId, item.id, 1)
            inventory.storeRequest(requestId, "inventory.use", actor, characterId, {
                itemId = item.id, armor = armorValue, definitionId = item.definitionId,
            })
        end)
        actor:SetArmor(armorValue)
        playUseSound(actor, def)
        inventory.notifyCharacter(characterId)
        Core.Notify(actor, string.format("Equipped %s armor (%d).", def.name or "Kevlar", armorValue), "success")
        return U.Ok({ itemId = item.id, armor = armorValue })
    end

    if def.usable == "letter" then
        if not LifeRP.Config.Get("features.letter_enabled") then reject("disabled", "Letters are disabled on this server.") end
        net.Start("liferp_letter_open")
        net.Send(actor)
        return U.Ok({ itemId = item.id, letter = true })
    end

    if def.usable ~= "heal" then reject("not_usable", "That item cannot be used.") end
    local heal = math.max(0, tonumber(def.use_health) or 0)
    inventory.Storage.Transaction(function()
        inventory.takeFromBagTx(characterId, item.id, 1)
        inventory.storeRequest(requestId, "inventory.use", actor, characterId, {
            itemId = item.id, health = heal, definitionId = item.definitionId,
        })
    end)
    actor:SetHealth(math.min(actor:GetMaxHealth(), actor:Health() + heal))
    playUseSound(actor, def)
    inventory.notifyCharacter(characterId)
    return U.Ok({ itemId = item.id, health = heal })
end

local DECLARATION = {
    id = "entity",
    order = 10,
    title = "Entity",
    adminTitle = "Entity",
    subtitle = "Buy entities",
    icon = "icon16/box.png",
    description = "Placeable items, consumables, gear, tools and equippable items.",
    defaultItems = DEFAULT_ITEMS,
    legacyFallback = true,
    fields = Catalog.ItemFields({
        { "width", "Bag width (cells)", "number", nil, "Width inside the bag grid." },
        { "height", "Bag height (cells)", "number", nil, "Height inside the bag grid." },
        { "container_cols", "Container columns granted while equipped (0 = none)", "number", nil, "Extra storage columns while equipped." },
        { "container_rows", "Container rows granted while equipped (0 = none)", "number", nil, "Extra storage rows while equipped." },
        { "stackable", "Allow stacking", "bool", nil, "Whether copies stack into one pile." },
        { "max_stack", "Maximum items per stack (1 if stacking is off)", "number", nil, "Units per stack." },
        { "weapon_class", "Installed weapon class (optional)", "string", nil, "Weapon class given while equipped (empty = no weapon)." },
        { "adapter", "Weapon adapter", "choice", { { "", "None" }, { "swep", "Native / scripted weapon" } }, "How the equipped weapon object is created." },
        { "usable", "Use action", "choice", { { "none", "No use action" }, { "heal", "Restore health" }, { "place", "Place in the world" }, { "armor", "Equip armor" }, { "letter", "Read letter" } }, "Action when the item is used." },
        { "use_health", "Health restored", "number", nil, "Health restored on use (0 = none)." },
        { "use_armor", "Armor granted", "number", nil, "Armor granted on use (0 = none)." },
        { "use_sound", "Sound played on use (path under sound/, empty for none)", "string", nil, "Sound played when the item is used." },
        { "place_class", "Place class (entities placed on use)", "string", nil, "Entity class spawned when the item is placed." },
        { "max_owned", "Maximum owned placed entities (0 = unlimited)", "number", nil, "Placement limit for this item per character." },
        { "direct_purchase", "Direct world purchase (feature handler)", "bool", nil, "Skip inventory delivery and let a registered purchase handler place it." },
    }),
    newItem = function()
        return {
            category = "Gear",
            width = 1, height = 1, container_cols = 0, container_rows = 0,
            stackable = false, max_stack = 1,
            weapon_class = "", adapter = "",
            usable = "none", use_health = 0, use_armor = 0, use_sound = "",
            place_class = "", max_owned = 0, direct_purchase = false,
        }
    end,
    normalize = normalize,
    validate = validate,
    matchLegacy = function()
        return true
    end,
    useItem = useItem,
    canUseItem = function(item)
        return item.usable == "heal" or item.usable == "place"
    end,
    canStorePlacedEntity = function(item)
        return item.usable == "place"
    end,
    armorValue = function(item)
        if item.usable == "armor" then return tonumber(item.use_armor) or 0 end
        return 0
    end,
    isWeaponBatch = function()
        return false
    end,
    weaponClass = function(item)
        return type(item.weapon_class) == "string" and item.weapon_class or ""
    end,
    adapter = function(item)
        return type(item.adapter) == "string" and item.adapter or ""
    end,
    needsBagSpace = function(item)
        return item.direct_purchase ~= true
    end,
    deliver = function(ctx)
        local inventory = Core.Service("Inventory")
        local ids = inventory.DeliverPurchase(ctx.characterId, ctx.item.id, ctx.quantity)
        return { itemIds = ids }
    end,
    afterPurchase = function(ctx)
        Core.Service("Inventory").NotifyCharacter(ctx.characterId)
    end,
    purchase = function(ctx)
        if ctx.item.direct_purchase then
            reject("purchase_unavailable", "No purchase handler is registered for this item.")
        end
        return Catalog.DefaultPurchase(ctx)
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

Entity.Init(function(ctx)
    ctx.SetService(DECLARATION)
end)
