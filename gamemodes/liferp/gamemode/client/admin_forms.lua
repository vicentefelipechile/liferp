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
    { "reward_items", "Reward items", "list", "items" },
}
Shared.CATEGORY_FIELDS = {
    { "id", "Stable identifier", "id", nil, "Identifier used by this category everywhere it is referenced." },
    { "name", "Name", "string", nil, "Display name in menus." },
    { "color", "Category color", "color", nil, "Accent color shown in menus." },
    { "enabled", "Enabled / offered", "bool", nil, "Whether players can see this category." },
    { "sort", "Display order", "number", nil, "Lower shows first." },
    { "min_playtime_minutes", "Minimum playtime (minutes)", "number", nil, "Playtime needed to see this category." },
    { "jobs", "Allowed jobs (empty = everyone)", "list", "jobs", "Jobs that can access this category." },
    { "ranks", "Allowed ranks (empty = everyone)", "list", "ranks", "Ranks that can access this category." },
    { "member_jobs", "Jobs in this category", "list", "jobs", "Jobs shown as members of this category." },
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
    requirements = "Required items", reward_items = "Reward items", tools = "Tools", weapons = "Weapons",
    map_points = "Map points",
    container_cols = "Container columns", container_rows = "Container rows",
    weapon_class = "Weapon class", weapon_batch = "Weapon batch", max_stack = "Maximum stack",
    sell_price = "Sale value", use_health = "Health restored", use_sound = "Use sound", itemId = "Item",
    price = "Shop price", quantity = "Shop quantity", jobs = "Allowed jobs", purchasable = "Purchasable",
    place_class = "Place class", max_owned = "Max owned", vehicle_class = "Vehicle class",
    vehicle_script = "Vehicle script", usable = "Use action", adapter = "Adapter", category = "Category",
    sandbox_build = "Building", police_arrest = "Arrest", players_heal = "Healing",
}
Shared.ACTION_LABELS = {
    ["module.reload"] = "Module reloaded", ["config.publish"] = "Configuration published",
    ["config.revert"] = "Configuration restored", ["inventory.return"] = "Item returned to its owner",
    ["inventory.reconcile"] = "Pending inventory operations retried", ["economy.adjust"] = "Balance adjusted",
    ["police.arrest"] = "Character arrested",
    ["protection.cleanup"] = "Player props removed",
    ["place"] = "World point placed", ["remove"] = "World point removed",
    ["doors.buy"] = "Door bought", ["doors.lock"] = "Door lock changed",
    ["doors.forceUnlock"] = "Door forced open",
}
Shared.HIDDEN_DETAIL_KEYS = {
    id = true, itemId = true, item_id = true, nodeId = true,
    entityKey = true, key = true, steamid = true, steamId = true, characterId = true,
    x = true, y = true, z = true, map = true,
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
