-- LifeRP / shared/config_schema.lua
-- Operational configuration is data. This file defines defaults, public fields
-- and validation. It never executes imported Lua.

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Grid = LifeRP.Internal.Grid

local Schema = {
    version = 1,
    entries = {},
    byKey = {},
}
LifeRP.ConfigSchema = Schema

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
    default = "citizen", min = 1, max = 48, public = true,
    description = "Job assigned when a character is created. Must exist in the jobs list.",
})
entry("general.character_slots", "General", "Character slots", "int", {
    default = 3, min = 1, max = 8, public = true,
    description = "Maximum characters per Steam account.",
})
entry("general.starting_money", "General", "Starting money", "int", {
    default = 500, min = 0, max = 100000000,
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
    default = 30, min = 0, max = 3600,
    apply = "next switch",
    description = "Seconds between character switches for one account.",
})

entry("players.death_respawn_delay", "Players", "Respawn delay", "int", {
    default = 5, min = 1, max = 60, public = true,
    description = "Seconds before a normal respawn.",
})
entry("players.idle_seconds", "Players", "Idle threshold", "int", {
    default = 900, min = 60, max = 86400,
    description = "Seconds without activity before salary is withheld.",
})

entry("inventory.bag_cols", "Inventory", "Bag columns", "int", {
    default = 6, min = 2, max = 12, public = true, apply = "immediate (overflow to recovery)",
    description = "Grid width of a character bag.",
})
entry("inventory.bag_rows", "Inventory", "Bag rows", "int", {
    default = 4, min = 2, max = 10, public = true, apply = "immediate (overflow to recovery)",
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
    description = "Grid width of the police confiscation container.",
})
entry("inventory.confiscated_rows", "Inventory", "Confiscated rows", "int", {
    default = 8, min = 2, max = 16, public = true,
    description = "Grid height of the police confiscation container.",
})
entry("inventory.pickup_range", "Inventory", "Pickup range", "int", {
    default = 120, min = 32, max = 300, public = true,
    description = "Maximum distance for picking up a world item.",
})
entry("inventory.drop_range", "Inventory", "Drop range", "int", {
    default = 150, min = 32, max = 400, public = true,
    description = "Maximum distance for dropping an item into the world.",
})
entry("inventory.max_world_items", "Inventory", "World item limit", "int", {
    default = 256, min = 16, max = 1024,
    description = "Maximum live LifeRP world-item entities. Full capacity rejects new drops without removing inventory.",
})

entry("economy.max_balance", "Economy", "Maximum balance", "int", {
    default = 10000000, min = 1000, max = 1000000000,
    description = "Upper balance limit. Operations that exceed it are rejected.",
})
entry("economy.sell_percent", "Economy", "Sell percentage", "int", {
    default = 50, min = 0, max = 100, public = true,
    description = "Percentage of an item's sell price paid to the character.",
})
entry("economy.salary_enabled", "Economy", "Salaries enabled", "bool", {
    default = true, public = true,
    description = "Pay configured job salaries on a fixed cycle.",
})
entry("economy.salary_interval", "Economy", "Salary interval", "int", {
    default = 600, min = 60, max = 86400, public = true,
    description = "Seconds between salary cycles.",
})
entry("economy.salary_while_arrested", "Economy", "Salary while arrested", "bool", {
    default = false, public = true,
    description = "Whether jailed characters receive salary.",
})
entry("economy.salary_ignore_afk", "Economy", "Ignore AFK for salary", "bool", {
    default = true, public = true,
    description = "Whether idle players are skipped by the salary cycle.",
})
entry("economy.currency", "Economy", "Currency symbol", "string", {
    default = "$", min = 1, max = 8, public = true,
    description = "Symbol shown by the HUD and shop.",
})

entry("properties.enabled", "Properties", "Properties enabled", "bool", {
    default = true, public = true,
    description = "Allow door purchases and access control.",
})
entry("properties.default_price", "Properties", "Default door price", "int", {
    default = 300, min = 0, max = 10000000, public = true,
    description = "Price for a door without a per-door override.",
})
entry("properties.max_per_account", "Properties", "Properties per account", "int", {
    default = 3, min = 0, max = 100, public = true,
    description = "Maximum doors owned by one Steam account. Zero disables the limit.",
})
entry("properties.max_access", "Properties", "Access entries per door", "int", {
    default = 10, min = 0, max = 100, public = true,
    description = "Maximum Steam accounts on one door access list.",
})

