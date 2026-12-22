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
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Layout = LifeRP.Core.Extend("inventory_panel").To("layout")
local Shared = Layout.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function buildContainerSection(content, container, x, y, cell, readOnly)
    local gridW, gridH = container.cols * cell, container.rows * cell
    local used = 0
    for _, item in ipairs(Shared.Inv.snapshot.items or {}) do
        if item.location == Enums.InventoryLocation.GRID and item.containerId == container.id then
            used = used + (item.width or 1) * (item.height or 1)
        end
    end
    local header = UI.Panel(content, x, y, gridW, 26)
    local title = UI.Label(header, string.format("%s  ·  %dx%d",
        container.label or container.kind or "Container", container.cols, container.rows), "LifeRP.Subtitle")
    title:SetPos(8, 4)
    title:SetSize(math.floor(gridW * 0.7), 18)
    local capacity = UI.Label(header, string.format("%d/%d cells", used, container.cols * container.rows),
        "LifeRP.Small", UI.Theme.muted)
    capacity:SetPos(math.floor(gridW * 0.7), 5)
    capacity:SetSize(math.floor(gridW * 0.3) - 8, 16)

    local grid = vgui.Create("DPanel", content)
    grid:SetPos(x, y + 28)
    grid:SetSize(gridW, gridH)
    Shared.Inv.gridPanels[grid] = true
    grid.Paint = function(_, w, h)
        surface.SetDrawColor(readOnly and UI.Theme.background or UI.Theme.panel)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        for cx = 1, container.cols - 1 do surface.DrawLine(cx * cell, 0, cx * cell, h) end
        for cy = 1, container.rows - 1 do surface.DrawLine(0, cy * cell, w, cy * cell) end
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        -- Source footprint while dragging, and the drop preview in this grid.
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
    return 28 + gridH + 10
