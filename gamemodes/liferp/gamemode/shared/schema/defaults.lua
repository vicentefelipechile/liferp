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
    },
    doors = {
        price = 300,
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
            id = "radio_host", name = "Radio Host", description = "Reports the news with live TV cameras and screens.",
            salary = 55, max = 1, color = { 220, 160, 60 }, capabilities = {}, tools = { "physgun" }, sort = 45,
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
            weapons = {}, member_jobs = {}, entities = { "bread", "water", "raw_meat", "medkit", "backpack", "donation_jar", "microwave", "letter", "billboard", "universal_ammo", "universal_ammo_crate", "ammo_pack" },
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
    positions = { maps = {} },
    weapons = { enabled = true },
    locker = {
        enabled = true,
        breach_duration = 120,
        robbery_lock_duration = 600,
        ammo_cooldown = 5,
        armor_cooldown = 15,
        package_cooldown = 30,
        default_stock = 3,
        default_regen = 120,
        ammo_pistol = 120,
        ammo_smg1 = 180,
        ammo_ar2 = 180,
        ammo_buckshot = 32,
        ammo_357 = 36,
        ammo_smg1_grenade = 10,
        ammo_slam = 10,
        ammo_xbowbolt = 20,
        lockpick_time = 15,
        lockpick_range = 120,
        default_open_jobs = {},
        default_pick_jobs = {},
    },
}

local CatalogInternal = LifeRP.Internal.Catalog
local catalogDefaults = {}
for _, category in ipairs(CatalogInternal.Categories()) do
    local bucket = { items = U.Copy(category.defaultItems or {}) }
    if category.toggleable then bucket.enabled = category.enabledDefault ~= false end
    catalogDefaults[category.id] = bucket
