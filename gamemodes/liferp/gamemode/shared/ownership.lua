-- =========================================================================================================
-- LifeRP / shared/ownership.lua
-- Ownership category root: NetworkVar-backed owner metadata for protected entities and doors on both realms.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Ownership = LifeRP.Core.Extend("ownership")
local Shared = Ownership.Shared

local OWNER_VAR = "LifeRPOwner"
local DOOR_OWNER_VAR = "LifeRPDoorOwner"
local DOOR_LOCKED_VAR = "LifeRPDoorLocked"
local DOOR_TITLE_VAR = "LifeRPDoorTitle"
local DOOR_ACCESS_VAR = "LifeRPDoorAccess"
local DOOR_PRICE_VAR = "LifeRPDoorPrice"
local STRING_SLOT_COUNT = 4
local BOOL_SLOT_COUNT = 32
local INT_SLOT_COUNT = 32
local FIELD_SEPARATOR = "\n"
local NEWLINE_PATTERN = "[\r\n]"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function freeSlot(ent, typeName, count)
    for slot = 0, count - 1 do
        if not ent:IsDTVarSlotUsed(typeName, slot) then return slot end
    end
    return nil
end

local function ensureVar(ent, typeName, varName)
    if ent["Get" .. varName] then return true end
    -- Engine props have no ENT:SetupDataTables, so install the DataTable before declaring the var.
    if not ent.DTVar then ent:InstallDataTable() end
    local count = STRING_SLOT_COUNT
    if typeName == "Bool" then count = BOOL_SLOT_COUNT end
    if typeName == "Int" then count = INT_SLOT_COUNT end
    local slot = freeSlot(ent, typeName, count)
    if slot == nil then return false end
    ent:NetworkVar(typeName, slot, varName)
    return true
end

local function encodeOwner(steamid, name)
    return tostring(steamid) .. FIELD_SEPARATOR .. string.gsub(name, NEWLINE_PATTERN, " ")
end

local function decodeOwner(value)
    if value == "" then return nil end
    local steamid, name = string.match(value, "^([^\n]*)\n(.*)$")
    if steamid == nil or steamid == "" then return nil end
    return { steamid = steamid, name = name }
end

local function setVar(ent, typeName, varName, value)
    if not ensureVar(ent, typeName, varName) then return false end
    ent["Set" .. varName](ent, value)
    return true
end

local function getVar(ent, typeName, varName)
    if not ensureVar(ent, typeName, varName) then return nil end
    return ent["Get" .. varName](ent)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function Shared.SetOwner(ent, steamid, name)
    return setVar(ent, "String", OWNER_VAR, encodeOwner(steamid, name))
end

function Shared.GetOwner(ent)
    return decodeOwner(getVar(ent, "String", OWNER_VAR))
end

function Shared.SetDoorOwner(ent, steamid, name)
    return setVar(ent, "String", DOOR_OWNER_VAR, encodeOwner(steamid, name))
end

function Shared.GetDoorOwner(ent)
    return decodeOwner(getVar(ent, "String", DOOR_OWNER_VAR))
end

function Shared.SetDoorLocked(ent, locked)
    return setVar(ent, "Bool", DOOR_LOCKED_VAR, locked)
end

function Shared.GetDoorLocked(ent)
    return getVar(ent, "Bool", DOOR_LOCKED_VAR)
end

function Shared.SetDoorTitle(ent, title)
    return setVar(ent, "String", DOOR_TITLE_VAR, tostring(title))
end

function Shared.GetDoorTitle(ent)
    return getVar(ent, "String", DOOR_TITLE_VAR)
end

function Shared.SetDoorAccess(ent, list)
    return setVar(ent, "String", DOOR_ACCESS_VAR, util.TableToJSON(list))
end

function Shared.GetDoorAccess(ent)
    local encoded = getVar(ent, "String", DOOR_ACCESS_VAR)
    if encoded == nil or encoded == "" then return {} end
    local decoded = util.JSONToTable(encoded)
    if type(decoded) ~= "table" then return {} end
    return decoded
end

function Shared.SetDoorPrice(ent, price)
    return setVar(ent, "Int", DOOR_PRICE_VAR, math.floor(tonumber(price) or 0))
end

function Shared.GetDoorPrice(ent)
    return getVar(ent, "Int", DOOR_PRICE_VAR) or 0
end

Shared.OWNER_VAR = OWNER_VAR
Shared.DOOR_OWNER_VAR = DOOR_OWNER_VAR
Shared.DOOR_LOCKED_VAR = DOOR_LOCKED_VAR
Shared.DOOR_TITLE_VAR = DOOR_TITLE_VAR
Shared.DOOR_ACCESS_VAR = DOOR_ACCESS_VAR
Shared.DOOR_PRICE_VAR = DOOR_PRICE_VAR
Shared.FIELD_SEPARATOR = FIELD_SEPARATOR

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Ownership.Init(function(ctx)
    ctx.SetService(Shared)
end)
