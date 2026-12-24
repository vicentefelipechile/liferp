-- =========================================================================================================
-- LifeRP / client/admin_forms/readable.lua
-- Human-readable detail, audit and item text for the admin panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local UI = LifeRP.UI
local Schema = LifeRP.ConfigSchema

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Readable = LifeRP.Core.Extend("admin_forms").To("readable")
local Shared = Readable.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function sortedKeys(value)
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end
local function detailLabel(key)
    local definition = Schema.GetEntry(tostring(key))
    if definition then return definition.label end
    key = tostring(key):match("([^%.]+)$") or key
    return Shared.DETAIL_LABELS[key] or tostring(key):gsub("_", " "):gsub("(%l)(%u)", "%1 %2")
end
function UI.AdminDetailText(value)
    if type(value) ~= "table" then return "No additional details." end
    local lines = {}
    local function append(record, indent)
        for _, key in ipairs(Shared.sortedKeys(record)) do
            if type(key) ~= "number" and Shared.HIDDEN_DETAIL_KEYS[key] then
                -- Skip internal identifiers and raw coordinates in the admin view.
            else
            local child = record[key]
            local label = type(key) == "number" and tostring(key) or Shared.detailLabel(key)
            if type(child) == "table" then
                if child.label and child.key then
                    lines[#lines + 1] = indent .. tostring(child.label)
                else
                    lines[#lines + 1] = indent .. label .. ":"
                    append(child, indent .. "  ")
                end
            else
                if type(child) == "boolean" then child = child and "Yes" or "No" end
                lines[#lines + 1] = indent .. label .. ": " .. tostring(child)
            end
            end
        end
    end
    append(value or {}, "")
    return #lines > 0 and table.concat(lines, "\n") or "No additional details."
end
function UI.AdminAuditTitle(entry)
    local action = Shared.ACTION_LABELS[entry.action] or Shared.detailLabel(entry.action)
    if entry.details and entry.details.ok == false then action = "Failed: " .. action end
    local details = entry.details or {}
    local name = details.name or details.itemName or details.label
    if type(name) == "string" and name ~= "" then return action .. "  ·  " .. name end
    return action
end
function UI.AdminItemText(data)
    local item, definition, character = data.item or {}, data.definition or {}, data.character or {}
    local locations = {
        grid = "In a bag or confiscated storage", equipment = "Equipped", world = "On the ground",
        transit = "Pending a world operation", recovery = "In recovery; an administrator can return it",
    }
    return string.format("Item: %s\nOwner: %s\nLocation: %s\nQuantity: %s%s",
        definition.name or item.definitionId or "Unknown item", character.name or item.characterId or "Unknown owner",
        locations[item.location] or item.location or "Unknown", tostring(item.quantity or 1),
        item.slot and ("\nEquipment: " .. item.slot) or "")
end

Shared.sortedKeys = sortedKeys
Shared.detailLabel = detailLabel

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Readable.Start(function(ctx)
end)