end
local function buildInspector(content, x, y, width)
    local chosen = Shared.selectedItem()
    local accent = chosen and UI.ItemColor(chosen.category) or UI.Theme.border
    local panel = UI.Panel(content, x, y, width, 208, accent)
    Shared.Inv.inspectorPanel = panel
    UI.ModelIcon(panel, chosen and chosen.model, 12, 30, 88)
    local name = UI.Label(panel, chosen and chosen.name or "Select an item", "LifeRP.Subtitle")
    name:SetPos(110, 12)
    name:SetSize(width - 122, 36)
    local meta = "Nothing selected."
    if chosen then
        local where = chosen.location == Enums.InventoryLocation.EQUIPMENT and "Equipped"
            or ((Shared.containerById(Shared.Inv.snapshot, chosen.containerId) or {}).label or "Stored")
        meta = string.format("%s · %dx%d · x%d · %s", chosen.category or "?", chosen.width or 1,
            chosen.height or 1, chosen.quantity or 1, where)
    end
    local metaLabel = UI.Label(panel, UI.FitText(meta, "LifeRP.Small", width - 122), "LifeRP.Small", UI.Theme.accent)
    metaLabel:SetPos(110, 52)
    metaLabel:SetSize(width - 122, 18)
    local description = UI.ReadOnlyText(panel, chosen and (chosen.description or "") or "Right-click an item for actions.")
    description:SetPos(110, 74)
    description:SetSize(width - 122, 74)
    if chosen and chosen.sellable and (chosen.sellPrice or 0) > 0 then
        local value = UI.Label(panel, "Sell value " .. UI.Money(chosen.sellPrice), "LifeRP.Small", UI.Theme.muted)
        value:SetPos(110, 150)
        value:SetSize(width - 122, 18)
    end

    if chosen then
        local itemId = chosen.id
        local inCarried = chosen.location == "grid"
            and Shared.containerById(Shared.Inv.snapshot, chosen.containerId) ~= nil
        local bx, by = 12, 168
        if inCarried and (chosen.usable == "heal" or chosen.usable == "place") then
            local use = UI.Button(panel, "Use", function()
                Core.Request("inventory.use", { itemId = itemId, requestId = UI.RequestId() }, function(result)
                    Shared.afterOperation(result, "Item used.")
                end)
            end, "primary")
            use:SetPos(bx, by)
            use:SetSize(84, 32)
            bx = bx + 92
        elseif inCarried and ((chosen.weaponClass and chosen.weaponClass ~= "") or (chosen.containerCols or 0) > 0) then
            local label = (chosen.containerCols or 0) > 0 and not chosen.weaponClass and "Wear" or "Equip"
            local equip = UI.Button(panel, label, function()
                Core.Request("inventory.equip", { itemId = itemId, requestId = UI.RequestId() }, function(result)
                    Shared.afterOperation(result, "Item equipped.")
                end)
            end, "primary")
            equip:SetPos(bx, by)
            equip:SetSize(84, 32)
            bx = bx + 92
        elseif chosen.location == Enums.InventoryLocation.EQUIPMENT and chosen.definitionId ~= "pocket" then
            local unequip = UI.Button(panel, "Unequip", function()
                Core.Request("inventory.unequip", { itemId = itemId, requestId = UI.RequestId() }, function(result)
                    Shared.afterOperation(result, "Item unequipped.")
                end)
            end, "primary")
            unequip:SetPos(bx, by)
            unequip:SetSize(96, 32)
            bx = bx + 104
        end
        if inCarried and chosen.width ~= chosen.height then
            local rotate = UI.Button(panel, "Rotate", function()
                local item = Shared.selectedItem(itemId)
                if item then Shared.rotateItem(item) end
            end)
            rotate:SetPos(bx, by)
            rotate:SetSize(84, 32)
            bx = bx + 92
        end
        if chosen.definitionId ~= "pocket" and (inCarried or chosen.location == Enums.InventoryLocation.EQUIPMENT) then
            local drop = UI.Button(panel, "Drop", function()
                Core.Request("inventory.drop", {
                    itemId = itemId, quantity = (Shared.selectedItem(itemId) or {}).quantity or 1,
                    requestId = UI.RequestId(),
                }, function(result) Shared.afterOperation(result, "Item dropped.") end)
            end, "danger")
            drop:SetPos(bx, by)
            drop:SetSize(84, 32)
        end
    end
    return 208
