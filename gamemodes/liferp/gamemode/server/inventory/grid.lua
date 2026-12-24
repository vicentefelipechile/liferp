-- =========================================================================================================
-- LifeRP / server/inventory/grid.lua
-- Grid operations for the inventory category: moving and stacking carried items.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Grid = LifeRP.Internal.Grid

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local GridOps = LifeRP.Core.Extend("inventory").To("grid")
local Shared = GridOps.Category().Shared

local LOCATION = Enums.InventoryLocation

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function overlappingItems(rows, x, y, width, height, excludeId)
    local hits = {}
    local candidate = Grid.Rect(x, y, width, height)
    for _, other in ipairs(rows) do
        if other.id ~= excludeId and Grid.Overlaps(candidate, Grid.ItemRect(other)) then
            hits[#hits + 1] = other
        end
    end
    return hits
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function mergeOntoStack(actor, characterId, item, target, rows, x, y, width, height, requestId)
    local hits = overlappingItems(rows, x, y, width, height, item.id)
    if #hits ~= 1 then return nil end
    local other = hits[1]
    local def = Shared.definition(item.definitionId)
    if other.definitionId ~= item.definitionId or not Shared.isStackable(def) then return nil end
    if other.w ~= item.w or other.h ~= item.h then return nil end
    local max = Shared.maxStack(def)
    local add = math.min(max - other.quantity, item.quantity)
    if add <= 0 then return nil end
    Shared.Storage.Transaction(function()
        Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity + " .. add
            .. ", revision = revision + 1, updated_at = " .. Shared.now()
            .. " WHERE id = " .. Shared.Storage.Escape(other.id))
        if add >= item.quantity then
            Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
        else
            Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity - " .. add
                .. ", revision = revision + 1, updated_at = " .. Shared.now()
                .. " WHERE id = " .. Shared.Storage.Escape(item.id))
        end
        Shared.bumpContainer(target.id)
        if item.containerId ~= target.id then Shared.bumpContainer(item.containerId) end
        Shared.storeRequest(requestId, "inventory.move", actor, characterId, {
            itemId = other.id, quantity = other.quantity + add, merged = add,
        })
    end)
    Shared.notifyCharacter(characterId)
    return U.Ok({ itemId = other.id, quantity = other.quantity + add, merged = add })
end


local function moveItem(actor, request)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if type(request) ~= "table" then return U.Err("invalid_request", "Invalid request.") end
    if not U.ValidateRequestId(request.requestId) then return U.Err("invalid_request", "Invalid request id.") end
    if type(request.itemId) ~= "string" then return U.Err("invalid_request", "Invalid item.") end

    return U.Try(function()
        local existing = Shared.requestResult(request.requestId, "inventory.move")
        if existing then return existing end

        local characterId = Shared.currentCharacter(actor)
        local item = Shared.toItem(Shared.itemRow(request.itemId))
        if not item or item.characterId ~= characterId then Shared.throw("item_not_found", "The item was not found.") end
        if item.location ~= LOCATION.GRID then Shared.throw("item_unavailable", "Unequip the item before moving it.") end
        local source = Shared.accessibleContainer(characterId, item.containerId)
        if not source then Shared.throw("item_unavailable", "The item is not in a carried container.") end
        local target = source
        if request.containerId ~= nil then
            target = Shared.accessibleContainer(characterId, request.containerId)
            if not target then Shared.throw("invalid_container", "That container is unavailable.") end
        end

        local quantity = U.ToInt(request.quantity, 1, item.quantity) or item.quantity
        local rotate = request.rotate == true
        local width, height = item.w, item.h
        if rotate then width, height = height, width end
        local rows = Shared.rowsToItems(Shared.gridItems(target.id))
        local fullMove = quantity >= item.quantity
        local rect, rotated

        if request.x ~= nil or request.y ~= nil then
            local x = U.ToInt(request.x, 0, 15)
            local y = U.ToInt(request.y, 0, 15)
            if x == nil or y == nil then Shared.throw("invalid_position", "Invalid grid position.") end
            local canPlace = Grid.CanPlace(rows, tonumber(target.cols) or 0, tonumber(target.rows) or 0, x, y, width, height,
                fullMove and source.id == target.id and item.id or nil)
            if not canPlace then
                local merged = fullMove and mergeOntoStack(actor, characterId, item, target, rows, x, y, width, height, request.requestId)
                if merged then return merged end
                Shared.throw("grid_full", "That grid area is not free.")
            end
            rect = Grid.Rect(x, y, width, height)
            rotated = rotate
        else
            rect, rotated = Shared.freeRect(target, rows, width, height,
                fullMove and source.id == target.id and item.id or nil)
            if not rect then Shared.throw("inventory_full", "That container has no space for that move.") end
        end

        if fullMove then
            Shared.Storage.Transaction(function()
                Shared.Storage.Query(string.format(
                    "UPDATE liferp_items SET container_id = %s, grid_x = %d, grid_y = %d, grid_w = %d, grid_h = %d, rotated = %d, "
                        .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                    Shared.Storage.Escape(target.id), rect.x, rect.y, rect.w, rect.h, rotated and 1 or 0, Shared.now(), Shared.Storage.Escape(item.id)
                ))
                Shared.bumpContainer(target.id)
                if source.id ~= target.id then Shared.bumpContainer(source.id) end
                Shared.storeRequest(request.requestId, "inventory.move", actor, characterId, {
                    itemId = item.id, quantity = quantity, containerId = target.id,
                    x = rect.x, y = rect.y, width = rect.w, height = rect.h,
                })
            end)
            Shared.notifyCharacter(characterId)
            return U.Ok({
                itemId = item.id, containerId = target.id,
                x = rect.x, y = rect.y, width = rect.w, height = rect.h, quantity = quantity,
            })
        end

        local newId = Shared.Storage.GenerateId("item")
        Shared.Storage.Transaction(function()
            Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity - " .. quantity
                .. ", revision = revision + 1, updated_at = " .. Shared.now() .. " WHERE id = " .. Shared.Storage.Escape(item.id))
            Shared.Storage.Query(string.format(
                "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, container_id, "
                    .. "grid_x, grid_y, grid_w, grid_h, rotated, revision, metadata, created_at, updated_at) "
                    .. "VALUES(%s, %s, %s, %d, %s, %s, %d, %d, %d, %d, %d, 0, %s, %d, %d)",
                Shared.Storage.Escape(newId), Shared.Storage.Escape(characterId), Shared.Storage.Escape(item.definitionId), quantity,
                Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(target.id), rect.x, rect.y, rect.w, rect.h,
                rotated and 1 or 0, Shared.Storage.Escape(Shared.Storage.JsonEncode(item.metadata)), Shared.now(), Shared.now()
            ))
            Shared.bumpContainer(target.id)
            if source.id ~= target.id then Shared.bumpContainer(source.id) end
            Shared.storeRequest(request.requestId, "inventory.move", actor, characterId, {
                itemId = newId, quantity = quantity, containerId = target.id,
                x = rect.x, y = rect.y, width = rect.w, height = rect.h,
            })
        end)
        Shared.notifyCharacter(characterId)
        return U.Ok({
            itemId = newId, containerId = target.id,
            x = rect.x, y = rect.y, width = rect.w, height = rect.h, quantity = quantity,
        })
    end)
