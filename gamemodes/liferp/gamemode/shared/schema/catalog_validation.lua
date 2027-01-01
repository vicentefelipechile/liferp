-- =========================================================================================================
-- LifeRP / shared/schema/catalog_validation.lua
-- Catalog validation: jobs, job categories, map positions and credit shop entries.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local CatalogInternal = LifeRP.Internal.Catalog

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
    special_weapon = true, permanent_weapon = true, job = true, bundle = true, case = true,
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
    local itemSet, pointSet = {}, {}
    for _, item in ipairs(CatalogInternal.ItemsFromPayload(payload)) do
        if type(item.id) == "string" then itemSet[item.id] = true end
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
            if not U.IsInteger(job.salary).Between(0, 1000000) then
                Internal.failure(errors, prefix .. ".salary", "Salary must be an integer between 0 and 1,000,000.")
            end
            if not U.IsInteger(job.max).Between(0, 500) then
                Internal.failure(errors, prefix .. ".max", "Slot limit must be an integer between 0 and 500.")
            end
            if job.sort ~= nil and not U.IsInteger(job.sort).Between(0, 100000) then
                Internal.failure(errors, prefix .. ".sort", "Sort must be a non-negative integer.")
            end
            if job.color ~= nil then
                if type(job.color) ~= "table" or #job.color ~= 3 then
                    Internal.failure(errors, prefix .. ".color", "Color must be {r, g, b}.")
                else
                    for channel = 1, 3 do
                        local value = job.color[channel]
                        if not U.IsInteger(value).Between(0, 255) then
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
            if job.admin ~= nil and type(job.admin) ~= "boolean" then
                Internal.failure(errors, prefix .. ".admin", "Admin access must be true or false.")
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
    local jobSet = {}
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
            if type(category.color) ~= "table" then
                Internal.failure(errors, prefix .. ".color", "Color must be three integers.")
            else
                local color = category.color
                if not (U.IsInteger(color[1]).Between(0, 255) and U.IsInteger(color[2]).Between(0, 255)
                    and U.IsInteger(color[3]).Between(0, 255)) then
                    Internal.failure(errors, prefix .. ".color", "Color channels must be integers from 0 to 255.")
                end
            end
            if category.enabled ~= nil and type(category.enabled) ~= "boolean" then
                Internal.failure(errors, prefix .. ".enabled", "Enabled must be true or false.")
            end
            if category.sort ~= nil and not U.IsInteger(category.sort).Between(0, 100000) then
                Internal.failure(errors, prefix .. ".sort", "Sort must be a non-negative integer.")
            end
            if category.min_playtime_minutes ~= nil
                and not U.IsInteger(category.min_playtime_minutes).Between(0, 525600) then
                Internal.failure(errors, prefix .. ".min_playtime_minutes", "Minimum playtime must be 0-525600 minutes.")
            end
            validateIdList(category.jobs, "jobs", jobSet, "job", errors, prefix, false)
            validateIdList(category.ranks, "ranks", nil, "rank", errors, prefix, true)
            validateIdList(category.member_jobs, "member_jobs", jobSet, "job", errors, prefix, false)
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
        if not U.IsInteger(color[channel]).Between(0, 255) then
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
    local valid = integer and U.IsInteger(value).IsValid() or U.IsFiniteNumber(value)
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

    local itemById, itemWeaponClass, jobSet, weaponClasses = {}, {}, {}, {}
    for _, entry in ipairs(CatalogInternal.ItemsWithPaths(payload)) do
        local item, category = entry.item, entry.category
        if type(item.id) == "string" then
            itemById[item.id] = item
            local weaponClass = category.weaponClass and category.weaponClass(item) or ""
            itemWeaponClass[item.id] = weaponClass
            if weaponClass ~= "" then weaponClasses[weaponClass] = true end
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
            if not U.IsInteger(entry.price).Between(0, 1000000000) then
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
            if entry.exclusive_group == "" then entry.exclusive_group = nil end
            if entry.exclusive_group ~= nil then
                if entry.kind ~= "permanent_weapon" then
                    Internal.failure(errors, prefix .. ".exclusive_group", "Exclusive groups are only supported for permanent weapons.")
                elseif type(entry.exclusive_group) ~= "string" or #entry.exclusive_group > 64
                    or not entry.exclusive_group:match("^[a-z0-9_%-]+$") then
                    Internal.failure(errors, prefix .. ".exclusive_group", "Exclusive group must use lowercase letters, digits, _ or - (maximum 64).")
                end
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
            elseif entry.kind == "special_weapon" or entry.kind == "permanent_weapon" then
                local item = itemById[entry.item_id]
                if not item then
                    Internal.failure(errors, prefix .. ".item_id", "Unknown item: " .. tostring(entry.item_id))
                elseif itemWeaponClass[entry.item_id] == nil or itemWeaponClass[entry.item_id] == "" then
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
                            if not U.IsInteger(content.quantity).Between(1, 99) then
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
                            if not U.IsInteger(drop.weight).Between(1, 100000) then
                                Internal.failure(errors, prefix .. ".drops", "Case weights must be 1-100000.")
                            end
                            if not U.IsInteger(drop.quantity).Between(1, 99) then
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
Internal.validateCategories = validateCategories
Internal.validatePositions = validatePositions
Internal.validateCreditShop = validateCreditShop



-- =========================================================================================================
-- Registration
-- =========================================================================================================
CatalogValidation.Init(function(ctx)
    ctx.SetService(Internal)
end)
