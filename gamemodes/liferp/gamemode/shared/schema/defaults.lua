-- =========================================================================================================
-- LifeRP / shared/schema/defaults.lua
-- Default configuration payload, editor presets and normalization.
-- =========================================================================================================
-- =========================================================================================================
-- Imports
-- =========================================================================================================
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local Defaults = LifeRP.Core.Extend("schema").To("defaults")

local Schema = LifeRP.ConfigSchema or { version = 1, entries = {}, byKey = {} }
LifeRP.ConfigSchema = Schema

local OLD_FULL_CHANNELS = { ic = true, ooc = true, me = true }
local OLD_FULL_CHANNEL_COUNT = 3
local ANONYMOUS_CHANNEL = "ano"

-- Presets and advanced controls belong to the configuration definition, not to the interface.
local editorOptions = {
    ["general.character_slots"] = { presets = { { "One character", 1 }, { "Standard", 3 }, { "Extended", 5 } } },
    ["general.starting_money"] = { presets = { { "None", 0 }, { "Standard", 500 }, { "Generous", 2000 } } },
    ["general.character_switch_cooldown"] = { presets = { { "None", 0 }, { "Standard", 30 }, { "Long", 120 } } },
    ["players.death_respawn_delay"] = { presets = { { "Short", 2 }, { "Standard", 5 }, { "Long", 15 } } },
    ["players.idle_seconds"] = { presets = { { "5 minutes", 300 }, { "15 minutes", 900 }, { "30 minutes", 1800 } } },
    ["inventory.bag_cols"] = { presets = { { "Narrow", 4 }, { "Standard", 6 }, { "Wide", 10 } } },
    ["inventory.bag_rows"] = { presets = { { "Small", 2 }, { "Standard", 4 }, { "Large", 8 } } },
    ["inventory.confiscated_cols"] = { presets = { { "Small", 4 }, { "Standard", 8 }, { "Large", 12 } } },
    ["inventory.confiscated_rows"] = { presets = { { "Small", 4 }, { "Standard", 8 }, { "Large", 12 } } },
    ["inventory.pickup_range"] = { control = "slider", presets = { { "Close", 64 }, { "Standard", 120 }, { "Far", 200 } } },
    ["inventory.drop_range"] = { control = "slider", presets = { { "Close", 64 }, { "Standard", 150 }, { "Far", 250 } } },
    ["inventory.max_world_items"] = { presets = { { "Low", 128 }, { "Standard", 256 }, { "High", 512 } } },
    ["economy.max_balance"] = { presets = { { "Low", 1000000 }, { "Standard", 10000000 }, { "High", 100000000 } } },
    ["economy.sell_percent"] = { control = "slider", presets = { { "Low", 25 }, { "Standard", 50 }, { "Full value", 100 } } },
    ["economy.salary_interval"] = { presets = { { "5 minutes", 300 }, { "10 minutes", 600 }, { "20 minutes", 1200 } } },
    ["economy.currency"] = { presets = { { "Dollar", "$" }, { "Euro", "EUR" }, { "Peso", "CLP" } } },
    ["properties.default_price"] = { presets = { { "Low", 150 }, { "Standard", 300 }, { "High", 1000 } } },
    ["properties.max_per_account"] = { presets = { { "One", 1 }, { "Standard", 3 }, { "Unlimited", 0 } } },
    ["properties.max_access"] = { presets = { { "Small", 5 }, { "Standard", 10 }, { "Large", 25 } } },
    ["police.arrest_duration"] = { presets = { { "Short", 120 }, { "Standard", 300 }, { "Long", 600 } } },
    ["police.arrest_range"] = { control = "slider", presets = { { "Close", 64 }, { "Standard", 120 }, { "Far", 200 } } },
    ["protection.max_props"] = { presets = { { "Low", 20 }, { "Standard", 40 }, { "High", 80 } } },
    ["protection.allowed_tools"] = { presets = {
        { "Standard", { "spawner", "paint", "colour", "material", "remover" } },
        { "Appearance only", { "paint", "colour", "material" } }, { "None", {} },
    } },
    ["chat.rate_window"] = { presets = { { "Short", 5 }, { "Standard", 10 }, { "Long", 20 } } },
    ["chat.rate_max"] = { presets = { { "Strict", 3 }, { "Standard", 6 }, { "Relaxed", 12 } } },
    ["chat.max_length"] = { presets = { { "Short", 100 }, { "Standard", 200 }, { "Long", 400 } } },
    ["chat.local_radius"] = { control = "slider", presets = { { "Quiet", 250 }, { "Standard", 500 }, { "Loud", 800 } } },
    ["heists.join_seconds"] = { presets = { { "Short", 15 }, { "Standard", 30 }, { "Long", 60 } } },
    ["heists.duration_seconds"] = { presets = { { "Short", 180 }, { "Standard", 300 }, { "Long", 480 } } },
    ["heists.min_police"] = { presets = { { "None", 0 }, { "Standard", 3 }, { "Heavy", 4 } } },
    ["heists.radius"] = { control = "slider", presets = { { "Tight", 250 }, { "Standard", 400 }, { "Wide", 700 } } },
    ["chat.enabled_channels"] = { presets = {
        { "All channels", { "ic", "ooc", "me", "ano" } }, { "Roleplay only", { "ic", "me" } }, { "In character only", { "ic" } },
    } },
    ["credits.max_balance"] = { presets = { { "Low", 1000000 }, { "Standard", 10000000 }, { "High", 100000000 } } },
    ["credits.time_interval"] = { presets = { { "30 seconds", 30 }, { "1 minute", 60 }, { "5 minutes", 300 } } },
    ["credits.time_amount"] = { presets = { { "Small", 1 }, { "Standard", 2 }, { "Generous", 5 } } },
    ["credits.daily_amount"] = { presets = { { "Small", 25 }, { "Standard", 50 }, { "Generous", 100 } } },
    ["credits.daily_streak_bonus"] = { presets = { { "None", 0 }, { "Standard", 10 }, { "Generous", 25 } } },
    ["credits.daily_streak_max_days"] = { presets = { { "3 days", 3 }, { "7 days", 7 }, { "30 days", 30 } } },
    ["credits.case_duplicate_refund_percent"] = { control = "slider", presets = { { "None", 0 }, { "Half", 50 }, { "Full", 100 } } },
}
-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function applyEditorOptions()
    for key, options in pairs(editorOptions) do
        local definition = Schema.byKey and Schema.byKey[key]
        if definition then definition.editor = options end
    end
