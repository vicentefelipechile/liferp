-- =========================================================================================================
-- LifeRP / shared/base/enums.lua
-- Central, immutable-by-convention enums. Use these instead of loose strings.
-- =========================================================================================================

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local EnumsNode = LifeRP.Core.Extend("base").To("enums")

LifeRP.Enums = LifeRP.Enums or {}
LifeRP.Internal = LifeRP.Internal or {}

local Enums = LifeRP.Enums
local names = {}
local defined = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function enumError(name, key)
    error(string.format("Unknown value %q in enum %s", tostring(key), name), 2)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
function Enums.Define(name, values)
    if defined[name] then return defined[name] end
    assert(type(name) == "string" and name ~= "", "Enum name required")
    assert(type(values) == "table", "Enum values required")

    local enum = { __name = name }
    local list = {}
    local seen = {}

    for _, value in ipairs(values) do
        assert(type(value) == "string" and value ~= "", "Enum values must be non-empty strings")
        assert(not seen[value], "Duplicate enum value: " .. value)
        seen[value] = true
        list[#list + 1] = value
        local key = string.upper(value):gsub("[^%w]", "_")
        assert(enum[key] == nil, "Enum key collision: " .. key)
        enum[key] = value
    end

    enum.Values = list
    names[enum] = name
    defined[name] = enum
    Enums[name] = enum
    return enum
end

function Enums.Name(enum)
    return names[enum] or (type(enum) == "table" and enum.__name) or nil
end

function Enums.Is(enum, value)
    if type(enum) ~= "table" or type(value) ~= "string" or names[enum] == nil then return false end
    for _, candidate in ipairs(enum.Values or {}) do
        if candidate == value then return true end
    end
    return false
end

function Enums.Assert(enum, value, label)
    if not Enums.Is(enum, value) then
        error(string.format("%s must be a valid %s value, got %q", label or "value", Enums.Name(enum) or "enum", tostring(value)), 2)
    end
    return value
end

function Enums.ValuesCopy(enum)
    local copy = {}
    for i, value in ipairs(enum.Values or {}) do copy[i] = value end
    return copy
end

Enums.Define("Module", {
    "Core", "Storage", "Config", "Admin", "Players", "Inventory", "Economy",
    "Jobs", "Properties", "Protection", "Police", "Chat", "UI", "HUDStyles",
})

Enums.Define("Realm", { "shared", "server", "client" })

Enums.Define("InventoryLocation", { "grid", "equipment", "world", "recovery", "transit" })

Enums.Define("ContainerKind", { "bag", "pocket", "attached", "confiscated" })

Enums.Define("ItemUse", { "none", "heal", "place", "armor", "letter" })


Enums.Define("OperationStatus", { "pending", "done", "failed" })

Enums.Define("PoliceStatus", { "active", "released", "expired" })

Enums.Define("ChatChannel", { "ic", "ooc", "me", "ano" })

Enums.Define("ConfigRevisionStatus", { "active", "pending", "failed", "superseded", "orphaned", "invalid" })

Enums.Define("ShopStatus", { "open", "closed" })

Enums.Define("ContractStatus", { "open", "accepted", "completed", "canceled", "expired" })

Enums.Define("TradeStatus", { "open", "completed", "canceled", "expired" })

Enums.Define("CraftStatus", { "crafting", "claimable" })

Enums.Define("ZoneKind", { "property", "exclusion" })

Enums.Define("ZoneRole", { "spawn", "jail" })

Enums.Define("PositionKind", { "spawn", "jail", "release" })


local privileges = Enums.Define("Privilege", {
    "liferp.panel.view",
    "liferp.config.view",
    "liferp.config.edit",
    "liferp.config.publish",
    "liferp.config.import",
    "liferp.module.reload",
    "liferp.inventory.inspect",
    "liferp.inventory.repair",
    "liferp.economy.adjust",
    "liferp.audit.view",
    "liferp.properties.manage",
    "liferp.protection.bypass",
    "liferp.sandbox.build",
    "liferp.jobs.assign",
    "liferp.police.manage",
    "liferp.weapons.manage",
    "liferp.players.manage",
})

-- Short aliases: Privilege.PANEL_VIEW == "liferp.panel.view".
for _, value in ipairs(privileges.Values) do
    local short = value:gsub("^liferp%.", ""):upper():gsub("[^%w]", "_")
    privileges[short] = value
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================
EnumsNode.Init(function(ctx)
    ctx.SetService(Enums)
end)
