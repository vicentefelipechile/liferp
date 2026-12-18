-- =========================================================================================================
-- LifeRP / tests/grid_capacity.lua
-- Pure grid, rotation, stacking/splitting, transfer and capacity-overflow checks (no GMod engine).
-- =========================================================================================================

local Grid = LifeRP.Internal.Grid

local function copyItems(items)
    local result = {}
    for index, item in ipairs(items) do
        local copy = {}
        for key, value in pairs(item) do copy[key] = value end
        result[index] = copy
    end
    return result
end

local function totalQuantity(items)
    local total = 0
    for _, item in ipairs(items) do total = total + (tonumber(item.quantity) or 1) end
    return total
end

local function count(state, predicate)
    local result = 0
    for _, item in ipairs(state) do if predicate(item) then result = result + 1 end end
    return result
end

-- Basic bounds, overlap edges and exclusion of the moving item.
assert(Grid.CanPlace({}, 6, 4, 0, 0, 1, 1))
assert(Grid.CanPlace({}, 6, 4, 5, 3, 1, 1))
local ok, reason = Grid.CanPlace({}, 6, 4, 6, 0, 1, 1)
assert(not ok and reason == "out_of_bounds")
ok = Grid.CanPlace({}, 6, 4, 0, 0, 0, 1)
assert(not ok)
ok = Grid.CanPlace({}, 6, 4, -1, 0, 1, 1)
assert(not ok)
ok = Grid.CanPlace({}, 6, 4, 5, 3, 2, 1)
assert(not ok)

local edgeItems = {
    { id = "left", x = 0, y = 0, w = 2, h = 1 },
    { id = "below", x = 0, y = 1, w = 1, h = 2 },
}
assert(Grid.CanPlace(edgeItems, 6, 4, 2, 0, 1, 1))
assert(Grid.CanPlace(edgeItems, 6, 4, 1, 1, 1, 1))
local occupied, why = Grid.CanPlace(edgeItems, 6, 4, 1, 0, 1, 1)
assert(not occupied and why == "occupied")
assert(Grid.CanPlace(edgeItems, 6, 4, 0, 0, 2, 1, "left"))
assert(Grid.CanPlace(edgeItems, 6, 4, 1, 0, 2, 1, "left"))
assert(not Grid.CanPlace(edgeItems, 6, 4, 1, 0, 2, 1, "below"))

-- Rotation and find-free behaviour.
local free, rotated = Grid.FindFreeRotated({}, 2, 2, 2, 1)
assert(free.x == 0 and free.y == 0 and free.w == 2 and free.h == 1 and rotated == false)
local blocker = { { id = "block", x = 0, y = 0, w = 2, h = 1 } }
local rotatedRect, usedRotation = Grid.FindFreeRotated(blocker, 2, 2, 2, 1)
assert(rotatedRect and rotatedRect.x == 0 and rotatedRect.y == 1 and rotatedRect.w == 2 and rotatedRect.h == 1)
assert(usedRotation == false)
local tall = { { id = "tall", x = 0, y = 0, w = 1, h = 2 } }
local turnRect, didRotate = Grid.FindFreeRotated(tall, 2, 2, 2, 1)
assert(turnRect and turnRect.x == 1 and turnRect.y == 0 and turnRect.w == 1 and turnRect.h == 2)
assert(didRotate == true)
assert(Grid.FindFree({}, 1, 1, 2, 1) == nil)
assert(Grid.SizeOf(2, 1, false) == 2 and select(2, Grid.SizeOf(2, 1, false)) == 1)
assert(Grid.SizeOf(2, 1, true) == 1 and select(2, Grid.SizeOf(2, 1, true)) == 2)

-- Stack/split quantity conservation (model mirrors server max_stack rule).
local function splitPlan(state, itemId, quantity, cols, rows)
    local planned = copyItems(state)
    local source, sourceIndex
    for index, item in ipairs(planned) do
        if item.id == itemId then source, sourceIndex = item, index break end
    end
    assert(source)
    if quantity < 1 or quantity >= source.quantity then return false, "invalid_quantity" end
    local rect = Grid.FindFree(planned, cols, rows, source.w, source.h)
    if not rect then return false, "inventory_full" end
    source.quantity = source.quantity - quantity
    planned[#planned + 1] = {
        id = itemId .. "_split", x = rect.x, y = rect.y, w = source.w, h = source.h,
        quantity = quantity, definitionId = source.definitionId, containerId = source.containerId,
    }
    assert(Grid.Fits(planned, Grid.ItemRect(source), source.id))
    return true, planned
end

