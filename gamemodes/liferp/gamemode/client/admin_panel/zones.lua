-- =========================================================================================================
-- LifeRP / client/admin_panel/zones.lua
-- Spatial zones tab of the admin panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local Enums = LifeRP.Enums
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Zones = LifeRP.Core.Extend("admin_panel").To("zones")
local Shared = Zones.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function parseDoorList(text)
    local list = {}
    for part in string.gmatch(tostring(text or ""), "[^,]+") do
        local key = part:match("^%s*(.-)%s*$")
        if key ~= "" then list[#list + 1] = key end
    end
    return list
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildZones(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Spatial Zones", scroll, "icon16/vector.png")
    local content = Shared.createContent(scroll, 900, 760)
    local title = UI.Label(content, "Spatial zone editor (current map)", "LifeRP.Subtitle", UI.Theme.text)
    title:SetPos(12, 8)
    title:SetSize(860, 24)
    local hint = UI.Label(content, "Draw zones by bounds, link door keys to a property or mark an exclusion as spawn/jail. Overlaps and limits are validated before Publish; an invalid draft never replaces the active zones.", "DermaDefault", UI.Theme.muted)
    hint:SetPos(12, 32)
    hint:SetSize(860, 38)

    local selectedId = nil
    local playerPos = LocalPlayer() and LocalPlayer():GetPos() or Vector(0, 0, 0)
    local nameEntry = UI.TextEntry(content)
    nameEntry:SetPos(12, 76)
    nameEntry:SetSize(200, 28)
    nameEntry:SetPlaceholderText("Zone name")

    local kindCombo = vgui.Create("DComboBox", content)
    kindCombo:SetPos(222, 76)
    kindCombo:SetSize(140, 28)
    kindCombo:AddChoice("Property", Enums.ZoneKind.PROPERTY)
    kindCombo:AddChoice("Exclusion", Enums.ZoneKind.EXCLUSION)
    kindCombo:ChooseOptionID(1)
    local selectedKind = Enums.ZoneKind.PROPERTY
    kindCombo.OnSelect = function(_, _, value) selectedKind = value end

    local roleCombo = vgui.Create("DComboBox", content)
    roleCombo:SetPos(372, 76)
    roleCombo:SetSize(140, 28)
    roleCombo:AddChoice("No role (property)", "")
    roleCombo:AddChoice("Spawn", Enums.ZoneRole.SPAWN)
    roleCombo:AddChoice("Jail", Enums.ZoneRole.JAIL)
    roleCombo:ChooseOptionID(1)
    local selectedRole = ""
    roleCombo.OnSelect = function(_, _, value) selectedRole = value end

    local doorsEntry = UI.TextEntry(content)
    doorsEntry:SetPos(522, 76)
    doorsEntry:SetSize(236, 28)
    doorsEntry:SetPlaceholderText("Door keys (comma separated)")

    local minEntries, maxEntries = {}, {}
    local labels = { "x", "y", "z" }
    for index = 1, 3 do
        local low = UI.TextEntry(content)
        low:SetPos(12 + (index - 1) * 92, 114)
        low:SetSize(84, 28)
        low:SetPlaceholderText("min " .. labels[index])
        low:SetText(tostring(math.floor((index == 1 and playerPos.x or (index == 2 and playerPos.y or playerPos.z)) - 128)))
        minEntries[index] = low
        local high = UI.TextEntry(content)
        high:SetPos(300 + (index - 1) * 92, 114)
        high:SetSize(84, 28)
        high:SetPlaceholderText("max " .. labels[index])
        high:SetText(tostring(math.floor((index == 1 and playerPos.x or (index == 2 and playerPos.y or playerPos.z)) + 128)))
        maxEntries[index] = high
    end

    local linkDoor = vgui.Create("DCheckBoxLabel", content)
    linkDoor:SetPos(584, 114)
    linkDoor:SetText("Link looked-at door")
    linkDoor:SetFont("DermaDefault")
    linkDoor:SetTextColor(UI.Theme.text)
    linkDoor:SetSize(160, 28)
    linkDoor:SetChecked(false)

    local status = UI.Label(content, "Select a zone to edit it, or add a new one to the draft.", "DermaDefault", UI.Theme.muted)
    status:SetPos(12, 152)
    status:SetSize(860, 22)

    local function fillForm(zone)
        selectedId = zone.id
        nameEntry:SetText(zone.name or "")
        doorList = zone.doors or {}
        local parts = {}
        for _, key in ipairs(doorList) do parts[#parts + 1] = key end
        doorsEntry:SetText(table.concat(parts, ", "))
        if zone.kind == Enums.ZoneKind.PROPERTY then kindCombo:ChooseOptionID(1); selectedKind = Enums.ZoneKind.PROPERTY; roleCombo:ChooseOptionID(1); selectedRole = ""
        else kindCombo:ChooseOptionID(2); selectedKind = Enums.ZoneKind.EXCLUSION; roleCombo:ChooseOptionID(zone.role == Enums.ZoneRole.JAIL and 3 or 2); selectedRole = zone.role or Enums.ZoneRole.SPAWN end
        for index, axis in ipairs({ "x", "y", "z" }) do
            minEntries[index]:SetText(tostring(zone.min[axis]))
            maxEntries[index]:SetText(tostring(zone.max[axis]))
        end
        status:SetText("Editing zone " .. zone.id .. " (" .. tostring(zone.name) .. "). Update or Remove applies to the draft.")
    end
    local doorList = {}

    local function collectData()
        local data = {
            name = nameEntry:GetValue(),
            kind = selectedKind,
            role = selectedRole ~= "" and selectedRole or nil,
            doors = parseDoorList(doorsEntry:GetValue()),
            linkLookedDoor = linkDoor:GetChecked(),
            min = { x = tonumber(minEntries[1]:GetValue()), y = tonumber(minEntries[2]:GetValue()), z = tonumber(minEntries[3]:GetValue()) },
            max = { x = tonumber(maxEntries[1]:GetValue()), y = tonumber(maxEntries[2]:GetValue()), z = tonumber(maxEntries[3]:GetValue()) },
        }
        return data
    end

    local add = UI.Button(content, "Add to draft", function()
        Core.Request("zones.draftAdd", collectData(), function(result)
            if not result.ok then
                status:SetText(result.error and result.error.message or "Could not add zone.")
                UI.Notify(status:GetText(), "error")
                return
            end
            UI.Notify("Zone added to draft.", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    add:SetPos(12, 186)
    add:SetSize(140, 30)

    local update = UI.Button(content, "Update selected", function()
        if not selectedId then UI.Notify("Select a draft zone first.", "error") return end
        local data = collectData()
        data.id = selectedId
        Core.Request("zones.draftUpdate", data, function(result)
            if not result.ok then
                status:SetText(result.error and result.error.message or "Could not update zone.")
                UI.Notify(status:GetText(), "error")
                return
            end
            UI.Notify("Zone updated in draft.", "success")
            UI.OpenAdminPanel(true)
        end)
    end)
    update:SetPos(162, 186)
    update:SetSize(150, 30)

    local remove = UI.Button(content, "Remove selected", function()
        if not selectedId then UI.Notify("Select a draft zone first.", "error") return end
        Core.Request("zones.draftRemove", { id = selectedId }, function(result)
            if not result.ok then
                status:SetText(result.error and result.error.message or "Could not remove zone.")
                UI.Notify(status:GetText(), "error")
                return
            end
            UI.Notify("Zone removed from draft.", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "danger")
    remove:SetPos(322, 186)
    remove:SetSize(150, 30)

    local publish = UI.Button(content, "Publish zones", function()
        Core.Request("zones.publish", {}, function(result)
            if not result.ok then
                status:SetText(result.error and result.error.message or "Could not publish zones.")
                UI.Notify(status:GetText(), "error")
                return
            end
            UI.Notify(string.format("Published %d zone(s).", tonumber(result.data.count) or 0), "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    publish:SetPos(482, 186)
    publish:SetSize(150, 30)

    local discard = UI.Button(content, "Discard draft", function()
        Core.Request("zones.draftDiscard", {}, function(result)
            if result.ok then UI.Notify("Zone draft discarded; active zones kept.", "info") end
            UI.OpenAdminPanel(true)
        end)
    end)
    discard:SetPos(642, 186)
    discard:SetSize(130, 30)

    local previewButton = UI.Button(content, "Toggle world preview", function()
        Core.Request("zones.setPreview", { enabled = not (LifeRP.UI.State.zonesPreviewEnabled == true) }, function(result)
            if result.ok then
                UI.Notify(result.data.preview and "Zone world preview enabled." or "Zone world preview disabled.", "info")
                UI.OpenAdminPanel(true)
            end
        end)
    end)
    previewButton:SetPos(782, 186)
    previewButton:SetSize(106, 30)

    local sections = UI.Panel(content, 12, 230, 876, 420)
    local function renderZones(state)
        for _, child in ipairs(sections:GetChildren()) do if IsValid(child) then child:Remove() end end
        local y = 8
        local validation = state.validation or {}
        local function addHeader(text)
            local label = UI.Label(sections, text, "LifeRP.Subtitle", UI.Theme.text)
            label:SetPos(8, y)
            label:SetSize(840, 22)
            y = y + 26
        end
        local function addZoneRow(zone, editable)
            local row = UI.Panel(sections, 6, y, 864, 50)
            local kindLabel = zone.kind == Enums.ZoneKind.EXCLUSION and ("exclusion/" .. tostring(zone.role)) or "property"
            local text = string.format("%s | %s | [%.0f,%.0f,%.0f]..[%.0f,%.0f,%.0f] | doors: %d",
                tostring(zone.name), kindLabel, zone.min.x, zone.min.y, zone.min.z, zone.max.x, zone.max.y, zone.max.z, #(zone.doors or {}))
            local label = UI.Label(row, text, "DermaDefault", UI.Theme.text)
            label:SetPos(8, 4)
            label:SetSize(740, 20)
            local idLabel = UI.Label(row, zone.id, "LifeRP.Small", UI.Theme.muted)
            idLabel:SetPos(8, 26)
            idLabel:SetSize(400, 16)
            if editable then
                local edit = UI.Button(row, "Edit", function() fillForm(zone) end)
                edit:SetPos(760, 10)
                edit:SetSize(90, 28)
            end
            y = y + 56
        end
        addHeader("Draft zones" .. (state.draft and (" (" .. #state.draft .. ")" ) or " (no draft; editing starts from active)"))
        local draft = state.draft or state.active or {}
        for _, zone in ipairs(draft) do addZoneRow(zone, state.draft ~= nil) end
        if #draft == 0 then
            local none = UI.Label(sections, "No zones.", "DermaDefault", UI.Theme.muted)
            none:SetPos(8, y); none:SetSize(840, 20); y = y + 26
        end
        local errors = validation.errors or {}
        local warnings = validation.warnings or {}
        local overlaps = validation.overlaps or {}
        local function addMessages(titleText, list, color)
            if #list == 0 then return end
            local head = UI.Label(sections, titleText, "LifeRP.Body", color)
            head:SetPos(8, y); head:SetSize(840, 20); y = y + 22
            for _, entry in ipairs(list) do
                local msg = string.format("%s: %s", tostring(entry.key or ""), tostring(entry.message or ""))
                local line = UI.Label(sections, msg, "DermaDefault", color)
                line:SetPos(18, y); line:SetSize(830, 18); y = y + 20
            end
        end
        addMessages("Validation errors (publish blocked)", errors, UI.Theme.danger)
        addMessages("Overlap warnings", warnings, UI.Theme.muted)
        local limits = state.limits or {}
        local limitsLabel = UI.Label(sections, string.format("Limits: %d zones/map, coords %d..%d, size %d..%d, doors %d",
            tonumber(limits.maxZones) or 0, tonumber(limits.minCoord) or 0, tonumber(limits.maxCoord) or 0,
            tonumber(limits.minSize) or 0, tonumber(limits.maxSize) or 0, tonumber(limits.maxDoors) or 0), "LifeRP.Small", UI.Theme.muted)
        limitsLabel:SetPos(8, y); limitsLabel:SetSize(840, 18); y = y + 24
        addHeader("Active published zones (" .. #(state.active or {}) .. ")")
        for _, zone in ipairs(state.active or {}) do addZoneRow(zone, false) end
        sections:SetTall(y + 8)
        content:SetTall(700)
    end

    Core.Request("zones.preview", {}, function(result)
        if IsValid(sections) then
            if result.ok then renderZones(result.data)
            else status:SetText(result.error and result.error.message or "Could not load zones.") end
        end
    end)
    content:SetTall(700)
    content.PerformLayout = function(self) self:SizeToChildren(false, true) end
end

Shared.buildZones = buildZones

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Zones.Start(function(ctx)
end)
