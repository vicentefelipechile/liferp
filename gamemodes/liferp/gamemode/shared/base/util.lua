-- =========================================================================================================
-- LifeRP / shared/base/util.lua
-- Pure helpers shared by both realms. No game state lives here.
-- =========================================================================================================

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local Util = LifeRP.Core.Extend("base").To("util")

LifeRP.Internal = LifeRP.Internal or {}

local U = {}
LifeRP.Internal.Util = U

local NATIVE_WEAPONS = {
    weapon_pistol = true,
    weapon_crowbar = true,
    weapon_physgun = true,
    weapon_physcannon = true,
}

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
-- Engine weapons are not SWEPs and do not appear in weapons.Get.
function U.HasWeaponClass(class)
    if type(class) ~= "string" or class == "" then return false end
    if NATIVE_WEAPONS[class] then return true end
    if not weapons or type(weapons.Get) ~= "function" then return false end
    local ok, definition = pcall(weapons.Get, class)
    return ok and definition ~= nil
end

function U.Ok(data)
    return { ok = true, data = data }
end

function U.Err(code, message, fields)
    return {
        ok = false,
        error = {
            code = tostring(code or "error"),
            message = tostring(message or code or "Error"),
            fields = fields,
        },
    }
end

function U.Thrown(code, message, fields)
    local info = debug.getinfo(2, "Sl")
    local location = nil
    if info and info.source and info.source ~= "[C]" then
        location = { source = info.source, line = info.currentline or 0 }
    end
    return {
        liferp = true,
        code = tostring(code or "error"),
        message = tostring(message or "Error"),
        fields = fields,
        location = location,
    }
end

function U.IsThrown(value)
    return type(value) == "table" and value.liferp == true
end

function U.FromThrown(value)
    return U.Err(value.code, value.message, value.fields)
end

function U.Try(fn)
    local captured = nil
    local ok, result = xpcall(fn, function(err)
        local traceback = debug.traceback(tostring(err), 2)
        captured = { error = err, traceback = traceback }
        return captured
    end)
    if ok then
        if type(result) == "table" and result.ok ~= nil then return result end
        return U.Ok(result)
    end
    local err = captured and captured.error or result
    if U.IsThrown(err) then
        err.traceback = captured and captured.traceback or err.traceback
        return U.FromThrown(err)
    end
    local diagnostics = LifeRP.Core and LifeRP.Core.Diagnostics
    if diagnostics then
        diagnostics.Report("Util", "try_internal_error", tostring(err), {
            traceback = captured and captured.traceback or nil,
            expected = "U.Try callback returns a value or throws a structured U.Thrown error",
            found = type(err),
            help = "inspect the backtrace; the caller only receives internal_error",
        })
    end
    return U.Err("internal_error", U.Truncate(tostring(err), 300))
end

function U.Copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local copy = {}
    seen[value] = copy
    for k, v in pairs(value) do
        copy[U.Copy(k, seen)] = U.Copy(v, seen)
    end
    return copy
end

function U.DeepEqual(a, b)
    if a == b then return true end
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return false end
    for k, v in pairs(a) do
        if not U.DeepEqual(v, b[k]) then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end

