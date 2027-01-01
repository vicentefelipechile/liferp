-- =========================================================================================================
-- LifeRP / client/admin_panel/pocket.lua
-- Pocket tab: installed entity classes and entity item definitions with the shared catalog editor shell.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Schema = LifeRP.ConfigSchema

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Pocket = Core.Extend("admin_panel").To("pocket")
local Shared = Pocket.Category().Shared
local Priv = Enums.Privilege

local DEFAULT_MODEL = "models/props_junk/cardboard_box004a.mdl"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function entityCategory()
    return LifeRP.Catalog.Category("entity")
end

local function pocketTitle(record)
    local name = record.name
    if type(name) == "string" and name ~= "" then return name end
    local info = record._installed
    if info and type(info.name) == "string" and info.name ~= "" then return info.name end
    return tostring(record.id or "Unnamed")
end

local function pocketDetail(record)
    local stateText
    if record._pocketable then
        stateText = "Pocketable"
    elseif record._undefined then
        stateText = "No definition"
    else
        stateText = "Defined"
    end
    return tostring(record.id or "—") .. " · " .. stateText
end

local function errorsText(result)
    local messages = {}
    for index, issue in ipairs(result.errors or {}) do
        if index > 5 then
            messages[#messages + 1] = "..."
            break
        end
        messages[#messages + 1] = Shared.detailLabel(issue.key) .. ": " .. tostring(issue.message)
    end
    return table.concat(messages, " | ")
end

local function pocketSetOf(payload)
    local set = {}
    local list = payload.inventory and payload.inventory.pocketable_entities
    if type(list) == "table" then
        for _, class in ipairs(list) do
            if type(class) == "string" and class ~= "" then set[class] = true end
        end
    end
    return set
end

local function buildTemplate(class, info)
    local definition = LifeRP.Catalog.NewItem("entity")
    definition.id = class
    definition.name = (info and type(info.name) == "string" and info.name ~= "" and info.name)
        or (class:gsub("_", " "):gsub("^%l", string.upper))
    definition.category = (info and type(info.category) == "string" and info.category ~= "" and info.category) or "Gear"
    definition.description = ""
    definition.model = (info and type(info.worldModel) == "string" and info.worldModel ~= "" and info.worldModel) or DEFAULT_MODEL
    definition.usable = "none"
    definition.purchasable = false
    definition.sellable = true
    definition.sort = 90
    return definition
end

local function collectRecords(payload, entityInfo)
    local category = entityCategory()
    local items = {}
    for _, raw in ipairs(U.GetPath(payload, category.configKey) or {}) do
        if type(raw) == "table" then items[#items + 1] = U.Copy(raw) end
    end
    local byId = {}
    for _, item in ipairs(items) do
        if type(item.id) == "string" then byId[item.id] = item end
    end
    local pocketSet = pocketSetOf(payload)
    local records, seen = {}, {}
    for class, info in pairs(entityInfo) do
        if type(class) == "string" and class ~= "" then
            local record = byId[class] and U.Copy(byId[class]) or buildTemplate(class, info)
            record._undefined = byId[class] == nil
            record._installed = info
            record._pocketable = pocketSet[class] == true
            records[#records + 1] = record
            seen[class] = true
        end
    end
    for _, item in ipairs(items) do
        if type(item.id) == "string" and not seen[item.id] then
            local record = U.Copy(item)
            record._undefined = false
            record._installed = entityInfo[item.id]
            record._pocketable = pocketSet[item.id] == true
            records[#records + 1] = record
            seen[item.id] = true
        end
    end
    table.sort(records, function(a, b)
        local left, right = string.lower(pocketTitle(a)), string.lower(pocketTitle(b))
        if left ~= right then return left < right end
        return tostring(a.id) < tostring(b.id)
    end)
    return records
end

local function savePocket(working)
    local payload = Shared.Admin.payload
    local record = U.Copy(working)
    local pocketable = record._pocketable == true
    record._pocketable = nil
    record._undefined = nil
    record._installed = nil
    local category = entityCategory()
    local key = category.configKey
    local list = {}
    for _, raw in ipairs(U.GetPath(payload, key) or {}) do
        if type(raw) == "table" then list[#list + 1] = U.Copy(raw) end
    end
    local index
    for i, item in ipairs(list) do
        if item.id == record.id then index = i break end
    end
    if index then list[index] = record else list[#list + 1] = record end
    local pocket = {}
    local existing = payload.inventory and payload.inventory.pocketable_entities
    if type(existing) == "table" then
        pocket = U.Copy(existing)
    end
    for i = #pocket, 1, -1 do
        if pocket[i] == record.id then table.remove(pocket, i) end
    end
    if pocketable then pocket[#pocket + 1] = record.id end
    local candidate = U.Copy(payload)
    U.SetPath(candidate, key, list)
    candidate.inventory = type(candidate.inventory) == "table" and candidate.inventory or {}
    candidate.inventory.pocketable_entities = pocket
    local result = Schema.Validate(candidate)
    if not result.ok then return false, errorsText(result) end
    U.SetPath(payload, key, list)
    payload.inventory.pocketable_entities = pocket
    return true
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildPocketTab(page)
    local entityInfo = {}
    local fields, sections = UI.CatalogItemLayout("entity")
    fields._pocketable = {
        key = "_pocketable", label = "Pocketable entity", kind = "bool",
        description = "Allow the pocket to convert this installed entity class into the defined inventory item.",
    }
    local pocketSections = { { title = "Pocket access", fields = { "_pocketable" } } }
    for _, section in ipairs(sections) do
        pocketSections[#pocketSections + 1] = { title = section.title, fields = U.Copy(section.fields) }
    end
    local function payload() return Shared.Admin.payload end
    local editor = UI.BuildCatalogEditor(page, {
        editable = Shared.can(Priv.CONFIG_EDIT),
        changed = Shared.markDraftDirty,
        payload = payload,
        fields = fields,
        sections = pocketSections,
        filters = {
            { id = "all", label = "All", test = function() return true end },
            { id = "defined", label = "Defined", test = function(record) return record._undefined ~= true end },
            { id = "pocketable", label = "Pocket", test = function(record) return record._pocketable == true end },
            { id = "undefined", label = "No def.", test = function(record) return record._undefined == true end },
        },
        searchPlaceholder = "Search name or class...",
        addLabel = "Add to draft",
        saveLabel = "Save changes",
        savedMessage = "Definition saved to draft.",
        emptyTitle = "No entity classes",
        emptyMessage = "No installed entity classes or entity items were found.",
        showPreview = true,
        isNew = function(record) return record._undefined == true end,
        fieldEditable = function(field)
            if field.key == "id" then return false end
            return true
        end,
        keyOf = function(record) return record.id end,
        titleOf = pocketTitle,
        detailOf = pocketDetail,
        searchText = function(record)
            local info = record._installed
            if not info then return "" end
            return tostring(info.name or "") .. " " .. tostring(info.category or "") .. " " .. tostring(info.worldModel or "")
        end,
        getRecords = function() return collectRecords(payload(), entityInfo) end,
        save = function(working) return savePocket(working) end,
        saved = function() Shared.saveDraft(true) end,
    })

    Core.Request("admin.entityClasses", {}, function(result)
        if not IsValid(page) then return end
        if result.ok then
            for _, entry in ipairs(result.data.classes or {}) do
                entityInfo[entry.class] = entry
            end
        else
            UI.Notify(result.error and result.error.message or "Could not list installed entities.", "error")
        end
        editor.Refresh()
    end)
end

Shared.buildPocketTab = buildPocketTab

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Pocket.Start(function(ctx)
end)
