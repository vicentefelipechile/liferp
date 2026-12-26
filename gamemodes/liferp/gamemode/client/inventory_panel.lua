-- =========================================================================================================
-- LifeRP / client/inventory_panel.lua
-- Inventory panel category root: shared snapshot state and placement helpers for the grid panels.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local Enums = LifeRP.Enums
LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local InventoryPanel = LifeRP.Core.Extend("inventory_panel")
local Shared = InventoryPanel.Shared
Shared.DRAG_HOOK = "LifeRP.Inventory.DragGhost"



Shared.Inv = Shared.Inv or {
    frame = nil,
    scroll = nil,
    content = nil,
    left = nil,
    right = nil,
    model = nil,
    equipped = nil,
    inspectorPanel = nil,
    inspector = nil,
    equipKey = nil,
    equipRow = nil,
    bodygroupPanel = nil,
    bodygroupsState = nil,
    bodygroupKey = nil,
    bodygroupExpanded = false,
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
    cell = 44,
    prevMouse = false,
    prevRotate = false,
    lastDragEnd = -1,
}


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


local function containersOf(snapshot)
    if snapshot.containers and #snapshot.containers > 0 then return snapshot.containers end
    if snapshot.bag then
        return { {
            id = snapshot.bag.id, kind = Enums.ContainerKind.BAG, label = "Bag",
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
    itemId = itemId or Shared.Inv.selectedId
    if not Shared.Inv.snapshot or not itemId then return nil end
    for _, item in ipairs(Shared.Inv.snapshot.items or {}) do
        if item.id == itemId then return item end
    end
    for _, item in ipairs(Shared.Inv.snapshot.equipment or {}) do
        if item.id == itemId then return item end
    end
    for _, item in ipairs(Shared.Inv.snapshot.recovery or {}) do
        if item.id == itemId then return item end
    end
    return nil
end

local function requestRefresh()
    if Shared.Inv.loading then
        Shared.Inv.refreshQueued = true
        return
    end
    Shared.Inv.loading = true
    Core.Request("inventory.snapshot", {}, function(result)
        Shared.Inv.loading = false
        local queued = Shared.Inv.refreshQueued
        Shared.Inv.refreshQueued = false
        if not result.ok then
            UI.Notify(result.error.message or "Could not load inventory.", "error")
            if IsValid(Shared.Inv.status) then Shared.Inv.status:SetText("Inventory unavailable. Use Retry to request it again.") end
            if queued then requestRefresh() end
            return
        end
        if not snapshotNewer(Shared.Inv.snapshot, result.data) then
            if queued then requestRefresh() end
            return
        end
        Shared.Inv.snapshot = result.data
        if Shared.Inv.selectedId and not selectedItem() then Shared.Inv.selectedId = nil end
        if IsValid(Shared.Inv.status) then Shared.Inv.status:Remove() end
        if IsValid(Shared.Inv.retry) then Shared.Inv.retry:Remove() end
        if Shared.Inv.open and IsValid(Shared.Inv.frame) then UI.BuildInventory() end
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


local function overlappingClient(container, x, y, w, h, excludeId)
    local hits = {}
    for _, item in ipairs(Shared.Inv.snapshot.items or {}) do
        if item.location == Enums.InventoryLocation.GRID and item.containerId == container.id and item.id ~= excludeId
            and item.x ~= nil and item.y ~= nil then
            if x < item.x + item.width and item.x < x + w and y < item.y + item.height and item.y < y + h then
                hits[#hits + 1] = item
            end
        end
    end
    return hits
end

local function fitsClient(container, x, y, w, h, excludeId)
    if not container or x < 0 or y < 0 or x + w > container.cols or y + h > container.rows then return false end
    return #overlappingClient(container, x, y, w, h, excludeId) == 0
end

local function canStackClient(container, item, x, y, w, h)
    if not container or not item or not item.stackable then return false end
    if x < 0 or y < 0 or x + w > container.cols or y + h > container.rows then return false end
    local hits = overlappingClient(container, x, y, w, h, item.id)
    if #hits ~= 1 then return false end
    local other = hits[1]
    if other.definitionId ~= item.definitionId then return false end
    if other.width ~= item.width or other.height ~= item.height then return false end
    return (other.quantity or 1) < (other.maxStack or item.maxStack or 1)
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
    for _, grid in ipairs(Shared.Inv.grids) do
        if grid.id == containerId then return grid end
    end
    return nil
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Shared.containersOf = containersOf
Shared.containerById = containerById
Shared.snapshotNewer = snapshotNewer
Shared.selectedItem = selectedItem
Shared.requestRefresh = requestRefresh
Shared.afterOperation = afterOperation
Shared.fitsClient = fitsClient
Shared.canStackClient = canStackClient
Shared.freeSpotClient = freeSpotClient
Shared.findGrid = findGrid

-- =========================================================================================================
-- Registration
-- =========================================================================================================

InventoryPanel.Init(function(ctx)
    ctx.SetService(Shared)
end)