end
Schema.ApplyEditorOptions = applyEditorOptions

local defaults = {
    general = {
        server_name = "LifeRP - Mapping Latam",
        motd = "Welcome to LifeRP.\nRespect other players. Roleplay before violence.\nRules are managed by Mapping Latam staff.",
        default_job = "citizen",
        character_slots = 3,
        starting_money = 500,
        death_drop = true,
        arrest_confiscate = true,
        character_switch_cooldown = 30,
    },
    players = {
        death_respawn_delay = 5,
        idle_seconds = 900,
    },
    inventory = {
        bag_cols = 6,
        bag_rows = 4,
        pocket_cols = 4,
        pocket_rows = 2,
        pocketable_entities = {},
        confiscated_cols = 8,
        confiscated_rows = 8,
        pickup_range = 120,
        drop_range = 150,
        max_world_items = 256,
    },
    economy = {
        max_balance = 10000000,
        sell_percent = 50,
        salary_enabled = true,
        salary_interval = 600,
        salary_while_arrested = false,
        salary_ignore_afk = true,
        currency = "$",
        death_penalty_percent = 10,
        death_penalty_rounding = "floor",
        death_penalty_min = 0,
        death_penalty_max = 0,
        bank_range = 150,
        direct_pay_range = 160,
        trade_range = 180,
        contract_range = 200,
        craft_range = 180,
        service_range = 180,
        clandestine_range = 180,
    },
    properties = {
        enabled = true,
        default_price = 300,
        max_per_account = 3,
        max_access = 10,
        resale_percent = 60,
        rental_price = 100,
        rental_duration = 3600,
    },
    police = {
        enabled = true,
        arrest_duration = 300,
        arrest_range = 120,
    },
    protection = {
        enabled = true,
        max_props = 40,
        max_props_global = 200,
        disconnect_grace_seconds = 120,
        allow_prop_damage = false,
        allow_physgun = true,
        allowed_tools = { "spawner", "paint", "colour", "material", "remover" },
        own_props = true,
        own_entities = true,
        own_vehicles = true,
        own_chairs = true,
        protect_world = true,
        superadmin_override = true,
        cami_bypasses_others = true,
        cami_bypasses_world = false,
        world_privilege = "",
        other_privilege = "liferp.protection.bypass",
        world_groups = { "superadmin" },
        other_groups = {},
        world_prop_groups = {},
        world_entity_groups = {},
        world_vehicle_groups = {},
        world_chair_groups = {},
        other_prop_groups = {},
        other_entity_groups = {},
        other_vehicle_groups = {},
        other_chair_groups = {},
        sharing_enabled = true,
        share_friends = true,
        share_objects = true,
        restrict_use = false,
        restrict_use_classes = {},
        open_use_classes = {},
        freeze_on_drop = true,
        anti_propkill = true,
        anti_grief = true,
        vehicle_runover = true,
    },
    dimensions = {
        enabled = true,
        max_dimensions = 64,
    },
    chat = {
        rate_window = 10,
        rate_max = 6,
        max_length = 200,
        local_radius = 500,
        enabled_channels = { "ic", "ooc", "me", "ano" },
    },
    heists = {
        enabled = true,
        join_seconds = 30,
        duration_seconds = 300,
        min_police = 3,
        radius = 400,
        vault_start = 5000,
        vault_min = 1000,
        vault_max = 50000,
        recharge_amount = 250,
        recharge_interval = 60,
        wash_percent = 100,
        halo_seconds = 45,
        wanted_seconds = 600,
        vault_model = "models/props/cs_assault/MoneyPallet.mdl",
        washer_model = "models/Humans/Group03/male_04.mdl",
    },
    radio = {
        enabled = true,
        listen_range = 180,
        ad_rotate_seconds = 12,
        contest_host_percent = 30,
        station_model = "models/props_lab/reciever01b.mdl",
        radio_model = "models/props_lab/citizenradio.mdl",
        camera_model = "models/dav0r/camera.mdl",
        screen_model = "models/props_lab/monitor02.mdl",
        kiosk_model = "models/props_lab/monitor01b.mdl",
        image_hosts = {
            "i.imgur.com",
            "imgur.com",
            "i.ibb.co",
            "ibb.co",
            "cdn.discordapp.com",
            "media.discordapp.net",
            "i.postimg.cc",
            "postimg.cc",
        },
    },
    jobs = {
        {
            id = "citizen", name = "Citizen", description = "A regular resident.",
            salary = 40, max = 0, color = { 205, 205, 205 }, capabilities = {}, sort = 10,
        },
        {
            id = "police", name = "Police Officer", description = "Keeps the peace and can arrest.",
            salary = 65, max = 4, color = { 70, 110, 220 }, capabilities = { "police.arrest" }, sort = 20,
        },
        {
            id = "paramedic", name = "Paramedic", description = "Heals other characters.",
            salary = 55, max = 3, color = { 230, 80, 80 }, capabilities = { "players.heal" }, sort = 30,
        },
        {
            id = "trader", name = "Trader", description = "Works the local economy.",
            salary = 50, max = 3, color = { 120, 200, 120 }, capabilities = {}, sort = 50,
        },
        {
            id = "criminal", name = "Criminal", description = "Takes part in bank heists.",
            salary = 35, max = 6, color = { 90, 90, 90 }, capabilities = { "heists.rob" }, sort = 40,
        },
        {
            id = "radio_host", name = "Radio Host", description = "Broadcasts to nearby radios and runs the city screens.",
            salary = 55, max = 1, color = { 220, 160, 60 }, capabilities = { "radio.host" }, tools = { "physgun" }, sort = 45,
        },
    },
    items = {
        {
            id = "bread", name = "Bread", category = "Food", description = "A simple meal.",
            model = "models/props_junk/garbage_takeoutcarton001a.mdl",
            width = 1, height = 1, stackable = true, max_stack = 5,
            weapon_class = "", adapter = "", usable = "heal", use_health = 10, use_sound = "ambient/creatures/pigeon_peck1.wav",
            sell_price = 8, sellable = true, purchasable = true, enabled = true, sort = 10,
        },
        {
            id = "water", name = "Water Bottle", category = "Food", description = "Cold water.",
            model = "models/props_junk/garbage_plasticbottle001a.mdl",
            width = 1, height = 1, stackable = true, max_stack = 5,
            weapon_class = "", adapter = "", usable = "heal", use_health = 5, use_sound = "ambient/water/water_splash2.wav",
            sell_price = 5, sellable = true, purchasable = true, enabled = true, sort = 20,
        },
        {
            id = "medkit", name = "Medkit", category = "Medical", description = "Restores health.",
            model = "models/items/healthkit.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "", usable = "heal", use_health = 40, use_sound = "items/battery_pickup.wav",
            sell_price = 60, sellable = true, purchasable = true, enabled = true, sort = 30,
        },
        {
            id = "pistol", name = "Pistol", category = "Weapons", description = "A licensed sidearm.",
            model = "models/weapons/w_pistol.mdl",
            width = 2, height = 1, stackable = false, max_stack = 1,
            weapon_class = "weapon_pistol", adapter = "swep", weapon_batch = true,
            usable = "none", use_health = 0, sell_price = 400, sellable = true, purchasable = true, enabled = true, sort = 40,
        },
        {
            id = "crowbar", name = "Crowbar", category = "Weapons", description = "A useful tool.",
            model = "models/weapons/w_crowbar.mdl",
            width = 2, height = 1, stackable = false, max_stack = 1,
            weapon_class = "weapon_crowbar", adapter = "swep", weapon_batch = true,
            usable = "none", use_health = 0, sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 50,
        },
        {
            id = "pocket", name = "Pocket", category = "Gear",
            description = "Slot 2 tool: left-click pockets the aimed item and opens your inventory, right-click takes the last one out, R toggles the inventory. Required to access your inventory.",
            model = "models/props_c17/briefcase001a.mdl",
            width = 1, height = 1, stackable = false, max_stack = 1,
            weapon_class = "liferp_pocket", adapter = "swep", weapon_batch = false,
            usable = "none", use_health = 0, sell_price = 0, sellable = false, purchasable = false, enabled = true, sort = 60,
        },
        {
            id = "backpack", name = "Backpack", category = "Gear",
            description = "Equip it to carry a second 8x6 grid.",
            model = "models/props_c17/suitcase001a.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "",
            usable = "none", use_health = 0, sell_price = 750, sellable = true, purchasable = true, enabled = true, sort = 70,
            container_cols = 8, container_rows = 6,
        },
        {
            id = "dirty_money_bag", name = "Dirty Money Bag", category = "Gear",
            description = "Stolen cash from a bank heist. Wash it with a cleaner to receive the money.",
            model = "models/props_c17/BriefCase001a.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "",
            usable = "none", use_health = 0, sell_price = 0, sellable = false, purchasable = false, enabled = true, sort = 80,
        },
        {
            id = "donation_jar", name = "Donation Jar", category = "Gear",
            description = "Place it in the world so other players can donate cash to your wallet.",
            model = "models/props_lab/jar01a.mdl",
            width = 1, height = 1, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "",
            usable = "none", use_health = 0, sell_price = 0, sellable = false, purchasable = true, enabled = true, sort = 90,
            place_class = "liferp_donation_jar", max_owned = 1,
        },
        {
            id = "portable_radio", name = "Portable Radio", category = "Gear",
            description = "Place it in the world to hear the radio host.",
            model = "models/props_lab/citizenradio.mdl",
            width = 1, height = 1, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "",
            usable = "place", use_health = 0, use_sound = "ui/buttonclickrelease.wav", sell_price = 35, sellable = true, purchasable = true, enabled = true, sort = 100,
        },
    },
    offers = {
        { id = "offer_bread", item_id = "bread", price = 25, quantity = 1, enabled = true, sort = 10 },
        { id = "offer_water", item_id = "water", price = 15, quantity = 1, enabled = true, sort = 20 },
        { id = "offer_medkit", item_id = "medkit", price = 120, quantity = 1, enabled = true, sort = 30 },
        { id = "offer_pistol", item_id = "pistol", price = 850, quantity = 1, enabled = true, sort = 40 },
        { id = "offer_crowbar", item_id = "crowbar", price = 200, quantity = 1, enabled = true, sort = 50 },
        { id = "offer_backpack", item_id = "backpack", price = 1500, quantity = 1, enabled = true, sort = 60 },
        { id = "offer_donation_jar", item_id = "donation_jar", price = 50, quantity = 1, enabled = true, sort = 70 },
        { id = "offer_portable_radio", item_id = "portable_radio", price = 75, quantity = 1, enabled = true, sort = 80 },
    },
    categories = {
        {
            id = "citizens", name = "Citizens", color = { 205, 205, 205 }, enabled = true, sort = 10,
            jobs = {}, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = {}, member_jobs = { "citizen" }, entities = {},
        },
        {
            id = "police", name = "Police", color = { 70, 110, 220 }, enabled = true, sort = 20,
            jobs = {}, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = {}, member_jobs = { "police" }, entities = {},
        },
        {
            id = "criminals", name = "Criminals", color = { 90, 90, 90 }, enabled = true, sort = 30,
            jobs = {}, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = {}, member_jobs = { "criminal" }, entities = {},
        },
        {
            id = "others", name = "Others", color = { 160, 160, 160 }, enabled = true, sort = 40,
            jobs = {}, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = {}, member_jobs = { "paramedic", "trader", "radio_host" }, entities = {},
        },
        {
            id = "weapons", name = "Weapons", color = { 120, 120, 140 }, enabled = true, sort = 50,
            jobs = {}, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = { "pistol", "crowbar", "pocket" }, member_jobs = {}, entities = {},
        },
        {
            id = "items", name = "Items", color = { 180, 160, 80 }, enabled = true, sort = 60,
            jobs = {}, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = {}, member_jobs = {}, entities = { "bread", "water", "medkit", "backpack", "donation_jar", "portable_radio" },
        },
    },
    credits = {
        enabled = true,
        max_balance = 10000000,
        starting_balance = 0,
        time_interval = 60,
        time_amount = 2,
        daily_amount = 50,
        daily_streak_bonus = 10,
        daily_streak_max_days = 7,
        activity_cooldown = 20,
        activity_salary = 5,
        activity_heal = 5,
        activity_arrest = 10,
        activity_collect = 3,
        activity_sell = 5,
        activity_craft = 5,
        kill_amount = 10,
        kill_cooldown = 30,
        case_duplicate_refund_percent = 50,
        nametag_enabled = true,
        accessories_enabled = true,
        trails_enabled = true,
        skins_enabled = true,
    },
    credit_shop = { entries = {} },
    doors = { overrides = {} },
    positions = { maps = {} },
    weapons = { enabled = true },
}

