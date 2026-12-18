-- =========================================================================================================
-- LifeRP / shared/base/grid.lua
-- Pure grid geometry. Container data is never trusted from clients.
-- =========================================================================================================

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local GridNode = LifeRP.Core.Extend("base").To("grid")

LifeRP.Internal = LifeRP.Internal or {}

local Grid = {}
LifeRP.Internal.Grid = Grid

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function effective(item)
    return tonumber(item.grid_w) or tonumber(item.w) or 0,
           tonumber(item.grid_h) or tonumber(item.h) or 0
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
function Grid.SizeOf(width, height, rotated)
    width, height = math.floor(tonumber(width) or 0), math.floor(tonumber(height) or 0)
    if rotated then return height, width end
    return width, height
end

function Grid.Rect(x, y, width, height)
    return {
        x = math.floor(tonumber(x) or 0),
        y = math.floor(tonumber(y) or 0),
        w = math.floor(tonumber(width) or 0),
        h = math.floor(tonumber(height) or 0),
    }
end

function Grid.ItemRect(item)
    local width, height = effective(item)
    return Grid.Rect(item.grid_x or item.x, item.grid_y or item.y, width, height)
end

function Grid.Overlaps(a, b)
    if not a or not b then return false end
    return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

function Grid.InBounds(rect, cols, rows)
    return rect.x >= 0 and rect.y >= 0
        and rect.w > 0 and rect.h > 0
        and rect.x + rect.w <= cols
        and rect.y + rect.h <= rows
end

function Grid.Fits(itemRects, candidate, excludeId)
    for _, item in ipairs(itemRects or {}) do
        if excludeId == nil or item.id ~= excludeId then
            if Grid.Overlaps(candidate, Grid.ItemRect(item)) then return false end
        end
    end
    return true
end

function Grid.CanPlace(itemRects, cols, rows, x, y, width, height, excludeId)
    local rect = Grid.Rect(x, y, width, height)
    if not Grid.InBounds(rect, cols, rows) then return false, "out_of_bounds" end
    if not Grid.Fits(itemRects, rect, excludeId) then return false, "occupied" end
    return true, rect
end

function Grid.FindFree(itemRects, cols, rows, width, height, excludeId)
    width, height = math.floor(tonumber(width) or 0), math.floor(tonumber(height) or 0)
    if width <= 0 or height <= 0 then return nil end
    for y = 0, math.max(0, rows - height) do
        for x = 0, math.max(0, cols - width) do
            local ok, rect = Grid.CanPlace(itemRects, cols, rows, x, y, width, height, excludeId)
            if ok then return rect end
        end
    end
    return nil
end

function Grid.FindFreeRotated(itemRects, cols, rows, width, height, excludeId)
    local rect = Grid.FindFree(itemRects, cols, rows, width, height, excludeId)
    if rect then return rect, false end
    if width ~= height then
        rect = Grid.FindFree(itemRects, cols, rows, height, width, excludeId)
        if rect then return rect, true end
    end
    return nil
end

function Grid.UsedCells(itemRects, item)
    local rect = Grid.ItemRect(item)
    local cells = {}
    for y = rect.y, rect.y + rect.h - 1 do
        for x = rect.x, rect.x + rect.w - 1 do
            cells[#cells + 1] = { x = x, y = y }
        end
    end
    return cells
end

function Grid.Overflowing(itemRects, cols, rows)
    local result = {}
    for _, item in ipairs(itemRects or {}) do
        if not Grid.InBounds(Grid.ItemRect(item), cols, rows) then
            result[#result + 1] = item
        end
    end
    return result
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================
GridNode.Init(function(ctx)
    ctx.SetService(Grid)
end)
