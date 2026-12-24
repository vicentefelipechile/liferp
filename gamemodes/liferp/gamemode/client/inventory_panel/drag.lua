-- =========================================================================================================
-- LifeRP / client/inventory_panel/drag.lua
-- Drag & drop with HUDPaint ghost preview (polled in Think).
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

local Drag = LifeRP.Core.Extend("inventory_panel").To("drag")
local Shared = Drag.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function dragDims()
    local item = Shared.Inv.drag.item
    if Shared.Inv.drag.rotated then return item.height, item.width end
    return item.width, item.height
end
local function computeDragTarget(mx, my)
    local item = Shared.Inv.drag.item
    local w, h = dragDims()
    for _, grid in ipairs(Shared.Inv.grids) do
        if not grid.readOnly then
            local cell = grid.cell
            local gx, gy = grid.panel:LocalToScreen(0, 0)
            if mx >= gx and my >= gy and mx < gx + grid.cols * cell and my < gy + grid.rows * cell then
                local grabCellX = math.Clamp(math.floor(Shared.Inv.drag.grabX / cell), 0, w - 1)
                local grabCellY = math.Clamp(math.floor(Shared.Inv.drag.grabY / cell), 0, h - 1)
                local ax = math.floor((mx - gx) / cell) - grabCellX
                local ay = math.floor((my - gy) / cell) - grabCellY
                local container = Shared.containerById(Shared.Inv.snapshot, grid.id)
                local fits = container and Shared.fitsClient(container, ax, ay, w, h, item.id) or false
                local stacked = container and Shared.canStackClient(container, item, ax, ay, w, h) or false
                return {
                    containerId = grid.id,
                    x = ax, y = ay, w = w, h = h,
                    valid = fits or stacked,
                }
            end
        end
    end
    return nil
