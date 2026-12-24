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

local NAME_WIDTH = 200
local KIND_WIDTH = 140
local ROLE_WIDTH = 140
local CORNER_WIDTH = 140
local DOOR_WIDTH = 160
local ADD_WIDTH = 120
local UPDATE_WIDTH = 120
local REMOVE_WIDTH = 100
local PUBLISH_WIDTH = 120
local PREVIEW_WIDTH = 120
local ROW_HEIGHT = 64
local DOOR_ROW = 36
local STATUS_HEIGHT = 22

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function playerPos()
    local ply = LocalPlayer()
    if not IsValid(ply) then return Vector(0, 0, 0) end
    return ply:GetPos()
end

local function boundsFromCorners(a, b)
    return {
        min = {
            x = math.min(a.x, b.x),
            y = math.min(a.y, b.y),
            z = math.min(a.z, b.z),
        },
        max = {
            x = math.max(a.x, b.x),
            y = math.max(a.y, b.y),
            z = math.max(a.z, b.z),
        },
    }
end

local function sizeText(a, b)
    if not a or not b then return "Mark both corners while standing in the world." end
    local bounds = boundsFromCorners(a, b)
    return string.format("Size  %.0f  x  %.0f  x  %.0f",
        math.abs(bounds.max.x - bounds.min.x),
        math.abs(bounds.max.y - bounds.min.y),
        math.abs(bounds.max.z - bounds.min.z))
end

