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
    { "players.heal", "Can heal players" },
    { "radio.host", "Can host the radio station" },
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
    { "id", "Stable identifier", "id" },
    { "name", "Name", "string" },
    { "category", "Category", "string" },
    { "description", "Description", "text" },
    { "model", "World model", "string" },
    { "width", "Bag width (cells)", "number" },
    { "height", "Bag height (cells)", "number" },
    { "container_cols", "Container columns granted while equipped (0 = none)", "number" },
    { "container_rows", "Container rows granted while equipped (0 = none)", "number" },
    { "stackable", "Allow stacking", "bool" },
    { "max_stack", "Maximum items per stack (1 if stacking is off)", "number" },
    { "weapon_class", "Installed weapon class (optional)", "string" },
    { "weapon_batch", "Deliver and store as a weapon batch", "bool" },
    { "adapter", "Weapon adapter", "choice", { { "", "None" }, { "swep", "Native / scripted weapon" } } },
    { "usable", "Use action", "choice", { { "none", "No use action" }, { "heal", "Restore health" }, { "place", "Place in the world" } } },
    { "use_health", "Health restored", "number" },
    { "use_sound", "Sound played on use (path under sound/, empty for none)", "string" },
    { "sellable", "Allow selling", "bool" },
    { "purchasable", "Allow buying in the shop", "bool" },
    { "sell_price", "Sale value", "number" },
    { "enabled", "Available", "bool" },
    { "sort", "Display order", "number" },
}
Shared.OFFER_FIELDS = {
    { "id", "Stable identifier", "id" },
    { "item_id", "Item", "item" },
    { "price", "Purchase price", "number" },
    { "quantity", "Quantity delivered", "number" },
    { "enabled", "Available in the shop", "bool" },
    { "sort", "Display order", "number" },
}
Shared.CATEGORY_FIELDS = {
    { "id", "Stable identifier", "id" },
    { "name", "Name", "string" },
    { "color", "Category color", "color" },
    { "enabled", "Enabled / offered", "bool" },
    { "sort", "Display order", "number" },
    { "price_percent", "Price percent (100 = full price)", "number" },
    { "min_playtime_minutes", "Minimum playtime (minutes)", "number" },
    { "jobs", "Allowed jobs (empty = everyone)", "list", "jobs" },
    { "ranks", "Allowed ranks (empty = everyone)", "list", "ranks" },
    { "weapons", "Weapons in this category", "list", "weapons" },
    { "member_jobs", "Jobs in this category", "list", "jobs" },
    { "entities", "Entities in this category", "list", "entities" },
}
Shared.DOOR_FIELDS = {
    { "map", "Map", "id" }, { "key", "Door identifier", "id" }, { "price", "Purchase price", "number" },
}
Shared.POSITION_FIELDS = {
    { "map", "Map", "id" },
    { "kind", "Location", "location", { { "spawn", "Player spawn" }, { "jail", "Jail" }, { "release", "Release" } } },
    { "x", "Position X", "number" }, { "y", "Position Y", "number" }, { "z", "Position Z", "number" },
    { "pitch", "Pitch", "number" }, { "yaw", "Facing direction", "number" }, { "roll", "Roll", "number" },
}
Shared.DETAIL_LABELS = {
    id = "Identifier", item_id = "Item", version = "Version", generation = "Reload number",
    ok = "Completed successfully", error = "Failure", message = "Message", code = "Error",
    baseRevision = "Previous revision", revertedFrom = "Restored revision", changes = "Changed settings",
    delta = "Balance adjustment", reason = "Reason", removed = "Props removed", recordId = "Arrest record",
    map = "Map", key = "Door", name = "Name", salary = "Salary", max = "Maximum players",
    sort = "Display order", capabilities = "Job permissions", color = "Color", enabled = "Available",
    requirements = "Required items", reward_items = "Reward items", tools = "Tools", accesses = "Accesses",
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