end
local function drawDragGhost()
    if not Shared.Inv.drag or not IsValid(Shared.Inv.frame) then
        hook.Remove("HUDPaint", Shared.DRAG_HOOK)
        return
    end
    local item = Shared.Inv.drag.item
    local w, h = dragDims()
    local cell = Shared.Inv.cell
    local mx, my = gui.MouseX(), gui.MouseY()
    local gx, gy, gw, gh, valid = mx - Shared.Inv.drag.grabX, my - Shared.Inv.drag.grabY, w * cell - 2, h * cell - 2, nil
    local target = Shared.Inv.drag.target
    if target then
        local grid = Shared.findGrid(target.containerId)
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
    local pending = Shared.Inv.pending
    Shared.Inv.pending = nil
    Shared.Inv.drag = {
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
    Shared.Inv.selectedId = pending.item.id
    hook.Add("HUDPaint", Shared.DRAG_HOOK, drawDragGhost)
end
local function outsideRoot(mx, my)
    if not IsValid(Shared.Inv.frame) then return false end
    local bx, by = Shared.Inv.frame:LocalToScreen(0, 0)
    if mx < bx or my < by or mx >= bx + Shared.Inv.frame:GetWide() or my >= by + Shared.Inv.frame:GetTall() then
        return true
    end
    return false
end
local function pressedEmptySpace()
    local hovered = vgui.GetHoveredPanel()
    if not IsValid(hovered) then return false end
    -- Inspector actions and the close button must keep the current selection.
    if hovered:GetName() == "LifeRP.Button" or hovered:GetName() == "DButton" then return false end
    local panel = hovered
    while IsValid(panel) do
        -- Only the middle inventory pane clears selection; the item card must stay put.
        if panel == Shared.Inv.right or panel == Shared.Inv.left then return false end
        if panel == Shared.Inv.scroll then return true end
        panel = panel:GetParent()
    end
    return false
end
local function finishDrag(mx, my)
    local drag = Shared.Inv.drag
    Shared.cancelDrag()
    Shared.Inv.lastDragEnd = CurTime()
    local item = drag.item
    local target = drag.target
    if target then
        if not target.valid then
            UI.Notify("That area is occupied or out of bounds.", "warning")
            return
        end
        if item.location == Enums.InventoryLocation.RECOVERY then
            Core.Request("inventory.claim", {
                itemId = item.id,
                containerId = target.containerId,
                x = target.x,
                y = target.y,
                requestId = UI.RequestId(),
            }, function(result) Shared.afterOperation(result, "Item taken.") end)
            return
        end
        local same = target.containerId == drag.source.containerId
            and target.x == drag.source.x and target.y == drag.source.y
            and target.w == drag.source.w
        if not same then
            Shared.sendMove(item, target.containerId, target.x, target.y, target.w, target.h, drag.rotated)
        end
        return
    end
    if item.location == Enums.InventoryLocation.RECOVERY then return end
    if outsideRoot(mx, my) then
        Core.Request("inventory.drop", {
            itemId = item.id, quantity = item.quantity, requestId = UI.RequestId(),
        }, function(result) Shared.afterOperation(result, "Item dropped.") end)
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function cancelDrag()
    Shared.Inv.drag = nil
    Shared.Inv.pending = nil
    hook.Remove("HUDPaint", Shared.DRAG_HOOK)
end
local function dragThink()
    if not IsValid(Shared.Inv.frame) then return end
    local down = input.IsMouseDown(MOUSE_LEFT)
    local mx, my = gui.MouseX(), gui.MouseY()

    local rotateDown = input.IsKeyDown(KEY_R)
    if rotateDown and not Shared.Inv.prevRotate then
        if Shared.Inv.drag then
            Shared.Inv.drag.rotated = not Shared.Inv.drag.rotated
        elseif Shared.Inv.selectedId and not down then
            local item = Shared.selectedItem()
            if item and item.location == Enums.InventoryLocation.GRID then Shared.rotateItem(item) end
        end
    end
    Shared.Inv.prevRotate = rotateDown

    if Shared.Inv.drag and input.IsKeyDown(KEY_ESCAPE) then
        Shared.cancelDrag()
        Shared.Inv.lastDragEnd = CurTime()
    end

    if down and not Shared.Inv.prevMouse then
        for button, itemId in pairs(Shared.Inv.buttons) do
            if IsValid(button) and button:IsHovered() then
                local item = Shared.selectedItem(itemId)
                if item and ((item.location == Enums.InventoryLocation.GRID and item.x ~= nil)
                    or item.location == Enums.InventoryLocation.RECOVERY) then
                    local bx, by = button:LocalToScreen(0, 0)
                    Shared.Inv.pending = { item = item, sx = mx, sy = my, grabX = mx - bx, grabY = my - by }
                end
                break
            end
        end
        if not Shared.Inv.pending then
            for button, itemId in pairs(Shared.Inv.clickSelect) do
                if IsValid(button) and button:IsHovered() then
                    Shared.Inv.pressClick = itemId
                    break
                end
            end
        end
        if not Shared.Inv.pending and not Shared.Inv.pressClick then
            Shared.Inv.pressEmpty = pressedEmptySpace()
        end
    end

    if Shared.Inv.pending and down and not Shared.Inv.drag then
        local dx, dy = mx - Shared.Inv.pending.sx, my - Shared.Inv.pending.sy
        if dx * dx + dy * dy >= 36 then startDrag() end
    end

    if Shared.Inv.drag then Shared.Inv.drag.target = computeDragTarget(mx, my) end

    if not down and Shared.Inv.prevMouse then
        if Shared.Inv.drag then
            finishDrag(mx, my)
        elseif Shared.Inv.pending then
            local item = Shared.Inv.pending.item
            Shared.Inv.pending = nil
            Shared.selectItem(item)
        elseif Shared.Inv.pressClick then
            local item = Shared.selectedItem(Shared.Inv.pressClick)
            Shared.Inv.pressClick = nil
            if item then Shared.selectItem(item) end
        elseif Shared.Inv.pressEmpty then
            Shared.Inv.pressEmpty = false
            Shared.clearSelection()
        end
    end
    Shared.Inv.prevMouse = down
end

Shared.cancelDrag = cancelDrag
Shared.dragThink = dragThink

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Drag.Start(function(ctx)
end)
