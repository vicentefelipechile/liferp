-- =========================================================================================================
-- LifeRP / client/admin_forms/catalog.lua
-- Catalog workflow: record lists and typed editors.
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

local Catalog = LifeRP.Core.Extend("admin_forms").To("catalog")
local Shared = Catalog.Category().Shared

local PICKER_HEIGHT = 32
local SUMMARY_HEIGHT = 64
local ADD_WIDTH = 90
local EDIT_WIDTH = 130
local REMOVE_WIDTH = 150
local DUPLICATE_WIDTH = 150
local CAPTURE_WIDTH = 190
local KIND_WIDTH = 180
local BUTTON_HEIGHT = 32

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function recordsFor(payload, key)
    if key == "jobs" or key == "items" or key == "offers" or key == "categories" then return U.Copy(payload[key] or {}) end
    local records = {}
    local maps = key == "doors" and payload.doors.overrides or payload.positions.maps
    for _, map in ipairs(Shared.sortedKeys(maps)) do
        for _, name in ipairs(Shared.sortedKeys(maps[map])) do
            local value = maps[map][name]
            if key == "doors" then
                records[#records + 1] = { map = map, key = name, price = value }
            else
                local ang = value.ang or {}
                records[#records + 1] = { map = map, kind = name, x = value.pos.x, y = value.pos.y, z = value.pos.z,
                    pitch = ang.p or 0, yaw = ang.y or 0, roll = ang.r or 0 }
            end
        end
    end
    return records
end
local function writeRecords(payload, key, records)
    if key == "jobs" or key == "items" or key == "offers" or key == "categories" then payload[key] = records; return end
    local maps = key == "doors" and payload.doors.overrides or payload.positions.maps
    for map in pairs(maps) do maps[map] = {} end
    for _, record in ipairs(records) do
        maps[record.map] = maps[record.map] or {}
        if key == "doors" then
            maps[record.map][record.key] = record.price
        else
            maps[record.map][record.kind] = { pos = { x = record.x, y = record.y, z = record.z },
                ang = { p = record.pitch, y = record.yaw, r = record.roll } }
        end
    end
end
local function recordKey(record)
    return record.id or (tostring(record.map) .. "/" .. tostring(record.key or record.kind))
end
local function summaryFor(key, record, payload)
    if key == "jobs" then
        return string.format("Salary: %s | Players: %s", UI.Money(record.salary),
            record.max == 0 and "Unlimited" or tostring(record.max))
    elseif key == "items" then
        return string.format("%s | Bag: %s x %s | %s", record.category, record.width, record.height,
            record.enabled == false and "Disabled" or "Available")
    elseif key == "offers" then
        local name = record.item_id
        for _, item in ipairs(payload.items) do if item.id == record.item_id then name = item.name; break end end
        return string.format("%s x%s | %s | %s", name, record.quantity or 1, UI.Money(record.price),
            record.enabled == false and "Disabled" or "Available")
    elseif key == "categories" then
        return string.format("%s | Price %s%% | Playtime %s min | %s",
            record.name or record.id, tostring(record.price_percent or 100),
            tostring(record.min_playtime_minutes or 0),
            record.enabled == false and "Disabled" or "Available")
    elseif key == "doors" then
        return record.map .. " | " .. UI.Money(record.price)
    end
    return string.format("%s | %s | Position: %.1f, %.1f, %.1f", record.map, record.kind, record.x, record.y, record.z)
end
local function validateChange(payload, key, records)
    local candidate = U.Copy(payload)
    writeRecords(candidate, key, records)
    local result = Schema.Validate(candidate)
    if not result.ok then
        local messages = {}
        for _, issue in ipairs(result.errors) do messages[#messages + 1] = Shared.detailLabel(issue.key) .. ": " .. issue.message end
        return false, table.concat(messages, "\n")
    end
    writeRecords(payload, key, records)
    return true
end
local function buildRecordList(sheet, title, key, fields, payload, editable, changed)
    local scroll = UI.Scroll(sheet)
    scroll:Dock(FILL)
    local content = UI.FillScroll(scroll)
    local selected, render
    local function edit(record, existing, previous)
        local original = U.Copy(previous or record)
        Shared.openEditor(scroll, (existing and "Edit " or "Add ") .. title, fields, record, existing, payload, function(value)
            local records = recordsFor(payload, key)
            local index
            for i, current in ipairs(records) do
                if recordKey(current) == recordKey(original) then index = i; break end
            end
            if existing and (not index or not U.DeepEqual(records[index], original)) then
                return false, "This record changed while the form was open. Close it and select the record again."
            end
            if not existing and index then return false, "That identifier already exists. Edit its existing record instead." end
            if existing then records[index] = value else records[#records + 1] = value end
            local ok, message = validateChange(payload, key, records)
            if not ok then return false, message end
            changed()
            render()
            return true
        end)
    end
    render = function()
        if not IsValid(content) then return end
        content:Clear()
        local records = recordsFor(payload, key)
        selected = records[1]
        local picker = UI.ComboBox(content)
        picker:Dock(TOP)
        picker:SetTall(PICKER_HEIGHT)
        picker:DockMargin(0, 0, 0, UI.Spacing.sm)
        for i, record in ipairs(records) do
            local label = record.name or record.id or (record.map .. " - " .. (record.kind or record.key))
            picker:AddChoice(label, i)
            if i == 1 then picker:SetValue(label) end
        end
        if #records == 0 then picker:SetValue("No records yet") end
        local actions = UI.Toolbar(content)
        local add = UI.Button(actions, "Add", function()
            local defaults = Schema.Defaults()
            local record = U.Copy((defaults[key] or {})[1] or {})
            if key == "doors" then record = { map = game.GetMap(), key = "", price = payload.properties.default_price } end
            if key == "positions" then record = { map = game.GetMap(), kind = Enums.PositionKind.SPAWN, x = 0, y = 0, z = 0, pitch = 0, yaw = 0, roll = 0 } end
            if record.id then record.id = ""; record.name = key ~= "offers" and "" or nil end
            if key == "categories" then
                record.color = record.color or { 160, 160, 160 }
                record.jobs = record.jobs or {}
                record.ranks = record.ranks or {}
                record.weapons = record.weapons or {}
                record.member_jobs = record.member_jobs or {}
                record.entities = record.entities or {}
                record.price_percent = record.price_percent or 100
                record.min_playtime_minutes = record.min_playtime_minutes or 0
                record.enabled = true
                record.sort = record.sort or 100
            end
            edit(record, false)
        end)
        add:SetWide(ADD_WIDTH)
        add:SetEnabled(editable)
        local editButton = UI.Button(actions, "Edit selected", function() if selected then edit(selected, true) end end)
        editButton:SetWide(EDIT_WIDTH)
        editButton:SetEnabled(editable and selected ~= nil)
        local remove = UI.Button(actions, "Remove selected", function()
            if not selected then return end
            local original = U.Copy(selected)
            UI.ConfirmAction(scroll, "Remove " .. (selected.name or selected.id or recordKey(selected)) .. " from the draft?", function()
                local remaining = {}
                for _, record in ipairs(recordsFor(payload, key)) do
                    if recordKey(record) == recordKey(original) then
                        if not U.DeepEqual(record, original) then
                            UI.Notify("The record changed. Select it again before removing it.", "error")
                            return
                        end
                    else
                        remaining[#remaining + 1] = record
                    end
                end
                local ok, message = validateChange(payload, key, remaining)
                if not ok then UI.Notify(message, "error"); return end
                changed()
                render()
            end)
        end, "danger")
        remove:SetWide(REMOVE_WIDTH)
        remove:SetEnabled(editable and selected ~= nil)
        if key == "jobs" then
            local duplicate = UI.Button(actions, "Duplicate selected", function()
                if not selected then return end
                local records = recordsFor(payload, key)
                local copy = U.Copy(selected)
                local used = {}
                for _, record in ipairs(records) do used[record.id] = true end
                local base = tostring(selected.id or "job") .. "_copy"
                local newId, suffix = base, 2
                while used[newId] do newId = base .. tostring(suffix); suffix = suffix + 1 end
                copy.id = newId
                copy.name = tostring(selected.name or newId) .. " (copy)"
                copy.enabled = true
                records[#records + 1] = copy
                local ok, message = validateChange(payload, key, records)
                if not ok then UI.Notify(message, "error"); return end
                changed()
                render()
            end)
            duplicate:SetWide(DUPLICATE_WIDTH)
            duplicate:SetEnabled(editable and selected ~= nil)
        end
        local summary = UI.Label(content, selected and summaryFor(key, selected, payload) or "No records.")
        summary:Dock(TOP)
        summary:SetTall(SUMMARY_HEIGHT)
        picker.OnSelect = function(_, _, _, index)
            selected = records[index]
            summary:SetText(selected and summaryFor(key, selected, payload) or "No records.")
        end
        if key == "doors" or key == "positions" then
            local captureBar = UI.Toolbar(content)
            local captureKind = Enums.PositionKind.SPAWN
            local capture = UI.Button(captureBar, key == "doors" and "Use looked-at door" or "Use my position", function()
                local selectedKind = captureKind
                Core.Request(key == "doors" and "properties.door" or "config.capturePosition", {}, function(result)
                    if not IsValid(content) then return end
                    if not result.ok then UI.Notify(result.error.message or "Could not capture.", "error"); return end
                    local data = result.data
                    local value
                    if key == "doors" then
                        value = { map = data.map, key = data.entityKey, price = data.price }
                    else
                        value = { map = data.map, kind = selectedKind, x = data.position.pos.x, y = data.position.pos.y,
                            z = data.position.pos.z, pitch = data.position.ang.p, yaw = data.position.ang.y, roll = data.position.ang.r }
                    end
                    local previous
                    for _, record in ipairs(recordsFor(payload, key)) do
                        if recordKey(record) == recordKey(value) then previous = record; break end
                    end
                    edit(value, previous ~= nil, previous)
                end)
            end)
            capture:SetWide(CAPTURE_WIDTH)
            capture:SetTall(BUTTON_HEIGHT)
            capture:SetEnabled(editable)
            if key == "positions" then
                local kind = UI.ComboBox(captureBar)
                kind:SetWide(KIND_WIDTH)
                kind:SetValue("Player spawn")
                for _, option in ipairs(Shared.POSITION_FIELDS[2][4]) do kind:AddChoice(option[2], option[1]) end
                kind.OnSelect = function(_, _, _, value) captureKind = value end
            end
        end
    end
    render()
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local CATALOG_SECTIONS = {
    { "jobs", "Jobs" },
    { "items", "Items" },
    { "offers", "Offers" },
    { "categories", "Categories" },
    { "doors", "Door prices" },
    { "positions", "Map positions" },
}

local function fieldsFor(key)
    if key == "jobs" then return Shared.JOB_FIELDS end
    if key == "items" then return Shared.ITEM_FIELDS end
    if key == "offers" then return Shared.OFFER_FIELDS end
    if key == "categories" then return Shared.CATEGORY_FIELDS end
    if key == "doors" then return Shared.DOOR_FIELDS end
    return Shared.POSITION_FIELDS
end

function UI.BuildAdminCatalogSection(parent, key, payload, editable, changed)
    for _, section in ipairs(CATALOG_SECTIONS) do
        if section[1] == key then
            buildRecordList(parent, section[2], key, fieldsFor(key), payload, editable, changed)
            return
        end
    end
    error("Unknown catalog section " .. tostring(key), 0)
end

function UI.CatalogSections()
    return CATALOG_SECTIONS
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Catalog.Start(function(ctx)
end)