local function kindLabel(zone)
    if zone.kind == Enums.ZoneKind.EXCLUSION then
        if zone.role == Enums.ZoneRole.JAIL then return "Jail" end
        return "Spawn"
    end
    return "Property"
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildZones(sheet)
    local scroll = UI.Scroll(sheet)
    sheet:AddSheet("Zones", scroll, "icon16/vector.png")
    local content = Shared.createContent(scroll)

    local selectedId = nil
    local cornerA, cornerB = nil, nil
    local doorList = {}
    local selectedKind = Enums.ZoneKind.PROPERTY
    local selectedRole = ""

    local identity = UI.Toolbar(content)
    local nameEntry = UI.TextEntry(identity)
    nameEntry:SetWide(NAME_WIDTH)
    nameEntry:SetPlaceholderText("Zone name")

    local kindCombo = UI.ComboBox(identity)
    kindCombo:SetWide(KIND_WIDTH)
    kindCombo:AddChoice("Property", Enums.ZoneKind.PROPERTY)
    kindCombo:AddChoice("Exclusion", Enums.ZoneKind.EXCLUSION)
    kindCombo:ChooseOptionID(1)
    kindCombo.OnSelect = function(_, _, value) selectedKind = value end

    local roleCombo = UI.ComboBox(identity)
    roleCombo:SetWide(ROLE_WIDTH)
    roleCombo:AddChoice("No role", "")
    roleCombo:AddChoice("Spawn", Enums.ZoneRole.SPAWN)
    roleCombo:AddChoice("Jail", Enums.ZoneRole.JAIL)
    roleCombo:ChooseOptionID(1)
    roleCombo.OnSelect = function(_, _, value) selectedRole = value end

    local corners = UI.Toolbar(content)
    local status = UI.Label(content, "Stand at one corner of the zone, then the opposite corner.", "LifeRP.Body", UI.Theme.muted)
    status:Dock(TOP)
    status:SetTall(STATUS_HEIGHT)
    status:DockMargin(0, 0, 0, UI.Spacing.sm)

    local doorHost = vgui.Create("DPanel", content)
    doorHost:Dock(TOP)
    doorHost.Paint = function() end
    doorHost.PerformLayout = function(self) self:SizeToChildren(false, true) end

    local function renderDoors()
        for _, child in ipairs(doorHost:GetChildren()) do child:Remove() end
        if #doorList == 0 then
            local empty = UI.Label(doorHost, "No doors linked.", "LifeRP.Body", UI.Theme.muted)
            empty:Dock(TOP)
            empty:SetTall(DOOR_ROW)
            return
        end
        for index, key in ipairs(doorList) do
            local row = UI.ItemRow(doorHost)
            row:SetTall(DOOR_ROW)
            row:SetTitle("Door " .. tostring(index))
            local remove = UI.Button(row, "Unlink", function()
                table.remove(doorList, index)
                renderDoors()
            end, "danger")
            row:AddAction(remove, 80)
        end
    end
    renderDoors()

    local function refreshStatus()
        status:SetText(sizeText(cornerA, cornerB))
    end

    local markA = UI.Button(corners, "Set corner A", function()
        cornerA = playerPos()
        refreshStatus()
    end, "primary")
    markA:SetWide(CORNER_WIDTH)
    local markB = UI.Button(corners, "Set corner B", function()
        cornerB = playerPos()
        refreshStatus()
    end, "primary")
    markB:SetWide(CORNER_WIDTH)
    local addDoor = UI.Button(corners, "Link looked door", function()
        Core.Request("properties.door", {}, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Look at a door first.", "error")
                return
            end
            local key = result.data.entityKey
            for _, existing in ipairs(doorList) do
                if existing == key then
                    UI.Notify("That door is already linked.", "warning")
                    return
                end
            end
            doorList[#doorList + 1] = key
            renderDoors()
        end)
    end)
    addDoor:SetWide(DOOR_WIDTH)

    local function collectData()
        if not cornerA or not cornerB then return nil end
        local bounds = boundsFromCorners(cornerA, cornerB)
        return {
            name = nameEntry:GetValue(),
            kind = selectedKind,
            role = selectedRole ~= "" and selectedRole or nil,
            doors = doorList,
            linkLookedDoor = false,
            min = bounds.min,
            max = bounds.max,
        }
    end

    local function fillForm(zone)
        selectedId = zone.id
        nameEntry:SetText(zone.name or "")
        doorList = {}
        for _, key in ipairs(zone.doors or {}) do doorList[#doorList + 1] = key end
        renderDoors()
        cornerA = Vector(zone.min.x, zone.min.y, zone.min.z)
        cornerB = Vector(zone.max.x, zone.max.y, zone.max.z)
        if zone.kind == Enums.ZoneKind.PROPERTY then
            kindCombo:ChooseOptionID(1)
            selectedKind = Enums.ZoneKind.PROPERTY
            roleCombo:ChooseOptionID(1)
            selectedRole = ""
        else
            kindCombo:ChooseOptionID(2)
            selectedKind = Enums.ZoneKind.EXCLUSION
            roleCombo:ChooseOptionID(zone.role == Enums.ZoneRole.JAIL and 3 or 2)
            selectedRole = zone.role or Enums.ZoneRole.SPAWN
        end
        refreshStatus()
    end

    local actions = UI.Toolbar(content)
    local add = UI.Button(actions, "Add zone", function()
        local data = collectData()
        if not data then UI.Notify("Set both corners first.", "error") return end
        Core.Request("zones.draftAdd", data, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not add zone.", "error")
                return
            end
            UI.Notify("Zone added.", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    add:SetWide(ADD_WIDTH)

    local update = UI.Button(actions, "Save zone", function()
        if not selectedId then UI.Notify("Select a zone first.", "error") return end
        local data = collectData()
        if not data then UI.Notify("Set both corners first.", "error") return end
        data.id = selectedId
        Core.Request("zones.draftUpdate", data, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not update zone.", "error")
                return
            end
            UI.Notify("Zone updated.", "success")
            UI.OpenAdminPanel(true)
        end)
    end)
    update:SetWide(UPDATE_WIDTH)

    local publish = UI.Button(actions, "Publish", function()
        Core.Request("zones.publish", {}, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not publish zones.", "error")
                return
            end
            UI.Notify("Zones published.", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    publish:SetWide(PUBLISH_WIDTH)

    local previewButton = UI.Button(actions, "Preview", function()
        Core.Request("zones.setPreview", { enabled = not LifeRP.UI.State.zonesPreviewEnabled }, function(result)
            if result.ok then
                UI.Notify(result.data.preview and "Zone preview on." or "Zone preview off.", "info")
            end
        end)
    end)
    previewButton:SetWide(PREVIEW_WIDTH)

    local list = vgui.Create("DPanel", content)
    list:Dock(TOP)
    list.Paint = function() end
    list.PerformLayout = function(self) self:SizeToChildren(false, true) end

    Core.Request("zones.preview", {}, function(result)
        if not IsValid(list) then return end
        if not result.ok then
            UI.Empty(list, "Could not load zones", result.error and result.error.message or "")
            return
        end
        local state = result.data
        local draft = state.draft or state.active or {}
        if #draft == 0 then
            UI.Empty(list, "No zones", "Mark two corners in the world to create one.")
        end
        for _, zone in ipairs(draft) do
            local row = UI.ItemRow(list)
            row:SetTall(ROW_HEIGHT)
            row:SetTitle(tostring(zone.name or "Zone"))
            row:SetDetail(kindLabel(zone) .. "  ·  " .. tostring(#(zone.doors or {})) .. " doors")
            if state.draft ~= nil then
                local edit = UI.Button(row, "Edit", function() fillForm(zone) end)
                row:AddAction(edit, 80)
                local remove = UI.Button(row, "Remove", function()
                    Core.Request("zones.draftRemove", { id = zone.id }, function(removeResult)
                        if not removeResult.ok then
                            UI.Notify(removeResult.error and removeResult.error.message or "Could not remove zone.", "error")
                            return
                        end
                        UI.OpenAdminPanel(true)
                    end)
                end, "danger")
                row:AddAction(remove, REMOVE_WIDTH)
            end
        end
        local errors = (state.validation and state.validation.errors) or {}
        for _, entry in ipairs(errors) do
            local line = UI.Label(list, tostring(entry.message or "Invalid zone"), "LifeRP.Body", UI.Theme.danger)
            line:Dock(TOP)
            line:SetTall(STATUS_HEIGHT)
        end
    end)
end

Shared.buildZones = buildZones

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Zones.Start(function(ctx)
end)
