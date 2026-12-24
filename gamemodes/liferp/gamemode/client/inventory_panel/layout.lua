-- =========================================================================================================
-- LifeRP / client/inventory_panel/layout.lua
-- Inventory layout: container grids, inspector and equipment list.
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

local Layout = LifeRP.Core.Extend("inventory_panel").To("layout")
local Shared = Layout.Category().Shared

local CELL = 48
local HEADER_HEIGHT = 22
local GRID_HEADER_GAP = 2
local SECTION_GAP = 8
local INSPECTOR_ICON = 72
local ACTION_WIDTH = 72
local ACTION_HEIGHT = 32
local EQUIP_SLOT = 48
local EQUIP_TITLE_HEIGHT = 20
local NAME_HEIGHT = 24
local META_HEIGHT = 18
local DESC_HEIGHT = 64
local BAG_KIND = "bag"
local POCKET_KIND = "pocket"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function sectionTall(container, cell)
    return HEADER_HEIGHT + GRID_HEADER_GAP + container.rows * cell
end

local function usedCells(container)
    local used = 0
    for _, item in ipairs(Shared.Inv.snapshot.items or {}) do
        if item.location == Enums.InventoryLocation.GRID and item.containerId == container.id then
            used = used + (item.width or 1) * (item.height or 1)
        end
    end
    return used
end

