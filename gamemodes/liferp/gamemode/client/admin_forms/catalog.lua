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
local APPLY_WIDTH = 180
local CANCEL_WIDTH = 120
local REMOVE_WIDTH = 150
local DUPLICATE_WIDTH = 150
local JOB_LABEL_WIDTH = 180
local JOB_ROW_HEIGHT = 32
local JOB_CHECK_HEIGHT = 26
local JOB_COLOR_HEIGHT = 180
local CARD_LABEL_HEIGHT = 20
local CARD_DESC_HEIGHT = 28
local CARD_CONTROL_HEIGHT = 32
local CARD_CONTROL_WIDTH = 300
local CARD_ROW_PADDING = 16
local CARD_LIST_HEIGHT = 118
local CARD_TEXT_HEIGHT = 90
local CARD_COLOR_HEIGHT = 180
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
    if key == "items" then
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
-- One settings-style card per field: label and description on the left, control on the right
-- (below the label for list, text and color controls). Controls write to the working record
-- through onEdit and commit through onCommit; discrete controls commit at once, text entries
-- commit on Enter or focus loss.
local function buildFieldCard(content, field, value, existing, payload, editable, onEdit, onCommit)
    local key, labelText, kind = field[1], field[2], field[3]
    local stacked = kind == "text" or kind == "color" or kind == "capabilities" or kind == "list"
    local controlTall = kind == "text" and CARD_TEXT_HEIGHT or kind == "color" and CARD_COLOR_HEIGHT
        or (kind == "list" or kind == "capabilities") and CARD_LIST_HEIGHT or CARD_CONTROL_HEIGHT
    local tall = stacked
        and CARD_LABEL_HEIGHT + CARD_DESC_HEIGHT + UI.Spacing.xs + controlTall + CARD_ROW_PADDING
        or math.max(CARD_CONTROL_HEIGHT, CARD_LABEL_HEIGHT + CARD_DESC_HEIGHT) + CARD_ROW_PADDING

    local card = UI.Card(content)
    card:Dock(TOP)
    card:DockMargin(0, 0, 0, UI.Spacing.sm)
    card:SetTall(tall)

    local left = vgui.Create("DPanel", card)
    left.Paint = function() end
    local title = UI.Label(left, labelText, "LifeRP.Subtitle")
    title:Dock(TOP)
    title:SetTall(CARD_LABEL_HEIGHT)
    local description = UI.Label(left, field[5] or "", "LifeRP.Small", UI.Theme.muted)
    description:Dock(TOP)
    description:SetTall(CARD_DESC_HEIGHT)

    local host = vgui.Create("DPanel", card)
    host.Paint = function() end
    if stacked then
        left:Dock(TOP)
        left:SetTall(CARD_LABEL_HEIGHT + CARD_DESC_HEIGHT)
        host:Dock(TOP)
        host:SetTall(controlTall)
        host:DockMargin(0, UI.Spacing.xs, 0, 0)
    else
        left:Dock(FILL)
        host:Dock(RIGHT)
        host:SetWide(CARD_CONTROL_WIDTH)
        host:DockMargin(UI.Spacing.sm, 0, 0, 0)
    end

    local function commitOnLeave(entry)
        entry.OnEnter = function() onCommit() end
        entry.OnFocusChanged = function(_, gained) if not gained then onCommit() end end
    end

    if kind == "bool" then
        local check = vgui.Create("DCheckBox", host)
        check:Dock(LEFT)
        check:SetSize(24, 24)
        check:DockMargin(0, 4, UI.Spacing.xs, 4)
        local state = UI.Label(host, "")
        state:Dock(FILL)
        check:SetChecked(value == true or (value == nil and key == "enabled"))
        state:SetText(check:GetChecked() and "Enabled" or "Disabled")
        check.OnChange = function(_, enabled)
            state:SetText(enabled and "Enabled" or "Disabled")
            onEdit(key, enabled)
            onCommit()
        end
        check:SetEnabled(editable)
    elseif kind == "color" then
        local mixer = vgui.Create("DColorMixer", host)
        mixer:Dock(FILL)
        mixer:SetPalette(false)
        mixer:SetAlphaBar(false)
        mixer:SetWangs(true)
        local color = value or { 200, 200, 200 }
        mixer:SetColor(Color(color[1], color[2], color[3]))
        mixer:SetEnabled(editable)
        local lastCommit = 0
        mixer.ValueChanged = function(_, picked)
            onEdit(key, { math.floor(picked.r + 0.5), math.floor(picked.g + 0.5), math.floor(picked.b + 0.5) })
            if CurTime() - lastCommit > 0.25 then
                lastCommit = CurTime()
                onCommit()
            end
        end
    elseif kind == "capabilities" then
        UI.StringListEditor(host, value, nil, controlTall, function(newValues)
            onEdit(key, newValues)
            onCommit()
        end, Shared.CAPABILITIES)
    elseif kind == "list" then
        local choices = {}
        local source = field[4]
        if source == "items" then
            for _, item in ipairs(payload.items or {}) do choices[#choices + 1] = { item.id, item.name or item.id } end
        elseif source == "tools" then
            for _, tool in ipairs(Shared.JOB_TOOLS) do choices[#choices + 1] = { tool[1], tool[2] } end
        elseif source == "map_points" then
            local seen, keys = {}, {}
            for _, definitions in pairs((payload.positions and payload.positions.maps) or {}) do
                if type(definitions) == "table" then
                    for pointKey in pairs(definitions) do
                        if type(pointKey) == "string" and not seen[pointKey] then seen[pointKey] = true; keys[#keys + 1] = pointKey end
                    end
                end
            end
            table.sort(keys)
            for _, pointKey in ipairs(keys) do choices[#choices + 1] = { pointKey, pointKey } end
        elseif source == "jobs" then
            for _, job in ipairs(payload.jobs or {}) do choices[#choices + 1] = { job.id, job.name or job.id } end
        elseif source == "weapons" then
            for _, item in ipairs(payload.items or {}) do
                if type(item.weapon_class) == "string" and item.weapon_class ~= "" then
                    choices[#choices + 1] = { item.id, item.name or item.id }
                end
            end
        elseif source == "entities" then
            local seen = {}
            for _, item in ipairs(payload.items or {}) do
                if not (type(item.weapon_class) == "string" and item.weapon_class ~= "") then
                    seen[item.id] = true
                    choices[#choices + 1] = { item.id, item.name or item.id }
                end
            end
            for _, class in ipairs((payload.inventory and payload.inventory.pocketable_entities) or {}) do
                if type(class) == "string" and class ~= "" and not seen[class] then
                    seen[class] = true
                    choices[#choices + 1] = { class, class }
                end
            end
        elseif source == "ranks" or source == "models" or source == "weapon_classes" then
            choices = nil
        elseif source == "accesses" then
            local seen, keys = {}, {}
            for _, overrides in pairs((payload.doors and payload.doors.overrides) or {}) do
                if type(overrides) == "table" then
                    for doorKey in pairs(overrides) do
                        if type(doorKey) == "string" and not seen[doorKey] then seen[doorKey] = true; keys[#keys + 1] = doorKey end
                    end
                end
            end
            table.sort(keys)
            for _, doorKey in ipairs(keys) do choices[#choices + 1] = { doorKey, doorKey } end
        end
        UI.StringListEditor(host, value, nil, controlTall, function(newValues)
            onEdit(key, newValues)
            onCommit()
        end, choices)
    elseif kind == "choice" or kind == "item" or kind == "location" then
        local combo = UI.ComboBox(host)
        combo:Dock(TOP)
        combo:SetTall(CARD_CONTROL_HEIGHT)
        local choices = field[4] or {}
        if kind == "item" then
            choices = {}
            for _, item in ipairs(payload.items or {}) do choices[#choices + 1] = { item.id, item.name or item.id } end
        end
        for _, option in ipairs(choices) do
            combo:AddChoice(option[2], option[1])
            if option[1] == value then combo:SetValue(option[2]) end
        end
        combo.OnSelect = function(_, _, _, data)
            onEdit(key, data)
            onCommit()
        end
        combo:SetEnabled(editable and not (existing and kind == "location"))
    elseif kind == "number" then
        local entry = UI.TextEntry(host, "DNumberWang")
        entry:Dock(TOP)
        entry:SetTall(CARD_CONTROL_HEIGHT)
        entry:SetValue(value or 0)
        entry:SetEnabled(editable)
        entry.OnValueChange = function()
            local raw = entry:GetValue()
            onEdit(key, tonumber(raw) or (raw == "" and 0 or raw))
        end
        commitOnLeave(entry)
    else
        local entry = UI.TextEntry(host)
        entry:Dock(TOP)
        entry:SetTall(controlTall)
        if kind == "text" then entry:SetMultiline(true) end
        entry:SetText(value == nil and "" or tostring(value))
        entry:SetEditable(editable)
        entry.OnValueChange = function() onEdit(key, entry:GetValue()) end
        commitOnLeave(entry)
    end
end

local function buildRecordList(sheet, title, key, fields, payload, editable, changed)
    local scroll = UI.Scroll(sheet)
    scroll:Dock(FILL)
    local content = UI.FillScroll(scroll)
    local selected, selectedKey, editing, editingOriginal, editingNew
    local picker, summary, editorArea, removeButton, buildEditor, commitEditing

    local function startEditing(record, isNew, original)
        editing = U.Copy(record)
        editingOriginal = U.Copy(original or record)
        editingNew = isNew == true
        if not editingNew then selectedKey = recordKey(record) end
    end

    local function findSelected(records)
        if selectedKey then
            for _, record in ipairs(records) do
                if recordKey(record) == selectedKey then return record end
            end
        end
        return records[1]
    end

    commitEditing = function()
        if not editing then return end
        local wasNew = editingNew
        local value = U.Copy(editing)
        local records = recordsFor(payload, key)
        local index
        for i, record in ipairs(records) do
            if recordKey(record) == recordKey(editingOriginal) then index = i; break end
        end
        if not wasNew and (not index or not U.DeepEqual(records[index], editingOriginal)) then
            UI.Notify("This record changed. Select it again before applying.", "error")
            startEditing(findSelected(records) or editingOriginal, false)
            buildEditor()
            return
        end
        if wasNew then
            for _, record in ipairs(records) do
                if recordKey(record) == recordKey(value) then
                    UI.Notify("That identifier already exists. Edit its existing record instead.", "error")
                    return
                end
            end
            records[#records + 1] = value
        else
            records[index] = value
        end
        local ok, message = validateChange(payload, key, records)
        if not ok then
            UI.Notify(message, "error")
            if not wasNew then
                startEditing(editingOriginal, false)
                buildEditor()
            end
            return
        end
        changed()
        editingNew = false
        editingOriginal = U.Copy(value)
        editing = U.Copy(value)
        selectedKey = recordKey(value)
        if IsValid(summary) then summary:SetText(summaryFor(key, value, payload)) end
        if IsValid(picker) then
            picker:SetValue(value.name or value.id or (value.map .. " - " .. (value.kind or value.key)))
        end
        if IsValid(removeButton) then removeButton:SetEnabled(editable and selected ~= nil) end
        if wasNew then buildEditor() end
    end

    buildEditor = function()
        if not IsValid(editorArea) then return end
        editorArea:Clear()
        if not editing then return end
        for _, field in ipairs(fields) do
            if editingNew or field[1] ~= "id" then
                buildFieldCard(editorArea, field, editing[field[1]], not editingNew, payload, editable,
                    function(fieldKey, value) editing[fieldKey] = value end,
                    function() if not editingNew then commitEditing() end end)
            end
        end
        if editingNew then
            local actions = UI.Toolbar(editorArea)
            local addButton = UI.Button(actions, "Add to draft", function() commitEditing() end, "primary")
            addButton:SetWide(APPLY_WIDTH)
            addButton:SetEnabled(editable)
        end
    end

    local function rebuildPicker()
        local records = recordsFor(payload, key)
        selected = findSelected(records)
        if selected and not selectedKey then selectedKey = recordKey(selected) end
        picker:Clear()
        for i, record in ipairs(records) do
            local label = record.name or record.id or (record.map .. " - " .. (record.kind or record.key))
            picker:AddChoice(label, i)
            if record == selected then picker:SetValue(label) end
        end
        if #records == 0 then picker:SetValue("No records yet") end
        if IsValid(summary) then
            summary:SetText(selected and summaryFor(key, selected, payload) or "No records.")
        end
        if IsValid(removeButton) then removeButton:SetEnabled(editable and selected ~= nil) end
    end

    picker = UI.ComboBox(content)
    picker:Dock(TOP)
    picker:SetTall(PICKER_HEIGHT)
    picker:DockMargin(0, 0, 0, UI.Spacing.sm)
    picker.OnSelect = function(_, _, _, index)
        local records = recordsFor(payload, key)
        selected = records[index]
        if selected then
            startEditing(selected, false)
            if IsValid(summary) then summary:SetText(summaryFor(key, selected, payload)) end
            buildEditor()
        end
    end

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
        startEditing(record, true, record)
        buildEditor()
    end)
    add:SetWide(ADD_WIDTH)
    add:SetEnabled(editable)
    removeButton = UI.Button(actions, "Remove selected", function()
        if not selected then return end
        local original = U.Copy(selected)
        UI.ConfirmAction(scroll, "Remove " .. (selected.name or selected.id or recordKey(selected)) .. " from the draft?", function()
            local remaining = {}
            for _, record in ipairs(recordsFor(payload, key)) do
                if recordKey(record) ~= recordKey(original) then remaining[#remaining + 1] = record end
            end
            local ok, message = validateChange(payload, key, remaining)
            if not ok then UI.Notify(message, "error"); return end
            changed()
            selectedKey = nil
            editing = nil
            rebuildPicker()
            if selected then startEditing(selected, false) end
            buildEditor()
        end)
    end, "danger")
    removeButton:SetWide(REMOVE_WIDTH)

    summary = UI.Label(content, "")
    summary:Dock(TOP)
    summary:SetTall(SUMMARY_HEIGHT)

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
                startEditing(value, previous == nil, previous or value)
                buildEditor()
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

    editorArea = vgui.Create("DPanel", content)
    editorArea:Dock(TOP)
    editorArea.Paint = function() end
    editorArea.PerformLayout = function(self) self:SizeToChildren(false, true) end

    rebuildPicker()
    if selected then startEditing(selected, false) end
    buildEditor()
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

-- Jobs are edited on this sheet itself: pick a job, change its sections, and each change
-- lands in the draft at once — the sheet is built once and only the editor area is rebuilt
-- when the selected job changes.
local function buildJobsPanel(sheet, payload, editable, changed)
    local scroll = UI.Scroll(sheet)
    scroll:Dock(FILL)
    local content = UI.FillScroll(scroll)
    local selected, selectedKey, editing, editingOriginal, editingNew
    local picker, editorArea, removeButton, duplicateButton, buildEditor, commitEditing

    local function startEditing(record, isNew, original)
        editing = U.Copy(record)
        editingOriginal = U.Copy(original or record)
        editingNew = isNew == true
        if not editingNew then selectedKey = recordKey(record) end
    end

    local function membershipFor(jobId)
        local set = {}
        for _, category in ipairs(payload.categories or {}) do
            for _, memberId in ipairs(category.member_jobs or {}) do
                if memberId == jobId then set[category.id] = true end
            end
        end
        return set
    end

    local function choiceKeys(source)
        local choices, seen = {}, {}
        if source == "items" then
            for _, item in ipairs(payload.items or {}) do
                choices[#choices + 1] = { item.id, item.name or item.id }
            end
        elseif source == "map_points" then
            for _, definitions in pairs((payload.positions and payload.positions.maps) or {}) do
                if type(definitions) == "table" then
                    for pointKey in pairs(definitions) do
                        if type(pointKey) == "string" and not seen[pointKey] then seen[pointKey] = true; choices[#choices + 1] = { pointKey, pointKey } end
                    end
                end
            end
            table.sort(choices, function(a, b) return a[1] < b[1] end)
        elseif source == "accesses" then
            for _, overrides in pairs((payload.doors and payload.doors.overrides) or {}) do
                if type(overrides) == "table" then
                    for doorKey in pairs(overrides) do
                        if type(doorKey) == "string" and not seen[doorKey] then seen[doorKey] = true; choices[#choices + 1] = { doorKey, doorKey } end
                    end
                end
            end
            table.sort(choices, function(a, b) return a[1] < b[1] end)
        end
        return choices
    end

    local function jobLabel(record)
        return (record.name or record.id) .. " — " .. UI.Money(record.salary or 0)
    end

    local function refreshPicker()
        local records = recordsFor(payload, "jobs")
        picker:Clear()
        for i, record in ipairs(records) do
            picker:AddChoice(jobLabel(record), i)
            if selectedKey and recordKey(record) == selectedKey then picker:SetValue(jobLabel(record)) end
        end
        if #records == 0 then picker:SetValue("No jobs yet") end
    end

    commitEditing = function()
        if not editing then return end
        local wasNew = editingNew
        local candidate = U.Copy(payload)
        local index
        for i, record in ipairs(candidate.jobs or {}) do
            if recordKey(record) == recordKey(editingOriginal) then index = i; break end
        end
        if not wasNew and (not index or not U.DeepEqual(candidate.jobs[index], editingOriginal)) then
            UI.Notify("This job changed. Select it again before applying.", "error")
            startEditing(editingOriginal, false)
            buildEditor()
            return
        end
        local memberOf = editing._categories or {}
        editing._categories = nil
        if wasNew then
            for _, record in ipairs(candidate.jobs or {}) do
                if recordKey(record) == recordKey(editing) then
                    UI.Notify("That identifier already exists. Edit its existing record instead.", "error")
                    return
                end
            end
            candidate.jobs[#candidate.jobs + 1] = U.Copy(editing)
        else
            candidate.jobs[index] = U.Copy(editing)
        end
        for _, category in ipairs(candidate.categories or {}) do
            local members = {}
            for _, memberId in ipairs(category.member_jobs or {}) do
                if memberId ~= editing.id then members[#members + 1] = memberId end
            end
            for _, memberId in ipairs(memberOf) do
                if memberId == category.id then members[#members + 1] = editing.id end
            end
            category.member_jobs = members
        end
        local result = Schema.Validate(candidate)
        if not result.ok then
            local messages = {}
            for _, issue in ipairs(result.errors) do messages[#messages + 1] = Shared.detailLabel(issue.key) .. ": " .. issue.message end
            UI.Notify(table.concat(messages, "\n"), "error")
            if not wasNew then
                startEditing(editingOriginal, false)
                buildEditor()
            end
            return
        end
        payload.jobs = candidate.jobs
        payload.categories = candidate.categories
        changed()
        editingNew = false
        editingOriginal = U.Copy(editing)
        selectedKey = recordKey(editing)
        if wasNew then
            refreshPicker()
            buildEditor()
        elseif IsValid(picker) then
            picker:SetValue(jobLabel(editing))
        end
    end

    buildEditor = function()
        if not IsValid(editorArea) then return end
        editorArea:Clear()
        if not editing then return end

        local weaponChoices, seenClass = {}, {}
        for _, item in ipairs(payload.items or {}) do
            local class = item.weapon_class
            if type(class) == "string" and class ~= "" and not seenClass[class] then
                seenClass[class] = true
                weaponChoices[#weaponChoices + 1] = { class, item.name or class }
            end
        end
        for _, class in ipairs(editing.weapons or {}) do
            if not seenClass[class] then
                seenClass[class] = true
                weaponChoices[#weaponChoices + 1] = { class, class }
            end
        end
        local weaponSet, capabilitySet, toolSet = {}, {}, {}
        for _, class in ipairs(editing.weapons or {}) do weaponSet[class] = true end
        for _, capability in ipairs(editing.capabilities or {}) do capabilitySet[capability] = true end
        for _, tool in ipairs(editing.tools or {}) do toolSet[tool] = true end
        local categorySet = membershipFor(editing.id)

        local function ordered(set, choices)
            local values = {}
            for _, choice in ipairs(choices) do
                if set[choice[1]] then values[#values + 1] = choice[1] end
            end
            return values
        end
        local function syncSets()
            editing.weapons = ordered(weaponSet, weaponChoices)
            editing.capabilities = ordered(capabilitySet, Shared.CAPABILITIES)
            editing.tools = ordered(toolSet, Shared.JOB_TOOLS)
            local memberOf = {}
            for _, category in ipairs(payload.categories or {}) do
                if categorySet[category.id] then memberOf[#memberOf + 1] = category.id end
            end
            editing._categories = memberOf
        end
        local function commitNow()
            syncSets()
            if not editingNew then commitEditing() end
        end

        local function section(title)
            local category = UI.Category(editorArea, title)
            category:Dock(TOP)
            category:DockMargin(0, UI.Spacing.sm, 0, 0)
            return category:GetBody()
        end
        local function entryField(body, labelText, value, onValue)
            local row = vgui.Create("DPanel", body)
            row:SetTall(JOB_ROW_HEIGHT)
            row.Paint = function() end
            local label = UI.Label(row, labelText)
            label:Dock(LEFT)
            label:SetWide(JOB_LABEL_WIDTH)
            local entry = UI.TextEntry(row)
            entry:Dock(FILL)
            entry:SetText(tostring(value or ""))
            entry:SetEnabled(editable)
            entry.OnValueChange = function() onValue(entry:GetValue()) end
            entry.OnEnter = function() commitNow() end
            entry.OnFocusChanged = function(_, gained) if not gained then commitNow() end end
            return entry
        end
        local function checkField(body, text, checked, onToggle)
            local check = vgui.Create("DCheckBoxLabel", body)
            check:SetTall(JOB_CHECK_HEIGHT)
            check:SetText(text)
            check:SetTextColor(UI.Theme.text)
            check:SetChecked(checked == true)
            check:SetEnabled(editable)
            check.OnChange = function(_, enabled) onToggle(enabled == true) end
            return check
        end
        local function listField(body, value, choices, onChange)
            local editor = UI.StringListEditor(body, value, nil, 100, function(newValues)
                onChange(newValues)
                commitNow()
            end, choices)
            editor:SetEnabled(editable)
            return editor
        end
        local function setFrom(set, value, on)
            if on then set[value] = true else set[value] = nil end
        end

        local identity = section("Identity")
        if editingNew then
            entryField(identity, "Identifier", editing.id, function(raw) editing.id = U.Trim(raw) end)
        end
        entryField(identity, "Name", editing.name, function(raw) editing.name = raw end)
        entryField(identity, "Description", editing.description, function(raw) editing.description = raw end)
        checkField(identity, "Enabled / offered", editing.enabled ~= false, function(on)
            editing.enabled = on
            commitNow()
        end)

        local pay = section("Pay & slots")
        entryField(pay, "Salary", editing.salary, function(raw) editing.salary = tonumber(raw) or raw end)
        entryField(pay, "Maximum players (0 = unlimited)", editing.max, function(raw) editing.max = tonumber(raw) or raw end)
        entryField(pay, "Display order", editing.sort, function(raw) editing.sort = tonumber(raw) or raw end)

        local appearance = section("Appearance")
        local colorValue = editing.color or { 200, 200, 200 }
        local mixer = vgui.Create("DColorMixer", appearance)
        mixer:SetTall(JOB_COLOR_HEIGHT)
        mixer:SetPalette(false)
        mixer:SetAlphaBar(false)
        mixer:SetWangs(true)
        mixer:SetColor(Color(colorValue[1] or 200, colorValue[2] or 200, colorValue[3] or 200))
        mixer:SetEnabled(editable)
        local lastColorCommit = 0
        mixer.ValueChanged = function(_, picked)
            editing.color = { math.floor(picked.r + 0.5), math.floor(picked.g + 0.5), math.floor(picked.b + 0.5) }
            if CurTime() - lastColorCommit > 0.25 then
                lastColorCommit = CurTime()
                commitNow()
            end
        end
        entryField(appearance, "World model", editing.model, function(raw) editing.model = raw end)
        listField(appearance, editing.models, nil, function(newValues) editing.models = newValues end)

        local weaponsBody = section("Weapons")
        if #weaponChoices == 0 then
            local none = UI.Label(weaponsBody, "No weapon classes in the item catalog.")
            none:SetTextColor(UI.Theme.muted)
        end
        for _, choice in ipairs(weaponChoices) do
            local class = choice[1]
            checkField(weaponsBody, choice[2] .. " (" .. class .. ")", weaponSet[class] == true, function(on)
                setFrom(weaponSet, class, on)
                commitNow()
            end)
        end

        local abilities = section("Abilities & tools")
        for _, capability in ipairs(Shared.CAPABILITIES) do
            checkField(abilities, capability[2] .. " (" .. capability[1] .. ")", capabilitySet[capability[1]] == true, function(on)
                setFrom(capabilitySet, capability[1], on)
                commitNow()
            end)
        end
        for _, tool in ipairs(Shared.JOB_TOOLS) do
            checkField(abilities, tool[2] .. " (" .. tool[1] .. ")", toolSet[tool[1]] == true, function(on)
                setFrom(toolSet, tool[1], on)
                commitNow()
            end)
        end

        local requirements = section("Requirements & rewards")
        listField(requirements, editing.requirements, choiceKeys("items"), function(newValues) editing.requirements = newValues end)
        listField(requirements, editing.reward_items, choiceKeys("items"), function(newValues) editing.reward_items = newValues end)
        listField(requirements, editing.map_points, choiceKeys("map_points"), function(newValues) editing.map_points = newValues end)
        listField(requirements, editing.accesses, choiceKeys("accesses"), function(newValues) editing.accesses = newValues end)

        local categoriesBody = section("Categories")
        for _, category in ipairs(payload.categories or {}) do
            checkField(categoriesBody, (category.name or category.id) .. " (" .. category.id .. ")",
                categorySet[category.id] == true, function(on)
                    setFrom(categorySet, category.id, on)
                    commitNow()
                end)
        end

        if editingNew then
            local actions = UI.Toolbar(editorArea)
            local addButton = UI.Button(actions, "Add job to draft", function() commitNow(); commitEditing() end, "primary")
            addButton:SetWide(APPLY_WIDTH)
            addButton:SetEnabled(editable)
        end
    end

    picker = UI.ComboBox(content)
    picker:Dock(TOP)
    picker:SetTall(PICKER_HEIGHT)
    picker:DockMargin(0, 0, 0, UI.Spacing.sm)
    picker.OnSelect = function(_, _, _, index)
        local records = recordsFor(payload, "jobs")
        selected = records[index]
        if selected then
            startEditing(selected, false)
            buildEditor()
        end
    end

    local actions = UI.Toolbar(content)
    local add = UI.Button(actions, "Add job", function()
        local record = U.Copy(Schema.Defaults().jobs[1])
        record.id = ""
        record.name = ""
        record.description = ""
        record.weapons = {}
        record.capabilities = {}
        record.tools = {}
        startEditing(record, true, record)
        buildEditor()
    end)
    add:SetWide(ADD_WIDTH)
    add:SetEnabled(editable)
    removeButton = UI.Button(actions, "Remove selected", function()
        if not selected then return end
        local original = U.Copy(selected)
        UI.ConfirmAction(scroll, "Remove " .. (selected.name or selected.id) .. " from the draft?", function()
            local remaining = {}
            for _, record in ipairs(recordsFor(payload, "jobs")) do
                if recordKey(record) ~= recordKey(original) then remaining[#remaining + 1] = record end
            end
            local ok, message = validateChange(payload, "jobs", remaining)
            if not ok then UI.Notify(message, "error"); return end
            changed()
            selectedKey = nil
            editing = nil
            selected = recordsFor(payload, "jobs")[1]
            if selected then startEditing(selected, false) end
            refreshPicker()
            buildEditor()
        end)
    end, "danger")
    removeButton:SetWide(REMOVE_WIDTH)
    duplicateButton = UI.Button(actions, "Duplicate selected", function()
        if not selected then return end
        local current = recordsFor(payload, "jobs")
        local copy = U.Copy(selected)
        local used = {}
        for _, record in ipairs(current) do used[record.id] = true end
        local base = tostring(selected.id or "job") .. "_copy"
        local newId, suffix = base, 2
        while used[newId] do newId = base .. tostring(suffix); suffix = suffix + 1 end
        copy.id = newId
        copy.name = tostring(selected.name or newId) .. " (copy)"
        copy.enabled = true
        current[#current + 1] = copy
        local ok, message = validateChange(payload, "jobs", current)
        if not ok then UI.Notify(message, "error"); return end
        changed()
        startEditing(copy, false)
        refreshPicker()
        buildEditor()
    end)
    duplicateButton:SetWide(DUPLICATE_WIDTH)

    editorArea = vgui.Create("DPanel", content)
    editorArea:Dock(TOP)
    editorArea.Paint = function() end
    editorArea.PerformLayout = function(self) self:SizeToChildren(false, true) end

    local records = recordsFor(payload, "jobs")
    selected = records[1]
    if selected then
        selectedKey = recordKey(selected)
        startEditing(selected, false)
    end
    refreshPicker()
    buildEditor()
end

function UI.BuildAdminCatalogSection(parent, key, payload, editable, changed)
    if key == "jobs" then
        buildJobsPanel(parent, payload, editable, changed)
        return
    end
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
