-- =========================================================================================================
-- LifeRP / client/inventory_panel/drag.lua
-- Drag & drop with HUDPaint ghost preview (polled in Think).
-- =========================================================================================================

function cancelDrag()
    Inv.drag = nil
    Inv.pending = nil
    hook.Remove("HUDPaint", DRAG_HOOK)
end

function dragDims()
    local item = Inv.drag.item
    if Inv.drag.rotated then return item.height, item.width end
    return item.width, item.height
end

function computeDragTarget(mx, my)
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

function drawDragGhost()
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

function startDrag()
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

function outsideRoot(mx, my)
    if not IsValid(Inv.frame) then return false end
    local bx, by = Inv.frame:LocalToScreen(0, 0)
    if mx < bx or my < by or mx >= bx + Inv.frame:GetWide() or my >= by + Inv.frame:GetTall() then
        return true
    end
    -- The inventory frame is full-screen; the drop target outside the item
    -- panel is the portrait/top/bottom margin around the scroll area.
    if IsValid(Inv.scroll) then
        local sx, sy = Inv.scroll:LocalToScreen(0, 0)
        if mx < sx or my < sy or mx >= sx + Inv.scroll:GetWide() or my >= sy + Inv.scroll:GetTall() then
            return true
        end
    end
    return false
end

function finishDrag(mx, my)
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

function dragThink()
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

