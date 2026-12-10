-- =========================================================================================================
-- LifeRP / client/inventory_panel.lua
-- Grid inventory across every carried container (bag, pocket, worn holders,
-- addon containers). Custom drag with full-footprint ghost + validity preview;
-- the server stays authoritative and rejects roll the optimistic move back.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.UI = LifeRP.UI or {}

local Core = LifeRP.Core
local UI = LifeRP.UI
local U = LifeRP.Internal.Util

local Inv = {
    frame = nil,
    scroll = nil,
    content = nil,
    snapshot = nil,
    selectedId = nil,
    loading = false,
    refreshQueued = false,
    open = false,
    pending = nil,
    drag = nil,
    grids = {},
    buttons = {},
    clickSelect = {},
    gridPanels = {},
    pressClick = nil,
    pressEmpty = false,
    cell = 48,
    prevMouse = false,
    prevRotate = false,
    lastDragEnd = -1,
}

local DRAG_HOOK = "LifeRP.InventoryDragGhost"

-- =========================================================================================================
-- Snapshot helpers
-- =========================================================================================================

local function containersOf(snapshot)
    if snapshot.containers and #snapshot.containers > 0 then return snapshot.containers end
    if snapshot.bag then
        return { {
            id = snapshot.bag.id, kind = "bag", label = "Bag",
            cols = snapshot.bag.cols, rows = snapshot.bag.rows, revision = snapshot.bag.revision,
        } }
    end
    return {}
end

local function containerById(snapshot, containerId)
    for _, container in ipairs(containersOf(snapshot)) do
        if container.id == containerId then return container end
    end
    return nil
end

local function snapshotNewer(stored, data)
    if not stored or not data then return true end
    if stored.bag and data.bag and data.bag.revision < stored.bag.revision then return false end
    for _, container in ipairs(data.containers or {}) do
        local old = containerById(stored, container.id)
        if old and (old.revision or 0) > (container.revision or 0) then return false end
    end
    return true
end

local function selectedItem(itemId)
    itemId = itemId or Inv.selectedId
    if not Inv.snapshot or not itemId then return nil end
    for _, item in ipairs(Inv.snapshot.items or {}) do
        if item.id == itemId then return item end
    end
    for _, item in ipairs(Inv.snapshot.equipment or {}) do
        if item.id == itemId then return item end
    end
    return nil
end

local function requestRefresh()
    if Inv.loading then
        Inv.refreshQueued = true
        return
    end
    Inv.loading = true
    Core.Request("inventory.snapshot", {}, function(result)
        Inv.loading = false
        local queued = Inv.refreshQueued
        Inv.refreshQueued = false
        if not result.ok then
            UI.Notify(result.error.message or "Could not load inventory.", "error")
            if IsValid(Inv.status) then Inv.status:SetText("Inventory unavailable. Use Retry to request it again.") end
            if queued then requestRefresh() end
            return
        end
        if not snapshotNewer(Inv.snapshot, result.data) then
            if queued then requestRefresh() end
            return
        end
        Inv.snapshot = result.data
        if Inv.selectedId and not selectedItem() then Inv.selectedId = nil end
        if IsValid(Inv.status) then Inv.status:Remove() end
        if IsValid(Inv.retry) then Inv.retry:Remove() end
        if Inv.open and IsValid(Inv.frame) then UI.BuildInventory() end
        if queued then requestRefresh() end
    end)
end

local function afterOperation(result, successMessage)
    if not result.ok then
        UI.Notify(result.error.message or "The operation failed.", "error")
        requestRefresh()
        return
    end
    if successMessage then UI.Notify(successMessage, "success") end
end

-- =========================================================================================================
-- Client-side placement (preview only; the server re-validates everything)
-- =========================================================================================================

local function fitsClient(container, x, y, w, h, excludeId)
    if not container or x < 0 or y < 0 or x + w > container.cols or y + h > container.rows then return false end
    for _, item in ipairs(Inv.snapshot.items or {}) do
        if item.location == "grid" and item.containerId == container.id and item.id ~= excludeId
            and item.x ~= nil and item.y ~= nil then
            if x < item.x + item.width and item.x < x + w and y < item.y + item.height and item.y < y + h then
                return false
            end
        end
    end
    return true
end

