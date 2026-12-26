-- =========================================================================================================
-- LifeRP / shared/schema/public.lua
-- Schema validation entry point, public payload shaping and change detection.
-- =========================================================================================================
-- =========================================================================================================
-- Imports
-- =========================================================================================================
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local Public = LifeRP.Core.Extend("schema").To("public")

local Schema = LifeRP.ConfigSchema or { version = 1, entries = {}, byKey = {} }
LifeRP.ConfigSchema = Schema
local Internal = LifeRP.Internal.SchemaInternal or {}
LifeRP.Internal.SchemaInternal = Internal

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function Schema.Validate(payload, options)
    options = options or {}
    local errors, warnings = {}, {}

    if type(payload) ~= "table" then
        return { ok = false, errors = { { key = "", message = "Configuration must be a table." } } }
    end

    payload = Schema.Normalize(payload)

    for _, definition in ipairs(Schema.entries) do
        if definition.type ~= "jobs" and definition.type ~= "items" and definition.type ~= "offers"
            and definition.type ~= "doors" and definition.type ~= "positions"
            and definition.type ~= "categories" and definition.type ~= "credit_shop" then
            Internal.validateBasic(U.GetPath(payload, definition.key), definition, errors)
        end
    end

    Internal.validateJobs(payload.jobs, errors, payload)
    Internal.validateItems(payload.items, errors, options)
    Internal.validateOffers(payload.offers, payload.items, errors)
    Internal.validateCategories(payload.categories, payload, errors)
    Internal.validateDoors(payload.doors, errors)
    Internal.validatePositions(payload.positions, errors)
    Internal.validateCreditShop(payload.credit_shop, errors, payload, options)

    local jobs = U.IndexById(payload.jobs)
    if not jobs[payload.general.default_job] then
        Internal.failure(errors, "general.default_job", "Default job does not exist in the jobs list.")
    end

    if payload.general.starting_money > payload.economy.max_balance then
        Internal.failure(errors, "general.starting_money", "Starting money cannot exceed the maximum balance.")
    end

    local bagCells = (payload.inventory.bag_cols or 0) * (payload.inventory.bag_rows or 0)
    if bagCells < 4 then Internal.failure(errors, "inventory.bag_cols", "Bag grid is too small.") end
    local confiscatedCells = (payload.inventory.confiscated_cols or 0) * (payload.inventory.confiscated_rows or 0)
    if confiscatedCells < 4 then Internal.failure(errors, "inventory.confiscated_cols", "Confiscated grid is too small.") end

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

-- =========================================================================================================
-- Registration
-- =========================================================================================================
Public.Init(function(ctx)
    ctx.SetService(Schema)
end)