local function sortContainers(containers)
    local ordered = {}
    local rest = {}
    local bag, pocket
    for _, container in ipairs(containers) do
        if container.kind == BAG_KIND or container.label == "Bag" then
            bag = container
        elseif container.kind == POCKET_KIND or container.label == "Pocket" then
            pocket = container
        else
            rest[#rest + 1] = container
        end
    end
    if bag then ordered[#ordered + 1] = bag end
    if pocket then ordered[#ordered + 1] = pocket end
    for _, container in ipairs(rest) do ordered[#ordered + 1] = container end
    return ordered, bag, pocket
end

local function buildContainerSection(parent, container, cell, readOnly)
    local gridW, gridH = container.cols * cell, container.rows * cell
    local section = vgui.Create("DPanel", parent)
    section:SetSize(gridW, HEADER_HEIGHT + GRID_HEADER_GAP + gridH)
    section.Paint = function() end

    local header = vgui.Create("DPanel", section)
    header:SetPos(0, 0)
    header:SetSize(gridW, HEADER_HEIGHT)
    header.Paint = function() end
    local title = UI.Label(header, container.label or "Bag", "LifeRP.Subtitle")
    title:Dock(FILL)
    local capacity = UI.Label(header, string.format("%d/%d", usedCells(container), container.cols * container.rows),
        "LifeRP.Small", UI.Theme.muted)
    capacity:Dock(RIGHT)
    capacity:SetWide(48)

    -- Dock stretches children to the parent width; keep each grid at its cell size.
    local grid = vgui.Create("DPanel", section)
    grid:SetPos(0, HEADER_HEIGHT + GRID_HEADER_GAP)
    grid:SetSize(gridW, gridH)
    Shared.Inv.gridPanels[grid] = true
    grid.Paint = function(_, w, h)
        surface.SetDrawColor(readOnly and UI.Theme.background or UI.Theme.panel)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        for cx = 1, container.cols - 1 do surface.DrawLine(cx * cell, 0, cx * cell, h) end
        for cy = 1, container.rows - 1 do surface.DrawLine(0, cy * cell, w, cy * cell) end
        surface.DrawOutlinedRect(0, 0, gridW, gridH, 1)
        if Shared.Inv.drag then
            local target = Shared.Inv.drag.target
            if target and target.containerId == container.id then
                surface.SetDrawColor(target.valid and Color(120, 200, 120, 110) or Color(220, 90, 90, 110))
                surface.DrawRect(target.x * cell + 1, target.y * cell + 1, target.w * cell - 2, target.h * cell - 2)
            end
            local source = Shared.Inv.drag.source
            if source.containerId == container.id and source.x ~= nil then
                surface.SetDrawColor(UI.Theme.accent)
                surface.DrawOutlinedRect(source.x * cell + 1, source.y * cell + 1,
                    source.w * cell - 2, source.h * cell - 2, 2)
            end
        end
    end
    Shared.Inv.grids[#Shared.Inv.grids + 1] = {
        id = container.id, panel = grid, cell = cell,
        cols = container.cols, rows = container.rows, readOnly = readOnly,
    }
    for _, item in ipairs(Shared.Inv.snapshot.items or {}) do
        if item.location == Enums.InventoryLocation.GRID and item.containerId == container.id and item.x and item.y then
            Shared.makeItemButton(grid, item, item.x * cell + 1, item.y * cell + 1,
                item.width * cell - 2, item.height * cell - 2, readOnly)
        end
    end
    return section
end

local function addAction(parent, text, callback, tone)
    local button = UI.Button(parent, text, callback, tone)
    button:SetWide(ACTION_WIDTH)
    button:SetTall(ACTION_HEIGHT)
    return button
end

local function ensureInspector(parent)
    if IsValid(Shared.Inv.inspectorPanel) and Shared.Inv.inspectorPanel:GetParent() == parent then
        return Shared.Inv.inspector
    end
    parent:Clear()
    local panel = UI.Card(parent)
    panel:Dock(FILL)
    Shared.Inv.inspectorPanel = panel

    local lead = vgui.Create("DPanel", panel)
    lead:Dock(TOP)
    lead:SetTall(INSPECTOR_ICON)
    lead.Paint = function() end

    local actions = UI.Toolbar(panel)
    actions:Dock(BOTTOM)
    actions:DockMargin(0, UI.Spacing.sm, 0, 0)

    local name = UI.Label(panel, "Select an item", "LifeRP.Subtitle")
    name:Dock(TOP)
    name:SetTall(NAME_HEIGHT)
    name:DockMargin(0, UI.Spacing.sm, 0, 0)

    local meta = UI.Label(panel, "", "LifeRP.Small", UI.Theme.muted)
    meta:Dock(TOP)
    meta:SetTall(META_HEIGHT)

    local description = UI.Label(panel, "", "LifeRP.Body", UI.Theme.muted)
    description:Dock(TOP)
    description:SetTall(DESC_HEIGHT)
    description:SetWrap(true)

    Shared.Inv.inspector = {
        panel = panel,
        lead = lead,
        actions = actions,
        name = name,
        meta = meta,
        description = description,
    }
    return Shared.Inv.inspector
end

local function fillInspectorActions(actions, chosen)
    actions:Clear()
    if not chosen then return end
    local itemId = chosen.id
    if chosen.location == Enums.InventoryLocation.RECOVERY then
        addAction(actions, "Take", function()
            Core.Request("inventory.claim", { itemId = itemId, requestId = UI.RequestId() }, function(result)
                Shared.afterOperation(result, "Item taken.")
            end)
        end, "primary")
        return
    end
    local inCarried = chosen.location == Enums.InventoryLocation.GRID
        and Shared.containerById(Shared.Inv.snapshot, chosen.containerId) ~= nil
    if inCarried and (chosen.usable == "heal" or chosen.usable == "place") then
        addAction(actions, "Use", function()
            Core.Request("inventory.use", { itemId = itemId, requestId = UI.RequestId() }, function(result)
                Shared.afterOperation(result, "Item used.")
            end)
        end, "primary")
    elseif inCarried and ((chosen.weaponClass and chosen.weaponClass ~= "") or (chosen.containerCols or 0) > 0) then
        local label = (chosen.containerCols or 0) > 0 and not chosen.weaponClass and "Wear" or "Equip"
        addAction(actions, label, function()
            Core.Request("inventory.equip", { itemId = itemId, requestId = UI.RequestId() }, function(result)
                Shared.afterOperation(result, "Item equipped.")
            end)
        end, "primary")
    elseif chosen.location == Enums.InventoryLocation.EQUIPMENT and chosen.definitionId ~= "pocket" then
        addAction(actions, "Unequip", function()
            Shared.requestUnequip(chosen)
        end, "primary")
    end
    if inCarried and (chosen.quantity or 1) > 1 then
        addAction(actions, "Split", function()
            Shared.splitHalf(Shared.selectedItem(itemId))
        end)
    end
    if inCarried and chosen.width ~= chosen.height then
        addAction(actions, "Rotate", function()
            local item = Shared.selectedItem(itemId)
            if item then Shared.rotateItem(item) end
        end)
    end
    if chosen.definitionId ~= "pocket" and (inCarried or chosen.location == Enums.InventoryLocation.EQUIPMENT) then
        addAction(actions, "Drop", function()
            Core.Request("inventory.drop", {
                itemId = itemId, quantity = (Shared.selectedItem(itemId) or {}).quantity or 1,
                requestId = UI.RequestId(),
            }, function(result) Shared.afterOperation(result, "Item dropped.") end)
        end, "danger")
    end
end

local function buildInspector(parent)
    local inspector = ensureInspector(parent)
    local chosen = Shared.selectedItem()
    inspector.panel:SetAccent(chosen and UI.ItemColor(chosen.category) or UI.Theme.border)
    inspector.lead:Clear()
    if chosen then
        local icon = UI.ModelIcon(inspector.lead, chosen.model, INSPECTOR_ICON)
        if IsValid(icon) then icon:Dock(LEFT) end
        local where = chosen.location == Enums.InventoryLocation.EQUIPMENT and "Equipped"
            or chosen.location == Enums.InventoryLocation.RECOVERY and "Held"
            or ((Shared.containerById(Shared.Inv.snapshot, chosen.containerId) or {}).label or "Stored")
        inspector.name:SetText(chosen.name or "Item")
        inspector.meta:SetText(string.format("%s  ·  x%d  ·  %s", chosen.category or "Item",
            chosen.quantity or 1, where))
        inspector.description:SetText(chosen.description or "")
    else
        inspector.name:SetText("Select an item")
        inspector.meta:SetText("")
        inspector.description:SetText("")
    end
    fillInspectorActions(inspector.actions, chosen)
end

local function equipmentKey()
    local ids = {}
    for _, item in ipairs(Shared.Inv.snapshot.equipment or {}) do
        ids[#ids + 1] = item.id
    end
    return table.concat(ids, ",")
end

local function buildEquipment(parent)
    local key = equipmentKey()
    if Shared.Inv.equipKey == key and IsValid(Shared.Inv.equipRow) then return end
    parent:Clear()
    Shared.Inv.equipKey = key
    local title = UI.Label(parent, "Equipped", "LifeRP.Small", UI.Theme.muted)
    title:Dock(TOP)
    title:SetTall(EQUIP_TITLE_HEIGHT)

    local row = vgui.Create("DPanel", parent)
    row:Dock(TOP)
    row:SetTall(EQUIP_SLOT)
    row:DockMargin(0, UI.Spacing.xs, 0, 0)
    row.Paint = function() end
    Shared.Inv.equipRow = row

    local equipment = Shared.Inv.snapshot.equipment or {}
    if #equipment == 0 then
        local empty = UI.Label(parent, "None", "LifeRP.Body", UI.Theme.muted)
        empty:Dock(TOP)
        empty:SetTall(EQUIP_TITLE_HEIGHT)
        return
    end
    for _, item in ipairs(equipment) do
        local slot = vgui.Create("DButton", row)
        slot:Dock(LEFT)
        slot:SetWide(EQUIP_SLOT)
        slot:DockMargin(0, 0, UI.Spacing.xs, 0)
        slot:SetText("")
        slot:SetTooltip(item.name or "Item")
        Shared.Inv.clickSelect[slot] = item.id
        slot.Paint = function(self, w, h)
            surface.SetDrawColor(UI.Theme.panelAlt)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(Shared.Inv.selectedId == item.id and UI.Theme.accent or UI.Theme.border)
            surface.DrawOutlinedRect(0, 0, w, h, Shared.Inv.selectedId == item.id and 2 or 1)
        end
        UI.ModelIcon(slot, item.model, EQUIP_SLOT)
        slot.DoRightClick = function()
            local mx, my = slot:LocalToScreen(slot:GetWide(), 0)
            Shared.Inv.selectedId = item.id
            UI.RefreshInventorySelection()
            Shared.showItemMenu(item, mx, my)
        end
    end
end

local function packHeldItems(items, cols)
    local placed = {}
    local x, y, rowH = 0, 0, 0
    local usedCols, usedRows = 1, 1
    for _, item in ipairs(items) do
        local w = item.width
        local h = item.height
        if x > 0 and x + w > cols then
            x = 0
            y = y + rowH
            rowH = 0
        end
        placed[#placed + 1] = { item = item, x = x, y = y, w = w, h = h }
        x = x + w
        rowH = math.max(rowH, h)
        usedCols = math.max(usedCols, x)
        usedRows = math.max(usedRows, y + rowH)
    end
    return placed, usedCols, usedRows
end

local function buildHeldList(parent, items, cell, availW)
    if #items == 0 then return end
    local header = UI.Label(parent, "Held", "LifeRP.Subtitle")
    header:Dock(TOP)
    header:SetTall(HEADER_HEIGHT)
    header:DockMargin(0, SECTION_GAP, 0, GRID_HEADER_GAP)
    -- Content width is still the default panel size while the list is built.
    local cols = math.max(1, math.floor(availW / cell))
    local placed, usedCols, usedRows = packHeldItems(items, cols)
    local gridW, gridH = usedCols * cell, usedRows * cell
    local grid = vgui.Create("DPanel", parent)
    grid:Dock(TOP)
    grid:SetTall(gridH)
    grid.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panel)
        surface.DrawRect(0, 0, gridW, gridH)
        surface.SetDrawColor(UI.Theme.border)
        for cx = 1, usedCols - 1 do surface.DrawLine(cx * cell, 0, cx * cell, gridH) end
        for cy = 1, usedRows - 1 do surface.DrawLine(0, cy * cell, gridW, cy * cell) end
        surface.DrawOutlinedRect(0, 0, gridW, gridH, 1)
    end
    for _, slot in ipairs(placed) do
        Shared.makeItemButton(grid, slot.item, slot.x * cell + 1, slot.y * cell + 1,
            slot.w * cell - 2, slot.h * cell - 2, false)
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.BuildInventory()
    if not Shared.Inv.snapshot or not IsValid(Shared.Inv.scroll) then return end
    Shared.cancelDrag()

    local snapshot = Shared.Inv.snapshot
    local containers = Shared.containersOf(snapshot)
    if #containers == 0 then
        UI.Notify("The character has no containers.", "error")
        return
    end

    local scroll = Shared.Inv.scroll
    scroll:InvalidateLayout(true)
    local scrollPosition = scroll:GetVBar():GetScroll()
    if IsValid(Shared.Inv.content) then Shared.Inv.content:Remove() end

    local ordered, bag, pocket = sortContainers(containers)
    local others = {}
    for _, container in ipairs(ordered) do
        if container ~= bag and container ~= pocket then others[#others + 1] = container end
    end

    local confiscated = snapshot.confiscated
    local confiscatedItems = {}
    if confiscated then
        for _, item in ipairs(snapshot.items or {}) do
            if item.containerId == confiscated.id then confiscatedItems[#confiscatedItems + 1] = item end
        end
    end
    local showConfiscated = confiscated and #confiscatedItems > 0
    if showConfiscated then
        others[#others + 1] = {
            id = confiscated.id, kind = Enums.ContainerKind.CONFISCATED, label = "Confiscated",
            cols = confiscated.cols, rows = confiscated.rows,
        }
    end

    -- Extra containers scroll; cell size stays fixed so equipping a backpack
    -- cannot rescale the bag, pocket or the rest of the inventory.
    local availW = math.max(CELL, scroll:GetCanvas():GetWide())
    local cell = CELL
    Shared.Inv.cell = cell
    Shared.Inv.grids = {}
    Shared.Inv.buttons = {}
    Shared.Inv.clickSelect = {}
    Shared.Inv.gridPanels = {}
    Shared.Inv.pressClick = nil
    Shared.Inv.pressEmpty = false

    local content = UI.FillScroll(scroll)
    Shared.Inv.content = content

    if bag or pocket then
        local top = vgui.Create("DPanel", content)
        top:Dock(TOP)
        top:DockMargin(0, 0, 0, SECTION_GAP)
        top.Paint = function() end
        local topTall = HEADER_HEIGHT + GRID_HEADER_GAP
        if bag then
            local section = buildContainerSection(top, bag, cell, false)
            section:Dock(LEFT)
            section:DockMargin(0, 0, UI.Spacing.sm, 0)
            topTall = math.max(topTall, section:GetTall())
        end
        if pocket then
            local section = buildContainerSection(top, pocket, cell, false)
            section:Dock(LEFT)
            topTall = math.max(topTall, section:GetTall())
        end
        top:SetTall(topTall)
    end

    for _, container in ipairs(others) do
        local readOnly = container.kind == Enums.ContainerKind.CONFISCATED or container.label == "Confiscated"
        local row = vgui.Create("DPanel", content)
        row:Dock(TOP)
        row:SetTall(sectionTall(container, cell))
        row:DockMargin(0, 0, 0, SECTION_GAP)
        row.Paint = function() end
        local section = buildContainerSection(row, container, cell, readOnly)
        section:Dock(LEFT)
    end

    buildHeldList(content, snapshot.recovery or {}, cell, availW)
    content:InvalidateLayout(true)
    scroll:InvalidateLayout(true)
    scroll:GetVBar():SetScroll(scrollPosition)

    if IsValid(Shared.Inv.equipped) then buildEquipment(Shared.Inv.equipped) end
    if IsValid(Shared.Inv.right) then buildInspector(Shared.Inv.right) end
end

function UI.RefreshInventorySelection()
    if not Shared.Inv.snapshot then return end
    if IsValid(Shared.Inv.equipped) then buildEquipment(Shared.Inv.equipped) end
    if IsValid(Shared.Inv.right) then buildInspector(Shared.Inv.right) end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Layout.Start(function(ctx)
end)
