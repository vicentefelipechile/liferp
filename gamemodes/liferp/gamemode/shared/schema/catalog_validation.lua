-- =========================================================================================================
-- LifeRP / shared/schema/catalog_validation.lua
-- Catalog validation: jobs, items, offers, categories, doors and map positions.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local CatalogValidation = LifeRP.Core.Extend("schema").To("catalog_validation")

local Schema = LifeRP.ConfigSchema or { version = 1, entries = {}, byKey = {} }
LifeRP.ConfigSchema = Schema
local Internal = LifeRP.Internal.SchemaInternal or {}
LifeRP.Internal.SchemaInternal = Internal

local knownCapabilities = {
    ["police.arrest"] = true,
    ["police.chief"] = true,
    ["players.heal"] = true,
    ["heists.rob"] = true,
    ["radio.host"] = true,
    ["mayor.manage"] = true,
    ["hitman.contracts"] = true,
    ["agenda.edit"] = true,
}

local knownJobTools = {
    spawner = true,
    paint = true,
    colour = true,
    material = true,
    remover = true,
    physgun = true,
}

local creditEntryKinds = {
    playermodel = true, accessory = true, title = true, trail = true,
    death_sound = true, kill_card = true, finisher = true, weapon_skin = true,
    special_weapon = true, job = true, bundle = true, case = true,
}

local creditAccessorySlots = { hat = true, face = true, neck = true, back = true, pet = true }

