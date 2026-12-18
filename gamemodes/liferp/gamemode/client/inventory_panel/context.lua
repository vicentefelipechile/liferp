-- =========================================================================================================
-- LifeRP / client/inventory_panel/context.lua
-- Grid inventory across every carried container (bag, pocket, worn holders,
-- addon containers). Custom drag with full-footprint ghost + validity preview;
-- the server stays authoritative and rejects roll the optimistic move back.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.UI = LifeRP.UI or {}

Core = LifeRP.Core
UI = LifeRP.UI
U = LifeRP.Internal.Util

Inv = {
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

DRAG_HOOK = "LifeRP.InventoryDragGhost"

-- =========================================================================================================
-- Snapshot helpers
-- =========================================================================================================

function containersOf(snapshot)
    if snapshot.containers and #snapshot.containers > 0 then return snapshot.containers end
    if snapshot.bag then
        return { {
            id = snapshot.bag.id, kind = "bag", label = "Bag",
            cols = snapshot.bag.cols, rows = snapshot.bag.rows, revision = snapshot.bag.revision,
        } }
    end
    return {}
end

function containerById(snapshot, containerId)
    for _, container in ipairs(containersOf(snapshot)) do
        if container.id == containerId then return container end
    end
    return nil
end

function snapshotNewer(stored, data)
    if not stored or not data then return true end
    if stored.bag and data.bag and data.bag.revision < stored.bag.revision then return false end
    for _, container in ipairs(data.containers or {}) do
        local old = containerById(stored, container.id)
        if old and (old.revision or 0) > (container.revision or 0) then return false end
    end
    return true
end

function selectedItem(itemId)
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

function requestRefresh()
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

function afterOperation(result, successMessage)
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

function fitsClient(container, x, y, w, h, excludeId)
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

function freeSpotClient(container, w, h, excludeId)
    for y = 0, container.rows - h do
        for x = 0, container.cols - w do
            if fitsClient(container, x, y, w, h, excludeId) then return x, y end
        end
    end
    return nil
end

function findGrid(containerId)
    for _, grid in ipairs(Inv.grids) do
        if grid.id == containerId then return grid end
    end
    return nil
end