local function merge(defaultValue, value)
    if type(value) ~= "table" then return U.Copy(value) end
    if type(defaultValue) ~= "table" or U.IsArray(defaultValue) or U.IsArray(value) then
        return U.Copy(value)
    end
    local result = U.Copy(defaultValue)
    for key, child in pairs(value) do
        result[key] = merge(defaultValue[key], child)
    end
    return result
end

local function isOldFullChannelSet(channels)
    if type(channels) ~= "table" or #channels ~= OLD_FULL_CHANNEL_COUNT then return false end
    local seen = {}
    for _, channel in ipairs(channels) do
        if not OLD_FULL_CHANNELS[channel] or seen[channel] then return false end
        seen[channel] = true
    end
    return seen.ic and seen.ooc and seen.me
end

-- Stored revisions copied the previous full channel list as-is, which would leave /ano disabled.
local function migrateEnabledChannels(payload)
    local chat = payload.chat
    if type(chat) ~= "table" or not isOldFullChannelSet(chat.enabled_channels) then return payload end
    chat.enabled_channels[#chat.enabled_channels + 1] = ANONYMOUS_CHANNEL
    return payload
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
function Schema.Defaults()
    return U.Copy(defaults)
end

local function itemIsWeapon(item)
    return type(item) == "table" and type(item.weapon_class) == "string" and item.weapon_class ~= ""
end

-- Older category drafts stored every catalog entry in items; split them into weapons and entities.
local function migrateCategoryMembers(payload)
    if type(payload.categories) ~= "table" then return payload end
    local byId = {}
    for _, item in ipairs(payload.items or {}) do
        if type(item) == "table" and type(item.id) == "string" then byId[item.id] = item end
    end
    for _, category in ipairs(payload.categories) do
        if type(category) == "table" then
            category.weapons = type(category.weapons) == "table" and category.weapons or {}
            category.entities = type(category.entities) == "table" and category.entities or {}
            if type(category.items) == "table" and #category.weapons == 0 then
                for _, memberId in ipairs(category.items) do
                    local item = byId[memberId]
                    if itemIsWeapon(item) then
                        category.weapons[#category.weapons + 1] = memberId
                    else
                        category.entities[#category.entities + 1] = memberId
                    end
                end
            end
            category.items = nil
        end
    end
    return payload
end

local function migrateItemShopFlags(payload)
    for _, item in ipairs(payload.items or {}) do
        if type(item) == "table" and item.purchasable == nil then
            item.purchasable = item.sellable ~= false
        end
    end
    return payload
end

-- Older catalogs omit use_sound; fill it from the default record with the same item id.
local function migrateItemUseSounds(payload)
    for _, item in ipairs(payload.items or {}) do
        if type(item) == "table" and item.use_sound == nil then
            for _, fallback in ipairs(defaults.items) do
                if fallback.id == item.id and fallback.use_sound ~= nil then
                    item.use_sound = fallback.use_sound
                    break
                end
            end
        end
    end
    return payload
end

-- Older catalogs omit weapon_batch; shop weapons become batches and loadout-only tools do not.
local function migrateWeaponBatchFlags(payload)
    for _, item in ipairs(payload.items or {}) do
        if type(item) == "table" and item.weapon_batch == nil then
            local isWeapon = type(item.weapon_class) == "string" and item.weapon_class ~= ""
            item.weapon_batch = isWeapon and (item.purchasable ~= false or item.sellable ~= false)
        end
    end
    return payload
end

-- Existing servers keep stored catalogs; add the default donation jar when it is absent.
local function migrateDonationJar(payload)
    payload.items = type(payload.items) == "table" and payload.items or {}
    payload.offers = type(payload.offers) == "table" and payload.offers or {}
    payload.categories = type(payload.categories) == "table" and payload.categories or {}
    local hasItem = false
    for _, item in ipairs(payload.items) do
        if type(item) == "table" and item.id == "donation_jar" then hasItem = true break end
    end
    if not hasItem then
        for _, item in ipairs(defaults.items) do
            if item.id == "donation_jar" then
                payload.items[#payload.items + 1] = U.Copy(item)
                break
            end
        end
    end
    local hasOffer = false
    for _, offer in ipairs(payload.offers) do
        if type(offer) == "table" and offer.id == "offer_donation_jar" then hasOffer = true break end
    end
    if not hasOffer then
        for _, offer in ipairs(defaults.offers) do
            if offer.id == "offer_donation_jar" then
                payload.offers[#payload.offers + 1] = U.Copy(offer)
                break
            end
        end
    end
    if not hasItem then
        for _, category in ipairs(payload.categories) do
            if type(category) == "table" and category.id == "items" then
                category.entities = type(category.entities) == "table" and category.entities or {}
                local listed = false
                for _, entityId in ipairs(category.entities) do
                    if entityId == "donation_jar" then listed = true break end
                end
                if not listed then category.entities[#category.entities + 1] = "donation_jar" end
            end
        end
    end
    return payload
end

-- Existing servers keep stored catalogs; add the radio host job and portable radio when absent.
local function migrateRadioHost(payload)
    payload.jobs = type(payload.jobs) == "table" and payload.jobs or {}
    payload.items = type(payload.items) == "table" and payload.items or {}
    payload.categories = type(payload.categories) == "table" and payload.categories or {}
    payload.radio = type(payload.radio) == "table" and payload.radio or U.Copy(defaults.radio)
    payload.offers = type(payload.offers) == "table" and payload.offers or {}
    local hasJob = false
    for _, job in ipairs(payload.jobs) do
        if type(job) == "table" and job.id == "radio_host" then hasJob = true break end
    end
    if not hasJob then
        for _, job in ipairs(defaults.jobs) do
            if job.id == "radio_host" then
                payload.jobs[#payload.jobs + 1] = U.Copy(job)
                break
            end
        end
    end
    local hasItem = false
    for _, item in ipairs(payload.items) do
        if type(item) == "table" and item.id == "portable_radio" then hasItem = true break end
    end
    if not hasItem then
        for _, item in ipairs(defaults.items) do
            if item.id == "portable_radio" then
                payload.items[#payload.items + 1] = U.Copy(item)
                break
            end
        end
    else
        for _, item in ipairs(payload.items) do
            if type(item) == "table" and item.id == "portable_radio" then
                item.purchasable = true
                item.sellable = true
                item.usable = "place"
                item.sell_price = item.sell_price and item.sell_price > 0 and item.sell_price or 35
            end
        end
    end
    local hasOffer = false
    for _, offer in ipairs(payload.offers) do
        if type(offer) == "table" and offer.id == "offer_portable_radio" then hasOffer = true break end
    end
    if not hasOffer then
        for _, offer in ipairs(defaults.offers) do
            if offer.id == "offer_portable_radio" then
                payload.offers[#payload.offers + 1] = U.Copy(offer)
                break
            end
        end
    end
    for _, category in ipairs(payload.categories) do
        if type(category) == "table" and category.id == "items" then
            category.entities = type(category.entities) == "table" and category.entities or {}
            local listed = false
            for _, entityId in ipairs(category.entities) do
                if entityId == "portable_radio" then listed = true break end
            end
            if not listed then category.entities[#category.entities + 1] = "portable_radio" end
        end
    end
    for _, category in ipairs(payload.categories) do
        if type(category) == "table" and category.id == "others" then
            category.member_jobs = type(category.member_jobs) == "table" and category.member_jobs or {}
            local listed = false
            for _, jobId in ipairs(category.member_jobs) do
                if jobId == "radio_host" then listed = true break end
            end
            if not listed then category.member_jobs[#category.member_jobs + 1] = "radio_host" end
        end
    end
    return payload
end

-- Older revisions allowed a disconnect grace longer than five minutes.
local function migrateProtectionGrace(payload)
    if type(payload.protection) ~= "table" then return payload end
    local grace = tonumber(payload.protection.disconnect_grace_seconds)
    if grace and grace > 300 then payload.protection.disconnect_grace_seconds = 300 end
    return payload
end

function Schema.Normalize(payload)
    if type(payload) ~= "table" then return Schema.Defaults() end
    return migrateProtectionGrace(migrateRadioHost(migrateDonationJar(migrateWeaponBatchFlags(migrateItemShopFlags(migrateItemUseSounds(migrateCategoryMembers(migrateEnabledChannels(merge(defaults, payload)))))))))
end

function Schema.GetEntry(key)
    applyEditorOptions()
    return Schema.byKey[key]
end


-- =========================================================================================================
-- Registration
-- =========================================================================================================
Defaults.Init(function(ctx)
    ctx.SetService(Schema)
end)