function U.IsFiniteNumber(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function makeNumberCheck(value, valid)
    local check = { _numberCheck = true, value = value, valid = valid }

    local function oneArg(a, b)
        if a == check then return b end
        return a
    end

    local function twoArgs(a, b, c)
        if a == check then return b, c end
        return a, b
    end

    local function isValid()
        return valid == true
    end

    local function greaterThan(a, b)
        local limit = oneArg(a, b)
        return valid and U.IsFiniteNumber(limit) and value > limit
    end

    local function greaterOrEqual(a, b)
        local limit = oneArg(a, b)
        return valid and U.IsFiniteNumber(limit) and value >= limit
    end

    local function lessThan(a, b)
        local limit = oneArg(a, b)
        return valid and U.IsFiniteNumber(limit) and value < limit
    end

    local function lessOrEqual(a, b)
        local limit = oneArg(a, b)
        return valid and U.IsFiniteNumber(limit) and value <= limit
    end

    local function between(a, b, c)
        local min, max = twoArgs(a, b, c)
        return valid and U.IsFiniteNumber(min) and U.IsFiniteNumber(max)
            and value >= min and value <= max
    end

    local function equals(a, b)
        local target = oneArg(a, b)
        return valid and value == target
    end

    local function multipleOf(a, b)
        local divisor = oneArg(a, b)
        return valid and U.IsFiniteNumber(divisor) and divisor ~= 0 and value % divisor == 0
    end

    check.IsValid = isValid
    check.Valid = isValid
    check.GreaterThan = greaterThan
    check.AtLeast = greaterOrEqual
    check.GreaterThanOrEqual = greaterOrEqual
    check.LessThan = lessThan
    check.AtMost = lessOrEqual
    check.LessThanOrEqual = lessOrEqual
    check.Between = between
    check.InRange = between
    check.Equals = equals
    check.Equal = equals
    check.MultipleOf = multipleOf
    check.Positive = function() return valid and value > 0 end
    check.NonNegative = function() return valid and value >= 0 end
    check.Negative = function() return valid and value < 0 end
    check.NonPositive = function() return valid and value <= 0 end
    check.NonZero = function() return valid and value ~= 0 end
    return check
end

function U.IsInteger(value)
    local valid = U.IsFiniteNumber(value) and value == math.floor(value)
    return makeNumberCheck(value, valid)
end

function U.Clamp(value, min, max)
    if value < min then return min end
    if value > max then return max end
    return value
end

function U.ToInt(value, min, max)
    local number = tonumber(value)
    if not U.IsInteger(number).IsValid() then return nil end
    if min ~= nil and number < min then return nil end
    if max ~= nil and number > max then return nil end
    return number
end

function U.ToNumber(value, min, max)
    local number = tonumber(value)
    if not U.IsFiniteNumber(number) then return nil end
    if min ~= nil and number < min then return nil end
    if max ~= nil and number > max then return nil end
    return number
end

function U.Trim(value)
    if type(value) ~= "string" then return "" end
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

function U.HasControlCharacters(value)
    if type(value) ~= "string" then return true end
    for i = 1, #value do
        local byte = value:byte(i)
        if byte < 32 or byte == 127 then return true end
    end
    return false
end

function U.Truncate(value, limit)
    value = tostring(value or "")
    if #value <= limit then return value end
    return value:sub(1, limit)
end

function U.SplitKey(key)
    local path = {}
    for part in tostring(key or ""):gmatch("[^%.]+") do
        path[#path + 1] = part
    end
    return path
end

function U.GetPath(root, key, fallback)
    if type(root) ~= "table" then return fallback end
    local current = root
    for _, part in ipairs(U.SplitKey(key)) do
        if type(current) ~= "table" then return fallback end
        current = current[part]
        if current == nil then return fallback end
    end
    return current
end

function U.SetPath(root, key, value)
    if type(root) ~= "table" then return false end
    local path = U.SplitKey(key)
    if #path == 0 then return false end
    local current = root
    for i = 1, #path - 1 do
        local part = path[i]
        if type(current[part]) ~= "table" then current[part] = {} end
        current = current[part]
    end
    current[path[#path]] = value
    return true
end

function U.Count(value)
    local count = 0
    for _ in pairs(value or {}) do count = count + 1 end
    return count
end

function U.SortedKeys(value)
    local keys = {}
    for key in pairs(value or {}) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

function U.IsArray(value)
    if type(value) ~= "table" then return false end
    local count = 0
    for _ in pairs(value) do count = count + 1 end
    if count == 0 then return true end
    for i = 1, count do
        if value[i] == nil then return false end
    end
    return true
end

function U.First(list, predicate)
    for _, value in ipairs(list or {}) do
        if predicate(value) then return value end
    end
    return nil
end

function U.IndexById(list)
    local index = {}
    for _, value in ipairs(list or {}) do
        if type(value) == "table" and type(value.id) == "string" then
            index[value.id] = value
        end
    end
    return index
end

function U.FormatMoney(amount, symbol)
    amount = math.floor(tonumber(amount) or 0)
    local negative = amount < 0
    local formatted = string.Comma(math.abs(amount), ".")
    return (negative and "-" or "") .. (symbol or "$") .. formatted
end

function U.DateStamp(timestamp)
    return os.date("%Y-%m-%d %H:%M:%S", tonumber(timestamp) or 0)
end

function U.ShortStamp(timestamp)
    return os.date("%Y-%m-%d %H:%M", tonumber(timestamp) or 0)
end

function U.ValidateRequestId(value)
    if type(value) ~= "string" then return false end
    if #value < 8 or #value > 64 then return false end
    return value:match("^[%w%-%_%.]+$") ~= nil
end

function U.SanitizeName(value)
    value = U.Trim(value)
    if #value < 3 or #value > 32 then return nil, "Name must be between 3 and 32 characters." end
    if U.HasControlCharacters(value) then return nil, "Name contains characters that are not allowed." end
    return value
end

function U.SanitizeChat(value, maxLength)
    value = U.Trim(value)
    if #value == 0 then return nil end
    value = value:gsub("[\r\n\t]", " ")
    if U.HasControlCharacters(value) then return nil end
    return U.Truncate(value, maxLength or 200)
end

function U.PackError(code, message)
    return { error = { code = code, message = message } }
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================
Util.Init(function(ctx)
    ctx.SetService(U)
end)