end
local function buildEquipment(content, x, y, width)
    local equipment = Shared.Inv.snapshot.equipment or {}
    local height = 34 + math.max(1, #equipment) * 38 + 8
    local panel = UI.Panel(content, x, y, width, height)
    Shared.Inv.equipmentPanel = panel
    local title = UI.Label(panel, "Equipped", "LifeRP.Subtitle")
    title:SetPos(8, 6)
    title:SetSize(width - 16, 22)
    for index, item in ipairs(equipment) do
        local row = UI.Button(panel, U.Truncate(item.name or "?", 36), function() end)
        Shared.Inv.clickSelect[row] = item.id
        row:SetPos(8, 32 + (index - 1) * 38)
        row:SetSize(width - 16, 32)
        row.LifeRPActive = Shared.Inv.selectedId == item.id
        row.DoRightClick = function()
            local mx, my = row:LocalToScreen(row:GetWide(), 0)
            Shared.Inv.selectedId = item.id
            UI.BuildInventory()
            Shared.showItemMenu(item, mx, my)
        end
    end
    if #equipment == 0 then
        local empty = UI.Label(panel, "No equipped items", "LifeRP.Body", UI.Theme.muted)
        empty:SetPos(8, 36)
        empty:SetSize(width - 16, 22)
    end
    return height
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
    local scrollPosition = scroll:GetVBar():GetScroll()
    if IsValid(Shared.Inv.content) then Shared.Inv.content:Remove() end

    local availW = scroll:GetWide() - 16
    local detailsW = 300
    local gap = 18
    local stacked = availW < 820
    local leftAvail = stacked and availW or availW - detailsW - gap

    local confiscated = snapshot.confiscated
    local confiscatedItems = {}
    if confiscated then
        for _, item in ipairs(snapshot.items or {}) do
            if item.containerId == confiscated.id then confiscatedItems[#confiscatedItems + 1] = item end
        end
    end
    local showConfiscated = confiscated and #confiscatedItems > 0

    local maxCols = 1
    for _, container in ipairs(containers) do maxCols = math.max(maxCols, container.cols) end
    if showConfiscated then maxCols = math.max(maxCols, confiscated.cols) end

    local cellCap = ScrH() >= 900 and 80 or 64
    local cell = math.Clamp(math.floor(leftAvail / maxCols), 34, cellCap)
    Shared.Inv.cell = cell
    Shared.Inv.grids = {}
    Shared.Inv.buttons = {}
    Shared.Inv.clickSelect = {}
    Shared.Inv.gridPanels = {}
    Shared.Inv.pressClick = nil
    Shared.Inv.pressEmpty = false

    local gridW = maxCols * cell
    local leftX = math.max(4, math.floor((availW - (stacked and gridW or gridW + gap + detailsW)) / 2))
    local rightX = stacked and leftX or leftX + gridW + gap

    local content = vgui.Create("DPanel", scroll)
    Shared.Inv.content = content
    scroll:AddItem(content)
    content.Paint = function() end

    local titleWidth = stacked and gridW or gridW + gap + detailsW
    local header = vgui.Create("DPanel", content)
    header:SetPos(leftX, 10)
    header:SetSize(titleWidth, 56)
    header.Paint = function(self, w2, h2)
        surface.SetDrawColor(0, 0, 0, 210)
        surface.DrawRect(0, 0, w2, h2)
    end
    local title = UI.Label(header, "Inventory", "LifeRP.Title")
    title:SetPos(6, 2)
    title:SetSize(titleWidth - 12, 26)
    local instructions = UI.Label(header,
        "Drag to move · R rotates · drag out drops · right-click actions · WASD + voice still work · R (pocket) closes", "LifeRP.Body", UI.Theme.muted)
    instructions:SetPos(6, 28)
    instructions:SetSize(titleWidth - 12, 20)

    local y = 66
    for _, container in ipairs(containers) do
        y = y + buildContainerSection(content, container, leftX, y, cell, false) + 6
    end
    if showConfiscated then
        y = y + buildContainerSection(content, {
            id = confiscated.id, kind = Enums.ContainerKind.CONFISCATED, label = "Confiscated",
            cols = confiscated.cols, rows = confiscated.rows,
        }, leftX, y, cell, true) + 6
    end

    local rightY = stacked and y + 4 or 66
    local inspectorH = buildInspector(content, rightX, rightY, detailsW)
    local equipmentH = buildEquipment(content, rightX, rightY + inspectorH + 12, detailsW)

    local bottom = math.max(y, rightY + inspectorH + 12 + equipmentH)
    local notices = {}
    if showConfiscated then
        notices[#notices + 1] = string.format("Confiscated: %d item(s). Release returns them when there is space.", #confiscatedItems)
    end
    if snapshot.recovery and #snapshot.recovery > 0 then
        notices[#notices + 1] = string.format("Recovery: %d item(s). Ask an administrator to return them.", #snapshot.recovery)
    end
    if #notices > 0 then
        local label = UI.ReadOnlyText(content, table.concat(notices, "\n"))
        label:SetTextColor(UI.Theme.warning)
        label:SetPos(leftX, bottom + 8)
        label:SetSize(titleWidth, 56)
        bottom = bottom + 72
    end
    content:SetSize(availW, bottom + 16)
    scroll:InvalidateLayout(true)
    scroll:GetVBar():SetScroll(scrollPosition)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Layout.Start(function(ctx)
end)
