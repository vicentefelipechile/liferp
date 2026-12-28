-- =========================================================================================================
-- LifeRP / shared/schema/defaults.lua
-- Default configuration payload and normalization.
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

-- Editor controls and presets live on each entry in entries.lua; this file owns only payload defaults.
-- =========================================================================================================
-- Helpers
-- =========================================================================================================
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
        default_weapons = { "gmod_tool", "weapon_physgun", "weapon_physcannon", "gmod_camera", "weapon_empty_hands", "fesi_moneygiver" },
    },
    features = {
        billboard_enabled = true,
        letter_enabled = true,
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
        unlock_on_start = true,
        can_force_unowned_doors = true,
        resale_percent = 60,
        rental_price = 100,
        rental_duration = 3600,
    },
    police = {
        enabled = true,
        arrest_duration = 300,
        arrest_range = 120,
        need_wanted_for_arrest = false,
        wanted_duration = 120,
        warrant_duration = 300,
        demote_ban_time = 120,
        stun_duration = 4,
        keypad_crack_time = 8,
        keypad_crack_chance = 75,
        stun_enabled = true,
        baton_enabled = true,
        keypad_cracker_enabled = true,
        demote_vote_open = true,
    },
    survival = {
        enabled = true,
        loss_interval = 30,
        starve_damage = 2,
        sleep_enabled = true,
    },
    cooking = {
        enabled = true,
        cook_time = 5,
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
        jobchat_enabled = true,
        agenda_enabled = true,
        questions_enabled = true,
        admintell_enabled = true,
        giveammo_enabled = true,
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
            models = {
                "models/player/Group01/female_01.mdl", "models/player/Group01/female_02.mdl",
                "models/player/Group01/female_03.mdl", "models/player/Group01/female_04.mdl",
                "models/player/Group01/female_05.mdl", "models/player/Group01/female_06.mdl",
                "models/player/Group01/male_01.mdl", "models/player/Group01/male_02.mdl",
                "models/player/Group01/male_03.mdl", "models/player/Group01/male_04.mdl",
                "models/player/Group01/male_05.mdl", "models/player/Group01/male_06.mdl",
                "models/player/Group01/male_07.mdl", "models/player/Group01/male_08.mdl",
                "models/player/Group01/male_09.mdl",
            },
        },
        {
            id = "police", name = "Police Officer", description = "Keeps the peace and can arrest.",
            salary = 65, max = 4, color = { 70, 110, 220 }, capabilities = { "police.arrest" }, sort = 20,
            model = "models/player/police.mdl", weapons = { "liferp_ram", "liferp_weaponchecker", "liferp_stunstick", "liferp_arreststick", "liferp_unarreststick" },
        },
        {
            id = "paramedic", name = "Paramedic", description = "Heals other characters.",
            salary = 55, max = 3, color = { 230, 80, 80 }, capabilities = { "players.heal" }, sort = 30,
            weapons = { "liferp_medkit" },
            model = "models/player/Group03m/male_01.mdl",
        },
        {
            id = "trader", name = "Trader", description = "Works the local economy.",
            salary = 50, max = 3, color = { 120, 200, 120 }, capabilities = {}, sort = 50,
            model = "models/player/Group01/male_02.mdl",
        },
        {
            id = "criminal", name = "Criminal", description = "Takes part in bank heists.",
            salary = 35, max = 6, color = { 90, 90, 90 }, capabilities = { "heists.rob" }, sort = 40,
            weapons = { "liferp_lockpick" },
            models = {
                "models/player/Group03/female_01.mdl", "models/player/Group03/female_02.mdl",
                "models/player/Group03/female_03.mdl", "models/player/Group03/female_04.mdl",
                "models/player/Group03/female_05.mdl", "models/player/Group03/female_06.mdl",
                "models/player/Group03/male_01.mdl", "models/player/Group03/male_02.mdl",
                "models/player/Group03/male_03.mdl", "models/player/Group03/male_04.mdl",
                "models/player/Group03/male_05.mdl", "models/player/Group03/male_06.mdl",
                "models/player/Group03/male_07.mdl", "models/player/Group03/male_08.mdl",
                "models/player/Group03/male_09.mdl",
            },
        },
        {
            id = "radio_host", name = "Radio Host", description = "Broadcasts to nearby radios and runs the city screens.",
            salary = 55, max = 1, color = { 220, 160, 60 }, capabilities = { "radio.host" }, tools = { "physgun" }, sort = 45,
            model = "models/player/Group01/male_05.mdl",
        },
        {
            id = "mayor", name = "Mayor", description = "Runs the city: laws, taxes, lockdowns and lotteries.",
            salary = 90, max = 1, color = { 230, 190, 60 }, capabilities = { "mayor.manage" }, sort = 15,
            model = "models/player/Group01/male_07.mdl",
        },
        {
            id = "police_chief", name = "Police Chief", description = "Leads the police force.",
            salary = 85, max = 1, color = { 50, 80, 200 }, capabilities = { "police.arrest", "police.chief" }, sort = 18,
            model = "models/player/police.mdl", weapons = { "liferp_ram", "liferp_weaponchecker", "liferp_stunstick", "liferp_arreststick", "liferp_unarreststick" },
        },
        {
            id = "hitman", name = "Hitman", description = "Takes paid contracts on targets.",
            salary = 30, max = 2, color = { 60, 60, 70 }, capabilities = { "hitman.contracts" }, sort = 42,
            model = "models/player/Group03/male_07.mdl", weapons = { "liferp_lockpick" },
        },
        {
            id = "gun_dealer", name = "Gun Dealer", description = "Sells weapons and runs weapon shipments.",
            salary = 55, max = 2, color = { 180, 140, 40 }, capabilities = {}, sort = 35,
            model = "models/player/Group01/male_09.mdl", weapons = { "liferp_lockpick" },
        },
    },
    items = {
        {
            id = "bread", name = "Bread", category = "Food", description = "A simple meal.",
            model = "models/props_junk/garbage_takeoutcarton001a.mdl",
            width = 1, height = 1, stackable = true, max_stack = 5,
            weapon_class = "", adapter = "", usable = "heal", use_health = 10, use_hunger = 25, use_sound = "ambient/creatures/pigeon_peck1.wav",
            sell_price = 8, sellable = true, purchasable = true, enabled = true, sort = 10,
        },
        {
            id = "water", name = "Water Bottle", category = "Food", description = "Cold water.",
            model = "models/props_junk/garbage_plasticbottle001a.mdl",
            width = 1, height = 1, stackable = true, max_stack = 5,
            weapon_class = "", adapter = "", usable = "heal", use_health = 5, use_hunger = 10, use_sound = "ambient/water/water_splash2.wav",
            sell_price = 5, sellable = true, purchasable = true, enabled = true, sort = 20,
        },
        {
            id = "raw_meat", name = "Raw Meat", category = "Food", description = "Cook it in a microwave before eating.",
            model = "models/props_junk/garbage_takeoutcarton001a.mdl",
            width = 1, height = 1, stackable = true, max_stack = 5,
            weapon_class = "", adapter = "",
            usable = "none", use_health = 0, use_hunger = 0,
            sell_price = 10, sellable = true, purchasable = true, enabled = true, sort = 25,
        },
        {
            id = "cooked_meat", name = "Cooked Meat", category = "Food", description = "Fresh out of the microwave.",
            model = "models/props_junk/garbage_takeoutcarton001a.mdl",
            width = 1, height = 1, stackable = true, max_stack = 5,
            weapon_class = "", adapter = "", usable = "heal", use_health = 15, use_hunger = 45, use_sound = "ambient/creatures/pigeon_peck1.wav",
            sell_price = 20, sellable = true, purchasable = false, enabled = true, sort = 26,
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
            id = "microwave", name = "Microwave", category = "Gear",
            description = "Place it and use it on raw meat to cook a meal.",
            model = "models/props_c17/microwave01a.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "",
            usable = "place", use_health = 0, sell_price = 100, sellable = true, purchasable = true, enabled = true, sort = 95,
            place_class = "liferp_microwave", max_owned = 2,
        },
        {
            id = "letter", name = "Letter", category = "Gear",
            description = "Write a note and drop the letter in the world for anyone to read.",
            model = "models/props_lab/manual01.mdl",
            width = 1, height = 1, stackable = true, max_stack = 5,
            weapon_class = "", adapter = "",
            usable = "letter", use_health = 0, sell_price = 2, sellable = true, purchasable = true, enabled = true, sort = 96,
        },
        {
            id = "billboard", name = "Billboard", category = "Gear",
            description = "Place a signboard and set its message from the owner side.",
            model = "models/props_lab/monitor01a.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "",
            usable = "place", use_health = 0, sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 97,
            place_class = "liferp_billboard", max_owned = 2,
        },
        {
            id = "portable_radio", name = "Portable Radio", category = "Gear",
            description = "Place it in the world to hear the radio host.",
            model = "models/props_lab/citizenradio.mdl",
            width = 1, height = 1, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "",
            usable = "place", use_health = 0, use_sound = "ui/buttonclickrelease.wav", sell_price = 35, sellable = true, purchasable = true, enabled = true, sort = 100,
        },
        {
            id = "money_printer", name = "Money Printer", category = "Devices",
            description = "Prints cash over time. Can overheat; destroying it pays a reward.",
            model = "models/props_c17/computer01_prod1.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "ui/buttonclickrelease.wav",
            sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 110,
        },
        {
            id = "drug_lab", name = "Drug Lab", category = "Devices",
            description = "Cooks drug packs over time for resale.",
            model = "models/props_lab/biotank003.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "ui/buttonclickrelease.wav",
            sell_price = 200, sellable = true, purchasable = true, enabled = true, sort = 120,
        },
        {
            id = "gun_lab", name = "Gun Lab", category = "Devices",
            description = "Assembles a pistol for the user, paid to the lab owner.",
            model = "models/props_c17/metalbox001a.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "ui/buttonclickrelease.wav",
            sell_price = 250, sellable = true, purchasable = true, enabled = true, sort = 130,
        },
        {
            id = "kevlar_light", name = "Light Kevlar", category = "Gear",
            description = "Light body armor (50 armor).",
            model = "models/props_c17/suitcase001a.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "", usable = "armor", use_health = 0, use_armor = 50, use_sound = "ui/buttonclickrelease.wav",
            sell_price = 150, sellable = true, purchasable = true, enabled = true, sort = 150,
        },
        {
            id = "kevlar_medium", name = "Medium Kevlar", category = "Gear",
            description = "Medium body armor (100 armor).",
            model = "models/props_c17/suitcase001a.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "", usable = "armor", use_health = 0, use_armor = 100, use_sound = "ui/buttonclickrelease.wav",
            sell_price = 300, sellable = true, purchasable = true, enabled = true, sort = 160,
        },
        {
            id = "kevlar_heavy", name = "Heavy Kevlar", category = "Gear",
            description = "Heavy body armor (150 armor).",
            model = "models/props_c17/suitcase001a.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "", usable = "armor", use_health = 0, use_armor = 150, use_sound = "ui/buttonclickrelease.wav",
            sell_price = 450, sellable = true, purchasable = true, enabled = true, sort = 170,
        },
        {
            id = "drugs", name = "Drug Pack", category = "Contraband",
            description = "Contraband produced by a drug lab. Sell it for profit.",
            model = "models/props_junk/garbage_glassbottle003a.mdl",
            width = 1, height = 1, stackable = true, max_stack = 20,
            weapon_class = "", adapter = "", usable = "", use_health = 0, use_sound = "",
            sell_price = 120, sellable = true, purchasable = false, enabled = true, sort = 140,
        },
        {
            id = "universal_ammo", name = "Universal Ammo Pile", category = "Gear",
            description = "Place it and use it to receive 2 magazines of your current weapon's ammo.",
            model = "models/items/ar2ammo.mdl",
            width = 1, height = 1, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "items/ammopickup.wav",
            sell_price = 20, sellable = true, purchasable = true, enabled = true, sort = 180,
        },
        {
            id = "universal_ammo_crate", name = "Universal Ammo Crate", category = "Gear",
            description = "Place it and use it to receive 4 magazines of your current weapon's ammo.",
            model = "models/items/item_item_crate.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "items/ammopickup.wav",
            sell_price = 35, sellable = true, purchasable = true, enabled = true, sort = 190,
        },
        {
            id = "ammo_pack", name = "Ammo Pack", category = "Gear",
            description = "Reusable ammo bag: use it to draw 1 magazine of your current weapon (5 uses).",
            model = "models/codbo6/other/ammobag.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "", usable = "place", use_health = 0, use_sound = "items/ammopickup.wav",
            sell_price = 75, sellable = true, purchasable = true, enabled = true, sort = 200,
        },
        {
            id = "locker_lockpick", name = "Locker Lockpick", category = "Weapons",
            description = "Slowly breaks into a police weapon locker.",
            model = "models/weapons/w_crowbar.mdl",
            width = 2, height = 1, stackable = false, max_stack = 1,
            weapon_class = "liferp_locker_lockpick", adapter = "swep", weapon_batch = false,
            usable = "none", use_health = 0, sell_price = 100, sellable = true, purchasable = true, enabled = true, sort = 210,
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
        { id = "offer_money_printer", item_id = "money_printer", price = 500, quantity = 1, enabled = true, sort = 90 },
        { id = "offer_drug_lab", item_id = "drug_lab", price = 750, quantity = 1, enabled = true, sort = 100 },
        { id = "offer_gun_lab", item_id = "gun_lab", price = 1000, quantity = 1, enabled = true, sort = 110 },
        { id = "offer_kevlar_light", item_id = "kevlar_light", price = 300, quantity = 1, enabled = true, sort = 120 },
        { id = "offer_kevlar_medium", item_id = "kevlar_medium", price = 600, quantity = 1, enabled = true, sort = 130 },
        { id = "offer_kevlar_heavy", item_id = "kevlar_heavy", price = 900, quantity = 1, enabled = true, sort = 140 },
        { id = "offer_universal_ammo", item_id = "universal_ammo", price = 40, quantity = 1, enabled = true, sort = 150 },
        { id = "offer_universal_ammo_crate", item_id = "universal_ammo_crate", price = 75, quantity = 1, enabled = true, sort = 160 },
        { id = "offer_ammo_pack", item_id = "ammo_pack", price = 150, quantity = 1, enabled = true, sort = 170 },
        { id = "offer_locker_lockpick", item_id = "locker_lockpick", price = 300, quantity = 1, enabled = true, sort = 180 },
        { id = "offer_raw_meat", item_id = "raw_meat", price = 30, quantity = 1, enabled = true, sort = 190 },
        { id = "offer_microwave", item_id = "microwave", price = 250, quantity = 1, enabled = true, sort = 200 },
        { id = "offer_letter", item_id = "letter", price = 10, quantity = 1, enabled = true, sort = 210 },
        { id = "offer_billboard", item_id = "billboard", price = 400, quantity = 1, enabled = true, sort = 220 },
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
            weapons = {}, member_jobs = { "police", "police_chief", "mayor" }, entities = {},
        },
        {
            id = "criminals", name = "Criminals", color = { 90, 90, 90 }, enabled = true, sort = 30,
            jobs = {}, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = {}, member_jobs = { "criminal", "hitman", "gun_dealer" }, entities = {},
        },
        {
            id = "others", name = "Others", color = { 160, 160, 160 }, enabled = true, sort = 40,
            jobs = {}, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = {}, member_jobs = { "paramedic", "trader", "radio_host" }, entities = {},
        },
        {
            id = "weapons", name = "Weapons", color = { 120, 120, 140 }, enabled = true, sort = 50,
            jobs = { "gun_dealer", "police", "police_chief", "mayor", "criminal", "hitman" }, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = { "pistol", "locker_lockpick" }, member_jobs = {}, entities = {},
        },
        {
            id = "items", name = "Items", color = { 180, 160, 80 }, enabled = true, sort = 60,
            jobs = {}, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = {}, member_jobs = {}, entities = { "bread", "water", "raw_meat", "medkit", "backpack", "donation_jar", "microwave", "letter", "billboard", "portable_radio", "universal_ammo", "universal_ammo_crate", "ammo_pack" },
        },
        {
            id = "armor", name = "Armor", color = { 150, 130, 90 }, enabled = true, sort = 70,
            jobs = { "police", "police_chief", "mayor", "criminal", "hitman", "gun_dealer" }, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = {}, member_jobs = {}, entities = { "kevlar_light", "kevlar_medium", "kevlar_heavy" },
        },
        {
            id = "devices", name = "Devices", color = { 110, 140, 110 }, enabled = true, sort = 80,
            jobs = { "criminal", "hitman", "gun_dealer", "trader" }, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = {}, member_jobs = {}, entities = { "money_printer", "drug_lab", "gun_lab" },
        },
        {
            id = "tools", name = "Tools", color = { 140, 140, 140 }, enabled = true, sort = 90,
            jobs = {}, ranks = {}, min_playtime_minutes = 0, price_percent = 100,
            weapons = { "crowbar" }, member_jobs = {}, entities = {},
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
    locker = {
        enabled = true,
        breach_duration = 120,
        robbery_lock_duration = 600,
    },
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

-- Existing servers keep stored catalogs; add the default playermodel variants when a job has none.
local function migrateJobModels(payload)
    payload.jobs = type(payload.jobs) == "table" and payload.jobs or {}
    for _, job in ipairs(payload.jobs) do
        if type(job) == "table" then
            for _, defaultJob in ipairs(defaults.jobs) do
                if defaultJob.id == job.id then
                    if job.models == nil and defaultJob.models ~= nil then
                        job.models = U.Copy(defaultJob.models)
                    end
                    if job.model == nil and defaultJob.model ~= nil then
                        job.model = defaultJob.model
                    end
                    break
                end
            end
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
-- Existing servers keep stored catalogs; add mayor/hitman/gundealer/chief jobs and criminal-economy items when absent.
local function migrateMayorPack(payload)
    payload.jobs = type(payload.jobs) == "table" and payload.jobs or {}
    payload.items = type(payload.items) == "table" and payload.items or {}
    payload.offers = type(payload.offers) == "table" and payload.offers or {}
    payload.categories = type(payload.categories) == "table" and payload.categories or {}
    local wantedJobs = { mayor = true, police_chief = true, hitman = true, gun_dealer = true }
    for jobId in pairs(wantedJobs) do
        local has = false
        for _, job in ipairs(payload.jobs) do
            if type(job) == "table" and job.id == jobId then has = true break end
        end
        if not has then
            for _, job in ipairs(defaults.jobs) do
                if job.id == jobId then
                    payload.jobs[#payload.jobs + 1] = U.Copy(job)
                    break
                end
            end
        end
    end
    local jobWeapons = {
        police = { "liferp_ram", "liferp_weaponchecker", "liferp_stunstick", "liferp_arreststick", "liferp_unarreststick" },
        police_chief = { "liferp_ram", "liferp_weaponchecker", "liferp_stunstick", "liferp_arreststick", "liferp_unarreststick" },
        paramedic = { "liferp_medkit" },
        criminal = { "liferp_lockpick" },
    }
    for _, job in ipairs(payload.jobs) do
        if type(job) == "table" then job.weapons = type(job.weapons) == "table" and job.weapons or {} end
        local weapons = type(job) == "table" and jobWeapons[job.id] or nil
        if weapons then
            for _, weaponId in ipairs(weapons) do
                local listed = false
                for _, existing in ipairs(job.weapons) do
                    if existing == weaponId then listed = true break end
                end
                if not listed then job.weapons[#job.weapons + 1] = weaponId end
            end
        end
    end
    local wantedItems = { money_printer = true, drug_lab = true, gun_lab = true, drugs = true, kevlar_light = true, kevlar_medium = true, kevlar_heavy = true }
    for itemId in pairs(wantedItems) do
        local has = false
        for _, item in ipairs(payload.items) do
            if type(item) == "table" and item.id == itemId then has = true break end
        end
        if not has then
            for _, item in ipairs(defaults.items) do
                if item.id == itemId then
                    payload.items[#payload.items + 1] = U.Copy(item)
                    break
                end
            end
        end
    end
    local wantedOffers = { offer_money_printer = true, offer_drug_lab = true, offer_gun_lab = true, offer_kevlar_light = true, offer_kevlar_medium = true, offer_kevlar_heavy = true }
    for offerId in pairs(wantedOffers) do
        local has = false
        for _, offer in ipairs(payload.offers) do
            if type(offer) == "table" and offer.id == offerId then has = true break end
        end
        if not has then
            for _, offer in ipairs(defaults.offers) do
                if offer.id == offerId then
                    payload.offers[#payload.offers + 1] = U.Copy(offer)
                    break
                end
            end
        end
    end
    for _, category in ipairs(payload.categories) do
        if type(category) == "table" then
            if category.id == "police" then
                category.member_jobs = type(category.member_jobs) == "table" and category.member_jobs or {}
                for _, jobId in ipairs({ "police_chief", "mayor" }) do
                    local listed = false
                    for _, existing in ipairs(category.member_jobs) do
                        if existing == jobId then listed = true break end
                    end
                    if not listed then category.member_jobs[#category.member_jobs + 1] = jobId end
                end
            elseif category.id == "criminals" then
                category.member_jobs = type(category.member_jobs) == "table" and category.member_jobs or {}
                for _, jobId in ipairs({ "hitman", "gun_dealer" }) do
                    local listed = false
                    for _, existing in ipairs(category.member_jobs) do
                        if existing == jobId then listed = true break end
                    end
                    if not listed then category.member_jobs[#category.member_jobs + 1] = jobId end
                end
            elseif category.id == "items" then
                category.entities = type(category.entities) == "table" and category.entities or {}
                for _, itemId in ipairs({ "money_printer", "drug_lab", "gun_lab", "drugs", "kevlar_light", "kevlar_medium", "kevlar_heavy" }) do
                    local listed = false
                    for _, existing in ipairs(category.entities) do
                        if existing == itemId then listed = true break end
                    end
                    if not listed then category.entities[#category.entities + 1] = itemId end
                end
            end
        end
    end
    return payload
end
-- Existing servers keep stored catalogs; add universal ammo resupply and the locker lockpick when absent.
local function migrateUniversalAmmo(payload)
    payload.items = type(payload.items) == "table" and payload.items or {}
    payload.offers = type(payload.offers) == "table" and payload.offers or {}
    payload.categories = type(payload.categories) == "table" and payload.categories or {}
    local wantedItems = { universal_ammo = true, universal_ammo_crate = true, ammo_pack = true, locker_lockpick = true }
    for itemId in pairs(wantedItems) do
        local has = false
        for _, item in ipairs(payload.items) do
            if type(item) == "table" and item.id == itemId then has = true break end
        end
        if not has then
            for _, item in ipairs(defaults.items) do
                if item.id == itemId then
                    payload.items[#payload.items + 1] = U.Copy(item)
                    break
                end
            end
        end
    end
    local wantedOffers = { offer_universal_ammo = true, offer_universal_ammo_crate = true, offer_ammo_pack = true, offer_locker_lockpick = true }
    for offerId in pairs(wantedOffers) do
        local has = false
        for _, offer in ipairs(payload.offers) do
            if type(offer) == "table" and offer.id == offerId then has = true break end
        end
        if not has then
            for _, offer in ipairs(defaults.offers) do
                if offer.id == offerId then
                    payload.offers[#payload.offers + 1] = U.Copy(offer)
                    break
                end
            end
        end
    end
    for _, category in ipairs(payload.categories) do
        if type(category) == "table" then
            if category.id == "items" then
                category.entities = type(category.entities) == "table" and category.entities or {}
                for _, itemId in ipairs({ "universal_ammo", "universal_ammo_crate", "ammo_pack" }) do
                    local listed = false
                    for _, existing in ipairs(category.entities) do
                        if existing == itemId then listed = true break end
                    end
                    if not listed then category.entities[#category.entities + 1] = itemId end
                end
            elseif category.id == "weapons" then
                category.weapons = type(category.weapons) == "table" and category.weapons or {}
                local listed = false
                for _, existing in ipairs(category.weapons) do
                    if existing == "locker_lockpick" then listed = true break end
                end
                if not listed then category.weapons[#category.weapons + 1] = "locker_lockpick" end
            end
        end
    end
    return payload
end
-- Existing servers keep stored catalogs; add survival/cooking items when absent.
local function migrateSurvivalPack(payload)
    payload.items = type(payload.items) == "table" and payload.items or {}
    payload.offers = type(payload.offers) == "table" and payload.offers or {}
    payload.categories = type(payload.categories) == "table" and payload.categories or {}
    local wantedItems = { raw_meat = true, cooked_meat = true, microwave = true, letter = true, billboard = true }
    for itemId in pairs(wantedItems) do
        local has = false
        for _, item in ipairs(payload.items) do
            if type(item) == "table" and item.id == itemId then has = true break end
        end
        if not has then
            for _, item in ipairs(defaults.items) do
                if item.id == itemId then
                    payload.items[#payload.items + 1] = U.Copy(item)
                    break
                end
            end
        end
    end
    local wantedOffers = { offer_raw_meat = true, offer_microwave = true, offer_letter = true, offer_billboard = true }
    for offerId in pairs(wantedOffers) do
        local has = false
        for _, offer in ipairs(payload.offers) do
            if type(offer) == "table" and offer.id == offerId then has = true break end
        end
        if not has then
            for _, offer in ipairs(defaults.offers) do
                if offer.id == offerId then
                    payload.offers[#payload.offers + 1] = U.Copy(offer)
                    break
                end
            end
        end
    end
    for _, category in ipairs(payload.categories) do
        if type(category) == "table" and category.id == "items" then
            category.entities = type(category.entities) == "table" and category.entities or {}
            for _, itemId in ipairs({ "raw_meat", "cooked_meat", "microwave", "letter", "billboard" }) do
                local listed = false
                for _, existing in ipairs(category.entities) do
                    if existing == itemId then listed = true break end
                end
                if not listed then category.entities[#category.entities + 1] = itemId end
            end
        end
    end
    return payload
end
-- Existing servers listed every offer in one unrestricted shop category. Move restricted
-- merchandise into job-restricted categories once; afterwards the admin catalog owns it.
local function migrateShopRestrictions(payload)
    payload.categories = type(payload.categories) == "table" and payload.categories or {}
    local present = {}
    for _, category in ipairs(payload.categories) do
        if type(category) == "table" and type(category.id) == "string" then present[category.id] = category end
    end
    if present.armor and present.devices and present.tools then return payload end
    local function removeIds(list, removed)
        local kept = {}
        for _, memberId in ipairs(list or {}) do
            if not removed[memberId] then kept[#kept + 1] = memberId end
        end
        return kept
    end
    local function defaultCategory(categoryId)
        for _, category in ipairs(defaults.categories) do
            if category.id == categoryId then return U.Copy(category) end
        end
        return nil
    end
    local items = present.items
    if items then
        items.entities = removeIds(items.entities, {
            money_printer = true, drug_lab = true, gun_lab = true, drugs = true,
            cooked_meat = true, kevlar_light = true, kevlar_medium = true, kevlar_heavy = true,
        })
    end
    local weapons = present.weapons
    if weapons then
        weapons.weapons = removeIds(weapons.weapons, { pocket = true, crowbar = true })
        if type(weapons.jobs) ~= "table" or #weapons.jobs == 0 then
            weapons.jobs = U.Copy(defaultCategory("weapons").jobs)
        end
    end
    for _, categoryId in ipairs({ "armor", "devices", "tools" }) do
        if not present[categoryId] then
            payload.categories[#payload.categories + 1] = defaultCategory(categoryId)
        end
    end
    return payload
end
-- Legacy catalogs stored an empty usable action, which is not an ItemUse value.
local function migrateEmptyItemUse(payload)
    payload.items = type(payload.items) == "table" and payload.items or {}
    for _, item in ipairs(payload.items) do
        if type(item) == "table" and item.usable == "" then item.usable = "none" end
    end
    return payload
end
    return migrateEmptyItemUse(migrateShopRestrictions(migrateSurvivalPack(migrateUniversalAmmo(migrateMayorPack(migrateProtectionGrace(migrateJobModels(migrateRadioHost(migrateDonationJar(migrateWeaponBatchFlags(migrateItemShopFlags(migrateItemUseSounds(migrateCategoryMembers(migrateEnabledChannels(merge(defaults, payload)))))))))))))))
end

function Schema.GetEntry(key)
    return Schema.byKey[key]
end


-- =========================================================================================================
-- Registration
-- =========================================================================================================
Defaults.Init(function(ctx)
    ctx.SetService(Schema)
end)