local function freeSpotClient(container, w, h, excludeId)
    for y = 0, container.rows - h do
        for x = 0, container.cols - w do
            if fitsClient(container, x, y, w, h, excludeId) then return x, y end
        end
    end
    return nil
end

local function findGrid(containerId)
    for _, grid in ipairs(Inv.grids) do
        if grid.id == containerId then return grid end
    end
    return nil
end

-- =========================================================================================================
-- Operations
-- =========================================================================================================

-- rotateRequest swaps the stored footprint server-side; w/h are the target
-- effective dimensions the ghost showed.
local function sendMove(item, containerId, x, y, w, h, rotateRequest)
    local container = containerById(Inv.snapshot, containerId)
    if not container then return end
    -- Optimistic: reflect the move this frame; a server rejection resyncs.
    local swapped = (w ~= item.width or h ~= item.height)
    item.containerId = containerId
    item.x, item.y = x, y
    item.width, item.height = w, h
    if swapped then item.rotated = not item.rotated end
    Inv.selectedId = item.id
    UI.BuildInventory()
    Core.Request("inventory.move", {
        requestId = UI.RequestId(),
        itemId = item.id,
        containerId = containerId,
        x = x,
        y = y,
        quantity = item.quantity,
        rotate = rotateRequest and true or false,
    }, function(result) afterOperation(result) end)
end

local function rotateItem(item)
    if not item or item.location ~= "grid" or item.width == item.height then return end
    local container = containerById(Inv.snapshot, item.containerId)
    if not container or not item.x or not item.y then return end
    if fitsClient(container, item.x, item.y, item.height, item.width, item.id) then
        sendMove(item, container.id, item.x, item.y, item.height, item.width, true)
    else
        UI.Notify("No room to rotate it there.", "warning")
    end
end

local function promptQuantity(title, callback)
    local owner = Inv.frame
    local dialog = UI.CreateFrame(title, 440, 220)
    local label = UI.Label(dialog, "How many items?", "LifeRP.Subtitle")
    label:SetPos(20, 50)
    label:SetSize(360, 24)
    local entry = UI.TextEntry(dialog)
    entry:SetPos(20, 90)
    entry:SetSize(dialog:GetWide() - 40, 36)
    entry:SetText("1")
    local accept = UI.Button(dialog, "Continue", function()
        if not IsValid(dialog) or not IsValid(owner) then return end
        local quantity = tonumber(entry:GetValue())
        if not quantity or quantity < 1 or quantity % 1 ~= 0 then
            UI.Notify("Invalid quantity.", "error")
            return
        end
        dialog:Remove()
        callback(math.floor(quantity))
    end, "primary")
    accept:SetPos(20, 152)
    accept:SetSize(140, 36)
    local cancel = UI.Button(dialog, "Cancel", function() dialog:Remove() end)
    cancel:SetPos(172, 152)
    cancel:SetSize(140, 36)
    local think = dialog.Think
    dialog.Think = function(self)
        if think then think(self) end
        if not IsValid(owner) then dialog:Remove() end
    end
end

