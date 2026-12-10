-- =========================================================================================================
-- LifeRP / client/admin_forms.lua
-- Typed configuration forms. Draft payloads stay internal; administrators never edit serialized data.
-- =========================================================================================================

local UI = LifeRP.UI
local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Schema = LifeRP.ConfigSchema

-- =========================================================================================================
-- Form definitions
-- =========================================================================================================

local CAPABILITIES = {
    { "police.arrest", "Can arrest players" },
    { "players.heal", "Can heal players" },
    { "sandbox.build", "Can build with tools" },
}
local JOB_FIELDS = {
    { "id", "Stable identifier", "id" },
    { "name", "Name", "string" },
    { "description", "Description", "text" },
    { "salary", "Salary", "number" },
    { "max", "Maximum players (0 = unlimited)", "number" },
    { "sort", "Display order", "number" },
    { "color", "Job color", "color" },
    { "capabilities", "Permissions granted by this job", "capabilities" },
}
local ITEM_FIELDS = {
    { "id", "Stable identifier", "id" },
    { "name", "Name", "string" },
    { "category", "Category", "string" },
    { "description", "Description", "text" },
    { "model", "World model", "string" },
    { "width", "Bag width (cells)", "number" },
    { "height", "Bag height (cells)", "number" },
    { "container_cols", "Container columns granted while equipped (0 = none)", "number" },
    { "container_rows", "Container rows granted while equipped (0 = none)", "number" },
    { "stackable", "Allow stacking", "bool" },
    { "max_stack", "Maximum items per stack (1 if stacking is off)", "number" },
    { "weapon_class", "Installed weapon class (optional)", "string" },
    { "adapter", "Weapon adapter", "choice", { { "", "None" }, { "swep", "Native / scripted weapon" } } },
    { "usable", "Use action", "choice", { { "none", "No use action" }, { "heal", "Restore health" } } },
    { "use_health", "Health restored", "number" },
    { "sellable", "Allow selling", "bool" },
    { "sell_price", "Sale value", "number" },
    { "enabled", "Available", "bool" },
    { "sort", "Display order", "number" },
}
local OFFER_FIELDS = {
    { "id", "Stable identifier", "id" },
    { "item_id", "Item", "item" },
    { "price", "Purchase price", "number" },
    { "quantity", "Quantity delivered", "number" },
    { "enabled", "Available in the shop", "bool" },
    { "sort", "Display order", "number" },
}
local DOOR_FIELDS = {
    { "map", "Map", "id" }, { "key", "Door identifier", "id" }, { "price", "Purchase price", "number" },
}
local POSITION_FIELDS = {
    { "map", "Map", "id" },
    { "kind", "Location", "location", { { "spawn", "Player spawn" }, { "jail", "Jail" }, { "release", "Release" } } },
    { "x", "Position X", "number" }, { "y", "Position Y", "number" }, { "z", "Position Z", "number" },
    { "pitch", "Pitch", "number" }, { "yaw", "Facing direction", "number" }, { "roll", "Roll", "number" },
}
local DETAIL_LABELS = {
    id = "Identifier", item_id = "Item", version = "Version", generation = "Reload number",
    ok = "Completed successfully", error = "Failure", message = "Message", code = "Error",
    baseRevision = "Previous revision", revertedFrom = "Restored revision", changes = "Changed settings",
    delta = "Balance adjustment", reason = "Reason", removed = "Props removed", recordId = "Arrest record",
    map = "Map", key = "Door", name = "Name", salary = "Salary", max = "Maximum players",
    sort = "Display order", capabilities = "Job permissions", color = "Color", enabled = "Available",
    container_cols = "Container columns", container_rows = "Container rows",
    weapon_class = "Weapon class", max_stack = "Maximum stack",
    sell_price = "Sale value", use_health = "Health restored", itemId = "Item",
    sandbox_build = "Building", police_arrest = "Arrest", players_heal = "Healing",
}
local ACTION_LABELS = {
    ["module.reload"] = "Module reloaded", ["config.publish"] = "Configuration published",
    ["config.revert"] = "Configuration restored", ["inventory.return"] = "Item returned to its owner",
    ["inventory.reconcile"] = "Pending inventory operations retried", ["economy.adjust"] = "Balance adjusted",
    ["properties.release"] = "Property released", ["police.arrest"] = "Character arrested",
    ["protection.cleanup"] = "Player props removed",
}
local activeEditor