entry("police.enabled", "Police", "Police enabled", "bool", {
    default = true, public = true,
    description = "Enable arrests, releases and confiscation.",
})
entry("police.arrest_duration", "Police", "Arrest duration", "int", {
    default = 300, min = 30, max = 3600, public = true,
    description = "Seconds a character stays jailed.",
})
entry("police.arrest_range", "Police", "Arrest range", "int", {
    default = 120, min = 32, max = 500, public = true,
    description = "Maximum distance for an arrest.",
})

entry("protection.enabled", "Protection", "Protection enabled", "bool", {
    default = true, public = true,
    description = "Protect owned props from tools, damage and physics gun use.",
})
entry("protection.max_props", "Protection", "Props per character", "int", {
    default = 40, min = 0, max = 500, public = true,
    description = "Maximum tracked props per character. Zero disables construction limits.",
})
entry("protection.allow_prop_damage", "Protection", "Allow prop damage", "bool", {
    default = false,
    description = "Allow damage to owned props. Owners and administrators always bypass.",
})
entry("protection.allow_physgun", "Protection", "Allow physgun", "bool", {
    default = true, public = true,
    description = "Allow builders to use the physgun on their own props.",
})
entry("protection.allowed_tools", "Protection", "Allowed tools", "stringlist", {
    default = { "spawner", "paint", "colour", "material", "remover" },
    minItems = 0, maxItems = 50, itemMin = 1, itemMax = 48, public = true,
    description = "Sandbox tools permitted for characters with the building capability.",
})

