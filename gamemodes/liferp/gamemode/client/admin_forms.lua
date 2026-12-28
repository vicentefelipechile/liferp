-- =========================================================================================================
-- LifeRP / client/admin_forms.lua
-- Admin forms category root: typed form field definitions and readable labels shared by form builders.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================


-- =========================================================================================================
-- Constants
-- =========================================================================================================

local AdminForms = LifeRP.Core.Extend("admin_forms")
local Shared = AdminForms.Shared



Shared.CAPABILITIES = {
    { "police.arrest", "Can arrest players" },
    { "police.chief", "Police chief powers" },
    { "players.heal", "Can heal players" },
    { "heists.rob", "Can rob and run heists" },
    { "radio.host", "Can host the radio station" },
    { "mayor.manage", "Mayor powers and laws" },
    { "hitman.contracts", "Can take hitman contracts" },
    { "agenda.edit", "Can edit the job agenda" },
}
Shared.JOB_TOOLS = {
    { "spawner", "Spawn props" },
    { "paint", "Paint props" },
    { "colour", "Color props" },
    { "material", "Material props" },
    { "remover", "Remove props" },
    { "physgun", "Physics gun" },
}
Shared.JOB_FIELDS = {
    { "id", "Stable identifier", "id" },
    { "name", "Name", "string" },
    { "description", "Description", "text" },
    { "model", "World model (optional, applied in game)", "string" },
    { "models", "Playermodel variants (empty = World model above)", "list", "models" },
    { "salary", "Salary", "number" },
    { "weapons", "Weapons (weapon classes)", "list", "weapon_classes" },
    { "max", "Maximum players (0 = unlimited)", "number" },
    { "sort", "Display order", "number" },
    { "color", "Job color", "color" },
    { "enabled", "Enabled / offered", "bool" },
    { "capabilities", "Registered activities (capabilities)", "capabilities" },
    { "requirements", "Required items (requirements)", "list", "items" },
    { "map_points", "Map points", "list", "map_points" },
    { "tools", "Tools", "list", "tools" },
    { "accesses", "Accesses (configured door keys)", "list", "accesses" },
    { "reward_items", "Reward items", "list", "items" },
}
Shared.ITEM_FIELDS = {
    { "id", "Stable identifier", "id", nil, "Identifier used everywhere this item is referenced." },
    { "name", "Name", "string", nil, "Display name shown to players." },
    { "category", "Category", "string", nil, "Shop grouping label for this item." },
    { "description", "Description", "text", nil, "Text shown to players in menus." },
    { "model", "World model", "string", nil, "World model path (.mdl) of the item." },
    { "width", "Bag width (cells)", "number", nil, "Width inside the bag grid." },
    { "height", "Bag height (cells)", "number", nil, "Height inside the bag grid." },
    { "container_cols", "Container columns granted while equipped (0 = none)", "number", nil, "Extra storage columns while equipped." },
    { "container_rows", "Container rows granted while equipped (0 = none)", "number", nil, "Extra storage rows while equipped." },
    { "stackable", "Allow stacking", "bool", nil, "Whether copies stack into one pile." },
    { "max_stack", "Maximum items per stack (1 if stacking is off)", "number", nil, "Units per stack." },
    { "weapon_class", "Installed weapon class (optional)", "string", nil, "Weapon class given while equipped (empty = no weapon)." },
    { "weapon_batch", "Deliver and store as a weapon batch", "bool", nil, "Drops as a shipment instead of a loose weapon." },
    { "adapter", "Weapon adapter", "choice", { { "", "None" }, { "swep", "Native / scripted weapon" } }, "How the equipped weapon object is created." },
    { "usable", "Use action", "choice", { { "none", "No use action" }, { "heal", "Restore health" }, { "place", "Place in the world" }, { "armor", "Equip armor" }, { "letter", "Read letter" } }, "Action when the item is used." },
    { "use_health", "Health restored", "number", nil, "Health restored on use (0 = none)." },
    { "use_sound", "Sound played on use (path under sound/, empty for none)", "string", nil, "Sound played when the item is used." },
    { "sellable", "Allow selling", "bool", nil, "Whether players can sell it back." },
    { "purchasable", "Allow buying in the shop", "bool", nil, "Whether it appears in the shop." },
    { "sell_price", "Sale value", "number", nil, "Buyback price paid to the player." },
    { "enabled", "Available", "bool", nil, "Whether the item exists in game." },
    { "sort", "Display order", "number", nil, "Lower shows first." },
}
Shared.OFFER_FIELDS = {
    { "id", "Stable identifier", "id", nil, "Identifier used by this offer everywhere it is referenced." },
    { "item_id", "Item", "item", nil, "Item delivered when a player buys this offer." },
    { "price", "Purchase price", "number", nil, "Price the buyer pays, in server currency." },
    { "quantity", "Quantity delivered", "number", nil, "Units of the item delivered per purchase." },
    { "enabled", "Available in the shop", "bool", nil, "Whether players can buy this offer." },
    { "sort", "Display order", "number", nil, "Lower shows first." },
}
Shared.CATEGORY_FIELDS = {
    { "id", "Stable identifier", "id", nil, "Identifier used by this category everywhere it is referenced." },
    { "name", "Name", "string", nil, "Display name in menus." },
    { "color", "Category color", "color", nil, "Accent color shown in menus." },
    { "enabled", "Enabled / offered", "bool", nil, "Whether players can see this category." },
    { "sort", "Display order", "number", nil, "Lower shows first." },
    { "price_percent", "Price percent (100 = full price)", "number", nil, "Price multiplier for this category." },
    { "min_playtime_minutes", "Minimum playtime (minutes)", "number", nil, "Playtime needed to see this category." },
    { "jobs", "Allowed jobs (empty = everyone)", "list", "jobs", "Jobs that can access this category." },
    { "ranks", "Allowed ranks (empty = everyone)", "list", "ranks", "Ranks that can access this category." },
    { "weapons", "Weapons in this category", "list", "weapons", "Weapon items listed here." },
    { "member_jobs", "Jobs in this category", "list", "jobs", "Jobs shown as members of this category." },
    { "entities", "Entities in this category", "list", "entities", "Entity items listed here." },
}
Shared.DOOR_FIELDS = {
    { "map", "Map", "id", nil, "Map this door belongs to." },
    { "key", "Door identifier", "id", nil, "Unique key of the door on this map." },
    { "price", "Purchase price", "number", nil, "Price to unlock this door." },
}
Shared.POSITION_FIELDS = {
    { "map", "Map", "id", nil, "Map this position belongs to." },
    { "kind", "Location", "location", { { "spawn", "Player spawn" }, { "jail", "Jail" }, { "release", "Release" } }, "What this position is used for." },
    { "x", "Position X", "number", nil, "World X coordinate." },
    { "y", "Position Y", "number", nil, "World Y coordinate." },
    { "z", "Position Z", "number", nil, "World Z coordinate." },
    { "pitch", "Pitch", "number", nil, "View pitch in degrees." },
    { "yaw", "Yaw", "number", nil, "View yaw in degrees." },
    { "roll", "Roll", "number", nil, "View roll in degrees." },
}
Shared.DETAIL_LABELS = {
    id = "Identifier", item_id = "Item", version = "Version", generation = "Reload number",
    ok = "Completed successfully", error = "Failure", message = "Message", code = "Error",
    baseRevision = "Previous revision", revertedFrom = "Restored revision", changes = "Changed settings",
    delta = "Balance adjustment", reason = "Reason", removed = "Props removed", recordId = "Arrest record",
    map = "Map", key = "Door", name = "Name", salary = "Salary", max = "Maximum players",
    sort = "Display order", capabilities = "Job permissions", color = "Color", enabled = "Available",
    requirements = "Required items", reward_items = "Reward items", tools = "Tools", accesses = "Accesses", weapons = "Weapons",
    map_points = "Map points",
    container_cols = "Container columns", container_rows = "Container rows",
    weapon_class = "Weapon class", weapon_batch = "Weapon batch", max_stack = "Maximum stack",
    sell_price = "Sale value", use_health = "Health restored", use_sound = "Use sound", itemId = "Item",
    sandbox_build = "Building", police_arrest = "Arrest", players_heal = "Healing",
}
Shared.ACTION_LABELS = {
    ["module.reload"] = "Module reloaded", ["config.publish"] = "Configuration published",
    ["config.revert"] = "Configuration restored", ["inventory.return"] = "Item returned to its owner",
    ["inventory.reconcile"] = "Pending inventory operations retried", ["economy.adjust"] = "Balance adjusted",
    ["properties.release"] = "Property released", ["police.arrest"] = "Character arrested",
    ["protection.cleanup"] = "Player props removed",
    ["place"] = "World point placed", ["remove"] = "World point removed",
    ["buyer.place"] = "Buyer placed", ["collection.place"] = "Resource placed",
    ["zones.publish"] = "Zones published", ["properties.sell"] = "Property sold",
    ["properties.rent"] = "Property rented", ["radio.placeScreen"] = "Radio screen placed",
    ["radio.removeScreen"] = "Radio screen removed",
}
Shared.HIDDEN_DETAIL_KEYS = {
    id = true, itemId = true, item_id = true, nodeId = true, buyerId = true,
    entityKey = true, key = true, steamid = true, steamId = true, characterId = true,
    x = true, y = true, z = true, map = true, offerId = true, categoryId = true,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================


-- =========================================================================================================
-- Registration
-- =========================================================================================================

AdminForms.Init(function(ctx)
    ctx.SetService(Shared)
end)