end

local function stackItems(actor, itemId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "inventory.stack")
        if existing then return existing end

        local characterId = Shared.currentCharacter(actor)
        local item = Shared.toItem(Shared.itemRow(itemId))
        if not item or item.characterId ~= characterId then Shared.throw("item_not_found", "The item was not found.") end
        local container = item.location == LOCATION.GRID and Shared.accessibleContainer(characterId, item.containerId)
        if not container then
            Shared.throw("item_unavailable", "The item is not in a carried container.")
        end
        local def = Shared.definition(item.definitionId)
        if not Shared.isStackable(def) then Shared.throw("not_stackable", "That item cannot be stacked.") end

        local max = Shared.maxStack(def)
        local remaining = item.quantity
        local merged = 0

        Shared.Storage.Transaction(function()
            local rows = Shared.gridItems(container.id)
            for _, row in ipairs(rows) do
                if remaining <= 0 then break end
                local other = Shared.toItem(row)
                if other.id ~= item.id and other.definitionId == item.definitionId
                    and other.quantity < max and other.w == item.w and other.h == item.h then
                    local add = math.min(max - other.quantity, remaining)
                    if add > 0 then
                        Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity + " .. add
                            .. ", revision = revision + 1, updated_at = " .. Shared.now()
                            .. " WHERE id = " .. Shared.Storage.Escape(other.id))
                        remaining = remaining - add
                        merged = merged + add
                    end
                end
            end

            if remaining <= 0 then
                Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
            else
                Shared.Storage.Query("UPDATE liferp_items SET quantity = " .. remaining
                    .. ", revision = revision + 1, updated_at = " .. Shared.now()
                    .. " WHERE id = " .. Shared.Storage.Escape(item.id))
            end
            Shared.bumpContainer(container.id)
            Shared.storeRequest(requestId, "inventory.stack", actor, characterId, { itemId = item.id, merged = merged })
        end)

        Shared.notifyCharacter(characterId)
        return U.Ok({ itemId = item.id, merged = merged })
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

GridOps.Api("Move", moveItem)
GridOps.Api("Stack", stackItems)

GridOps.Start(function()
    GridOps.Action("inventory.move", function(ply, data)
        return moveItem(ply, data)
    end, { rate = { max = 40, window = 10 } })

    GridOps.Action("inventory.stack", function(ply, data)
        return stackItems(ply, data.itemId, data.requestId)
    end, { rate = { max = 8, window = 10 } })
end)