local breadStack = {
    { id = "bread_a", definitionId = "bread", quantity = 5, x = 0, y = 0, w = 1, h = 1, maxStack = 5 },
    { id = "bread_b", definitionId = "bread", quantity = 3, x = 1, y = 0, w = 1, h = 1, maxStack = 5 },
}
local splitOk, splitState = splitPlan(breadStack, "bread_a", 2, 6, 4)
assert(splitOk)
assert(totalQuantity(breadStack) == totalQuantity(splitState))
assert(splitState[1].quantity == 3)
assert(splitState[#splitState].quantity == 2)
assert(splitState[#splitState].x ~= breadStack[1].x or splitState[#splitState].y ~= breadStack[1].y)

local fullGrid = {}
for y = 0, 1 do
    for x = 0, 2 do
        local stack = (x == 0 and y == 0) and 2 or 1
        fullGrid[#fullGrid + 1] = { id = "full_" .. x .. "_" .. y, x = x, y = y, w = 1, h = 1, quantity = stack }
    end
end
local splitRejected, splitReason = splitPlan(fullGrid, "full_0_0", 1, 3, 2)
assert(not splitRejected and splitReason == "inventory_full", "split must fail when no cell is free")
assert(totalQuantity(fullGrid) == 7 and splitRejected == false)

-- Transfer between bag, pocket and backpack uses FindFreeRotated; all-or-nothing holder removal.
local function planVacate(holderItems, bagItems, bagCols, bagRows)
    local planned = copyItems(bagItems)
    local moves = {}
    for _, item in ipairs(holderItems) do
        local rect, used = Grid.FindFreeRotated(planned, bagCols, bagRows, item.w, item.h, nil)
        if not rect then return false, nil end
        planned[#planned + 1] = {
            id = item.id, x = rect.x, y = rect.y,
            w = used and item.h or item.w, h = used and item.w or item.h,
            quantity = item.quantity, definitionId = item.definitionId,
        }
        moves[#moves + 1] = { item = item, rect = rect, rotated = used }
    end
    return true, { bag = planned, moves = moves }
end

local backpackContents = {
    { id = "bp_a", definitionId = "medkit", w = 2, h = 2, quantity = 1 },
    { id = "bp_b", definitionId = "crowbar", w = 2, h = 1, quantity = 1 },
    { id = "bp_c", definitionId = "bread", w = 1, h = 1, quantity = 5 },
}
local bagState = {
    { id = "bag_a", definitionId = "bread", x = 0, y = 0, w = 1, h = 1, quantity = 5 },
}
local beforeBagQty = totalQuantity(bagState)
local beforeHolderQty = totalQuantity(backpackContents)
local vacated, plan = planVacate(backpackContents, bagState, 4, 3)
assert(vacated, "planned backpack contents should fit in 4x3 bag")
assert(totalQuantity(plan.bag) == beforeBagQty + beforeHolderQty)
assert(#plan.bag == 4)
for _, item in ipairs(plan.bag) do assert(Grid.InBounds(Grid.ItemRect(item), 4, 3)) end

local tinyBag = {
    { id = "tiny_a", x = 0, y = 0, w = 1, h = 1, quantity = 1 },
    { id = "tiny_b", x = 1, y = 0, w = 1, h = 1, quantity = 1 },
    { id = "tiny_c", x = 0, y = 1, w = 1, h = 1, quantity = 1 },
    { id = "tiny_d", x = 1, y = 1, w = 1, h = 1, quantity = 1 },
}
local tinySnapshot = copyItems(tinyBag)
local failedVacate = planVacate(backpackContents, tinyBag, 2, 2)
assert(not failedVacate)
assert(totalQuantity(tinyBag) == totalQuantity(tinySnapshot) and #tinyBag == #tinySnapshot)
assert(totalQuantity(backpackContents) == beforeHolderQty)

-- Simulated bag/pocket/backpack move preserves quantities and never overlaps.
local containers = {
    bag = { cols = 4, rows = 2, items = { { id = "move_me", x = 0, y = 0, w = 2, h = 1, quantity = 4, definitionId = "bread" } } },
    pocket = { cols = 2, rows = 2, items = {} },
    backpack = { cols = 2, rows = 2, items = { { id = "blocker", x = 0, y = 0, w = 1, h = 1, quantity = 1, definitionId = "bread" } } },
}
local moveItem = table.remove(containers.bag.items, 1)
local targetRect, targetRotated = Grid.FindFreeRotated(containers.backpack.items, 2, 2, moveItem.w, moveItem.h)
assert(targetRect and targetRect.x == 0 and targetRect.y == 1 and targetRotated == false)
moveItem.x, moveItem.y = targetRect.x, targetRect.y
containers.backpack.items[#containers.backpack.items + 1] = moveItem
assert(#containers.bag.items == 0)
assert(count(containers.backpack.items, function(it) return it.id == "move_me" end) == 1)
local sum = 0
for _, container in pairs(containers) do sum = sum + totalQuantity(container.items) end
assert(sum == 5, "transfer must conserve total quantity")
assert(Grid.Fits({ containers.backpack.items[1] }, Grid.ItemRect(moveItem)))

-- Shrinking capacity: out-of-bounds items become recovery candidates, nothing disappears.
local oldBag = {
    { id = "keep_a", x = 0, y = 0, w = 1, h = 1, quantity = 2 },
    { id = "keep_b", x = 2, y = 2, w = 2, h = 1, quantity = 3 },
    { id = "keep_c", x = 3, y = 0, w = 1, h = 1, quantity = 4 },
    { id = "keep_d", x = 0, y = 3, w = 2, h = 1, quantity = 5 },
}
local overflow = Grid.Overflowing(oldBag, 3, 3)
local overflowIds = {}
for _, item in ipairs(overflow) do overflowIds[item.id] = true end
assert(overflowIds.keep_c and overflowIds.keep_b and overflowIds.keep_d)
assert(not overflowIds.keep_a)
assert(totalQuantity(oldBag) == 14)
local retained = 0
for _, item in ipairs(oldBag) do if not overflowIds[item.id] then retained = retained + item.quantity end end
local recovered = totalQuantity(overflow)
assert(retained + recovered == totalQuantity(oldBag))

print("[LifeRP] Isolated grid/capacity checks passed.")
