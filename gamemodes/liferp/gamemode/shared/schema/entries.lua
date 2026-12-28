-- =========================================================================================================
-- LifeRP / shared/schema/entries.lua
-- Configuration entries: keys, categories, types, limits and public visibility.
-- =========================================================================================================

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local Entries = LifeRP.Core.Extend("schema").To("entries")
local U = LifeRP.Internal.Util

local Schema = LifeRP.ConfigSchema or { version = 1, entries = {}, byKey = {} }
Schema.version = Schema.version or 1
Schema.entries = Schema.entries or {}
Schema.byKey = Schema.byKey or {}
LifeRP.ConfigSchema = Schema

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function entry(key, category, label, kind, options)
    local value = options or {}
    value.key = key
    value.category = category
    value.label = label
    value.type = kind
    value.description = value.description or ""
    value.public = value.public == true
    value.apply = value.apply or "immediate"
    value.default = value.default
    Schema.entries[#Schema.entries + 1] = value
    Schema.byKey[key] = value
    return value
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
entry("general.server_name", "General", "Server name", "string", {
    default = "LifeRP - Mapping Latam", min = 1, max = 64, public = true,
    description = "Name shown in the HUD and help menu.",
})
entry("general.motd", "General", "Rules / MOTD", "text", {
    default = "Welcome to LifeRP.\nRespect other players. Roleplay before violence.\nRules are managed by Mapping Latam staff.",
    min = 0, max = 2000, public = true,
    description = "Text shown in the help menu.",
})
entry("general.default_job", "General", "Default job", "string", {
    default = "citizen", min = 1, max = 48, public = true, editor = { source = "jobs" },
    description = "Job assigned when a character is created. Must exist in the jobs list.",
})
entry("general.character_slots", "General", "Character slots", "int", {
    default = 3, min = 1, max = 8, public = true,
    editor = { presets = { { "1", 1 }, { "3", 3 }, { "5", 5 } } },
    description = "Maximum characters per Steam account.",
})
entry("general.starting_money", "General", "Starting money", "int", {
    default = 500, min = 0, max = 100000000,
    editor = { presets = { { "0", 0 }, { "500", 500 }, { "2,000", 2000 } } },
    description = "Opening balance for every new character.",
})
entry("general.death_drop", "General", "Drop inventory on death", "bool", {
    default = true,
    description = "When enabled, carried and equipped items are dropped in the world on death.",
})
entry("general.arrest_confiscate", "General", "Confiscate on arrest", "bool", {
    default = true,
    description = "When enabled, police arrest moves items to the character's confiscated container.",
})
entry("general.character_switch_cooldown", "General", "Character switch cooldown", "int", {
    default = 30, min = 0, max = 3600, unit = "s",
    apply = "next switch",
    editor = { presets = { { "0 s", 0 }, { "30 s", 30 }, { "2 min", 120 } } },
    description = "Seconds between character switches for one account.",
})

entry("players.death_respawn_delay", "Players", "Respawn delay", "int", {
    default = 5, min = 1, max = 60, public = true, unit = "s",
    editor = { presets = { { "2 s", 2 }, { "5 s", 5 }, { "15 s", 15 } } },
    description = "Seconds before a normal respawn.",
})
entry("players.idle_seconds", "Players", "Idle threshold", "int", {
    default = 900, min = 60, max = 86400, unit = "s",
    editor = { presets = { { "5 min", 300 }, { "15 min", 900 }, { "30 min", 1800 } } },
    description = "Seconds without activity before salary is withheld.",
})
entry("players.default_weapons", "Players", "Default weapons", "stringlist", {
    default = { "gmod_tool", "weapon_physgun", "weapon_physcannon", "gmod_camera", "weapon_empty_hands", "fesi_moneygiver" },
    minItems = 0, maxItems = 32, itemMin = 1, itemMax = 64,
    editor = { presets = {
        { "Default set", { "gmod_tool", "weapon_physgun", "weapon_physcannon", "gmod_camera", "weapon_empty_hands", "fesi_moneygiver" } },
        { "Tools only", { "gmod_tool", "weapon_physgun", "weapon_physcannon", "gmod_camera" } },
        { "None", {} },
    } },
    description = "Weapon classes every character receives on spawn, independent of job (toolgun, physgun, gravity gun, camera). Classes that do not exist on the server are skipped.",
})
entry("features.billboard_enabled", "Features", "Billboards enabled", "bool", {
    default = true, public = true,
    description = "Billboards can be placed and their message edited by their owner.",
})
entry("features.letter_enabled", "Features", "Letters enabled", "bool", {
    default = true, public = true,
    description = "Letter items can be written on and dropped in the world to be read.",
})

entry("inventory.bag_cols", "Inventory", "Bag columns", "int", {
    default = 6, min = 2, max = 12, public = true, apply = "immediate (overflow to recovery)",
    editor = { presets = { { "4", 4 }, { "6", 6 }, { "10", 10 } } },
    description = "Grid width of a character bag.",
})
entry("inventory.bag_rows", "Inventory", "Bag rows", "int", {
    default = 4, min = 2, max = 10, public = true, apply = "immediate (overflow to recovery)",
    editor = { presets = { { "2", 2 }, { "4", 4 }, { "8", 8 } } },
    description = "Grid height of a character bag.",
})
entry("inventory.pocket_cols", "Inventory", "Pocket columns", "int", {
    default = 4, min = 1, max = 12, public = true, apply = "immediate (overflow to recovery)",
    description = "Grid width of the character pocket (weapon_pocket storage).",
})
entry("inventory.pocket_rows", "Inventory", "Pocket rows", "int", {
    default = 2, min = 1, max = 12, public = true, apply = "immediate (overflow to recovery)",
    description = "Grid height of the character pocket.",
})
entry("inventory.pocketable_entities", "Inventory", "Pocketable entity classes", "stringlist", {
    default = {}, minItems = 0, maxItems = 64, itemMin = 1, itemMax = 64, public = true,
    description = "External entity classes the pocket may convert into the item definition with the same id (for example kevlar_vest_vip). Empty means only LifeRP world items can be pocketed; everything else is left untouched.",
})
entry("inventory.confiscated_cols", "Inventory", "Confiscated columns", "int", {
    default = 8, min = 2, max = 16, public = true,
    editor = { presets = { { "4", 4 }, { "8", 8 }, { "12", 12 } } },
    description = "Grid width of the police confiscation container.",
})
entry("inventory.confiscated_rows", "Inventory", "Confiscated rows", "int", {
    default = 8, min = 2, max = 16, public = true,
    editor = { presets = { { "4", 4 }, { "8", 8 }, { "12", 12 } } },
    description = "Grid height of the police confiscation container.",
})
entry("inventory.pickup_range", "Inventory", "Pickup range", "int", {
    default = 120, min = 32, max = 300, public = true,
    editor = { control = "slider", presets = { { "64", 64 }, { "120", 120 }, { "200", 200 } } },
    description = "Maximum distance for picking up a world item.",
})
entry("inventory.drop_range", "Inventory", "Drop range", "int", {
    default = 150, min = 32, max = 400, public = true,
    editor = { control = "slider", presets = { { "64", 64 }, { "150", 150 }, { "250", 250 } } },
    description = "Maximum distance for dropping an item into the world.",
})
entry("inventory.max_world_items", "Inventory", "World item limit", "int", {
    default = 256, min = 16, max = 1024,
    editor = { presets = { { "128", 128 }, { "256", 256 }, { "512", 512 } } },
    description = "Maximum live LifeRP world-item entities. Full capacity rejects new drops without removing inventory.",
})

entry("economy.max_balance", "Economy", "Maximum balance", "int", {
    default = 10000000, min = 1000, max = 1000000000,
    editor = { presets = { { "1,000,000", 1000000 }, { "10,000,000", 10000000 }, { "100,000,000", 100000000 } } },
    description = "Upper balance limit. Operations that exceed it are rejected.",
})
entry("economy.sell_percent", "Economy", "Sell percentage", "int", {
    default = 50, min = 0, max = 100, public = true, unit = "%",
    editor = { control = "slider", presets = { { "25%", 25 }, { "50%", 50 }, { "100%", 100 } } },
    description = "Percentage of an item's sell price paid to the character.",
})
entry("economy.salary_enabled", "Economy", "Salaries enabled", "bool", {
    default = true, public = true,
    description = "Pay configured job salaries on a fixed cycle.",
})
entry("economy.salary_interval", "Economy", "Salary interval", "int", {
    default = 600, min = 60, max = 86400, public = true, unit = "s",
    editor = { presets = { { "5 min", 300 }, { "10 min", 600 }, { "20 min", 1200 } } },
    description = "Seconds between salary cycles.",
})
entry("economy.salary_while_arrested", "Economy", "Salary while arrested", "bool", {
    default = false, public = true,
    description = "Whether jailed characters receive salary.",
})
entry("economy.salary_ignore_afk", "Economy", "Ignore AFK for salary", "bool", {
    default = true, public = true,
    description = "Legacy setting. AFK status is displayed only and never affects salary or job slots.",
})
entry("economy.currency", "Economy", "Currency symbol", "string", {
    default = "$", min = 1, max = 8, public = true,
    editor = { presets = { { "$", "$" }, { "EUR", "EUR" }, { "CLP", "CLP" } } },
    description = "Symbol shown by the HUD and shop.",
})
entry("economy.death_penalty_percent", "Economy", "Death penalty percent", "int", {
    default = 10, min = 0, max = 100, public = true, unit = "%",
    description = "Percentage of carried cash charged once on death. Zero disables the penalty.",
})
entry("economy.death_penalty_rounding", "Economy", "Death penalty rounding", "enum", {
    default = "floor", public = true,
    values = { { "floor", "Floor (round down)" }, { "nearest", "Nearest" }, { "ceil", "Ceil (round up)" } },
    description = "Rounding used on the cash percentage.",
})
entry("economy.death_penalty_min", "Economy", "Death penalty minimum", "int", {
    default = 0, min = 0, max = 1000000000, public = true,
    description = "Minimum cash penalty applied when the percentage is greater than zero.",
})
entry("economy.death_penalty_max", "Economy", "Death penalty maximum", "int", {
    default = 0, min = 0, max = 1000000000, public = true,
    description = "Maximum cash penalty. Zero means uncapped.",
})
entry("economy.bank_range", "Economy", "Bank terminal range", "int", {
    default = 150, min = 32, max = 500, public = true,
    description = "Maximum distance from a bank terminal to deposit, withdraw or open its panel.",
})
entry("economy.direct_pay_range", "Economy", "Direct payment range", "int", {
    default = 160, min = 32, max = 500, public = true,
    description = "Maximum distance between two characters for a direct cash or bank payment.",
})
entry("economy.trade_range", "Economy", "Secure trade range", "int", {
    default = 180, min = 32, max = 500, public = true,
    description = "Maximum distance between two characters during a secure item/cash trade.",
})
entry("economy.contract_range", "Economy", "Contract delivery range", "int", {
    default = 200, min = 32, max = 500, public = true,
    description = "Maximum distance between executor and creator when delivering contract goods.",
})
entry("economy.craft_range", "Economy", "Crafting station range", "int", {
    default = 180, min = 32, max = 500, public = true,
    description = "Maximum distance from a crafting station to start or continue a recipe.",
})
entry("economy.service_range", "Economy", "Service terminal range", "int", {
    default = 180, min = 32, max = 500, public = true,
    description = "Maximum distance from a service terminal to open its panel.",
})
entry("economy.clandestine_range", "Economy", "Clandestine point range", "int", {
    default = 180, min = 32, max = 500, public = true,
    description = "Maximum distance from a clandestine sale point to sell restricted merchandise.",
})

entry("properties.enabled", "Properties", "Properties enabled", "bool", {
    default = true, public = true,
    description = "Allow door purchases and access control.",
})
entry("properties.default_price", "Properties", "Default door price", "int", {
    default = 300, min = 0, max = 10000000, public = true,
    editor = { presets = { { "150", 150 }, { "300", 300 }, { "1,000", 1000 } } },
    description = "Price for a door without a per-door override.",
})
entry("properties.max_per_account", "Properties", "Properties per account", "int", {
    default = 3, min = 0, max = 100, public = true,
    editor = { presets = { { "1", 1 }, { "3", 3 }, { "Unlimited (0)", 0 } } },
    description = "Maximum doors owned by one Steam account. Zero disables the limit.",
})
entry("properties.max_access", "Properties", "Access entries per door", "int", {
    default = 10, min = 0, max = 100, public = true,
    editor = { presets = { { "5", 5 }, { "10", 10 }, { "25", 25 } } },
    description = "Maximum Steam accounts on one door access list.",
})
entry("properties.unlock_on_start", "Properties", "Unlock doors on start", "bool", {
    default = true, public = true,
    description = "Unlock every registered door when the server starts.",
})
entry("properties.can_force_unowned_doors", "Properties", "Force unowned doors", "bool", {
    default = true, public = true,
    description = "Allow lockpicks and rams to force doors with no registered owner.",
})
entry("properties.resale_percent", "Properties", "Resale payout percent", "int", {
    default = 60, min = 0, max = 100, public = true, unit = "%",
    description = "Percentage of the purchase price paid back to the active character when selling a property.",
})
entry("properties.rental_price", "Properties", "Prepaid rent price", "int", {
    default = 100, min = 0, max = 10000000, public = true,
    description = "Upfront cost charged to the active character to rent a property group for one term.",
})
entry("properties.rental_duration", "Properties", "Rental term seconds", "int", {
    default = 3600, min = 1, max = 31536000, public = true, unit = "s",
    description = "Duration in seconds of one prepaid rental term. Expiry never creates debt.",
})

entry("heists.enabled", "Heists", "Heists enabled", "bool", {
    default = true, public = true,
    description = "Enable bank vaults, washers and heist raids.",
})
entry("heists.join_seconds", "Heists", "Join window", "int", {
    default = 30, min = 5, max = 180, public = true, unit = "s",
    editor = { presets = { { "15 s", 15 }, { "30 s", 30 }, { "1 min", 60 } } },
    description = "Seconds other criminals can join after a heist starts.",
})
entry("heists.duration_seconds", "Heists", "Heist duration", "int", {
    default = 300, min = 30, max = 1800, public = true, unit = "s",
    editor = { presets = { { "3 min", 180 }, { "5 min", 300 }, { "8 min", 480 } } },
    description = "Seconds the crew must hold the vault after the join window.",
})
entry("heists.min_police", "Heists", "Minimum police", "int", {
    default = 3, min = 0, max = 32, public = true,
    editor = { presets = { { "None (0)", 0 }, { "3", 3 }, { "4", 4 } } },
    description = "Police jobs that must be online before a heist can begin.",
})
entry("heists.radius", "Heists", "Heist radius", "int", {
    default = 400, min = 80, max = 2000, public = true,
    editor = { control = "slider", presets = { { "250", 250 }, { "400", 400 }, { "700", 700 } } },
    description = "Distance from the vault that participants must stay inside.",
})
entry("heists.vault_start", "Heists", "Starting vault cash", "int", {
    default = 5000, min = 0, max = 100000000,
    description = "Cash placed in a newly spawned vault.",
})
entry("heists.vault_min", "Heists", "Minimum cash to rob", "int", {
    default = 1000, min = 0, max = 100000000, public = true,
    description = "A vault cannot be robbed until it holds at least this much.",
})
entry("heists.vault_max", "Heists", "Vault cash cap", "int", {
    default = 50000, min = 1, max = 100000000, public = true,
    description = "Maximum cash a vault can accumulate.",
})
entry("heists.recharge_amount", "Heists", "Recharge amount", "int", {
    default = 250, min = 0, max = 10000000,
    description = "Cash added to each idle vault on every recharge tick.",
})
entry("heists.recharge_interval", "Heists", "Recharge interval", "int", {
    default = 60, min = 5, max = 3600, unit = "s",
    description = "Seconds between vault recharge ticks.",
})
entry("heists.wash_percent", "Heists", "Wash payout percent", "int", {
    default = 100, min = 1, max = 100, public = true, unit = "%",
    description = "Percent of dirty cash paid when a bag is washed.",
})
entry("heists.halo_seconds", "Heists", "Police halo duration", "int", {
    default = 45, min = 5, max = 300, public = true, unit = "s",
    description = "Seconds police see the vault halo after a heist starts.",
})
entry("heists.wanted_seconds", "Heists", "Robbery mark duration", "int", {
    default = 600, min = 30, max = 3600, public = true, unit = "s",
    description = "Seconds a non-crew player stays marked after taking a dirty bag.",
})
entry("heists.vault_model", "Heists", "Vault model", "string", {
    default = "models/props/cs_assault/MoneyPallet.mdl", min = 5, max = 256, public = true,
    editor = { control = "model" },
    description = "World model used for bank vault piles.",
})
entry("heists.washer_model", "Heists", "Washer model", "string", {
    default = "models/Humans/Group03/male_04.mdl", min = 5, max = 256, public = true,
    editor = { control = "model" },
    description = "World model used for money washers.",
})

entry("radio.enabled", "Radio", "Radio station enabled", "bool", {
    default = true, public = true,
    description = "Enable the radio host job tools, radios and city screens.",
})
entry("radio.listen_range", "Radio", "Radio listen range", "int", {
    default = 180, min = 64, max = 600, public = true,
    description = "How close a player must stand to a powered radio to hear the host.",
})
entry("radio.ad_rotate_seconds", "Radio", "Ad rotation seconds", "int", {
    default = 12, min = 4, max = 120, public = true, unit = "s",
    description = "Seconds each approved ad stays on the city screens.",
})
entry("radio.contest_host_percent", "Radio", "Contest host cut", "int", {
    default = 30, min = 0, max = 90, unit = "%",
    description = "Percent of a call-in contest pot kept by the radio host.",
})
entry("radio.station_model", "Radio", "Station model", "string", {
    default = "models/props_lab/reciever01b.mdl", min = 5, max = 256, public = true,
    editor = { control = "model" },
    description = "World model used for the radio station and microphone.",
})
entry("radio.radio_model", "Radio", "Radio model", "string", {
    default = "models/props_lab/citizenradio.mdl", min = 5, max = 256, public = true,
    editor = { control = "model" },
    description = "World model used for portable radios.",
})
entry("radio.camera_model", "Radio", "Camera model", "string", {
    default = "models/dav0r/camera.mdl", min = 5, max = 256, public = true,
    editor = { control = "model" },
    description = "World model used for the live broadcast camera.",
})
entry("radio.screen_model", "Radio", "Screen model", "string", {
    default = "models/props_lab/monitor02.mdl", min = 5, max = 256, public = true,
    editor = { control = "model" },
    description = "World model used for city screens.",
})
entry("radio.kiosk_model", "Radio", "Ad stand model", "string", {
    default = "models/props_lab/monitor01b.mdl", min = 5, max = 256, public = true,
    editor = { control = "model" },
    description = "World model used for ad stands.",
})
entry("radio.image_hosts", "Radio", "Allowed image hosts", "stringlist", {
    default = {
        "i.imgur.com", "imgur.com", "i.ibb.co", "ibb.co",
        "cdn.discordapp.com", "media.discordapp.net", "i.postimg.cc", "postimg.cc",
    },
    minItems = 1, maxItems = 32, itemMin = 3, itemMax = 64, public = true,
    description = "Image hosting sites allowed for radio ads. Other websites are rejected.",
})

entry("police.enabled", "Police", "Police enabled", "bool", {
    default = true, public = true,
    description = "Enable arrests, releases and confiscation.",
})
entry("police.arrest_duration", "Police", "Arrest duration", "int", {
    default = 300, min = 30, max = 3600, public = true, unit = "s",
    editor = { presets = { { "2 min", 120 }, { "5 min", 300 }, { "10 min", 600 } } },
    description = "Seconds a character stays jailed.",
})
entry("police.arrest_range", "Police", "Arrest range", "int", {
    default = 120, min = 32, max = 500, public = true,
    editor = { control = "slider", presets = { { "64", 64 }, { "120", 120 }, { "200", 200 } } },
    description = "Maximum distance for an arrest.",
})
entry("police.need_wanted_for_arrest", "Police", "Arrest only wanted", "bool", {
    default = false, public = true,
    description = "Only allow arresting players who currently have an active wanted status.",
})
entry("police.wanted_duration", "Police", "Wanted duration", "int", {
    default = 120, min = 10, max = 3600, public = true, unit = "s",
    description = "Default seconds a wanted status lasts.",
})
entry("police.warrant_duration", "Police", "Warrant duration", "int", {
    default = 300, min = 30, max = 3600, public = true, unit = "s",
    description = "Seconds a search warrant stays valid.",
})
entry("police.demote_ban_time", "Police", "Demote ban time", "int", {
    default = 120, min = 0, max = 3600, public = true, unit = "s",
    description = "Seconds a demoted character is banned from every job in the demote group.",
})
entry("police.stun_duration", "Police", "Stun duration", "int", {
    default = 4, min = 1, max = 30, public = true, unit = "s",
    description = "Seconds a police stunstick hit freezes the target.",
})
entry("police.keypad_crack_time", "Police", "Keypad crack time", "int", {
    default = 8, min = 1, max = 60, public = true, unit = "s",
    description = "Seconds of holding a keypad cracker on a keypad before it opens or fails.",
})
entry("police.keypad_crack_chance", "Police", "Keypad crack chance", "int", {
    default = 75, min = 1, max = 100, public = true, unit = "%",
    description = "Chance that a finished keypad crack grants access instead of denying it.",
})
entry("police.stun_enabled", "Police", "Stunsticks enabled", "bool", {
    default = true, public = true,
    description = "Give police the stunstick and let it stun on hit.",
})
entry("police.baton_enabled", "Police", "Arrest/release batons enabled", "bool", {
    default = true, public = true,
    description = "Give police the arrest and release batons.",
})
entry("police.keypad_cracker_enabled", "Police", "Keypad cracker enabled", "bool", {
    default = true, public = true,
    description = "Give criminal jobs the keypad cracker and let it crack keypads.",
})
entry("police.demote_vote_open", "Police", "Open demote votes", "bool", {
    default = true, public = true,
    description = "Let any player start a demote vote with /demote or /demotevote. Mayor and police chief instant-demote is not affected.",
})

entry("survival.enabled", "Survival", "Hunger enabled", "bool", {
    default = true, public = true,
    description = "Track hunger: it drains over time, food restores it and starving damages the character.",
})
entry("survival.loss_interval", "Survival", "Hunger loss interval", "int", {
    default = 30, min = 5, max = 3600, public = true, unit = "s",
    description = "Seconds between each point of hunger lost while alive.",
})
entry("survival.starve_damage", "Survival", "Starve damage", "int", {
    default = 2, min = 0, max = 20, public = true,
    description = "Damage taken per loss interval while hunger is empty.",
})
entry("survival.sleep_enabled", "Survival", "Sleep enabled", "bool", {
    default = true, public = true,
    description = "Allow players to fall asleep with /sleep.",
})
entry("cooking.enabled", "Cooking", "Cooking enabled", "bool", {
    default = true, public = true,
    description = "Microwaves cook raw meat into cooked meat.",
})
entry("cooking.cook_time", "Cooking", "Cook time", "int", {
    default = 5, min = 1, max = 120, public = true, unit = "s",
    description = "Seconds a microwave needs to cook one raw item.",
})

entry("protection.enabled", "Protection", "Protection enabled", "bool", {
    default = true, public = true,
    description = "Protect owned props from tools, damage and physics gun use.",
})
entry("protection.max_props", "Protection", "Props per character", "int", {
    default = 40, min = 0, max = 500, public = true,
    editor = { presets = { { "20", 20 }, { "40", 40 }, { "80", 80 } } },
    description = "Maximum tracked props per character. Zero disables construction limits.",
})
entry("protection.max_props_global", "Protection", "Global props limit", "int", {
    default = 200, min = 0, max = 10000, public = true,
    description = "Maximum tracked props across the whole server. Zero disables the global limit.",
})
entry("protection.disconnect_grace_seconds", "Protection", "Disconnect cleanup grace", "int", {
    default = 120, min = 0, max = 300, public = true, unit = "s",
    description = "Seconds after disconnect before the player's props, entities, vehicles and chairs are removed. Reconnecting cancels cleanup; zero removes immediately. Maximum 300 seconds.",
})
entry("protection.allow_prop_damage", "Protection", "Allow prop damage", "bool", {
    default = false,
    description = "Allow damage to owned props. Owners and administrators always bypass.",
})
entry("protection.allow_physgun", "Protection", "Allow physgun", "bool", {
    default = true, public = true,
    description = "Allow basic construction tools (physgun, spawner) for all non-arrested characters.",
})
entry("protection.allowed_tools", "Protection", "Allowed tools", "stringlist", {
    default = { "spawner", "paint", "colour", "material", "remover" },
    minItems = 0, maxItems = 50, itemMin = 1, itemMax = 48, public = true,
    editor = { presets = {
        { "Default tools", { "spawner", "paint", "colour", "material", "remover" } },
        { "Appearance only", { "paint", "colour", "material" } }, { "None", {} },
    } },
    description = "Sandbox tools permitted for basic construction by all characters.",
})
entry("protection.own_props", "Protection", "Protect props", "bool", {
    default = true, public = true,
    description = "Track and protect player-spawned props.",
})
entry("protection.own_entities", "Protection", "Protect entities", "bool", {
    default = true, public = true,
    description = "Track and protect player-spawned entities.",
})
entry("protection.own_vehicles", "Protection", "Protect vehicles", "bool", {
    default = true, public = true,
    description = "Track and protect spawned vehicles, including LVS, simfphys and similar addons.",
})
entry("protection.own_chairs", "Protection", "Protect chairs", "bool", {
    default = true, public = true,
    description = "Track and protect spawned chairs. Sitting is left to other addons.",
})
entry("protection.protect_world", "Protection", "Protect world objects", "bool", {
    default = true, public = true,
    description = "Stop ordinary players from moving unowned world props and entities.",
})
entry("protection.superadmin_override", "Protection", "Superadmin override", "bool", {
    default = true,
    description = "Superadmins can move world and player-owned objects.",
})
entry("protection.cami_bypasses_others", "Protection", "CAMI bypass for others' objects", "bool", {
    default = true,
    description = "Players with liferp.protection.bypass can move objects owned by other players.",
})
entry("protection.cami_bypasses_world", "Protection", "CAMI bypass for world objects", "bool", {
    default = false,
    description = "Players with liferp.protection.bypass can move unowned world objects.",
})
entry("protection.world_privilege", "Protection", "World CAMI privilege", "string", {
    default = "", min = 0, max = 64,
    description = "Optional CAMI privilege that can move world objects. Empty uses groups only.",
})
entry("protection.other_privilege", "Protection", "Others CAMI privilege", "string", {
    default = "liferp.protection.bypass", min = 0, max = 64,
    description = "CAMI privilege that can move objects owned by other players.",
})
entry("protection.world_groups", "Protection", "World groups", "stringlist", {
    default = { "superadmin" },
    minItems = 0, maxItems = 32, itemMin = 1, itemMax = 48,
    description = "ULX/ULib or CAMI groups that can move unowned world objects.",
})
entry("protection.other_groups", "Protection", "Other-owner groups", "stringlist", {
    default = {},
    minItems = 0, maxItems = 32, itemMin = 1, itemMax = 48,
    description = "ULX/ULib or CAMI groups that can move objects owned by other players.",
})
entry("protection.world_prop_groups", "Protection", "World prop groups", "stringlist", {
    default = {},
    minItems = 0, maxItems = 32, itemMin = 1, itemMax = 48,
    description = "Groups that can move world props. Empty uses the world groups list.",
})
entry("protection.world_entity_groups", "Protection", "World entity groups", "stringlist", {
    default = {},
    minItems = 0, maxItems = 32, itemMin = 1, itemMax = 48,
    description = "Groups that can move world entities. Empty uses the world groups list.",
})
entry("protection.world_vehicle_groups", "Protection", "World vehicle groups", "stringlist", {
    default = {},
    minItems = 0, maxItems = 32, itemMin = 1, itemMax = 48,
    description = "Groups that can move world vehicles. Empty uses the world groups list.",
})
entry("protection.world_chair_groups", "Protection", "World chair groups", "stringlist", {
    default = {},
    minItems = 0, maxItems = 32, itemMin = 1, itemMax = 48,
    description = "Groups that can move world chairs. Empty uses the world groups list.",
})
entry("protection.other_prop_groups", "Protection", "Other players' prop groups", "stringlist", {
    default = {},
    minItems = 0, maxItems = 32, itemMin = 1, itemMax = 48,
    description = "Groups that can move other players' props. Empty uses the other-owner groups list.",
})
entry("protection.other_entity_groups", "Protection", "Other players' entity groups", "stringlist", {
    default = {},
    minItems = 0, maxItems = 32, itemMin = 1, itemMax = 48,
    description = "Groups that can move other players' entities. Empty uses the other-owner groups list.",
})
entry("protection.other_vehicle_groups", "Protection", "Other players' vehicle groups", "stringlist", {
    default = {},
    minItems = 0, maxItems = 32, itemMin = 1, itemMax = 48,
    description = "Groups that can move other players' vehicles. Empty uses the other-owner groups list.",
})
entry("protection.other_chair_groups", "Protection", "Other players' chair groups", "stringlist", {
    default = {},
    minItems = 0, maxItems = 32, itemMin = 1, itemMax = 48,
    description = "Groups that can move other players' chairs. Empty uses the other-owner groups list.",
})
entry("protection.sharing_enabled", "Protection", "Sharing enabled", "bool", {
    default = true, public = true,
    description = "Allow players to share props with friends or share a single object.",
})
entry("protection.share_friends", "Protection", "Share with friends", "bool", {
    default = true, public = true,
    description = "Allow a general share with a friend for moving, tools and restricted use.",
})
entry("protection.share_objects", "Protection", "Share single objects", "bool", {
    default = true, public = true,
    description = "Allow sharing one looked-at object with another player.",
})
entry("protection.restrict_use", "Protection", "Restrict entity use", "bool", {
    default = false, public = true,
    description = "When off, anyone can press use on entities. When on, only the owner, shares and staff can use them unless a class is listed as open.",
})
entry("protection.restrict_use_classes", "Protection", "Restricted use classes", "stringlist", {
    default = {},
    minItems = 0, maxItems = 64, itemMin = 1, itemMax = 64, public = true,
    description = "Entity classes that require owner, share or staff permission to use.",
})
entry("protection.open_use_classes", "Protection", "Open use classes", "stringlist", {
    default = {},
    minItems = 0, maxItems = 64, itemMin = 1, itemMax = 64, public = true,
    description = "Entity classes that anyone can use even when restricted use is on.",
})
entry("protection.freeze_on_drop", "Protection", "Freeze props on drop", "bool", {
    default = true, public = true,
    description = "Freeze props when they are dropped with the physics gun.",
})
entry("protection.anti_propkill", "Protection", "Anti prop-kill", "bool", {
    default = true, public = true,
    description = "Block player damage from carried or thrown props.",
})
entry("protection.anti_grief", "Protection", "Anti griefing", "bool", {
    default = true, public = true,
    description = "Keep ownership checks on gravity-gun punting and similar grief actions.",
})
entry("protection.vehicle_runover", "Protection", "Vehicle run-over damage", "bool", {
    default = true, public = true,
    description = "Allow vehicles to damage players they hit. Prop-kill protection never blocks this.",
})

entry("dimensions.enabled", "Dimensions", "Dimensions enabled", "bool", {
    default = true,
    description = "Enable dimension isolation on the same map. Turning this off stops isolation immediately; assignments are kept but ignored.",
})
entry("dimensions.max_dimensions", "Dimensions", "Maximum dimensions", "int", {
    default = 64, min = 0, max = 1024,
    description = "Maximum non-main dimensions that can exist. Zero means unlimited.",
})

entry("weapons.enabled", "Weapons", "Weapon balance module", "bool", {
    default = true, public = true,
    description = "Live weapon tuning and usage tracking. The fast toggle lives in the spawnmenu (LifeRP tab); this entry seeds the first boot and publishing it here also applies it.",
})
entry("locker.enabled", "Locker", "Weapon lockers enabled", "bool", {
    default = true, public = true,
    description = "Enable police weapon lockers and their package menus.",
})
entry("locker.breach_duration", "Locker", "Breach duration", "int", {
    default = 120, min = 10, max = 1800, public = true, unit = "s",
    description = "Seconds a breached locker stays open to anyone.",
})
entry("locker.robbery_lock_duration", "Locker", "Robbery lock duration", "int", {
    default = 600, min = 0, max = 86400, public = true, unit = "s",
    description = "Seconds a stolen package stays locked until its crate is returned.",
})

entry("chat.rate_window", "Chat", "Chat rate window", "int", {
    default = 10, min = 2, max = 120, unit = "s",
    editor = { presets = { { "5 s", 5 }, { "10 s", 10 }, { "20 s", 20 } } },
    description = "Rate limit window in seconds.",
})
entry("chat.rate_max", "Chat", "Messages per window", "int", {
    default = 6, min = 1, max = 60,
    editor = { presets = { { "3", 3 }, { "6", 6 }, { "12", 12 } } },
    description = "Messages or commands allowed per rate window.",
})
entry("chat.max_length", "Chat", "Maximum message length", "int", {
    default = 200, min = 20, max = 500,
    editor = { presets = { { "100", 100 }, { "200", 200 }, { "400", 400 } } },
    description = "Maximum characters in a chat message.",
})
entry("chat.local_radius", "Chat", "Local chat radius", "int", {
    default = 500, min = 100, max = 2000,
    editor = { control = "slider", presets = { { "250", 250 }, { "500", 500 }, { "800", 800 } } },
    description = "Maximum distance in game units for IC chat and emotes. OOC and anonymous chat remain global.",
})
entry("chat.enabled_channels", "Chat", "Enabled channels", "stringlist", {
    default = { "ic", "ooc", "me", "ano" },
    minItems = 1, maxItems = 4, itemMin = 2, itemMax = 4, public = true,
    editor = {
        options = { { "ic", "In character" }, { "ooc", "Out of character" }, { "me", "Actions" }, { "ano", "Anonymous" } },
        presets = {
            { "All channels", { "ic", "ooc", "me", "ano" } }, { "Roleplay only", { "ic", "me" } },
            { "In character only", { "ic" } },
        },
    },
    description = "Channels available to players: ic, ooc, me and ano.",
})
entry("chat.jobchat_enabled", "Chat", "Job chat enabled", "bool", {
    default = true, public = true,
    description = "Allow /j and /jobchat group messages for the sender's job.",
})
entry("chat.agenda_enabled", "Chat", "Job agendas enabled", "bool", {
    default = true, public = true,
    description = "Allow reading and editing per-job agendas with /agenda and /setagenda.",
})
entry("chat.questions_enabled", "Chat", "Admin questions enabled", "bool", {
    default = true, public = true,
    description = "Allow /question, /questions and /answer between players and admins.",
})
entry("chat.admintell_enabled", "Chat", "Admin tell enabled", "bool", {
    default = true, public = true,
    description = "Allow admins to send private messages with /admintell.",
})
entry("chat.giveammo_enabled", "Chat", "Give ammo enabled", "bool", {
    default = true, public = true,
    description = "Allow /giveammo transfers of reserve ammo between players.",
})

entry("credits.enabled", "Credits", "Credits enabled", "bool", {
    default = true, public = true,
    description = "Enable the account-bound credit currency and the F6 credit shop.",
})
entry("credits.max_balance", "Credits", "Maximum credit balance", "int", {
    default = 10000000, min = 1000, max = 1000000000, public = true,
    editor = { presets = { { "1,000,000", 1000000 }, { "10,000,000", 10000000 }, { "100,000,000", 100000000 } } },
    description = "Upper credit balance limit. Earnings above it are clamped.",
})
entry("credits.starting_balance", "Credits", "Starting credits", "int", {
    default = 0, min = 0, max = 1000000000,
    description = "Credits granted when a credit account is first created.",
})
entry("credits.time_interval", "Credits", "Time reward interval (seconds)", "int", {
    default = 60, min = 10, max = 86400, public = true, unit = "s",
    editor = { presets = { { "30 s", 30 }, { "1 min", 60 }, { "5 min", 300 } } },
    description = "Seconds of presence on the server between time rewards.",
})
entry("credits.time_amount", "Credits", "Time reward amount", "int", {
    default = 2, min = 0, max = 1000000, public = true,
    editor = { presets = { { "1", 1 }, { "2", 2 }, { "5", 5 } } },
    description = "Credits granted per time interval while connected.",
})
entry("credits.daily_amount", "Credits", "Daily reward amount", "int", {
    default = 50, min = 0, max = 1000000, public = true,
    editor = { presets = { { "25", 25 }, { "50", 50 }, { "100", 100 } } },
    description = "Base credits granted once per day.",
})
entry("credits.daily_streak_bonus", "Credits", "Daily streak bonus", "int", {
    default = 10, min = 0, max = 1000000, public = true,
    editor = { presets = { { "None (0)", 0 }, { "10", 10 }, { "25", 25 } } },
    description = "Extra credits per consecutive day beyond the first.",
})
entry("credits.daily_streak_max_days", "Credits", "Daily streak cap (days)", "int", {
    default = 7, min = 1, max = 365, public = true,
    editor = { presets = { { "3 days", 3 }, { "7 days", 7 }, { "30 days", 30 } } },
    description = "Day count where the streak bonus stops growing.",
})
entry("credits.activity_cooldown", "Credits", "Activity cooldown (seconds)", "int", {
    default = 20, min = 0, max = 3600, unit = "s",
    description = "Minimum seconds between two paid rewards from the same activity.",
})
entry("credits.activity_salary", "Credits", "Salary cycle reward", "int", {
    default = 5, min = 0, max = 1000000, public = true,
    description = "Credits granted on each salary cycle while working a job.",
})
entry("credits.activity_heal", "Credits", "Heal reward", "int", {
    default = 5, min = 0, max = 1000000, public = true,
    description = "Credits granted when a medical job heals a player.",
})
entry("credits.activity_arrest", "Credits", "Arrest reward", "int", {
    default = 10, min = 0, max = 1000000, public = true,
    description = "Credits granted when police arrests a player.",
})
entry("credits.activity_collect", "Credits", "Collect reward", "int", {
    default = 3, min = 0, max = 1000000, public = true,
    description = "Credits granted when a resource is collected.",
})
entry("credits.activity_sell", "Credits", "Sell reward", "int", {
    default = 5, min = 0, max = 1000000, public = true,
    description = "Credits granted when goods are sold to a buyer.",
})
entry("credits.activity_craft", "Credits", "Craft reward", "int", {
    default = 5, min = 0, max = 1000000, public = true,
    description = "Credits granted when a crafted product is claimed.",
})
entry("credits.kill_amount", "Credits", "Kill reward", "int", {
    default = 10, min = 0, max = 1000000, public = true,
    description = "Credits granted to the killer of another character.",
})
entry("credits.kill_cooldown", "Credits", "Kill reward cooldown (seconds)", "int", {
    default = 30, min = 0, max = 3600, unit = "s",
    description = "Minimum seconds between two paid kill rewards for one player.",
})
entry("credits.case_duplicate_refund_percent", "Credits", "Case duplicate refund (%)", "int", {
    default = 50, min = 0, max = 100, public = true, unit = "%",
    editor = { control = "slider", presets = { { "0%", 0 }, { "50%", 50 }, { "100%", 100 } } },
    description = "Percent of a permanent drop's price refunded as credits when the player already owns it.",
})
entry("credits.nametag_enabled", "Credits", "Job nametag enabled", "bool", {
    default = true, public = true,
    description = "Show the job-colored nametag above players wearing a store playermodel or title.",
})
entry("credits.accessories_enabled", "Credits", "Accessories enabled", "bool", {
    default = true, public = true,
    description = "Render equipped hats, facemasks, neck, back items and pets for every player.",
})
entry("credits.trails_enabled", "Credits", "Trails enabled", "bool", {
    default = true, public = true,
    description = "Attach equipped trails to players.",
})
entry("credits.skins_enabled", "Credits", "Weapon skins enabled", "bool", {
    default = true, public = true,
    description = "Apply equipped weapon skins on clients.",
})

entry("credit_shop.entries", "Credits", "Credit shop entries", "credit_shop", {
    public = true, apply = "immediate (owned items are preserved)",
    description = "Unified credit shop catalog: playermodels, accessories, titles, trails, sounds, kill cards, finishers, weapon skins, reclaimable weapons, special jobs, bundles and cases.",
})

entry("jobs", "Jobs", "Job definitions", "jobs", {
    public = true, apply = "immediate (occupied removals rejected)",
    description = "List of job records. IDs are stable and must be unique.",
})
entry("items", "Items", "Item definitions", "items", {
    public = true, apply = "immediate (existing instances preserved)",
    description = "Item catalog. Removing a definition does not delete existing instances.",
})
entry("offers", "Offers", "Shop offers", "offers", {
    public = true, apply = "next purchase",
    description = "Purchasable offers. Prices are revalidated on every purchase.",
})
entry("categories", "Categories", "Category definitions", "categories", {
    public = false, apply = "immediate",
    description = "Permission and grouping layer for items, jobs and entities. Hidden categories are omitted from player lists.",
})
entry("doors.overrides", "Map", "Door price overrides", "doors", {
    apply = "next purchase",
    description = "Per-map, per-door price overrides keyed by the door's stable entity key.",
})
entry("positions.maps", "Map", "Map positions", "positions", {
    apply = "immediate",
    description = "Jail, release and spawn positions per map.",
})

-- Every defaults leaf needs an entry and every entry needs a defaults leaf, or a
-- setting exists (or is configured) without appearing in the configuration UI.
local function collectLeaves(value, prefix, leaves)
    if type(value) == "table" and not U.IsArray(value) then
        for key, child in pairs(value) do
            collectLeaves(child, prefix == "" and tostring(key) or prefix .. "." .. tostring(key), leaves)
        end
    else
        leaves[prefix] = true
    end
end
local leaves = {}
collectLeaves(Schema.Defaults(), "", leaves)
local missingDefaults, missingEntries = {}, {}
for key in pairs(Schema.byKey) do
    if not leaves[key] then missingDefaults[#missingDefaults + 1] = key end
end
for key in pairs(leaves) do
    if not Schema.byKey[key] then missingEntries[#missingEntries + 1] = key end
end
table.sort(missingDefaults)
table.sort(missingEntries)
if #missingDefaults > 0 or #missingEntries > 0 then
    error("Schema entries/defaults mismatch. Entries without defaults: "
        .. table.concat(missingDefaults, ", ") .. ". Defaults without entries: "
        .. table.concat(missingEntries, ", "), 0)
end
-- =========================================================================================================
-- Registration
-- =========================================================================================================
Entries.Init(function(ctx)
    ctx.SetService(Schema)
end)