-- =========================================================================================================
-- Readable information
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
    return DETAIL_LABELS[key] or tostring(key):gsub("_", " "):gsub("(%l)(%u)", "%1 %2")
end

function UI.AdminDetailText(value)
    if type(value) ~= "table" then return "No additional details." end
    local lines = {}
    local function append(record, indent)
        for _, key in ipairs(sortedKeys(record)) do
            local child = record[key]
            local label = type(key) == "number" and tostring(key) or detailLabel(key)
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
    append(value or {}, "")
    return #lines > 0 and table.concat(lines, "\n") or "No additional details."
end

function UI.AdminAuditTitle(entry)
    local action = ACTION_LABELS[entry.action] or detailLabel(entry.action)
    if entry.details and entry.details.ok == false then action = "Failed: " .. action end
    return action .. (entry.target and (" - " .. entry.target) or "")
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

-- =========================================================================================================
-- Lists and typed inputs
-- =========================================================================================================

function UI.StringListEditor(parent, initial, width, height, onChange, options)
    local panel = UI.Panel(parent, 0, 0, width, height)
    local values = U.Copy(initial or {})
    function panel:GetValues() return U.Copy(values) end
    local function changed()
        if onChange then onChange(U.Copy(values)) end
    end
    if options then
        for index, option in ipairs(options) do
            local check = vgui.Create("DCheckBoxLabel", panel)
            check:SetPos(8, 8 + (index - 1) * 28)
            check:SetSize(width - 16, 24)
            check:SetText(option[2])
            check:SetTextColor(UI.Theme.text)
            local selected = false
            for _, value in ipairs(values) do if value == option[1] then selected = true end end
            check:SetChecked(selected)
            check.OnChange = function(_, enabled)
                for i = #values, 1, -1 do if values[i] == option[1] then table.remove(values, i) end end
                if enabled then values[#values + 1] = option[1] end
                changed()
            end
        end
        return panel
    end
    local list = UI.CreateScroll(panel)
    list:SetPos(8, 8)
    list:SetSize(width - 16, height - 56)
    local function render()
        list:GetCanvas():Clear()
        for index, value in ipairs(values) do
            local row = UI.Panel(list, 0, (index - 1) * 30, width - 32, 26)
            list:AddItem(row)
            local label = UI.Label(row, value)
            label:SetPos(6, 3)
            label:SetSize(width - 130, 20)
            local remove = UI.Button(row, "Remove", function()
                table.remove(values, index)
                changed()
                render()
            end)
            remove:SetPos(width - 110, 2)
            remove:SetSize(72, 22)
        end
    end
    local entry = UI.TextEntry(panel)
    entry:SetPos(8, height - 40)
    entry:SetSize(width - 104, 30)
    entry:SetPlaceholderText("Tool name")
    local add = UI.Button(panel, "Add", function()
        local value = U.Trim(entry:GetValue())
        if value == "" then return end
        for _, existing in ipairs(values) do if existing == value then return end end
        values[#values + 1] = value
        entry:SetText("")
        changed()
        render()
    end)
    add:SetPos(width - 88, height - 40)
    add:SetSize(80, 30)
    render()
    return panel
end

local function addInput(content, field, value, y, existing, payload)
    local key, title, kind = field[1], field[2], field[3]
    local width = content:GetWide() - 24
    local label = UI.Label(content, title)
    label:SetPos(12, y)
    label:SetSize(width, 24)
    local top = y
    local stacked = kind == "text" or kind == "color" or kind == "capabilities"
    local inputX = stacked and 12 or math.floor(content:GetWide() * 0.48)
    local inputWidth = stacked and width or content:GetWide() - inputX - 12
    label:SetSize(stacked and width or inputX - 24, 24)
    if stacked then y = y + 28 end
    local control, read
    local height = 32
    if kind == "bool" then
        control = vgui.Create("DCheckBox", content)
        control:SetChecked(value == true)
        read = function() return control:GetChecked() end
    elseif kind == "color" then
        height = 180
        control = vgui.Create("DColorMixer", content)
        control:SetPalette(false)
        control:SetAlphaBar(false)
        control:SetWangs(true)
        value = value or { 200, 200, 200 }
        control:SetColor(Color(value[1], value[2], value[3]))
        read = function()
            local color = control:GetColor()
            return { math.floor(color.r + 0.5), math.floor(color.g + 0.5), math.floor(color.b + 0.5) }
        end
    elseif kind == "capabilities" then
        height = 100
        control = UI.StringListEditor(content, value, inputWidth, height, nil, CAPABILITIES)
        read = function() return control:GetValues() end
    elseif kind == "choice" or kind == "item" or kind == "location" then
        control = UI.ComboBox(content)
        local choices = field[4] or {}
        if kind == "item" then
            choices = {}
            for _, item in ipairs(payload.items) do choices[#choices + 1] = { item.id, item.name } end
        end
        local selected = value
        for _, option in ipairs(choices) do
            control:AddChoice(option[2], option[1])
            if option[1] == value then control:SetValue(option[2]) end
        end
        control.OnSelect = function(_, _, _, data) selected = data end
        control:SetEnabled(not (existing and kind == "location"))
        read = function() return selected end
    else
        control = UI.TextEntry(content)
        if kind == "text" then
            height = 90
            control:SetMultiline(true)
        end
        control:SetText(value == nil and "" or tostring(value))
        control:SetEditable(not (existing and kind == "id"))
        read = function()
            if existing and kind == "id" then return value end
            local raw = control:GetValue()
            return kind == "number" and (tonumber(raw) or (raw == "" and 0 or raw)) or raw
        end
    end
    control:SetPos(inputX, y)
    control:SetSize(kind == "bool" and 24 or inputWidth, kind == "bool" and 24 or height)
    return read, stacked and (y + height + 8) or (top + 36)
end

local function openEditor(owner, title, fields, record, existing, payload, apply)
    if IsValid(activeEditor) then activeEditor:Remove() end
    local frame = UI.CreateFrame(title, 600, 700)
    activeEditor = frame
    local scroll = UI.CreateScroll(frame)
    scroll:SetPos(12, 44)
    scroll:SetSize(frame:GetWide() - 24, frame:GetTall() - 190)
    local content = UI.Panel(scroll, 0, 0, frame:GetWide() - 40, 100)
    scroll:AddItem(content)
    local getters, y = {}, 12
    for _, field in ipairs(fields) do
        if not (existing and field[1] == "id") then
            getters[field[1]], y = addInput(content, field, record[field[1]], y, existing, payload)
        end
    end
    content:SetTall(y)
    scroll:SetTall(frame:GetTall() - 104)
    local status = UI.ReadOnlyText(frame, "")
    status:SetPos(12, frame:GetTall() - 134)
    status:SetSize(frame:GetWide() - 24, 72)
    status:SetVisible(false)
    local save = UI.Button(frame, "Apply to draft", function()
        if not IsValid(frame) or not IsValid(owner) then return end
        local value = U.Copy(record)
        for key, getter in pairs(getters) do value[key] = getter() end
        local ok, message = apply(value)
        if not ok then
            status:SetText(message)
            status:SetTextColor(UI.Theme.danger)
            status:SetVisible(true)
            scroll:SetTall(frame:GetTall() - 190)
            return
        end
        frame:Remove()
    end, "primary")
    save:SetPos(12, frame:GetTall() - 50)
    save:SetSize(180, 32)
    local cancel = UI.Button(frame, "Cancel", function() frame:Remove() end)
    cancel:SetPos(204, frame:GetTall() - 50)
    cancel:SetSize(120, 32)
    local think = frame.Think
    frame.Think = function(self)
        if think then think(self) end
        if not IsValid(owner) then self:Remove() end
    end
end

-- =========================================================================================================
-- Catalog workflow
-- =========================================================================================================

local function recordsFor(payload, key)
    if key == "jobs" or key == "items" or key == "offers" then return U.Copy(payload[key]) end
    local records = {}
    local maps = key == "doors" and payload.doors.overrides or payload.positions.maps
    for _, map in ipairs(sortedKeys(maps)) do
        for _, name in ipairs(sortedKeys(maps[map])) do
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
    if key == "jobs" or key == "items" or key == "offers" then payload[key] = records; return end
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
        for _, issue in ipairs(result.errors) do messages[#messages + 1] = detailLabel(issue.key) .. ": " .. issue.message end
        return false, table.concat(messages, "\n")
    end
    writeRecords(payload, key, records)
    return true
end

local function buildRecordList(sheet, title, key, fields, payload, editable, changed)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet(title, scroll)
    local content = UI.Panel(scroll, 0, 0, scroll.ContentWidth, (key == "doors" or key == "positions") and 222 or 166)
    scroll:AddItem(content)
    local selected, render
    local function edit(record, existing, previous)
        local original = U.Copy(previous or record)
        openEditor(scroll, (existing and "Edit " or "Add ") .. title, fields, record, existing, payload, function(value)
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
        local width = content:GetWide()
        local picker = UI.ComboBox(content)
        picker:SetPos(8, 8)
        picker:SetSize(width - 16, 32)
        for i, record in ipairs(records) do
            local label = record.name or record.id or (record.map .. " - " .. (record.kind or record.key))
            picker:AddChoice(label, i)
            if i == 1 then picker:SetValue(label) end
        end
        if #records == 0 then picker:SetValue("No records yet") end
        local summary = UI.Label(content, selected and summaryFor(key, selected, payload) or "No records.")
        summary:SetPos(8, 92)
        summary:SetSize(width - 16, 64)
        picker.OnSelect = function(_, _, _, index)
            selected = records[index]
            summary:SetText(selected and summaryFor(key, selected, payload) or "No records.")
        end
        local add = UI.Button(content, "Add", function()
            local defaults = Schema.Defaults()
            local record = U.Copy((defaults[key] or {})[1] or {})
            if key == "doors" then record = { map = game.GetMap(), key = "", price = payload.properties.default_price } end
            if key == "positions" then record = { map = game.GetMap(), kind = "spawn", x = 0, y = 0, z = 0, pitch = 0, yaw = 0, roll = 0 } end
            if record.id then record.id = ""; record.name = key ~= "offers" and "" or nil end
            edit(record, false)
        end)
        add:SetPos(8, 50)
        add:SetSize(90, 32)
        add:SetEnabled(editable)
        local editButton = UI.Button(content, "Edit selected", function() if selected then edit(selected, true) end end)
        editButton:SetPos(106, 50)
        editButton:SetSize(130, 32)
        editButton:SetEnabled(editable and selected ~= nil)
        local remove = UI.Button(content, "Remove selected", function()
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
        remove:SetPos(244, 50)
        remove:SetSize(150, 32)
        remove:SetEnabled(editable and selected ~= nil)
        if key == "doors" or key == "positions" then
            local captureKind = "spawn"
            if key == "positions" then
                local kind = UI.ComboBox(content)
                kind:SetPos(206, 176)
                kind:SetSize(180, 32)
                kind:SetValue("Player spawn")
                for _, option in ipairs(POSITION_FIELDS[2][4]) do kind:AddChoice(option[2], option[1]) end
                kind.OnSelect = function(_, _, _, value) captureKind = value end
            end
            local capture = UI.Button(content, key == "doors" and "Use looked-at door" or "Use my position", function()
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
            capture:SetPos(8, 176)
            capture:SetSize(190, 32)
            capture:SetEnabled(editable)
        end
    end
    render()
end

function UI.BuildAdminCatalog(sheet, payload, editable, changed)
    local page = vgui.Create("DPanel", sheet)
    sheet:AddSheet("Catalog", page, "icon16/box.png")
    page.Paint = function() end
    local tabs = UI.CreateTabs(page, page:GetWide() - 8, page:GetTall() - 8)
    tabs:SetPos(4, 4)
    buildRecordList(tabs, "Jobs", "jobs", JOB_FIELDS, payload, editable, changed)
    buildRecordList(tabs, "Items", "items", ITEM_FIELDS, payload, editable, changed)
    buildRecordList(tabs, "Offers", "offers", OFFER_FIELDS, payload, editable, changed)
    buildRecordList(tabs, "Doors", "doors", DOOR_FIELDS, payload, editable, changed)
    buildRecordList(tabs, "Positions", "positions", POSITION_FIELDS, payload, editable, changed)
end