local function itemTooltip(item)
    local lines = { item.name or "Unknown item" }
    lines[#lines + 1] = string.format("%s · %dx%d", item.category or "Unknown", item.width or 1, item.height or 1)
    if item.quantity and item.quantity > 1 then lines[#lines + 1] = "Quantity: " .. item.quantity end
    if item.description and item.description ~= "" then lines[#lines + 1] = item.description end
    return table.concat(lines, "\n")
end

local function selectItem(item)
    Inv.selectedId = Inv.selectedId == item.id and nil or item.id
    UI.BuildInventory()
end

local function clearSelection()
    if CurTime() - Inv.lastDragEnd < 0.05 then return end
    if not Inv.selectedId then return end
    Inv.selectedId = nil
    UI.BuildInventory()
end

local function justDragged()
    return CurTime() - Inv.lastDragEnd < 0.05
end

local function showItemMenu(item, x, y)
    local inCarried = item.location == "grid" and containerById(Inv.snapshot, item.containerId) ~= nil
    local isHolder = (item.containerCols or 0) > 0
    local menu = DermaMenu()

    if inCarried and item.usable == "heal" then
        menu:AddOption("Use", function()
            Core.Request("inventory.use", { itemId = item.id, requestId = UI.RequestId() }, function(result)
                afterOperation(result, "Item used.")
            end)
        end):SetIcon("icon16/wrench.png")
    end
    if inCarried and ((item.weaponClass and item.weaponClass ~= "") or isHolder) then
        menu:AddOption(isHolder and not item.weaponClass and "Wear" or "Equip", function()
            Core.Request("inventory.equip", { itemId = item.id, requestId = UI.RequestId() }, function(result)
                afterOperation(result, "Item equipped.")
            end)
        end):SetIcon("icon16/box.png")
    end
    if item.location == "equipment" and item.definitionId ~= "pocket" then
        menu:AddOption("Unequip", function()
            Core.Request("inventory.unequip", { itemId = item.id, requestId = UI.RequestId() }, function(result)
                afterOperation(result, "Item unequipped.")
            end)
        end):SetIcon("icon16/box.png")
    end
    if inCarried and item.width ~= item.height then
        menu:AddOption("Rotate (R)", function() rotateItem(item) end)
            :SetIcon("icon16/arrow_rotate_clockwise.png")
    end
    if inCarried then
        for _, container in ipairs(containersOf(Inv.snapshot)) do
            if container.id ~= item.containerId then
                local freeX, freeY = freeSpotClient(container, item.width, item.height, item.id)
                if freeX then
                    local target = container
                    menu:AddOption("Move to " .. (target.label or "container"), function()
                        sendMove(item, target.id, freeX, freeY, item.width, item.height, false)
                    end):SetIcon("icon16/brick_add.png")
                end
            end
        end
    end
    if item.definitionId ~= "pocket" and (inCarried or item.location == "equipment") then
        menu:AddOption("Drop", function()
            Core.Request("inventory.drop", {
                itemId = item.id, quantity = item.quantity, requestId = UI.RequestId(),
            }, function(result) afterOperation(result, "Item dropped.") end)
        end)
    end
    if inCarried and item.quantity > 1 then
        menu:AddOption("Split", function()
            promptQuantity("Split item", function(quantity)
                if quantity >= item.quantity then
                    UI.Notify("Choose a quantity smaller than the stack.", "warning")
                    return
                end
                Core.Request("inventory.move", {
                    requestId = UI.RequestId(), itemId = item.id, quantity = quantity,
                }, function(result) afterOperation(result, "Stack split.") end)
            end)
        end):SetIcon("icon16/page_copy.png")
    end
    if inCarried and item.sellable and (item.sellPrice or 0) > 0 then
        menu:AddOption("Sell", function()
            promptQuantity("Sell item", function(quantity)
                Core.Request("economy.sell", {
                    itemId = item.id, quantity = quantity, requestId = UI.RequestId(),
                }, function(result)
                    if not result.ok then
                        UI.Notify(result.error.message or "Could not sell the item.", "error")
                        return
                    end
                    UI.Notify(string.format("Sold for %s.", UI.Money(result.data.amount)), "success")
                end)
            end)
        end)
    end
    if inCarried and item.stackable then
        menu:AddOption("Stack", function()
            Core.Request("inventory.stack", { itemId = item.id, requestId = UI.RequestId() }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not stack the item.", "error")
                    return
                end
                UI.Notify(string.format("Merged %d item(s).", result.data.merged or 0), "success")
            end)
        end):SetIcon("icon16/page_copy.png")
    end
    menu:Open(x, y)
end

-- =========================================================================================================
-- Item buttons
-- =========================================================================================================

local function makeItemButton(parent, item, x, y, width, height, readOnly)
    local button = vgui.Create("DButton", parent)
    button:SetPos(x, y)
    button:SetSize(width, height)
    button:SetText("")
    pcall(button.SetTooltip, button, itemTooltip(item))
    button.Paint = function(self, w, h)
        local base = UI.ItemColor(item.category)
        local dragging = Inv.drag and Inv.drag.item.id == item.id
        local alpha = dragging and 60 or (self:IsHovered() and 210 or 150)
        surface.SetDrawColor(base.r, base.g, base.b, alpha)
        surface.DrawRect(0, 0, w, h)
        if Inv.selectedId == item.id then
            surface.SetDrawColor(255, 255, 255)
            surface.DrawOutlinedRect(0, 0, w, h, 2)
        elseif self:IsHovered() then
            surface.SetDrawColor(UI.Theme.text)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
        else
            surface.SetDrawColor(UI.Theme.border)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
        end
    end
    local labelH = item.height >= 2 and 16 or 0
    local iconSize = math.max(14, math.min(width - 10, height - labelH - 8, 96))
    UI.ModelIcon(button, item.model, math.floor((width - iconSize) / 2), 3, iconSize)
    button.PaintOver = function(_, w, h)
        if labelH > 0 then
            local label = UI.FitText(item.name or "?", "LifeRP.Small", w - 10)
            surface.SetDrawColor(0, 0, 0, 120)
            surface.DrawRect(2, h - 16, w - 4, 14)
            draw.SimpleText(label, "LifeRP.Small", 5, h - 15, UI.Theme.text)
        end
        if item.quantity and item.quantity > 1 then
            surface.SetDrawColor(UI.Theme.background)
            surface.DrawRect(math.max(4, w - 36), 3, 32, 16)
            draw.SimpleText("x" .. item.quantity, "LifeRP.Small", w - 5, 4, UI.Theme.accent, TEXT_ALIGN_RIGHT)
        end
    end
    -- Selection is handled on mouse release in dragThink: presses bubble to
    -- parent panels, and any press-time rebuild would destroy this button
    -- before its release could fire DoClick.
    button.DoClick = function() end
    button.DoRightClick = function()
        local mx, my = button:LocalToScreen(button:GetWide(), 0)
        Inv.selectedId = item.id
        UI.BuildInventory()
        showItemMenu(item, mx, my)
    end
    Inv.clickSelect[button] = item.id
    if readOnly then
        button._lrpReadOnly = true
    else
        Inv.buttons[button] = item.id
    end
    return button
end

-- =========================================================================================================
-- Drag & drop (polled in Think; the ghost is drawn in HUDPaint so it is never
-- clipped by the scroll panel and always shows the full footprint)
-- =========================================================================================================

local function cancelDrag()
    Inv.drag = nil
    Inv.pending = nil
    hook.Remove("HUDPaint", DRAG_HOOK)
end

local function dragDims()
    local item = Inv.drag.item
    if Inv.drag.rotated then return item.height, item.width end
    return item.width, item.height
end

local function computeDragTarget(mx, my)
    local item = Inv.drag.item
    local w, h = dragDims()
    for _, grid in ipairs(Inv.grids) do
        if not grid.readOnly then
            local cell = grid.cell
            local gx, gy = grid.panel:LocalToScreen(0, 0)
            if mx >= gx and my >= gy and mx < gx + grid.cols * cell and my < gy + grid.rows * cell then
                local grabCellX = math.Clamp(math.floor(Inv.drag.grabX / cell), 0, w - 1)
                local grabCellY = math.Clamp(math.floor(Inv.drag.grabY / cell), 0, h - 1)
                local ax = math.floor((mx - gx) / cell) - grabCellX
                local ay = math.floor((my - gy) / cell) - grabCellY
                local container = containerById(Inv.snapshot, grid.id)
                return {
                    containerId = grid.id,
                    x = ax, y = ay, w = w, h = h,
                    valid = container and fitsClient(container, ax, ay, w, h, item.id) or false,
                }
            end
        end
    end
    return nil
end

local function drawDragGhost()
    if not Inv.drag or not IsValid(Inv.frame) then
        hook.Remove("HUDPaint", DRAG_HOOK)
        return
    end
    local item = Inv.drag.item
    local w, h = dragDims()
    local cell = Inv.cell
    local mx, my = gui.MouseX(), gui.MouseY()
    local gx, gy, gw, gh, valid = mx - Inv.drag.grabX, my - Inv.drag.grabY, w * cell - 2, h * cell - 2, nil
    local target = Inv.drag.target
    if target then
        local grid = findGrid(target.containerId)
        if grid then
            gx, gy = grid.panel:LocalToScreen(target.x * cell + 1, target.y * cell + 1)
            valid = target.valid
        end
    end
    local base = UI.ItemColor(item.category)
    surface.SetDrawColor(base.r, base.g, base.b, 170)
    surface.DrawRect(gx, gy, gw, gh)
    surface.SetDrawColor(valid == false and UI.Theme.danger or UI.Theme.accent)
    surface.DrawOutlinedRect(gx, gy, gw, gh, 2)
    local label = string.format("%s  %dx%d", item.name or "?", w, h)
    draw.SimpleText(label, "LifeRP.Small", gx + gw / 2, gy + gh - 16, UI.Theme.text, TEXT_ALIGN_CENTER)
end

local function startDrag()
    local pending = Inv.pending
    Inv.pending = nil
    Inv.drag = {
        item = pending.item,
        grabX = pending.grabX,
        grabY = pending.grabY,
        rotated = false,
        source = {
            containerId = pending.item.containerId,
            x = pending.item.x, y = pending.item.y,
            w = pending.item.width, h = pending.item.height,
        },
        target = nil,
    }
    Inv.selectedId = pending.item.id
    hook.Add("HUDPaint", DRAG_HOOK, drawDragGhost)
end

local function outsideRoot(mx, my)
    if not IsValid(Inv.frame) then return false end
    local bx, by = Inv.frame:LocalToScreen(0, 0)
    return mx < bx or my < by or mx >= bx + Inv.frame:GetWide() or my >= by + Inv.frame:GetTall()
end

local function finishDrag(mx, my)
    local drag = Inv.drag
    cancelDrag()
    Inv.lastDragEnd = CurTime()
    local item = drag.item
    local target = drag.target
    if target then
        if not target.valid then
            UI.Notify("That area is occupied or out of bounds.", "warning")
            return
        end
        local same = target.containerId == drag.source.containerId
            and target.x == drag.source.x and target.y == drag.source.y
            and target.w == drag.source.w
        if not same then
            sendMove(item, target.containerId, target.x, target.y, target.w, target.h, drag.rotated)
        end
        return
    end
    if outsideRoot(mx, my) then
        Core.Request("inventory.drop", {
            itemId = item.id, quantity = item.quantity, requestId = UI.RequestId(),
        }, function(result) afterOperation(result, "Item dropped.") end)
    end
end

local function dragThink()
    if not IsValid(Inv.frame) then return end
    local down = input.IsMouseDown(MOUSE_LEFT)
    local mx, my = gui.MouseX(), gui.MouseY()

    local rotateDown = input.IsKeyDown(KEY_R)
    if rotateDown and not Inv.prevRotate then
        if Inv.drag then
            Inv.drag.rotated = not Inv.drag.rotated
        elseif Inv.selectedId and not down then
            local item = selectedItem()
            if item and item.location == "grid" then rotateItem(item) end
        end
    end
    Inv.prevRotate = rotateDown

    if Inv.drag and input.IsKeyDown(KEY_ESCAPE) then
        cancelDrag()
        Inv.lastDragEnd = CurTime()
    end

    if down and not Inv.prevMouse then
        for button, itemId in pairs(Inv.buttons) do
            if IsValid(button) and button:IsHovered() then
                local item = selectedItem(itemId)
                if item and item.location == "grid" and item.x ~= nil then
                    local bx, by = button:LocalToScreen(0, 0)
                    Inv.pending = { item = item, sx = mx, sy = my, grabX = mx - bx, grabY = my - by }
                end
                break
            end
        end
        if not Inv.pending then
            for button, itemId in pairs(Inv.clickSelect) do
                if IsValid(button) and button:IsHovered() then
                    Inv.pressClick = itemId
                    break
                end
            end
        end
        if not Inv.pending and not Inv.pressClick then
            local hovered = vgui.GetHoveredPanel()
            Inv.pressEmpty = hovered == Inv.content or hovered == Inv.inspectorPanel
                or hovered == Inv.equipmentPanel or Inv.gridPanels[hovered] == true
        end
    end

    if Inv.pending and down and not Inv.drag then
        local dx, dy = mx - Inv.pending.sx, my - Inv.pending.sy
        if dx * dx + dy * dy >= 36 then startDrag() end
    end

    if Inv.drag then Inv.drag.target = computeDragTarget(mx, my) end

    if not down and Inv.prevMouse then
        if Inv.drag then
            finishDrag(mx, my)
        elseif Inv.pending then
            local item = Inv.pending.item
            Inv.pending = nil
            selectItem(item)
        elseif Inv.pressClick then
            local item = selectedItem(Inv.pressClick)
            Inv.pressClick = nil
            if item then selectItem(item) end
        elseif Inv.pressEmpty then
            Inv.pressEmpty = false
            clearSelection()
        end
    end
    Inv.prevMouse = down
end

-- =========================================================================================================
-- Layout
-- =========================================================================================================

local function buildContainerSection(content, container, x, y, cell, readOnly)
    local gridW, gridH = container.cols * cell, container.rows * cell
    local used = 0
    for _, item in ipairs(Inv.snapshot.items or {}) do
        if item.location == "grid" and item.containerId == container.id then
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
    Inv.gridPanels[grid] = true
    grid.Paint = function(_, w, h)
        surface.SetDrawColor(readOnly and UI.Theme.background or UI.Theme.panel)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        for cx = 1, container.cols - 1 do surface.DrawLine(cx * cell, 0, cx * cell, h) end
        for cy = 1, container.rows - 1 do surface.DrawLine(0, cy * cell, w, cy * cell) end
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        -- Source footprint while dragging, and the drop preview in this grid.
        if Inv.drag then
            local target = Inv.drag.target
            if target and target.containerId == container.id then
                surface.SetDrawColor(target.valid and Color(120, 200, 120, 110) or Color(220, 90, 90, 110))
                surface.DrawRect(target.x * cell + 1, target.y * cell + 1, target.w * cell - 2, target.h * cell - 2)
            end
            local source = Inv.drag.source
            if source.containerId == container.id and source.x ~= nil then
                surface.SetDrawColor(UI.Theme.accent)
                surface.DrawOutlinedRect(source.x * cell + 1, source.y * cell + 1,
                    source.w * cell - 2, source.h * cell - 2, 2)
            end
        end
    end
    Inv.grids[#Inv.grids + 1] = {
        id = container.id, panel = grid, cell = cell,
        cols = container.cols, rows = container.rows, readOnly = readOnly,
    }
    for _, item in ipairs(Inv.snapshot.items or {}) do
        if item.location == "grid" and item.containerId == container.id and item.x and item.y then
            makeItemButton(grid, item, item.x * cell + 1, item.y * cell + 1,
                item.width * cell - 2, item.height * cell - 2, readOnly)
        end
    end
    return 28 + gridH + 10
end

local function buildInspector(content, x, y, width)
    local chosen = selectedItem()
    local accent = chosen and UI.ItemColor(chosen.category) or UI.Theme.border
    local panel = UI.Panel(content, x, y, width, 208, accent)
    Inv.inspectorPanel = panel
    UI.ModelIcon(panel, chosen and chosen.model, 12, 30, 88)
    local name = UI.Label(panel, chosen and chosen.name or "Select an item", "LifeRP.Subtitle")
    name:SetPos(110, 12)
    name:SetSize(width - 122, 36)
    local meta = "Nothing selected."
    if chosen then
        local where = chosen.location == "equipment" and "Equipped"
            or ((containerById(Inv.snapshot, chosen.containerId) or {}).label or "Stored")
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
            and containerById(Inv.snapshot, chosen.containerId) ~= nil
        local bx, by = 12, 168
        if inCarried and chosen.usable == "heal" then
            local use = UI.Button(panel, "Use", function()
                Core.Request("inventory.use", { itemId = itemId, requestId = UI.RequestId() }, function(result)
                    afterOperation(result, "Item used.")
                end)
            end, "primary")
            use:SetPos(bx, by)
            use:SetSize(84, 32)
            bx = bx + 92
        elseif inCarried and ((chosen.weaponClass and chosen.weaponClass ~= "") or (chosen.containerCols or 0) > 0) then
            local label = (chosen.containerCols or 0) > 0 and not chosen.weaponClass and "Wear" or "Equip"
            local equip = UI.Button(panel, label, function()
                Core.Request("inventory.equip", { itemId = itemId, requestId = UI.RequestId() }, function(result)
                    afterOperation(result, "Item equipped.")
                end)
            end, "primary")
            equip:SetPos(bx, by)
            equip:SetSize(84, 32)
            bx = bx + 92
        elseif chosen.location == "equipment" and chosen.definitionId ~= "pocket" then
            local unequip = UI.Button(panel, "Unequip", function()
                Core.Request("inventory.unequip", { itemId = itemId, requestId = UI.RequestId() }, function(result)
                    afterOperation(result, "Item unequipped.")
                end)
            end, "primary")
            unequip:SetPos(bx, by)
            unequip:SetSize(96, 32)
            bx = bx + 104
        end
        if inCarried and chosen.width ~= chosen.height then
            local rotate = UI.Button(panel, "Rotate", function()
                local item = selectedItem(itemId)
                if item then rotateItem(item) end
            end)
            rotate:SetPos(bx, by)
            rotate:SetSize(84, 32)
            bx = bx + 92
        end
        if chosen.definitionId ~= "pocket" and (inCarried or chosen.location == "equipment") then
            local drop = UI.Button(panel, "Drop", function()
                Core.Request("inventory.drop", {
                    itemId = itemId, quantity = (selectedItem(itemId) or {}).quantity or 1,
                    requestId = UI.RequestId(),
                }, function(result) afterOperation(result, "Item dropped.") end)
            end, "danger")
            drop:SetPos(bx, by)
            drop:SetSize(84, 32)
        end
    end
    return 208
end

local function buildEquipment(content, x, y, width)
    local equipment = Inv.snapshot.equipment or {}
    local height = 34 + math.max(1, #equipment) * 38 + 8
    local panel = UI.Panel(content, x, y, width, height)
    Inv.equipmentPanel = panel
    local title = UI.Label(panel, "Equipped", "LifeRP.Subtitle")
    title:SetPos(8, 6)
    title:SetSize(width - 16, 22)
    for index, item in ipairs(equipment) do
        local row = UI.Button(panel, U.Truncate(item.name or "?", 36), function() end)
        Inv.clickSelect[row] = item.id
        row:SetPos(8, 32 + (index - 1) * 38)
        row:SetSize(width - 16, 32)
        row.LifeRPActive = Inv.selectedId == item.id
        row.DoRightClick = function()
            local mx, my = row:LocalToScreen(row:GetWide(), 0)
            Inv.selectedId = item.id
            UI.BuildInventory()
            showItemMenu(item, mx, my)
        end
    end
    if #equipment == 0 then
        local empty = UI.Label(panel, "No equipped items", "LifeRP.Body", UI.Theme.muted)
        empty:SetPos(8, 36)
        empty:SetSize(width - 16, 22)
    end
    return height
end

function UI.BuildInventory()
    if not Inv.snapshot or not IsValid(Inv.scroll) then return end
    cancelDrag()

    local snapshot = Inv.snapshot
    local containers = containersOf(snapshot)
    if #containers == 0 then
        UI.Notify("The character has no containers.", "error")
        return
    end

    local scroll = Inv.scroll
    local scrollPosition = scroll:GetVBar():GetScroll()
    if IsValid(Inv.content) then Inv.content:Remove() end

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
    Inv.cell = cell
    Inv.grids = {}
    Inv.buttons = {}
    Inv.clickSelect = {}
    Inv.gridPanels = {}
    Inv.pressClick = nil
    Inv.pressEmpty = false

    local gridW = maxCols * cell
    local leftX = math.max(4, math.floor((availW - (stacked and gridW or gridW + gap + detailsW)) / 2))
    local rightX = stacked and leftX or leftX + gridW + gap

    local content = vgui.Create("DPanel", scroll)
    Inv.content = content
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
            id = confiscated.id, kind = "confiscated", label = "Confiscated",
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
-- Open / refresh / push
-- =========================================================================================================

-- The pocket SWEP (slot 2, free loadout) is the inventory key: every entry
-- point (chat command, pocket attack, R) goes through OpenInventory.
local function hasInventoryWeapon()
    local ply = LocalPlayer()
    return IsValid(ply) and ply:Alive() and ply:HasWeapon("liferp_pocket")
end

function UI.OpenInventory()
    if not hasInventoryWeapon() then
        UI.Notify("You can't open your inventory without your pocket weapon.", "error")
        return
    end
    if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end
    if IsValid(Inv.frame) then
        requestRefresh()
        return
    end
    Inv.open = true

    local theme = UI.Theme
    local leftW = math.floor(ScrW() * 0.2)
    local frame = vgui.Create("DFrame")
    frame:SetSize(ScrW(), ScrH())
    frame:SetPos(0, 0)
    frame:SetTitle("")
    frame:SetDraggable(false)
    frame:SetSizable(false)
    frame:SetPaintShadow(false)
    frame:ShowCloseButton(false)
    frame:MakePopup()
    -- Keyboard stays with the game: WASD movement and voice keep working
    -- while the mouse drives the panel.
    frame:SetKeyboardInputEnabled(false)
    frame.Paint = function(self, w, h)
        -- Linear veil left-to-right: 10% opaque at both edges (alpha 26),
        -- ramping to a 70% opaque plateau (alpha 179) between 20% and 80%.
        -- Built from the stock vgui gradient textures so the falloff is a
        -- single smooth ramp with no strip seams; the 26 base plus 170 top
        -- layers composite to the exact stops above.
        surface.SetMaterial(Material("vgui/white"))
        surface.SetDrawColor(0, 0, 0, 26)
        surface.DrawRect(0, 32, w, h - 32)
        surface.SetDrawColor(0, 0, 0, 170)
        surface.DrawRect(w * 0.2, 32, w * 0.6, h - 32)
        surface.SetMaterial(Material("vgui/gradient-r"))
        surface.DrawTexturedRect(0, 32, w * 0.2, h - 32)
        surface.SetMaterial(Material("vgui/gradient-l"))
        surface.DrawTexturedRect(w * 0.8, 32, w * 0.2, h - 32)
        surface.SetDrawColor(theme.panelAlt.r, theme.panelAlt.g, theme.panelAlt.b, 200)
        surface.DrawRect(0, 0, w, 32)
        draw.SimpleText("Inventory", "LifeRP.Subtitle", 12, 8, theme.text)
        surface.SetDrawColor(theme.border)
        surface.DrawRect(leftW, 32, 1, h - 32)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        surface.DrawLine(0, 32, w, 32)
    end
    local close = vgui.Create("DButton", frame)
    close:SetText("")
    close:SetTooltip("Close")
    close:SetPos(frame:GetWide() - 42, 2)
    close:SetSize(36, 28)
    close.Paint = function(self, w, h)
        surface.SetDrawColor(self:IsHovered() and theme.accentDark or theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        draw.SimpleText("x", "LifeRP.Subtitle", w / 2, h / 2, theme.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    close.DoClick = function() frame:Close() end
    Inv.frame = frame
    UI.InventoryFrame = frame

    local ply = LocalPlayer()
    local modelPanel = vgui.Create("DModelPanel", frame)
    modelPanel:SetPos(0, 32)
    modelPanel:SetSize(leftW, ScrH() - 32 - 8)
    modelPanel:SetModel(ply:GetModel())
    local ent = modelPanel.Entity
    if IsValid(ent) then
        ent:SetSkin(ply:GetSkin())
        for i = 0, ply:GetNumBodyGroups() - 1 do
            ent:SetBodygroup(i, ply:GetBodygroup(i))
        end
        ent:SetAngles(Angle(0, 0, 0))
    end
    modelPanel.LayoutEntity = function() end
    modelPanel:SetLookAt(Vector(0, 0, 48))
    modelPanel:SetCamPos(Vector(72, 0, 52))
    modelPanel:SetFOV(38)

    Inv.scroll = UI.CreateScroll(frame)
    Inv.scroll:SetPos(leftW + 14, 44)
    Inv.scroll:SetSize(ScrW() - leftW - 28, ScrH() - 58)
    frame.OnRemove = function(self)
        cancelDrag()
        if Inv.frame == self then
            Inv.frame = nil
            Inv.open = false
        end
        if UI.InventoryFrame == self then UI.InventoryFrame = nil end
    end
    Inv.status = UI.Label(Inv.scroll, "Loading your belongings...", "LifeRP.Title")
    Inv.status:SetPos(12, 12)
    Inv.status:SetSize(Inv.scroll:GetWide() - 24, 80)
    Inv.retry = UI.Button(Inv.scroll, "Retry", requestRefresh)
    Inv.retry:SetPos(12, 100)
    Inv.retry:SetSize(140, 36)
    frame.Think = dragThink
    requestRefresh()
end

function UI.ToggleInventory()
    if IsValid(Inv.frame) then
        Inv.frame:Remove()
        return
    end
    UI.OpenInventory()
end

function UI.RefreshInventory()
    if IsValid(Inv.frame) then requestRefresh() end
end

if UI.InventoryChangedUnsubscribe then UI.InventoryChangedUnsubscribe() end
UI.InventoryChangedUnsubscribe = Core.On("inventory.changed", function(data)
    if not IsValid(Inv.frame) then return end
    if type(data) ~= "table" or type(data.bag) ~= "table" then
        requestRefresh()
        return
    end
    if not snapshotNewer(Inv.snapshot, data) then return end
    Inv.snapshot = data
    if Inv.selectedId and not selectedItem() then Inv.selectedId = nil end
    UI.BuildInventory()
end)