entry("chat.rate_window", "Chat", "Chat rate window", "int", {
    default = 10, min = 2, max = 120,
    description = "Rate limit window in seconds.",
})
entry("chat.rate_max", "Chat", "Messages per window", "int", {
    default = 6, min = 1, max = 60,
    description = "Messages or commands allowed per rate window.",
})
entry("chat.max_length", "Chat", "Maximum message length", "int", {
    default = 200, min = 20, max = 500,
    description = "Maximum characters in a chat message.",
})
entry("chat.local_radius", "Chat", "Local chat radius", "int", {
    default = 500, min = 100, max = 2000,
    description = "Maximum distance in game units for IC chat and emotes. OOC remains global.",
})
entry("chat.enabled_channels", "Chat", "Enabled channels", "stringlist", {
    default = { "ic", "ooc", "me" },
    minItems = 1, maxItems = 3, itemMin = 2, itemMax = 4, public = true,
    description = "Channels available to players: ic, ooc and me.",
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
entry("doors.overrides", "Map", "Door price overrides", "doors", {
    apply = "next purchase",
    description = "Per-map, per-door price overrides keyed by the door's stable entity key.",
})
entry("positions.maps", "Map", "Map positions", "positions", {
    apply = "immediate",
    description = "Jail, release and spawn positions per map.",
})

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
    ["chat.enabled_channels"] = { presets = {
        { "All channels", { "ic", "ooc", "me" } }, { "Roleplay only", { "ic", "me" } }, { "In character only", { "ic" } },
    } },
}
for key, options in pairs(editorOptions) do Schema.byKey[key].editor = options end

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
    },
    properties = {
        enabled = true,
        default_price = 300,
        max_per_account = 3,
        max_access = 10,
    },
    police = {
        enabled = true,
        arrest_duration = 300,
        arrest_range = 120,
    },
    protection = {
        enabled = true,
        max_props = 40,
        allow_prop_damage = false,
        allow_physgun = true,
        allowed_tools = { "spawner", "paint", "colour", "material", "remover" },
    },
    chat = {
        rate_window = 10,
        rate_max = 6,
        max_length = 200,
        local_radius = 500,
        enabled_channels = { "ic", "ooc", "me" },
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
            id = "builder", name = "Builder", description = "Can construct with sandbox tools.",
            salary = 45, max = 3, color = { 230, 170, 60 }, capabilities = { "sandbox.build" }, sort = 40,
        },
        {
            id = "trader", name = "Trader", description = "Works the local economy.",
            salary = 50, max = 3, color = { 120, 200, 120 }, capabilities = {}, sort = 50,
        },
    },
    items = {
        {
            id = "bread", name = "Bread", category = "Food", description = "A simple meal.",
            model = "models/props_junk/garbage_takeoutcarton001a.mdl",
            width = 1, height = 1, stackable = true, max_stack = 5,
            weapon_class = "", adapter = "", usable = "heal", use_health = 10,
            sell_price = 8, sellable = true, enabled = true, sort = 10,
        },
        {
            id = "water", name = "Water Bottle", category = "Food", description = "Cold water.",
            model = "models/props_junk/garbage_plasticbottle001a.mdl",
            width = 1, height = 1, stackable = true, max_stack = 5,
            weapon_class = "", adapter = "", usable = "heal", use_health = 5,
            sell_price = 5, sellable = true, enabled = true, sort = 20,
        },
        {
            id = "medkit", name = "Medkit", category = "Medical", description = "Restores health.",
            model = "models/items/healthkit.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "", usable = "heal", use_health = 40,
            sell_price = 60, sellable = true, enabled = true, sort = 30,
        },
        {
            id = "pistol", name = "Pistol", category = "Weapons", description = "A licensed sidearm.",
            model = "models/weapons/w_pistol.mdl",
            width = 2, height = 1, stackable = false, max_stack = 1,
            weapon_class = "weapon_pistol", adapter = "swep",
            usable = "none", use_health = 0, sell_price = 400, sellable = true, enabled = true, sort = 40,
        },
        {
            id = "crowbar", name = "Crowbar", category = "Weapons", description = "A useful tool.",
            model = "models/weapons/w_crowbar.mdl",
            width = 2, height = 1, stackable = false, max_stack = 1,
            weapon_class = "weapon_crowbar", adapter = "swep",
            usable = "none", use_health = 0, sell_price = 150, sellable = true, enabled = true, sort = 50,
        },
        {
            id = "pocket", name = "Pocket", category = "Gear",
            description = "Slot 2 tool: left-click pockets the aimed item and opens your inventory, right-click takes the last one out, R toggles the inventory. Required to access your inventory.",
            model = "models/props_c17/briefcase001a.mdl",
            width = 1, height = 1, stackable = false, max_stack = 1,
            weapon_class = "liferp_pocket", adapter = "swep",
            usable = "none", use_health = 0, sell_price = 0, sellable = false, enabled = true, sort = 60,
        },
        {
            id = "backpack", name = "Backpack", category = "Gear",
            description = "Equip it to carry a second 8x6 grid. Empty it before unequipping.",
            model = "models/props_c17/suitcase001a.mdl",
            width = 2, height = 2, stackable = false, max_stack = 1,
            weapon_class = "", adapter = "",
            usable = "none", use_health = 0, sell_price = 750, sellable = true, enabled = true, sort = 70,
            container_cols = 8, container_rows = 6,
        },
    },
    offers = {
        { id = "offer_bread", item_id = "bread", price = 25, quantity = 1, enabled = true, sort = 10 },
        { id = "offer_water", item_id = "water", price = 15, quantity = 1, enabled = true, sort = 20 },
        { id = "offer_medkit", item_id = "medkit", price = 120, quantity = 1, enabled = true, sort = 30 },
        { id = "offer_pistol", item_id = "pistol", price = 850, quantity = 1, enabled = true, sort = 40 },
        { id = "offer_crowbar", item_id = "crowbar", price = 200, quantity = 1, enabled = true, sort = 50 },
        { id = "offer_backpack", item_id = "backpack", price = 1500, quantity = 1, enabled = true, sort = 60 },
    },
    doors = { overrides = {} },
    positions = { maps = {} },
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

function Schema.Defaults()
    return U.Copy(defaults)
end

function Schema.Normalize(payload)
    if type(payload) ~= "table" then return Schema.Defaults() end
    return merge(defaults, payload)
end

function Schema.GetEntry(key)
    return Schema.byKey[key]
end

