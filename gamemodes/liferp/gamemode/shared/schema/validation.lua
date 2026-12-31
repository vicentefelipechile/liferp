-- =========================================================================================================
-- LifeRP / shared/schema/validation.lua
-- Basic typed-field validation shared by the catalog validators.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
Enums.Define("SchemaFieldKind", { "string", "text", "int", "number", "bool", "enum", "stringlist" })

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local Validation = LifeRP.Core.Extend("schema").To("validation")

local SchemaInternal = LifeRP.Internal.SchemaInternal or {}
LifeRP.Internal.SchemaInternal = SchemaInternal

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function failure(errors, key, message)
    errors[#errors + 1] = { key = key, message = message }
end

local function validateBasic(value, definition, errors)
    local kind = definition.type
    if kind == Enums.SchemaFieldKind.STRING or kind == Enums.SchemaFieldKind.TEXT then
        if type(value) ~= "string" then failure(errors, definition.key, "Must be text.") return end
        if #value < (definition.min or 0) then failure(errors, definition.key, "Too short.") return end
        if #value > (definition.max or 100000) then failure(errors, definition.key, "Too long.") return end
        if definition.min and #value == 0 and definition.min > 0 then failure(errors, definition.key, "Required.") end
        if U.HasControlCharacters(value) and kind ~= Enums.SchemaFieldKind.TEXT then failure(errors, definition.key, "Contains control characters.") end
    elseif kind == Enums.SchemaFieldKind.INT then
        if not U.IsInteger(value).IsValid() then failure(errors, definition.key, "Must be an integer.") return end
        if definition.min ~= nil and value < definition.min then failure(errors, definition.key, "Below minimum.") end
        if definition.max ~= nil and value > definition.max then failure(errors, definition.key, "Above maximum.") end
    elseif kind == Enums.SchemaFieldKind.NUMBER then
        if not U.IsFiniteNumber(value) then failure(errors, definition.key, "Must be a finite number.") return end
        if definition.min ~= nil and value < definition.min then failure(errors, definition.key, "Below minimum.") end
        if definition.max ~= nil and value > definition.max then failure(errors, definition.key, "Above maximum.") end
    elseif kind == Enums.SchemaFieldKind.BOOL then
        if type(value) ~= "boolean" then failure(errors, definition.key, "Must be true or false.") end
    elseif kind == Enums.SchemaFieldKind.ENUM then
        local valid = false
        for _, option in ipairs(definition.values or {}) do
            local optionValue = type(option) == "table" and option[1] or option
            if value == optionValue then valid = true break end
        end
        if not valid then failure(errors, definition.key, "Invalid option.") end
    elseif kind == Enums.SchemaFieldKind.STRINGLIST then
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

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
SchemaInternal.failure = failure
SchemaInternal.validateBasic = validateBasic


-- =========================================================================================================
-- Registration
-- =========================================================================================================
Validation.Init(function(ctx)
    ctx.SetService(SchemaInternal)
end)