local creditGestures = {
    ACT_GMOD_GESTURE_AGREE = true,
    ACT_GMOD_GESTURE_DISAGREE = true,
    ACT_GMOD_GESTURE_BECON = true,
    ACT_GMOD_TAUNT_CHEER = true,
    ACT_GMOD_GESTURE_WAVE = true,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function validateJobReferenceList(values, field, allowed, label, errors, prefix)
    if values == nil then return end
    if type(values) ~= "table" then
        Internal.failure(errors, prefix .. "." .. field, label .. " must be a list.")
        return
    end
    if #values > 64 then
        Internal.failure(errors, prefix .. "." .. field, "Too many " .. field .. " entries (maximum 64).")
    end
    local seen = {}
    for _, value in ipairs(values) do
        if type(value) ~= "string" or value == "" then
            Internal.failure(errors, prefix .. "." .. field, label .. " entries must be non-empty text.")
        elseif seen[value] then
            Internal.failure(errors, prefix .. "." .. field, "Duplicate " .. field .. " entry: " .. value)
        elseif not allowed[value] then
            Internal.failure(errors, prefix .. "." .. field, "Unknown " .. label .. ": " .. value)
        else
            seen[value] = true
        end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
local function validateJobs(jobs, errors, payload)
    if type(jobs) ~= "table" then Internal.failure(errors, "jobs", "Jobs must be a list.") return end
    if #jobs == 0 then Internal.failure(errors, "jobs", "At least one job is required.") return end
    if #jobs > 64 then Internal.failure(errors, "jobs", "Too many jobs (maximum 64).") end
    local itemSet, doorSet, pointSet = {}, {}, {}
    for _, item in ipairs((payload and type(payload.items) == "table") and payload.items or {}) do
        if type(item) == "table" and type(item.id) == "string" then itemSet[item.id] = true end
    end
    if payload and type(payload.doors) == "table" and type(payload.doors.overrides) == "table" then
        for _, overrides in pairs(payload.doors.overrides) do
            if type(overrides) == "table" then
                for key in pairs(overrides) do if type(key) == "string" then doorSet[key] = true end end
            end
        end
    end
    if payload and type(payload.positions) == "table" and type(payload.positions.maps) == "table" then
        for _, definitions in pairs(payload.positions.maps) do
            if type(definitions) == "table" then
                for key in pairs(definitions) do if type(key) == "string" then pointSet[key] = true end end
            end
        end
    end
    local seen = {}
    for index, job in ipairs(jobs) do
        local prefix = "jobs[" .. index .. "]"
        if type(job) ~= "table" then Internal.failure(errors, prefix, "Job must be a table.") else
            if type(job.id) ~= "string" or not job.id:match("^[a-z][a-z0-9_%-]*$") then
                Internal.failure(errors, prefix .. ".id", "Use lowercase letters, digits, _ or -.")
            elseif seen[job.id] then
                Internal.failure(errors, prefix .. ".id", "Duplicate job id: " .. job.id)
            else
                seen[job.id] = true
            end
            if type(job.name) ~= "string" or #U.Trim(job.name) < 1 or #job.name > 48 then
                Internal.failure(errors, prefix .. ".name", "Name must be 1-48 characters.")
            end
            if job.description ~= nil and (type(job.description) ~= "string" or #job.description > 256) then
                Internal.failure(errors, prefix .. ".description", "Description must be text (maximum 256).")
            end
            if not U.IsInteger(job.salary) or job.salary < 0 or job.salary > 1000000 then
                Internal.failure(errors, prefix .. ".salary", "Salary must be an integer between 0 and 1,000,000.")
            end
            if not U.IsInteger(job.max) or job.max < 0 or job.max > 500 then
                Internal.failure(errors, prefix .. ".max", "Slot limit must be an integer between 0 and 500.")
            end
            if job.sort ~= nil and (not U.IsInteger(job.sort) or job.sort < 0 or job.sort > 100000) then
                Internal.failure(errors, prefix .. ".sort", "Sort must be a non-negative integer.")
            end
            if job.color ~= nil then
                if type(job.color) ~= "table" or #job.color ~= 3 then
                    Internal.failure(errors, prefix .. ".color", "Color must be {r, g, b}.")
                else
                    for channel = 1, 3 do
                        local value = job.color[channel]
                        if not U.IsInteger(value) or value < 0 or value > 255 then
                            Internal.failure(errors, prefix .. ".color", "Color channels must be integers from 0 to 255.")
                            break
                        end
                    end
                end
            end
            if job.model == "" then job.model = nil end
            if job.model ~= nil and (type(job.model) ~= "string" or #job.model > 256 or not string.EndsWith(job.model, ".mdl")) then
                Internal.failure(errors, prefix .. ".model", "Job model must be a model path ending in .mdl.")
            end
            if type(job.models) == "table" and #job.models == 0 then job.models = nil end
            if job.models ~= nil then
                if type(job.models) ~= "table" then
                    Internal.failure(errors, prefix .. ".models", "Playermodel variants must be a list of model paths.")
                elseif #job.models > 32 then
                    Internal.failure(errors, prefix .. ".models", "Playermodel variants are limited to 32 per job.")
                else
                    local seenModels = {}
                    for variantIndex, variantModel in ipairs(job.models) do
                        local variantPrefix = prefix .. ".models[" .. variantIndex .. "]"
                        if type(variantModel) ~= "string" or #variantModel > 256 or not string.EndsWith(variantModel, ".mdl") then
                            Internal.failure(errors, variantPrefix, "Variant must be a model path ending in .mdl.")
                        elseif seenModels[variantModel] then
                            Internal.failure(errors, variantPrefix, "Duplicate playermodel variant.")
                        else
                            seenModels[variantModel] = true
                        end
                    end
                end
            end
            if job.capabilities ~= nil then
                if type(job.capabilities) ~= "table" then
                    Internal.failure(errors, prefix .. ".capabilities", "Capabilities must be a list.")
                else
                    local caps = {}
                    for _, capability in ipairs(job.capabilities) do
                        if capability == "sandbox.build" then
                            Internal.failure(errors, prefix .. ".capabilities", "Construction is a common rule; sandbox.build cannot be a job capability.")
                        elseif type(capability) ~= "string" or not knownCapabilities[capability] then
                            Internal.failure(errors, prefix .. ".capabilities", "Unknown capability: " .. tostring(capability))
                        elseif caps[capability] then
                            Internal.failure(errors, prefix .. ".capabilities", "Duplicate capability: " .. capability)
                        else
                            caps[capability] = true
                        end
                    end
                end
            end
            if job.enabled == nil then
                job.enabled = true
            elseif type(job.enabled) ~= "boolean" then
                Internal.failure(errors, prefix .. ".enabled", "Enabled must be true or false.")
            end
            if job.weapons ~= nil then
                if type(job.weapons) ~= "table" then
                    Internal.failure(errors, prefix .. ".weapons", "Job weapons must be a list of weapon classes.")
                elseif #job.weapons > 32 then
                    Internal.failure(errors, prefix .. ".weapons", "A job may carry at most 32 weapons.")
                else
                    local seenWeapons = {}
                    for weaponIndex, weaponClass in ipairs(job.weapons) do
                        local weaponPrefix = prefix .. ".weapons[" .. weaponIndex .. "]"
                        if type(weaponClass) ~= "string" or weaponClass == "" or #weaponClass > 64 or not weaponClass:match("^[a-z0-9_]+$") then
                            Internal.failure(errors, weaponPrefix, "Weapon class must be lowercase letters, digits or underscore.")
                        elseif seenWeapons[weaponClass] then
                            Internal.failure(errors, weaponPrefix, "Duplicate weapon class.")
                        else
                            seenWeapons[weaponClass] = true
                        end
                    end
                end
            end
            validateJobReferenceList(job.requirements, "requirements", itemSet, "required item", errors, prefix)
            validateJobReferenceList(job.reward_items, "reward_items", itemSet, "reward item", errors, prefix)
            validateJobReferenceList(job.tools, "tools", knownJobTools, "tool", errors, prefix)
            validateJobReferenceList(job.map_points, "map_points", pointSet, "map point", errors, prefix)
            validateJobReferenceList(job.accesses, "accesses", doorSet, "access", errors, prefix)
        end
    end
end

local function validateItems(items, errors, options)
    if type(items) ~= "table" then Internal.failure(errors, "items", "Items must be a list.") return end
    if #items > 500 then Internal.failure(errors, "items", "Too many items (maximum 500).") end
    local seen = {}
    for index, item in ipairs(items) do
        local prefix = "items[" .. index .. "]"
        if type(item) ~= "table" then Internal.failure(errors, prefix, "Item must be a table.") else
            if type(item.id) ~= "string" or not item.id:match("^[a-z][a-z0-9_%-]*$") then
                Internal.failure(errors, prefix .. ".id", "Use lowercase letters, digits, _ or -.")
            elseif seen[item.id] then
                Internal.failure(errors, prefix .. ".id", "Duplicate item id: " .. item.id)
            else
                seen[item.id] = true
            end
            if type(item.name) ~= "string" or #U.Trim(item.name) < 1 or #item.name > 64 then
                Internal.failure(errors, prefix .. ".name", "Name must be 1-64 characters.")
            end
            if type(item.category) ~= "string" or #item.category < 1 or #item.category > 32 then
                Internal.failure(errors, prefix .. ".category", "Category must be 1-32 characters.")
            end
            if item.description ~= nil and (type(item.description) ~= "string" or #item.description > 256) then
                Internal.failure(errors, prefix .. ".description", "Description must be text (maximum 256).")
            end
            if type(item.model) ~= "string" or item.model == "" or #item.model > 256 then
                Internal.failure(errors, prefix .. ".model", "Model path is required.")
            end
            if not U.IsInteger(item.width) or item.width < 1 or item.width > 8 then
                Internal.failure(errors, prefix .. ".width", "Width must be 1-8.")
            end
            if not U.IsInteger(item.height) or item.height < 1 or item.height > 8 then
                Internal.failure(errors, prefix .. ".height", "Height must be 1-8.")
            end
            if type(item.stackable) ~= "boolean" then
                Internal.failure(errors, prefix .. ".stackable", "Stackable must be true or false.")
            end
            local maxStack = U.ToInt(item.max_stack, 1, 999)
            if not maxStack then Internal.failure(errors, prefix .. ".max_stack", "Max stack must be 1-999.") end
            if item.stackable == false and maxStack ~= nil and maxStack ~= 1 then
                Internal.failure(errors, prefix .. ".max_stack", "Non-stackable items must use max_stack 1.")
            end
            if item.weapon_class ~= nil and type(item.weapon_class) ~= "string" then
                Internal.failure(errors, prefix .. ".weapon_class", "Weapon class must be text.")
            end
            if type(item.weapon_class) == "string" and item.weapon_class ~= "" then
                if options.hasWeapon and not options.hasWeapon(item.weapon_class) then
                    Internal.failure(errors, prefix .. ".weapon_class", "Installed weapon class not found: " .. item.weapon_class)
                end
            end
            if item.weapon_batch ~= nil and type(item.weapon_batch) ~= "boolean" then
                Internal.failure(errors, prefix .. ".weapon_batch", "Weapon batch must be true or false.")
            end
            if item.weapon_batch == true and (type(item.weapon_class) ~= "string" or item.weapon_class == "") then
                Internal.failure(errors, prefix .. ".weapon_batch", "Weapon batches require a weapon class.")
            end
            if item.adapter ~= nil and type(item.adapter) ~= "string" then
                Internal.failure(errors, prefix .. ".adapter", "Adapter must be text.")
            end
            if item.usable ~= nil and not Enums.Is(Enums.ItemUse, item.usable) then
                Internal.failure(errors, prefix .. ".usable", "Invalid use action.")
            end
            if item.use_health ~= nil and (not U.IsInteger(item.use_health) or item.use_health < 0 or item.use_health > 1000) then
                Internal.failure(errors, prefix .. ".use_health", "Healing amount must be 0-1000.")
            end
            if item.use_hunger ~= nil and (not U.IsInteger(item.use_hunger) or item.use_hunger < 0 or item.use_hunger > 1000) then
                Internal.failure(errors, prefix .. ".use_hunger", "Hunger amount must be 0-1000.")
            end
            if item.use_sound ~= nil and (type(item.use_sound) ~= "string" or #item.use_sound > 160) then
                Internal.failure(errors, prefix .. ".use_sound", "Use sound must be text up to 160 characters.")
            end
            if item.sell_price ~= nil and (not U.IsInteger(item.sell_price) or item.sell_price < 0 or item.sell_price > 1000000000) then
                Internal.failure(errors, prefix .. ".sell_price", "Sell price must be a non-negative integer.")
            end
            if item.sellable ~= nil and type(item.sellable) ~= "boolean" then
                Internal.failure(errors, prefix .. ".sellable", "Sellable must be true or false.")
            end
            if item.purchasable ~= nil and type(item.purchasable) ~= "boolean" then
                Internal.failure(errors, prefix .. ".purchasable", "Purchasable must be true or false.")
            end
            if item.place_class ~= nil and (type(item.place_class) ~= "string" or (item.place_class ~= "" and not item.place_class:match("^[a-z][a-z0-9_]*$"))) then
                Internal.failure(errors, prefix .. ".place_class", "Place class must be a lowercase entity class.")
            end
            if item.max_owned ~= nil and (not U.IsInteger(item.max_owned) or item.max_owned < 0 or item.max_owned > 99) then
                Internal.failure(errors, prefix .. ".max_owned", "Max owned must be 0-99.")
            end
            if item.enabled ~= nil and type(item.enabled) ~= "boolean" then
                Internal.failure(errors, prefix .. ".enabled", "Enabled must be true or false.")
            end
            if item.sort ~= nil and (not U.IsInteger(item.sort) or item.sort < 0 or item.sort > 100000) then
                Internal.failure(errors, prefix .. ".sort", "Sort must be a non-negative integer.")
            end
            local containerCols = item.container_cols == nil and 0 or item.container_cols
            local containerRows = item.container_rows == nil and 0 or item.container_rows
            if not U.IsInteger(containerCols) or containerCols < 0 or containerCols > 12 then
                Internal.failure(errors, prefix .. ".container_cols", "Container columns must be 0-12 (0 = not a container).")
            end
            if not U.IsInteger(containerRows) or containerRows < 0 or containerRows > 12 then
                Internal.failure(errors, prefix .. ".container_rows", "Container rows must be 0-12 (0 = not a container).")
            end
            if (containerCols > 0) ~= (containerRows > 0) then
                Internal.failure(errors, prefix .. ".container_cols", "Container columns and rows must both be set or both be 0.")
            end
        end
    end
end

local function validateOffers(offers, items, errors)
    if type(offers) ~= "table" then Internal.failure(errors, "offers", "Offers must be a list.") return end
    if #offers > 500 then Internal.failure(errors, "offers", "Too many offers (maximum 500).") end
    local byId = U.IndexById(items)
    local seen = {}
    for index, offer in ipairs(offers) do
        local prefix = "offers[" .. index .. "]"
        if type(offer) ~= "table" then Internal.failure(errors, prefix, "Offer must be a table.") else
            if type(offer.id) ~= "string" or not offer.id:match("^[a-z][a-z0-9_%-]*$") then
                Internal.failure(errors, prefix .. ".id", "Use lowercase letters, digits, _ or -.")
            elseif seen[offer.id] then
                Internal.failure(errors, prefix .. ".id", "Duplicate offer id: " .. offer.id)
            else
                seen[offer.id] = true
            end
            local item = byId[offer.item_id]
            if not item then
                Internal.failure(errors, prefix .. ".item_id", "Unknown item: " .. tostring(offer.item_id))
            end
            if not U.IsInteger(offer.price) or offer.price < 0 or offer.price > 1000000000 then
                Internal.failure(errors, prefix .. ".price", "Price must be a non-negative integer.")
            end
            if offer.quantity ~= nil and (not U.IsInteger(offer.quantity) or offer.quantity < 1 or offer.quantity > 100) then
                Internal.failure(errors, prefix .. ".quantity", "Quantity must be 1-100.")
            end
            if offer.enabled ~= nil and type(offer.enabled) ~= "boolean" then
                Internal.failure(errors, prefix .. ".enabled", "Enabled must be true or false.")
            end
            if offer.sort ~= nil and (not U.IsInteger(offer.sort) or offer.sort < 0 or offer.sort > 100000) then
                Internal.failure(errors, prefix .. ".sort", "Sort must be a non-negative integer.")
            end
            if offer.enabled ~= false and item and item.enabled == false then
                Internal.failure(errors, prefix .. ".item_id", "An enabled offer cannot reference a disabled item.")
            end
            if offer.enabled ~= false and item and item.purchasable == false then
                Internal.failure(errors, prefix .. ".item_id", "An enabled offer cannot reference an item that is not for sale.")
            end
        end
    end
end

local function validateDoors(doors, errors)
    if type(doors) ~= "table" or type(doors.overrides) ~= "table" then
        Internal.failure(errors, "doors.overrides", "Door overrides must be a table.")
        return
    end
    local count = 0
    for map, overrides in pairs(doors.overrides) do
        if type(map) ~= "string" or #map < 1 or #map > 128 then
            Internal.failure(errors, "doors.overrides", "Map names must be strings.")
            break
        end
        if type(overrides) ~= "table" then
            Internal.failure(errors, "doors.overrides." .. map, "Overrides must be a table.")
            break
        end
        for key, price in pairs(overrides) do
            count = count + 1
            if count > 5000 then
                Internal.failure(errors, "doors.overrides", "Too many door overrides (maximum 5000).")
                break
            end
            if type(key) ~= "string" or #key < 8 or #key > 128 then
                Internal.failure(errors, "doors.overrides." .. map, "Door keys must be 8-128 characters.")
            end
            if not U.IsInteger(price) or price < 0 or price > 10000000 then
                Internal.failure(errors, "doors.overrides." .. map .. "." .. key, "Price must be an integer from 0 to 10,000,000.")
            end
        end
    end
end

local positionKeys = { spawn = true, jail = true, release = true }

local function validVector(vector, key, errors, label)
    if type(vector) ~= "table" then
        Internal.failure(errors, key, label .. " must be a table.")
        return false
    end
    for _, axis in ipairs({ "x", "y", "z" }) do
        if not U.IsFiniteNumber(vector[axis]) then
            Internal.failure(errors, key, label .. "." .. axis .. " must be a finite number.")
            return false
        end
    end
    return true
end

local function validatePositions(positions, errors)
    if type(positions) ~= "table" or type(positions.maps) ~= "table" then
        Internal.failure(errors, "positions.maps", "Map positions must be a table.")
        return
    end
    local mapCount = 0
    for mapName, definitions in pairs(positions.maps) do
        mapCount = mapCount + 1
        if mapCount > 200 then
            Internal.failure(errors, "positions.maps", "Too many maps (maximum 200).")
            break
        end
        if type(mapName) ~= "string" or #mapName < 1 or #mapName > 128 then
            Internal.failure(errors, "positions.maps", "Map names must be strings.")
            break
        end
        if type(definitions) ~= "table" then
            Internal.failure(errors, "positions.maps." .. mapName, "Map positions must be a table.")
        else
            for key, definition in pairs(definitions) do
                local prefix = "positions.maps." .. mapName .. "." .. tostring(key)
                if not positionKeys[key] then
                    Internal.failure(errors, prefix, "Only spawn, jail and release are supported.")
                elseif type(definition) ~= "table" then
                    Internal.failure(errors, prefix, "Position must be a table.")
                else
                    if not validVector(definition.pos, prefix .. ".pos", errors, "pos") then
                        -- Failure already recorded.
                    end
                    if definition.ang ~= nil then
                        if type(definition.ang) ~= "table"
                            or not U.IsFiniteNumber(definition.ang.p)
                            or not U.IsFiniteNumber(definition.ang.y)
                            or not U.IsFiniteNumber(definition.ang.r) then
                            Internal.failure(errors, prefix .. ".ang", "ang must contain finite p, y and r.")
                        end
                    end
                end
            end
        end
    end
end

local function validateIdList(values, field, allowed, label, errors, prefix, allowUnknown)
    if values == nil then return end
    if type(values) ~= "table" then
        Internal.failure(errors, prefix .. "." .. field, label .. " must be a list.")
        return
    end
    if #values > 64 then
        Internal.failure(errors, prefix .. "." .. field, "Too many " .. field .. " entries (maximum 64).")
    end
    local seen = {}
    for _, value in ipairs(values) do
        if type(value) ~= "string" or value == "" or #value > 64 then
            Internal.failure(errors, prefix .. "." .. field, label .. " entries must be non-empty text.")
        elseif seen[value] then
            Internal.failure(errors, prefix .. "." .. field, "Duplicate " .. field .. " entry: " .. value)
        elseif allowed and not allowed[value] and not allowUnknown then
            Internal.failure(errors, prefix .. "." .. field, "Unknown " .. label .. ": " .. value)
        else
            seen[value] = true
        end
    end
end

local function validateCategories(categories, payload, errors)
    if categories == nil then return end
    if type(categories) ~= "table" then Internal.failure(errors, "categories", "Categories must be a list.") return end
    if #categories > 64 then Internal.failure(errors, "categories", "Too many categories (maximum 64).") end
    local itemSet, weaponSet, entitySet, jobSet = {}, {}, {}, {}
    for _, item in ipairs((payload and type(payload.items) == "table") and payload.items or {}) do
        if type(item) == "table" and type(item.id) == "string" then
            itemSet[item.id] = true
            if type(item.weapon_class) == "string" and item.weapon_class ~= "" then
                weaponSet[item.id] = true
            else
                entitySet[item.id] = true
            end
        end
    end
    for _, job in ipairs((payload and type(payload.jobs) == "table") and payload.jobs or {}) do
        if type(job) == "table" and type(job.id) == "string" then jobSet[job.id] = true end
    end
    local seen = {}
    local defaultJob = payload and payload.general and payload.general.default_job
    local defaultVisible = defaultJob == nil
    for index, category in ipairs(categories) do
        local prefix = "categories[" .. index .. "]"
        if type(category) ~= "table" then
            Internal.failure(errors, prefix, "Category must be a table.")
        else
            if type(category.id) ~= "string" or not category.id:match("^[a-z][a-z0-9_%-]*$") then
                Internal.failure(errors, prefix .. ".id", "Use lowercase letters, digits, _ or -.")
            elseif seen[category.id] then
                Internal.failure(errors, prefix .. ".id", "Duplicate category id: " .. category.id)
            elseif category.id == "uncategorized" then
                Internal.failure(errors, prefix .. ".id", "The id uncategorized is reserved.")
            else
                seen[category.id] = true
            end
            if type(category.name) ~= "string" or #U.Trim(category.name) < 1 or #category.name > 48 then
                Internal.failure(errors, prefix .. ".name", "Name must be 1-48 characters.")
            end
            if type(category.color) ~= "table" or not U.IsInteger(category.color[1]) or not U.IsInteger(category.color[2])
                or not U.IsInteger(category.color[3]) then
                Internal.failure(errors, prefix .. ".color", "Color must be three integers.")
            else
                for channel = 1, 3 do
                    if category.color[channel] < 0 or category.color[channel] > 255 then
                        Internal.failure(errors, prefix .. ".color", "Color channels must be 0-255.")
                        break
                    end
                end
            end
            if category.enabled ~= nil and type(category.enabled) ~= "boolean" then
                Internal.failure(errors, prefix .. ".enabled", "Enabled must be true or false.")
            end
            if category.sort ~= nil and (not U.IsInteger(category.sort) or category.sort < 0 or category.sort > 100000) then
                Internal.failure(errors, prefix .. ".sort", "Sort must be a non-negative integer.")
            end
            if category.min_playtime_minutes ~= nil and (not U.IsInteger(category.min_playtime_minutes)
                or category.min_playtime_minutes < 0 or category.min_playtime_minutes > 525600) then
                Internal.failure(errors, prefix .. ".min_playtime_minutes", "Minimum playtime must be 0-525600 minutes.")
            end
            if category.price_percent ~= nil and (not U.IsInteger(category.price_percent)
                or category.price_percent < 1 or category.price_percent > 1000) then
                Internal.failure(errors, prefix .. ".price_percent", "Price percent must be 1-1000.")
            end
            validateIdList(category.jobs, "jobs", jobSet, "job", errors, prefix, false)
            validateIdList(category.ranks, "ranks", nil, "rank", errors, prefix, true)
            validateIdList(category.weapons, "weapons", weaponSet, "weapon", errors, prefix, false)
            validateIdList(category.member_jobs, "member_jobs", jobSet, "job", errors, prefix, false)
            validateIdList(category.entities, "entities", entitySet, "entity", errors, prefix, true)
            if category.items ~= nil then
                Internal.failure(errors, prefix .. ".items", "Use weapons and entities, not items.")
            end
            for _, weaponId in ipairs(category.weapons or {}) do
                if entitySet[weaponId] then
                    Internal.failure(errors, prefix .. ".weapons", "Only weapons can be listed as weapons: " .. tostring(weaponId))
                end
            end
            for _, entityId in ipairs(category.entities or {}) do
                if weaponSet[entityId] then
                    Internal.failure(errors, prefix .. ".entities", "Weapons cannot be listed as entities: " .. tostring(entityId))
                end
            end
            if defaultJob and category.enabled ~= false then
                local members = category.member_jobs or {}
                local listed = false
                for _, jobId in ipairs(members) do if jobId == defaultJob then listed = true break end end
                if listed then
                    local jobs = category.jobs or {}
                    local ranks = category.ranks or {}
                    local playtime = tonumber(category.min_playtime_minutes) or 0
                    if #jobs == 0 and #ranks == 0 and playtime == 0 then defaultVisible = true end
                end
            end
        end
    end
    if defaultJob then
        local listedAnywhere = false
        for _, category in ipairs(categories) do
            for _, jobId in ipairs(category.member_jobs or {}) do
                if jobId == defaultJob then listedAnywhere = true break end
            end
            if listedAnywhere then break end
        end
        if listedAnywhere and not defaultVisible then
            Internal.failure(errors, "general.default_job", "The default job must stay available in an unrestricted category.")
        end
    end
end

local function creditOptionalPath(entry, field, prefix, errors, label)
    local value = entry[field]
    if value == nil or value == "" then return nil end
    if type(value) ~= "string" or #value > 256 then
        Internal.failure(errors, prefix .. "." .. field, label .. " must be text up to 256 characters.")
        return nil
    end
    return value
end

local function creditRequiredPath(entry, field, prefix, errors, label)
    local value = creditOptionalPath(entry, field, prefix, errors, label)
    if value == nil then
        Internal.failure(errors, prefix .. "." .. field, label .. " is required.")
    end
    return value
end

local function creditModelField(entry, field, prefix, errors, options, label)
    local value = creditRequiredPath(entry, field, prefix, errors, label)
    if value ~= nil and not string.EndsWith(value, ".mdl") then
        Internal.failure(errors, prefix .. "." .. field, label .. " must end in .mdl.")
    elseif value ~= nil and options.hasModel and not options.hasModel(value) then
        Internal.failure(errors, prefix .. "." .. field, "Installed model not found: " .. value)
    end
    return value
end

local function creditMaterialField(entry, field, prefix, errors, options, label)
    local value = creditRequiredPath(entry, field, prefix, errors, label)
    if value ~= nil and options.hasMaterial and not options.hasMaterial(value) then
        Internal.failure(errors, prefix .. "." .. field, "Installed material not found: " .. value)
    end
    return value
end

local function creditSoundField(entry, field, prefix, errors, options, label)
    local value = creditRequiredPath(entry, field, prefix, errors, label)
    if value ~= nil and options.hasSound and not options.hasSound(value) then
        Internal.failure(errors, prefix .. "." .. field, "Installed sound not found: " .. value)
    end
    return value
end

local function creditColor(entry, prefix, errors)
    local color = entry.color
    if color == nil then
        entry.color = { 255, 255, 255 }
        return
    end
    if type(color) ~= "table" or #color ~= 3 then
        Internal.failure(errors, prefix .. ".color", "Color must be {r, g, b}.")
        return
    end
    for channel = 1, 3 do
        if not U.IsInteger(color[channel]) or color[channel] < 0 or color[channel] > 255 then
            Internal.failure(errors, prefix .. ".color", "Color channels must be integers from 0 to 255.")
            break
        end
    end
end

local function creditNumber(entry, field, prefix, errors, fallback, minValue, maxValue, integer)
    local value = entry[field]
    if value == nil then
        entry[field] = fallback
        return fallback
    end
    local valid = integer and U.IsInteger(value) or U.IsFiniteNumber(value)
    if not valid or value < minValue or value > maxValue then
        Internal.failure(errors, prefix .. "." .. field, "Value must be between " .. tostring(minValue) .. " and " .. tostring(maxValue) .. ".")
    end
    return value
end

local function validateCreditShop(creditShop, errors, payload, options)
    options = options or {}
    if type(creditShop) ~= "table" then
        Internal.failure(errors, "credit_shop", "Credit shop must be a table.")
        return
    end
    local entries = creditShop.entries
    if type(entries) ~= "table" then
        Internal.failure(errors, "credit_shop.entries", "Credit shop entries must be a list.")
        return
    end
    if #entries > 500 then Internal.failure(errors, "credit_shop.entries", "Too many credit shop entries (maximum 500).") end

    local itemById, jobSet, weaponClasses = {}, {}, {}
    for _, item in ipairs((payload and type(payload.items) == "table") and payload.items or {}) do
        if type(item) == "table" and type(item.id) == "string" then
            itemById[item.id] = item
            if type(item.weapon_class) == "string" and item.weapon_class ~= "" then weaponClasses[item.weapon_class] = true end
        end
    end
    for _, job in ipairs((payload and type(payload.jobs) == "table") and payload.jobs or {}) do
        if type(job) == "table" and type(job.id) == "string" then jobSet[job.id] = true end
    end

    local byId, seen = {}, {}
    for index, entry in ipairs(entries) do
        local prefix = "credit_shop.entries[" .. index .. "]"
        if type(entry) ~= "table" then
            Internal.failure(errors, prefix, "Credit shop entry must be a table.")
        else
            if type(entry.id) ~= "string" or not entry.id:match("^[a-z][a-z0-9_%-]*$") then
                Internal.failure(errors, prefix .. ".id", "Use lowercase letters, digits, _ or -.")
            elseif seen[entry.id] then
                Internal.failure(errors, prefix .. ".id", "Duplicate credit shop entry id: " .. entry.id)
            else
                seen[entry.id] = true
                byId[entry.id] = entry
            end
            if type(entry.name) ~= "string" or #U.Trim(entry.name) < 1 or #entry.name > 64 then
                Internal.failure(errors, prefix .. ".name", "Name must be 1-64 characters.")
            end
            if entry.description ~= nil and (type(entry.description) ~= "string" or #entry.description > 256) then
                Internal.failure(errors, prefix .. ".description", "Description must be text (maximum 256).")
            end
            if not creditEntryKinds[entry.kind] then
                Internal.failure(errors, prefix .. ".kind", "Unknown credit shop entry kind: " .. tostring(entry.kind))
            end
            if not U.IsInteger(entry.price) or entry.price < 0 or entry.price > 1000000000 then
                Internal.failure(errors, prefix .. ".price", "Price must be a non-negative integer.")
            end
            creditNumber(entry, "promo_percent", prefix, errors, 0, 0, 90, true)
            creditNumber(entry, "sort", prefix, errors, 0, 0, 100000, true)
            if entry.rarity == nil then
                entry.rarity = "common"
            elseif type(entry.rarity) ~= "string" or #entry.rarity < 1 or #entry.rarity > 24 then
                Internal.failure(errors, prefix .. ".rarity", "Rarity must be 1-24 characters.")
            end
            if entry.enabled == nil then
                entry.enabled = true
            elseif type(entry.enabled) ~= "boolean" then
                Internal.failure(errors, prefix .. ".enabled", "Enabled must be true or false.")
            end

            if entry.kind == "playermodel" then
                creditModelField(entry, "model", prefix, errors, options, "Model")
            elseif entry.kind == "accessory" then
                if not creditAccessorySlots[entry.slot] then
                    Internal.failure(errors, prefix .. ".slot", "Slot must be hat, face, neck, back or pet.")
                end
                creditModelField(entry, "model", prefix, errors, options, "Model")
                creditOptionalPath(entry, "bone", prefix, errors, "Bone")
                creditOptionalPath(entry, "attachment", prefix, errors, "Attachment")
                creditOptionalPath(entry, "sequence", prefix, errors, "Sequence")
                for _, field in ipairs({ "off_x", "off_y", "off_z" }) do
                    creditNumber(entry, field, prefix, errors, 0, -10000, 10000, false)
                end
                for _, field in ipairs({ "ang_p", "ang_y", "ang_r" }) do
                    creditNumber(entry, field, prefix, errors, 0, -360, 360, false)
                end
                creditNumber(entry, "scale", prefix, errors, 1, 0.01, 10, false)
                creditColor(entry, prefix, errors)
            elseif entry.kind == "title" then
                if type(entry.text) ~= "string" or #entry.text < 1 or #entry.text > 32 then
                    Internal.failure(errors, prefix .. ".text", "Title text must be 1-32 characters.")
                end
                if entry.mode == nil then
                    entry.mode = "solid"
                elseif entry.mode ~= "solid" and entry.mode ~= "rainbow" then
                    Internal.failure(errors, prefix .. ".mode", "Title mode must be solid or rainbow.")
                end
                creditColor(entry, prefix, errors)
            elseif entry.kind == "trail" then
                creditMaterialField(entry, "material", prefix, errors, options, "Trail material")
                creditColor(entry, prefix, errors)
            elseif entry.kind == "death_sound" then
                creditSoundField(entry, "sound", prefix, errors, options, "Death sound")
            elseif entry.kind == "kill_card" then
                creditMaterialField(entry, "material", prefix, errors, options, "Kill card material")
            elseif entry.kind == "finisher" then
                if not creditGestures[entry.gesture] then
                    Internal.failure(errors, prefix .. ".gesture", "Unknown finisher gesture: " .. tostring(entry.gesture))
                end
                local effect = creditOptionalPath(entry, "effect", prefix, errors, "Effect")
                if effect ~= nil and not effect:match("^[%w_%-]+$") then
                    Internal.failure(errors, prefix .. ".effect", "Effect must be a plain effect name.")
                end
                local sound = creditOptionalPath(entry, "sound", prefix, errors, "Finisher sound")
                if sound ~= nil and options.hasSound and not options.hasSound(sound) then
                    Internal.failure(errors, prefix .. ".sound", "Installed sound not found: " .. sound)
                end
            elseif entry.kind == "weapon_skin" then
                if type(entry.weapon_class) ~= "string" or entry.weapon_class == "" or #entry.weapon_class > 128 then
                    Internal.failure(errors, prefix .. ".weapon_class", "Weapon class is required.")
                elseif options.hasWeapon and not options.hasWeapon(entry.weapon_class) then
                    Internal.failure(errors, prefix .. ".weapon_class", "Installed weapon class not found: " .. entry.weapon_class)
                elseif not weaponClasses[entry.weapon_class] then
                    Internal.failure(errors, prefix .. ".weapon_class", "Weapon class is not in the item catalog: " .. entry.weapon_class)
                end
                creditMaterialField(entry, "material", prefix, errors, options, "Skin material")
            elseif entry.kind == "special_weapon" then
                local item = itemById[entry.item_id]
                if not item then
                    Internal.failure(errors, prefix .. ".item_id", "Unknown item: " .. tostring(entry.item_id))
                elseif type(item.weapon_class) ~= "string" or item.weapon_class == "" then
                    Internal.failure(errors, prefix .. ".item_id", "Special weapons must reference a weapon item.")
                elseif item.purchasable ~= false then
                    Internal.failure(errors, prefix .. ".item_id", "Special weapons must reference an item that is not purchasable with money.")
                elseif item.enabled == false and entry.enabled ~= false then
                    Internal.failure(errors, prefix .. ".item_id", "An enabled entry cannot reference a disabled item.")
                end
            elseif entry.kind == "job" then
                if not jobSet[entry.job_id] then
                    Internal.failure(errors, prefix .. ".job_id", "Unknown job: " .. tostring(entry.job_id))
                end
            elseif entry.kind == "bundle" then
                local contents = entry.contents
                if type(contents) ~= "table" or #contents < 1 or #contents > 32 then
                    Internal.failure(errors, prefix .. ".contents", "Bundle contents must list 1-32 entries.")
                else
                    local contentSeen = {}
                    for _, content in ipairs(contents) do
                        if type(content) ~= "table" or type(content.entry_id) ~= "string" or content.entry_id == "" then
                            Internal.failure(errors, prefix .. ".contents", "Bundle contents need an entry id.")
                        elseif contentSeen[content.entry_id] then
                            Internal.failure(errors, prefix .. ".contents", "Duplicate bundle entry: " .. content.entry_id)
                        else
                            contentSeen[content.entry_id] = true
                            if not U.IsInteger(content.quantity) or content.quantity < 1 or content.quantity > 99 then
                                Internal.failure(errors, prefix .. ".contents", "Bundle quantities must be 1-99.")
                            end
                        end
                    end
                end
            elseif entry.kind == "case" then
                local drops = entry.drops
                if type(drops) ~= "table" or #drops < 1 or #drops > 32 then
                    Internal.failure(errors, prefix .. ".drops", "Case drops must list 1-32 entries.")
                else
                    local dropSeen = {}
                    for _, drop in ipairs(drops) do
                        if type(drop) ~= "table" or type(drop.entry_id) ~= "string" or drop.entry_id == "" then
                            Internal.failure(errors, prefix .. ".drops", "Case drops need an entry id.")
                        elseif dropSeen[drop.entry_id] then
                            Internal.failure(errors, prefix .. ".drops", "Duplicate case drop: " .. drop.entry_id)
                        else
                            dropSeen[drop.entry_id] = true
                            if not U.IsInteger(drop.weight) or drop.weight < 1 or drop.weight > 100000 then
                                Internal.failure(errors, prefix .. ".drops", "Case weights must be 1-100000.")
                            end
                            if not U.IsInteger(drop.quantity) or drop.quantity < 1 or drop.quantity > 99 then
                                Internal.failure(errors, prefix .. ".drops", "Case quantities must be 1-99.")
                            end
                        end
                    end
                end
            end
        end
    end

    for index, entry in ipairs(entries) do
        if type(entry) == "table" then
            local prefix = "credit_shop.entries[" .. index .. "]"
            local refs = entry.kind == "bundle" and entry.contents or entry.kind == "case" and entry.drops or nil
            if type(refs) == "table" then
                for _, ref in ipairs(refs) do
                    if type(ref) == "table" and type(ref.entry_id) == "string" and ref.entry_id ~= "" then
                        local target = byId[ref.entry_id]
                        if not target then
                            Internal.failure(errors, prefix .. ".contents", "Unknown credit shop entry: " .. ref.entry_id)
                        elseif target.kind == "bundle" or target.kind == "case" then
                            Internal.failure(errors, prefix .. ".contents", "Bundles and cases cannot contain bundles or cases: " .. ref.entry_id)
                        end
                    end
                end
            end
        end
    end
end

Internal.validateJobs = validateJobs
Internal.validateItems = validateItems
Internal.validateOffers = validateOffers
Internal.validateCategories = validateCategories
Internal.validateDoors = validateDoors
Internal.validatePositions = validatePositions
Internal.validateCreditShop = validateCreditShop



-- =========================================================================================================
-- Registration
-- =========================================================================================================
CatalogValidation.Init(function(ctx)
    ctx.SetService(Internal)
end)