local function failure(errors, key, message)
    errors[#errors + 1] = { key = key, message = message }
end

local function validateBasic(value, definition, errors)
    local kind = definition.type
    if kind == "string" or kind == "text" then
        if type(value) ~= "string" then failure(errors, definition.key, "Must be text.") return end
        if #value < (definition.min or 0) then failure(errors, definition.key, "Too short.") return end
        if #value > (definition.max or 100000) then failure(errors, definition.key, "Too long.") return end
        if definition.min and #value == 0 and definition.min > 0 then failure(errors, definition.key, "Required.") end
        if U.HasControlCharacters(value) and kind ~= "text" then failure(errors, definition.key, "Contains control characters.") end
    elseif kind == "int" then
        if not U.IsInteger(value) then failure(errors, definition.key, "Must be an integer.") return end
        if definition.min ~= nil and value < definition.min then failure(errors, definition.key, "Below minimum.") end
        if definition.max ~= nil and value > definition.max then failure(errors, definition.key, "Above maximum.") end
    elseif kind == "number" then
        if not U.IsFiniteNumber(value) then failure(errors, definition.key, "Must be a finite number.") return end
        if definition.min ~= nil and value < definition.min then failure(errors, definition.key, "Below minimum.") end
        if definition.max ~= nil and value > definition.max then failure(errors, definition.key, "Above maximum.") end
    elseif kind == "bool" then
        if type(value) ~= "boolean" then failure(errors, definition.key, "Must be true or false.") end
    elseif kind == "enum" then
        local valid = false
        for _, option in ipairs(definition.values or {}) do
            if value == option then valid = true break end
        end
        if not valid then failure(errors, definition.key, "Invalid option.") end
    elseif kind == "stringlist" then
        if type(value) ~= "table" then failure(errors, definition.key, "Must be a list.") return end
        if #value < (definition.minItems or 0) then failure(errors, definition.key, "Too few entries.") end
        if #value > (definition.maxItems or 1000) then failure(errors, definition.key, "Too many entries.") end
        local seen = {}
        for index, item in ipairs(value) do
            if type(item) ~= "string" then failure(errors, definition.key, "Entry " .. index .. " must be text.") break end
            local length = #item
            if length < (definition.itemMin or 1) or length > (definition.itemMax or 100) then
                failure(errors, definition.key, "Entry " .. index .. " has an invalid length.")
                break
            end
            if U.HasControlCharacters(item) then failure(errors, definition.key, "Entry " .. index .. " has control characters.") break end
            if seen[item] then failure(errors, definition.key, "Duplicate entry: " .. item) break end
            seen[item] = true
        end
    end
end

local knownCapabilities = {
    ["police.arrest"] = true,
    ["players.heal"] = true,
    ["sandbox.build"] = true,
}

local function validateJobs(jobs, errors)
    if type(jobs) ~= "table" or #jobs == 0 then
        failure(errors, "jobs", "At least one job is required.")
        return
    end
    if #jobs > 64 then failure(errors, "jobs", "Too many jobs (maximum 64).") end
    local seen = {}
    for index, job in ipairs(jobs) do
        local prefix = "jobs[" .. index .. "]"
        if type(job) ~= "table" then failure(errors, prefix, "Job must be a table.") else
            if type(job.id) ~= "string" or not job.id:match("^[a-z][a-z0-9_%-]*$") then
                failure(errors, prefix .. ".id", "Use lowercase letters, digits, _ or -.")
            elseif seen[job.id] then
                failure(errors, prefix .. ".id", "Duplicate job id: " .. job.id)
            else
                seen[job.id] = true
            end
            if type(job.name) ~= "string" or #U.Trim(job.name) < 1 or #job.name > 48 then
                failure(errors, prefix .. ".name", "Name must be 1-48 characters.")
            end
            if job.description ~= nil and (type(job.description) ~= "string" or #job.description > 256) then
                failure(errors, prefix .. ".description", "Description must be text (maximum 256).")
            end
            if not U.IsInteger(job.salary) or job.salary < 0 or job.salary > 1000000 then
                failure(errors, prefix .. ".salary", "Salary must be an integer between 0 and 1,000,000.")
            end
            if not U.IsInteger(job.max) or job.max < 0 or job.max > 500 then
                failure(errors, prefix .. ".max", "Slot limit must be an integer between 0 and 500.")
            end
            if job.sort ~= nil and (not U.IsInteger(job.sort) or job.sort < 0 or job.sort > 100000) then
                failure(errors, prefix .. ".sort", "Sort must be a non-negative integer.")
            end
            if job.color ~= nil then
                if type(job.color) ~= "table" or #job.color ~= 3 then
                    failure(errors, prefix .. ".color", "Color must be {r, g, b}.")
                else
                    for channel = 1, 3 do
                        local value = job.color[channel]
                        if not U.IsInteger(value) or value < 0 or value > 255 then
                            failure(errors, prefix .. ".color", "Color channels must be integers from 0 to 255.")
                            break
                        end
                    end
                end
            end
            if job.capabilities ~= nil then
                if type(job.capabilities) ~= "table" then
                    failure(errors, prefix .. ".capabilities", "Capabilities must be a list.")
                else
                    local caps = {}
                    for _, capability in ipairs(job.capabilities) do
                        if type(capability) ~= "string" or not knownCapabilities[capability] then
                            failure(errors, prefix .. ".capabilities", "Unknown capability: " .. tostring(capability))
                        elseif caps[capability] then
                            failure(errors, prefix .. ".capabilities", "Duplicate capability: " .. capability)
                        else
                            caps[capability] = true
                        end
                    end
                end
            end
        end
    end
end

local function validateItems(items, errors, options)
    if type(items) ~= "table" then failure(errors, "items", "Items must be a list.") return end
    if #items > 500 then failure(errors, "items", "Too many items (maximum 500).") end
    local seen = {}
    for index, item in ipairs(items) do
        local prefix = "items[" .. index .. "]"
        if type(item) ~= "table" then failure(errors, prefix, "Item must be a table.") else
            if type(item.id) ~= "string" or not item.id:match("^[a-z][a-z0-9_%-]*$") then
                failure(errors, prefix .. ".id", "Use lowercase letters, digits, _ or -.")
            elseif seen[item.id] then
                failure(errors, prefix .. ".id", "Duplicate item id: " .. item.id)
            else
                seen[item.id] = true
            end
            if type(item.name) ~= "string" or #U.Trim(item.name) < 1 or #item.name > 64 then
                failure(errors, prefix .. ".name", "Name must be 1-64 characters.")
            end
            if type(item.category) ~= "string" or #item.category < 1 or #item.category > 32 then
                failure(errors, prefix .. ".category", "Category must be 1-32 characters.")
            end
            if item.description ~= nil and (type(item.description) ~= "string" or #item.description > 256) then
                failure(errors, prefix .. ".description", "Description must be text (maximum 256).")
            end
            if type(item.model) ~= "string" or item.model == "" or #item.model > 256 then
                failure(errors, prefix .. ".model", "Model path is required.")
            end
            if not U.IsInteger(item.width) or item.width < 1 or item.width > 8 then
                failure(errors, prefix .. ".width", "Width must be 1-8.")
            end
            if not U.IsInteger(item.height) or item.height < 1 or item.height > 8 then
                failure(errors, prefix .. ".height", "Height must be 1-8.")
            end
            if type(item.stackable) ~= "boolean" then
                failure(errors, prefix .. ".stackable", "Stackable must be true or false.")
            end
            local maxStack = U.ToInt(item.max_stack, 1, 999)
            if not maxStack then failure(errors, prefix .. ".max_stack", "Max stack must be 1-999.") end
            if item.stackable == false and maxStack ~= nil and maxStack ~= 1 then
                failure(errors, prefix .. ".max_stack", "Non-stackable items must use max_stack 1.")
            end
            if item.weapon_class ~= nil and type(item.weapon_class) ~= "string" then
                failure(errors, prefix .. ".weapon_class", "Weapon class must be text.")
            end
            if type(item.weapon_class) == "string" and item.weapon_class ~= "" then
                if options.hasWeapon and not options.hasWeapon(item.weapon_class) then
                    failure(errors, prefix .. ".weapon_class", "Installed weapon class not found: " .. item.weapon_class)
                end
            end
            if item.adapter ~= nil and type(item.adapter) ~= "string" then
                failure(errors, prefix .. ".adapter", "Adapter must be text.")
            end
            if item.usable ~= nil and not Enums.Is(Enums.ItemUse, item.usable) then
                failure(errors, prefix .. ".usable", "Invalid use action.")
            end
            if item.use_health ~= nil and (not U.IsInteger(item.use_health) or item.use_health < 0 or item.use_health > 1000) then
                failure(errors, prefix .. ".use_health", "Healing amount must be 0-1000.")
            end
            if item.sell_price ~= nil and (not U.IsInteger(item.sell_price) or item.sell_price < 0 or item.sell_price > 1000000000) then
                failure(errors, prefix .. ".sell_price", "Sell price must be a non-negative integer.")
            end
            if item.sellable ~= nil and type(item.sellable) ~= "boolean" then
                failure(errors, prefix .. ".sellable", "Sellable must be true or false.")
            end
            if item.enabled ~= nil and type(item.enabled) ~= "boolean" then
                failure(errors, prefix .. ".enabled", "Enabled must be true or false.")
            end
            if item.sort ~= nil and (not U.IsInteger(item.sort) or item.sort < 0 or item.sort > 100000) then
                failure(errors, prefix .. ".sort", "Sort must be a non-negative integer.")
            end
            local containerCols = item.container_cols == nil and 0 or item.container_cols
            local containerRows = item.container_rows == nil and 0 or item.container_rows
            if not U.IsInteger(containerCols) or containerCols < 0 or containerCols > 12 then
                failure(errors, prefix .. ".container_cols", "Container columns must be 0-12 (0 = not a container).")
            end
            if not U.IsInteger(containerRows) or containerRows < 0 or containerRows > 12 then
                failure(errors, prefix .. ".container_rows", "Container rows must be 0-12 (0 = not a container).")
            end
            if (containerCols > 0) ~= (containerRows > 0) then
                failure(errors, prefix .. ".container_cols", "Container columns and rows must both be set or both be 0.")
            end
        end
    end
end

local function validateOffers(offers, items, errors)
    if type(offers) ~= "table" then failure(errors, "offers", "Offers must be a list.") return end
    if #offers > 500 then failure(errors, "offers", "Too many offers (maximum 500).") end
    local byId = U.IndexById(items)
    local seen = {}
    for index, offer in ipairs(offers) do
        local prefix = "offers[" .. index .. "]"
        if type(offer) ~= "table" then failure(errors, prefix, "Offer must be a table.") else
            if type(offer.id) ~= "string" or not offer.id:match("^[a-z][a-z0-9_%-]*$") then
                failure(errors, prefix .. ".id", "Use lowercase letters, digits, _ or -.")
            elseif seen[offer.id] then
                failure(errors, prefix .. ".id", "Duplicate offer id: " .. offer.id)
            else
                seen[offer.id] = true
            end
            local item = byId[offer.item_id]
            if not item then
                failure(errors, prefix .. ".item_id", "Unknown item: " .. tostring(offer.item_id))
            end
            if not U.IsInteger(offer.price) or offer.price < 0 or offer.price > 1000000000 then
                failure(errors, prefix .. ".price", "Price must be a non-negative integer.")
            end
            if offer.quantity ~= nil and (not U.IsInteger(offer.quantity) or offer.quantity < 1 or offer.quantity > 100) then
                failure(errors, prefix .. ".quantity", "Quantity must be 1-100.")
            end
            if offer.enabled ~= nil and type(offer.enabled) ~= "boolean" then
                failure(errors, prefix .. ".enabled", "Enabled must be true or false.")
            end
            if offer.sort ~= nil and (not U.IsInteger(offer.sort) or offer.sort < 0 or offer.sort > 100000) then
                failure(errors, prefix .. ".sort", "Sort must be a non-negative integer.")
            end
            if offer.enabled ~= false and item and item.enabled == false then
                failure(errors, prefix .. ".item_id", "An enabled offer cannot reference a disabled item.")
            end
        end
    end
end

local function validateDoors(doors, errors)
    if type(doors) ~= "table" or type(doors.overrides) ~= "table" then
        failure(errors, "doors.overrides", "Door overrides must be a table.")
        return
    end
    local count = 0
    for map, overrides in pairs(doors.overrides) do
        if type(map) ~= "string" or #map < 1 or #map > 128 then
            failure(errors, "doors.overrides", "Map names must be strings.")
            break
        end
        if type(overrides) ~= "table" then
            failure(errors, "doors.overrides." .. map, "Overrides must be a table.")
            break
        end
        for key, price in pairs(overrides) do
            count = count + 1
            if count > 5000 then
                failure(errors, "doors.overrides", "Too many door overrides (maximum 5000).")
                break
            end
            if type(key) ~= "string" or #key < 8 or #key > 128 then
                failure(errors, "doors.overrides." .. map, "Door keys must be 8-128 characters.")
            end
            if not U.IsInteger(price) or price < 0 or price > 10000000 then
                failure(errors, "doors.overrides." .. map .. "." .. key, "Price must be an integer from 0 to 10,000,000.")
            end
        end
    end
end

local positionKeys = { spawn = true, jail = true, release = true }

local function validVector(vector, key, errors, label)
    if type(vector) ~= "table" then
        failure(errors, key, label .. " must be a table.")
        return false
    end
    for _, axis in ipairs({ "x", "y", "z" }) do
        if not U.IsFiniteNumber(vector[axis]) then
            failure(errors, key, label .. "." .. axis .. " must be a finite number.")
            return false
        end
    end
    return true
end

local function validatePositions(positions, errors)
    if type(positions) ~= "table" or type(positions.maps) ~= "table" then
        failure(errors, "positions.maps", "Map positions must be a table.")
        return
    end
    local mapCount = 0
    for mapName, definitions in pairs(positions.maps) do
        mapCount = mapCount + 1
        if mapCount > 200 then
            failure(errors, "positions.maps", "Too many maps (maximum 200).")
            break
        end
        if type(mapName) ~= "string" or #mapName < 1 or #mapName > 128 then
            failure(errors, "positions.maps", "Map names must be strings.")
            break
        end
        if type(definitions) ~= "table" then
            failure(errors, "positions.maps." .. mapName, "Map positions must be a table.")
        else
            for key, definition in pairs(definitions) do
                local prefix = "positions.maps." .. mapName .. "." .. tostring(key)
                if not positionKeys[key] then
                    failure(errors, prefix, "Only spawn, jail and release are supported.")
                elseif type(definition) ~= "table" then
                    failure(errors, prefix, "Position must be a table.")
                else
                    if not validVector(definition.pos, prefix .. ".pos", errors, "pos") then
                        -- Failure already recorded.
                    end
                    if definition.ang ~= nil then
                        if type(definition.ang) ~= "table"
                            or not U.IsFiniteNumber(definition.ang.p)
                            or not U.IsFiniteNumber(definition.ang.y)
                            or not U.IsFiniteNumber(definition.ang.r) then
                            failure(errors, prefix .. ".ang", "ang must contain finite p, y and r.")
                        end
                    end
                end
            end
        end
    end
end

function Schema.Validate(payload, options)
    options = options or {}
    local errors, warnings = {}, {}

    if type(payload) ~= "table" then
        return { ok = false, errors = { { key = "", message = "Configuration must be a table." } } }
    end

    payload = Schema.Normalize(payload)

    for _, definition in ipairs(Schema.entries) do
        if definition.type ~= "jobs" and definition.type ~= "items" and definition.type ~= "offers"
            and definition.type ~= "doors" and definition.type ~= "positions" then
            validateBasic(U.GetPath(payload, definition.key), definition, errors)
        end
    end

    validateJobs(payload.jobs, errors)
    validateItems(payload.items, errors, options)
    validateOffers(payload.offers, payload.items, errors)
    validateDoors(payload.doors, errors)
    validatePositions(payload.positions, errors)

    local jobs = U.IndexById(payload.jobs)
    if not jobs[payload.general.default_job] then
        failure(errors, "general.default_job", "Default job does not exist in the jobs list.")
    end

    if payload.general.starting_money > payload.economy.max_balance then
        failure(errors, "general.starting_money", "Starting money cannot exceed the maximum balance.")
    end

    local bagCells = (payload.inventory.bag_cols or 0) * (payload.inventory.bag_rows or 0)
    if bagCells < 4 then failure(errors, "inventory.bag_cols", "Bag grid is too small.") end
    local confiscatedCells = (payload.inventory.confiscated_cols or 0) * (payload.inventory.confiscated_rows or 0)
    if confiscatedCells < 4 then failure(errors, "inventory.confiscated_cols", "Confiscated grid is too small.") end

    if payload.offers and #payload.offers == 0 then
        warnings[#warnings + 1] = { key = "offers", message = "The shop has no offers." }
    end

    if #errors > 0 then
        return { ok = false, errors = errors, warnings = warnings }
    end
    return { ok = true, warnings = warnings, payload = payload }
end

function Schema.SanitizePublic(payload)
    local public = {}
    for _, definition in ipairs(Schema.entries) do
        if definition.public then
            U.SetPath(public, definition.key, U.Copy(U.GetPath(payload, definition.key)))
        end
    end
    return public
end

function Schema.ChangedKeys(previous, current)
    local changes = {}
    for _, definition in ipairs(Schema.entries) do
        local before = U.GetPath(previous, definition.key)
        local after = U.GetPath(current, definition.key)
        if not U.DeepEqual(before, after) then
            changes[#changes + 1] = { key = definition.key, label = definition.label }
        end
    end
    return changes
end