end
defaults.catalog = catalogDefaults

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
    local defaultItems = CatalogInternal.DefaultItemsList()
    for _, item in ipairs(payload.items or {}) do
        if type(item) == "table" and item.use_sound == nil then
            for _, fallback in ipairs(defaultItems) do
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
    local hasItem = false
    for _, item in ipairs(payload.items) do
        if type(item) == "table" and item.id == "donation_jar" then hasItem = true break end
    end
    if not hasItem then
        for _, item in ipairs(CatalogInternal.DefaultItemsList()) do
            if item.id == "donation_jar" then
                payload.items[#payload.items + 1] = U.Copy(item)
                break
            end
        end
    end
    return payload
end

-- Existing servers keep stored catalogs; add the radio host job when absent.
local function migrateRadioHost(payload)
    payload.jobs = type(payload.jobs) == "table" and payload.jobs or {}
    payload.categories = type(payload.categories) == "table" and payload.categories or {}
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

local function eachItemList(payload)
    local lists = {}
    if type(payload.items) == "table" then lists[#lists + 1] = payload.items end
    if type(payload.catalog) == "table" then
        for _, bucket in pairs(payload.catalog) do
            if type(bucket) == "table" and type(bucket.items) == "table" then
                lists[#lists + 1] = bucket.items
            end
        end
    end
    return lists
end

-- Remove the retired hunger system from stored catalogs and payloads.
local function migrateNoHunger(payload)
    if type(payload.survival) == "table" then
        payload.survival.enabled = nil
        payload.survival.loss_interval = nil
        payload.survival.starve_damage = nil
    end
    for _, list in ipairs(eachItemList(payload)) do
        for _, item in ipairs(list) do
            if type(item) == "table" then item.use_hunger = nil end
        end
    end
    return payload
end

local function removeIdFromList(list, id)
    if type(list) ~= "table" then return end
    for index = #list, 1, -1 do
        if list[index] == id then table.remove(list, index) end
    end
end

local function removeRecordById(list, id)
    if type(list) ~= "table" then return end
    for index = #list, 1, -1 do
        if type(list[index]) == "table" and list[index].id == id then table.remove(list, index) end
    end
end

-- Fold legacy shop offers and category product lists into item definitions.
local function migrateMergeOffersIntoItems(payload)
    payload.items = type(payload.items) == "table" and payload.items or {}
    payload.categories = type(payload.categories) == "table" and payload.categories or {}
    local offersByItem = {}
    for _, offer in ipairs(type(payload.offers) == "table" and payload.offers or {}) do
        if type(offer) == "table" and type(offer.item_id) == "string" then
            offersByItem[offer.item_id] = offersByItem[offer.item_id] or {}
            offersByItem[offer.item_id][#offersByItem[offer.item_id] + 1] = offer
        end
    end
    local categoriesByItem = {}
    for _, category in ipairs(payload.categories) do
        if type(category) == "table" then
            for _, field in ipairs({ "weapons", "entities" }) do
                for _, itemId in ipairs(type(category[field]) == "table" and category[field] or {}) do
                    if type(itemId) == "string" then
                        categoriesByItem[itemId] = categoriesByItem[itemId] or {}
                        categoriesByItem[itemId][#categoriesByItem[itemId] + 1] = category
                    end
                end
            end
        end
    end
    for _, item in ipairs(payload.items) do
        if type(item) == "table" and type(item.id) == "string" then
            local offers = offersByItem[item.id]
            local chosen
            if offers then
                for _, offer in ipairs(offers) do
                    if offer.enabled ~= false then chosen = offer break end
                end
                chosen = chosen or offers[1]
            end
            local fallback = CatalogInternal.DefaultItem(item.id)
            local fallbackCategory = CatalogInternal.DefaultCategoryId(item.id)
            if item.price == nil then
                if chosen then
                    item.price = U.ToInt(chosen.price, 0, 1000000000) or 0
                elseif fallback then
                    item.price = fallback.price or 0
                else
                    item.price = 0
                end
            end
            if item.quantity == nil then
                item.quantity = chosen and (U.ToInt(chosen.quantity, 1, 100) or 1) or 1
            end
            if item.jobs == nil then
                local categories = categoriesByItem[item.id]
                if categories and #categories > 0 then
                    local unrestricted, seen, jobs = false, {}, {}
                    for _, category in ipairs(categories) do
                        local allowed = type(category.jobs) == "table" and category.jobs or {}
                        if #allowed == 0 then
                            unrestricted = true
                            break
                        end
                        for _, jobId in ipairs(allowed) do
                            if not seen[jobId] then
                                seen[jobId] = true
                                jobs[#jobs + 1] = jobId
                            end
                        end
                    end
                    item.jobs = unrestricted and {} or jobs
                elseif fallback then
                    item.jobs = U.Copy(fallback.jobs or {})
                else
                    item.jobs = {}
                end
            end
            if item.shop_tab == nil then
                if fallbackCategory then
                    item.shop_tab = fallbackCategory
                elseif type(item.weapon_class) == "string" and item.weapon_class ~= "" then
                    item.shop_tab = "shipment"
                else
                    item.shop_tab = "entity"
                end
            end
        end
    end
    payload.offers = nil
    return payload
end

-- Drop configuration keys, items and job fields that belonged to removed systems.
local function migrateCleanupRemovedSystems(payload)
    local oldDoorPrice = type(payload.properties) == "table" and tonumber(payload.properties.default_price) or nil
    payload.properties = nil
    payload.dimensions = nil
    payload.radio = nil
    payload.offers = nil
    if type(payload.economy) == "table" then payload.economy.clandestine_range = nil end
    if type(payload.credits) == "table" then payload.credits.activity_collect = nil end
    if oldDoorPrice ~= nil then
        payload.doors = type(payload.doors) == "table" and payload.doors or {}
        payload.doors.price = oldDoorPrice
    end
    if type(payload.doors) == "table" then payload.doors.overrides = nil end
    for _, list in ipairs(eachItemList(payload)) do removeRecordById(list, "portable_radio") end
    for _, category in ipairs(type(payload.categories) == "table" and payload.categories or {}) do
        if type(category) == "table" then
            removeIdFromList(category.weapons, "portable_radio")
            removeIdFromList(category.entities, "portable_radio")
            removeIdFromList(category.member_jobs, "portable_radio")
            category.weapons = nil
            category.entities = nil
            category.price_percent = nil
        end
    end
    for index = #(payload.categories or {}), 1, -1 do
        local category = payload.categories[index]
        if type(category) == "table" and category.id == "live_news" then table.remove(payload.categories, index) end
    end
    for _, job in ipairs(type(payload.jobs) == "table" and payload.jobs or {}) do
        if type(job) == "table" then
            job.accesses = nil
            removeIdFromList(job.capabilities, "radio.host")
            removeIdFromList(job.requirements, "portable_radio")
            removeIdFromList(job.reward_items, "portable_radio")
            job.weapons = type(job.weapons) == "table" and job.weapons or {}
            if job.id == "radio_host" and job.description == "Broadcasts to nearby radios and runs the city screens." then
                job.description = "Reports the news with live TV cameras and screens."
            end
        end
    end
    return payload
end

local LIVE_NEWS_ITEMS = {
    { id = "live_news_tv", name = "Live News TV", model = "models/live_news/tv.mdl", price = 200,
        description = "Place a TV that shows Live News channels." },
    { id = "live_news_screen", name = "Live News Big Screen TV", model = "models/live_news/screen.mdl", price = 1500,
        description = "Place a big screen that shows Live News channels." },
    { id = "live_news_wall_tv", name = "Live News Wall TV", model = "models/live_news/wall_tv.mdl", price = 300,
        description = "Place a wall-mounted TV for Live News channels." },
    { id = "live_news_billboard", name = "Live News Billboard", model = "models/live_news/billboard.mdl", price = 5000,
        description = "Place a billboard that shows Live News channels." },
    { id = "live_news_operator", name = "Live News Camera Operator", model = "models/player/Group01/male_05.mdl", price = 1000,
        description = "Hire a camera operator who follows you with a live camera." },
}

local LIVE_NEWS_WORKSHOP_ID = "3861464507"

local function hasLiveNewsAddon()
    if not SERVER then return false end
    if file.Exists("entities/live_news_tv.lua", "LUA") then return true end
    if file.Exists("weapons/weapon_live_news.lua", "LUA") then return true end
    if file.Exists("lua/entities/live_news_tv.lua", "GAME") then return true end
    if file.Exists("lua/autorun/live_news.lua", "GAME") then return true end
    local ok, addons = pcall(engine.GetAddons)
    if ok and type(addons) == "table" then
        for _, addon in ipairs(addons) do
            if tostring(addon.wsid or "") == LIVE_NEWS_WORKSHOP_ID then return true end
        end
    end
    return false
end

local function addUnique(list, value)
    if type(list) ~= "table" then return end
    for _, existing in ipairs(list) do
        if existing == value then return end
    end
    list[#list + 1] = value
end

-- When the Live News addon is installed, expose its entities for the Radio Host job.
local function migrateLiveNewsAddon(payload)
    if not hasLiveNewsAddon() then return payload end
    payload.catalog = type(payload.catalog) == "table" and payload.catalog or {}
    local entity = type(payload.catalog.entity) == "table" and payload.catalog.entity or {}
    payload.catalog.entity = entity
    entity.items = type(entity.items) == "table" and entity.items or {}
    local items = entity.items
    payload.jobs = type(payload.jobs) == "table" and payload.jobs or {}
    for index, definition in ipairs(LIVE_NEWS_ITEMS) do
        local existing
        for _, item in ipairs(items) do
            if type(item) == "table" and item.id == definition.id then existing = item break end
        end
        if not existing then
            existing = {
                id = definition.id, name = definition.name, category = "Live News",
                description = definition.description, model = definition.model,
                width = 2, height = 2, stackable = false, max_stack = 1,
                weapon_class = "", adapter = "", usable = "place", use_health = 0,
                use_sound = "ui/buttonclickrelease.wav", sell_price = math.floor(definition.price / 2),
                sellable = true, purchasable = true, enabled = true, sort = 300 + index,
                place_class = definition.id, price = definition.price, quantity = 1, jobs = { "radio_host" },
            }
            items[#items + 1] = existing
        else
            existing.shop_tab = nil
            if existing.price == nil then existing.price = definition.price end
            if existing.quantity == nil then existing.quantity = 1 end
            existing.jobs = type(existing.jobs) == "table" and existing.jobs or {}
            addUnique(existing.jobs, "radio_host")
        end
    end
    for _, job in ipairs(payload.jobs) do
        if type(job) == "table" and job.id == "radio_host" then
            job.weapons = type(job.weapons) == "table" and job.weapons or {}
            addUnique(job.weapons, "weapon_live_news")
        end
    end
    return payload
end

-- Existing servers keep stored catalogs; add mayor/hitman/gundealer/chief jobs and criminal-economy items when absent.
local function migrateMayorPack(payload)
    payload.jobs = type(payload.jobs) == "table" and payload.jobs or {}
    payload.items = type(payload.items) == "table" and payload.items or {}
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
    local defaultItems = CatalogInternal.DefaultItemsList()
    for itemId in pairs(wantedItems) do
        local has = false
        for _, item in ipairs(payload.items) do
            if type(item) == "table" and item.id == itemId then has = true break end
        end
        if not has then
            for _, item in ipairs(defaultItems) do
                if item.id == itemId then
                    payload.items[#payload.items + 1] = U.Copy(item)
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
    payload.categories = type(payload.categories) == "table" and payload.categories or {}
    local wantedItems = { universal_ammo = true, universal_ammo_crate = true, ammo_pack = true, locker_lockpick = true }
    local defaultItems = CatalogInternal.DefaultItemsList()
    for itemId in pairs(wantedItems) do
        local has = false
        for _, item in ipairs(payload.items) do
            if type(item) == "table" and item.id == itemId then has = true break end
        end
        if not has then
            for _, item in ipairs(defaultItems) do
                if item.id == itemId then
                    payload.items[#payload.items + 1] = U.Copy(item)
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
    payload.categories = type(payload.categories) == "table" and payload.categories or {}
    local wantedItems = { raw_meat = true, cooked_meat = true, microwave = true, letter = true, billboard = true }
    local defaultItems = CatalogInternal.DefaultItemsList()
    for itemId in pairs(wantedItems) do
        local has = false
        for _, item in ipairs(payload.items) do
            if type(item) == "table" and item.id == itemId then has = true break end
        end
        if not has then
            for _, item in ipairs(defaultItems) do
                if item.id == itemId then
                    payload.items[#payload.items + 1] = U.Copy(item)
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

local RETIRED_PRODUCT_CATEGORIES = {
    weapons = true, items = true, armor = true, devices = true, tools = true, live_news = true,
}

-- Category records are job groups only now; drop legacy product-only categories and fields.
local function migrateCatalogShape(payload)
    payload.catalog = type(payload.catalog) == "table" and payload.catalog or {}
    if type(payload.features) == "table" then payload.features.vehicles_enabled = nil end
    payload.items = nil
    payload.offers = nil
    if type(payload.categories) == "table" then
        for index = #payload.categories, 1, -1 do
            local category = payload.categories[index]
            if type(category) == "table" and RETIRED_PRODUCT_CATEGORIES[category.id] then
                local members = category.member_jobs
                if type(members) ~= "table" or #members == 0 then
                    table.remove(payload.categories, index)
                end
            end
        end
        for _, category in ipairs(payload.categories) do
            if type(category) == "table" then
                category.weapons = nil
                category.entities = nil
                category.price_percent = nil
                category.items = nil
            end
        end
    end
    return payload
end

function Schema.Normalize(payload)
    if type(payload) ~= "table" then return Schema.Defaults() end
    payload = U.Copy(payload)
    if type(payload.features) == "table" and payload.features.vehicles_enabled ~= nil then
        local catalog = type(payload.catalog) == "table" and payload.catalog or {}
        payload.catalog = catalog
        local vehicle = type(catalog.vehicle) == "table" and catalog.vehicle or {}
        catalog.vehicle = vehicle
        if vehicle.enabled == nil then vehicle.enabled = payload.features.vehicles_enabled end
        payload.features.vehicles_enabled = nil
    end
    local legacyItems = type(payload.items) == "table" or type(payload.offers) == "table"
    local normalized = merge(defaults, payload)
    normalized = migrateEnabledChannels(normalized)
    normalized = migrateRadioHost(normalized)
    normalized = migrateJobModels(normalized)
    normalized = migrateProtectionGrace(normalized)
    normalized = migrateNoHunger(normalized)
    if legacyItems then
        normalized = migrateItemUseSounds(normalized)
        normalized = migrateItemShopFlags(normalized)
        normalized = migrateWeaponBatchFlags(normalized)
        normalized = migrateDonationJar(normalized)
        normalized = migrateMayorPack(normalized)
        normalized = migrateUniversalAmmo(normalized)
        normalized = migrateSurvivalPack(normalized)
        normalized = migrateCategoryMembers(normalized)
        normalized = migrateShopRestrictions(normalized)
        normalized = migrateEmptyItemUse(normalized)
        normalized = migrateMergeOffersIntoItems(normalized)
        normalized = migrateCleanupRemovedSystems(normalized)
        normalized = CatalogInternal.MigrateLegacyItems(normalized)
    else
        normalized = migrateCleanupRemovedSystems(normalized)
    end
    normalized = migrateCatalogShape(normalized)
    normalized = migrateLiveNewsAddon(normalized)
    normalized = CatalogInternal.NormalizePayload(normalized)
    return normalized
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
