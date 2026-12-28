-- =========================================================================================================
-- LifeRP / server/inventory/delivery.lua
-- Delivery and transfer primitives for the inventory category: purchases,
-- crafted results, held/trade snapshots, bag takes, confiscation and counts.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Grid = LifeRP.Internal.Grid

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Delivery = LifeRP.Core.Extend("inventory").To("delivery")
local Shared = Delivery.Category().Shared

local LOCATION = Enums.InventoryLocation
local POCKET_DEFINITION = "pocket"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function overlappingItems(rows, x, y, width, height)
    local hits = {}
    local candidate = Grid.Rect(x, y, width, height)
    for _, other in ipairs(rows) do
        if Grid.Overlaps(candidate, Grid.ItemRect(other)) then
            hits[#hits + 1] = other
        end
    end
    return hits
end

local function stackFit(item, rows, x, y)
    local hits = overlappingItems(rows, x, y, item.w, item.h)
    if #hits ~= 1 then return nil end
    local other = hits[1]
    local def = Shared.definition(item.definitionId)
    if other.definitionId ~= item.definitionId or not Shared.isStackable(def) then return nil end
    if other.w ~= item.w or other.h ~= item.h then return nil end
    local add = math.min(Shared.maxStack(def) - other.quantity, item.quantity)
    if add <= 0 then return nil end
    return other, add
end

local function applyClaimStack(item, other, add)
    Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity + " .. add
        .. ", revision = revision + 1, updated_at = " .. Shared.now()
        .. " WHERE id = " .. Shared.Storage.Escape(other.id))
    if add >= item.quantity then
        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
        item.quantity = 0
        return
    end
    item.quantity = item.quantity - add
    Shared.Storage.Query("UPDATE liferp_items SET quantity = " .. item.quantity
        .. ", revision = revision + 1, updated_at = " .. Shared.now()
        .. " WHERE id = " .. Shared.Storage.Escape(item.id))
end

local function fillClaimStacks(characterId, item)
    local def = Shared.definition(item.definitionId)
    if not Shared.isStackable(def) then return nil, 0 end
    local max = Shared.maxStack(def)
    local merged = 0
    local lastTarget
    for _, container in ipairs(Shared.placementContainers(characterId)) do
        if item.quantity <= 0 then break end
        local rows = Shared.rowsToItems(Shared.gridItems(container.id))
        for _, other in ipairs(rows) do
            if item.quantity <= 0 then break end
            if other.definitionId == item.definitionId
                and other.quantity < max
                and other.w == item.w
                and other.h == item.h then
                local add = math.min(max - other.quantity, item.quantity)
                if add > 0 then
                    applyClaimStack(item, other, add)
                    other.quantity = other.quantity + add
                    merged = merged + add
                    lastTarget = container
                    Shared.bumpContainer(container.id)
                end
            end
        end
    end
    return lastTarget, merged
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function deliverItemTx(characterId, def, quantity)
    quantity = U.ToInt(quantity, 1, 999)
    if not quantity then Shared.throw("invalid_quantity", "Invalid quantity.") end
    if not Shared.bagContainer(characterId) then Shared.throw("no_bag", "The character has no bag container.") end

    -- Fill stacks and free cells container by container (bag, worn, pocket)
    -- so a full bag spills into a backpack instead of aborting the purchase.
    local remaining = quantity
    local ids = {}
    local max = Shared.maxStack(def)
    local touched = {}

    for _, container in ipairs(Shared.placementContainers(characterId)) do
        if remaining <= 0 then break end
        local rows = Shared.rowsToItems(Shared.gridItems(container.id))

        for _, item in ipairs(rows) do
            if remaining <= 0 then break end
            if item.definitionId == def.id
                and item.quantity < max
                and item.w == (tonumber(def.width) or 1)
                and item.h == (tonumber(def.height) or 1) then
                local add = math.min(max - item.quantity, remaining)
                if add > 0 then
                    item.quantity = item.quantity + add
                    remaining = remaining - add
                    touched[container.id] = true
                    Shared.Storage.Query("UPDATE liferp_items SET quantity = " .. item.quantity
                        .. ", revision = revision + 1, updated_at = " .. Shared.now()
                        .. " WHERE id = " .. Shared.Storage.Escape(item.id))
                end
            end
        end

        while remaining > 0 do
            local chunk = math.min(remaining, max)
            local rect, rotated = Shared.freeRect(container, rows, def.width, def.height)
            if not rect then break end
            local instanceId = Shared.insertItemTx(characterId, def, chunk, LOCATION.GRID, {
                containerId = container.id,
                x = rect.x,
                y = rect.y,
                w = rotated and def.height or def.width,
                h = rotated and def.width or def.height,
                rotated = rotated,
            })
            ids[#ids + 1] = instanceId
            touched[container.id] = true
            rows[#rows + 1] = { id = instanceId, definitionId = def.id, quantity = chunk,
                x = rect.x, y = rect.y, w = rotated and def.height or def.width,
                h = rotated and def.width or def.height }
            remaining = remaining - chunk
        end
    end

    if remaining > 0 then Shared.throw("inventory_full", "Your containers have no space for that item.") end
    for containerId in pairs(touched) do Shared.bumpContainer(containerId) end
    return ids
end

local function takeFromBagTx(characterId, instanceId, quantity)
    local item = Shared.toItem(Shared.itemRow(instanceId))
    if not item or item.characterId ~= characterId then Shared.throw("item_not_found", "The item was not found.") end
    if item.location ~= LOCATION.GRID or not Shared.accessibleContainer(characterId, item.containerId) then
        Shared.throw("item_unavailable", "The item is not in a carried container.")
    end
    quantity = U.ToInt(quantity, 1, item.quantity)
    if not quantity then Shared.throw("invalid_quantity", "Invalid quantity.") end
    if quantity >= item.quantity then
        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
    else
        Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity - " .. quantity
            .. ", revision = revision + 1, updated_at = " .. Shared.now()
            .. " WHERE id = " .. Shared.Storage.Escape(item.id))
    end
    Shared.bumpContainer(item.containerId)
    return item, quantity
end

local function createCharacterContainers(characterId, bagCols, bagRows, confiscatedCols, confiscatedRows)
    if Shared.containerRow(characterId, Shared.BAG_KIND) then Shared.throw("containers_exist", "The character already has containers.") end
    local bagId = "bag_" .. characterId
    local confiscatedId = "conf_" .. characterId
    Shared.Storage.Query(string.format(
        "INSERT INTO liferp_containers(id, character_id, kind, cols, rows, revision, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %d, 0, %d)",
        Shared.Storage.Escape(bagId), Shared.Storage.Escape(characterId), Shared.Storage.Escape(Shared.BAG_KIND),
        tonumber(bagCols) or 6, tonumber(bagRows) or 4, Shared.now()
    ))
    Shared.Storage.Query(string.format(
        "INSERT INTO liferp_containers(id, character_id, kind, cols, rows, revision, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %d, 0, %d)",
        Shared.Storage.Escape(confiscatedId), Shared.Storage.Escape(characterId), Shared.Storage.Escape(Shared.CONFISCATED_KIND),
        tonumber(confiscatedCols) or 8, tonumber(confiscatedRows) or 8, Shared.now()
    ))
    Shared.ensurePocketContainer(characterId)
    return true
end

local function deliverPurchase(characterId, definitionId, quantity)
    local def = Shared.definition(definitionId)
    if not def or def.enabled == false then Shared.throw("item_unavailable", "That item is not available.") end
    -- Weapons arrive as a world supply crate so the buyer takes each weapon from it.
    if Shared.isWeaponBatch(def) then
        return { Shared.SpawnWeaponShipment(characterId, def, quantity) }
    end
    local ids = deliverItemTx(characterId, def, quantity)
    return ids
end

local function takeFromBag(characterId, instanceId, quantity)
    local item = takeFromBagTx(characterId, instanceId, quantity)
    return item
end

local function hasItems(characterId, required)
    if type(required) ~= "table" or #required == 0 then return true, {} end
    local counts = {}
    for _, container in ipairs(Shared.accessibleContainers(characterId)) do
        for _, item in ipairs(Shared.rowsToItems(Shared.gridItems(container.id))) do
            counts[item.definitionId] = (counts[item.definitionId] or 0) + (tonumber(item.quantity) or 1)
        end
    end
    local missing = {}
    for _, definitionId in ipairs(required) do
        if (counts[definitionId] or 0) < 1 then missing[#missing + 1] = definitionId end
    end
    return #missing == 0, missing
end

-- Dry-run that delivers into a transaction which is always rolled back.
local function canDeliver(characterId, definitionId, quantity)
    local def = Shared.definition(definitionId)
    if not def or def.enabled == false then return false, "item_unavailable" end
    if Shared.isWeaponBatch(def) then
        if Shared.countWorldEntities() >= LifeRP.Config.Get("inventory.max_world_items") then
            return false, "world_limit"
        end
        return true
    end
    if not Shared.bagContainer(characterId) then return false, "no_bag" end
    local resultOk, probeError = pcall(function()
        Shared.Storage.Transaction(function()
            deliverItemTx(characterId, def, quantity or 1)
            error(U.Thrown("capacity_probe", "probe"), 0)
        end)
    end)
    if resultOk then return false, "capacity_probe_failed" end
    if U.IsThrown(probeError) and probeError.code == "capacity_probe" then return true end
    if U.IsThrown(probeError) then return false, probeError.code end
    return false, "capacity_probe_failed"
end

local function returnToRecovery(characterId, snapshot)
    if type(characterId) ~= "string" or type(snapshot) ~= "table" or type(snapshot.id) ~= "string" then
        Shared.throw("invalid_snapshot", "Storage snapshot is invalid.")
    end
    if Shared.itemRow(snapshot.id) then return false end
    local timestamp = Shared.now()
    local quantity = math.max(1, tonumber(snapshot.quantity) or 1)
    Shared.Storage.Query(string.format(
        "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, container_id, "
            .. "grid_x, grid_y, grid_w, grid_h, rotated, slot, world_x, world_y, world_z, world_ang, "
            .. "world_map, world_entity, op_id, revision, metadata, created_at, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %s, NULL, 0, 0, %d, %d, %d, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0, %s, %d, %d)",
        Shared.Storage.Escape(snapshot.id), Shared.Storage.Escape(characterId), Shared.Storage.Escape(snapshot.definitionId), quantity,
        Shared.Storage.Escape(LOCATION.RECOVERY), math.max(1, tonumber(snapshot.w) or 1), math.max(1, tonumber(snapshot.h) or 1),
        snapshot.rotated and 1 or 0, Shared.Storage.Escape(Shared.Storage.JsonEncode(snapshot.metadata or {})),
        tonumber(snapshot.createdAt) or timestamp, timestamp
    ))
    return true
end

local function holdItem(characterId, instanceId)
    local item = Shared.toItem(Shared.itemRow(instanceId))
    if not item or item.characterId ~= characterId then Shared.throw("item_not_found", "The item was not found.") end
    if item.location ~= LOCATION.GRID then Shared.throw("item_unavailable", "Only carried bag items can be stored.") end
    if not Shared.accessibleContainer(characterId, item.containerId) then
        Shared.throw("item_unavailable", "The item is not in a carried container.")
    end
    local snapshot = {
        id = item.id, definitionId = item.definitionId, quantity = item.quantity,
        w = item.w, h = item.h, rotated = item.rotated, metadata = item.metadata,
        createdAt = item.createdAt, updatedAt = item.updatedAt,
    }
    Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
    Shared.bumpContainer(item.containerId)
    return snapshot
end

local function tradeItemSnapshot(characterId, instanceId)
    local row = Shared.itemRow(instanceId)
    local item = Shared.toItem(row)
    if not item or item.characterId ~= characterId then Shared.throw("item_not_found", "The offered item does not exist.") end
    if item.location ~= LOCATION.GRID then Shared.throw("item_unavailable", "Only bag items can be offered in a trade.") end
    if not Shared.accessibleContainer(characterId, item.containerId) then
        Shared.throw("item_unavailable", "The offered item is not in a carried container.")
    end
    if row.op_id ~= nil and tostring(row.op_id) ~= "" and tostring(row.op_id) ~= "NULL" then
        Shared.throw("item_committed", "That item is committed to another pending operation.")
    end
    if Shared.isRestrictedDefinition(item.definitionId) then
        Shared.throw("restricted_item", "Restricted merchandise cannot be exchanged in common trade or contracts.")
    end
    return {
        id = item.id, definitionId = item.definitionId, quantity = item.quantity,
        w = item.w, h = item.h, rotated = item.rotated, metadata = item.metadata,
        createdAt = item.createdAt, updatedAt = item.updatedAt,
    }
end

local function deliverHeldItem(characterId, snapshot)
    if type(snapshot) ~= "table" or type(snapshot.id) ~= "string" then
        Shared.throw("invalid_snapshot", "Trade item snapshot is invalid.")
    end
    if Shared.itemRow(snapshot.id) then Shared.throw("item_exists", "The traded item already exists.") end
    local bag = Shared.bagContainer(characterId)
    if not bag then Shared.throw("no_bag", "The character has no bag container.") end
    local def = Shared.definition(snapshot.definitionId)
    local width = math.max(1, (def and tonumber(def.width)) or (snapshot.rotated and snapshot.h or snapshot.w) or 1)
    local height = math.max(1, (def and tonumber(def.height)) or (snapshot.rotated and snapshot.w or snapshot.h) or 1)
    local placed = false
    for _, container in ipairs(Shared.placementContainers(characterId)) do
        local rows = Shared.rowsToItems(Shared.gridItems(container.id))
        local rect, rotated = Shared.freeRect(container, rows, width, height)
        if rect then
            local timestamp = Shared.now()
            local gridW, gridH = width, height
            if rotated then gridW, gridH = height, width end
            Shared.Storage.Query(string.format(
                "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, container_id, "
                    .. "grid_x, grid_y, grid_w, grid_h, rotated, slot, world_x, world_y, world_z, world_ang, "
                    .. "world_map, world_entity, op_id, revision, metadata, created_at, updated_at) "
                .. "VALUES(%s, %s, %s, %d, %s, %s, %d, %d, %d, %d, %d, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0, %s, %s, %d)",
                Shared.Storage.Escape(snapshot.id), Shared.Storage.Escape(characterId), Shared.Storage.Escape(snapshot.definitionId),
                math.max(1, tonumber(snapshot.quantity) or 1), Shared.Storage.Escape(LOCATION.GRID),
                Shared.Storage.Escape(container.id), rect.x, rect.y, gridW, gridH, rotated and 1 or 0,
                Shared.Storage.Escape(Shared.Storage.JsonEncode(snapshot.metadata or {})),
                Shared.Storage.Escape(snapshot.createdAt or timestamp), timestamp
            ))
            Shared.bumpContainer(container.id)
            placed = true
            break
        end
    end
    if not placed then Shared.throw("inventory_full", "The receiving bag has no space for the traded items.") end
    return snapshot.id
end

local function countItem(characterId, definitionId)
    local total = 0
    for _, container in ipairs(Shared.accessibleContainers(characterId)) do
        for _, item in ipairs(Shared.rowsToItems(Shared.gridItems(container.id))) do
            if item.definitionId == definitionId then total = total + (tonumber(item.quantity) or 0) end
        end
    end
    return total
end

local function consumeItem(characterId, definitionId, quantity)
    if Shared.isRestrictedDefinition(definitionId) then
        Shared.throw("restricted_item", "Restricted merchandise cannot be consumed.")
    end
    quantity = math.max(1, math.floor(tonumber(quantity) or 1))
    local remaining = quantity
    local touched = {}
    for _, container in ipairs(Shared.accessibleContainers(characterId)) do
        if remaining <= 0 then break end
        for _, item in ipairs(Shared.rowsToItems(Shared.gridItems(container.id))) do
            if remaining <= 0 then break end
            if item.definitionId == definitionId then
                local take = math.min(remaining, tonumber(item.quantity) or 0)
                if take > 0 then
                    if take >= (tonumber(item.quantity) or 0) then
                        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
                    else
                        Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity - " .. take
                            .. ", revision = revision + 1, updated_at = " .. Shared.now()
                            .. " WHERE id = " .. Shared.Storage.Escape(item.id))
                    end
                    remaining = remaining - take
                    touched[container.id] = true
                end
            end
        end
    end
    if remaining > 0 then Shared.throw("insufficient_material", "Not enough crafting materials in carried containers.") end
    for containerId in pairs(touched) do Shared.bumpContainer(containerId) end
    return true
end

local function deliverToRecovery(characterId, definitionId, quantity)
    local def = Shared.definition(definitionId)
    if not def or def.enabled == false then Shared.throw("item_unavailable", "Item is unavailable.") end
    return Shared.insertItemTx(characterId, def, math.max(1, tonumber(quantity) or 1), LOCATION.RECOVERY, {})
end

local function deliverCrafted(characterId, results)
    local ids = {}
    for _, result in ipairs(results or {}) do
        local def = Shared.definition(result.itemId)
        if not def or def.enabled == false then Shared.throw("item_unavailable", "Craft result item is unavailable.") end
        local delivered = deliverItemTx(characterId, def, math.max(1, tonumber(result.quantity) or 1))
        for _, id in ipairs(delivered) do ids[#ids + 1] = id end
    end
    return ids
end

local function confiscateAll(actor, characterId)
    local targetPlayer = nil
    local players = Core.Service("Players")
    targetPlayer = players.GetPlayerByCharacterId(characterId)
    local equipment = Shared.rowsToItems(Shared.equipmentItems(characterId))
    for _, item in ipairs(equipment) do
        if IsValid(targetPlayer) and item.definitionId ~= POCKET_DEFINITION then
            Shared.stripItemWeapon(targetPlayer, item)
        end
    end

    local moved, recovered = 0, 0
    Shared.Storage.Transaction(function()
        local confiscated = Shared.confiscatedContainer(characterId)
        if not confiscated then Shared.throw("no_container", "The character has no confiscated container.") end
        local bag = Shared.bagContainer(characterId)
        local bagItems = {}
        for _, container in ipairs(Shared.accessibleContainers(characterId)) do
            for _, carried in ipairs(Shared.rowsToItems(Shared.gridItems(container.id))) do
                bagItems[#bagItems + 1] = carried
            end
        end
        local rows = Shared.rowsToItems(Shared.gridItems(confiscated.id))
        for _, item in ipairs(bagItems) do
            local rect, rotated = Shared.freeRect(confiscated, rows, item.w, item.h, nil)
            if rect then
                Shared.Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, revision = revision + 1, updated_at = %d "
                        .. "WHERE id = %s",
                    Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(confiscated.id), rect.x, rect.y,
                    rotated and item.h or item.w, rotated and item.w or item.h, rotated and 1 or 0,
                    Shared.now(), Shared.Storage.Escape(item.id)
                ))
                rows[#rows + 1] = { id = item.id, w = rect.w, h = rect.h }
                moved = moved + 1
            else
                Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, revision = revision + 1, updated_at = "
                    .. Shared.now() .. " WHERE id = " .. Shared.Storage.Escape(item.id))
                recovered = recovered + 1
            end
        end

        for _, item in ipairs(equipment) do
            if item.definitionId ~= POCKET_DEFINITION then
                local rect, rotated = Shared.freeRect(confiscated, rows, item.w, item.h, nil)
                if rect then
                    Shared.Storage.Query(string.format(
                        "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                            .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, revision = revision + 1, updated_at = %d "
                            .. "WHERE id = %s",
                        Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(confiscated.id), rect.x, rect.y,
                        rotated and item.h or item.w, rotated and item.w or item.h, rotated and 1 or 0,
                        Shared.now(), Shared.Storage.Escape(item.id)
                    ))
                    rows[#rows + 1] = { id = item.id, w = rect.w, h = rect.h }
                    moved = moved + 1
                else
                    Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                        .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, revision = revision + 1, updated_at = "
                        .. Shared.now() .. " WHERE id = " .. Shared.Storage.Escape(item.id))
                    recovered = recovered + 1
                end
            end
        end

        if bag then Shared.bumpContainer(bag.id) end
        Shared.bumpContainer(confiscated.id)
    end)

    Shared.notifyCharacter(characterId)
    return U.Ok({ moved = moved, recovered = recovered })
end

local function seizeEquipmentItem(ply, instanceId)
    local item = Shared.toItem(Shared.itemRow(instanceId))
    if not item or item.location ~= LOCATION.EQUIPMENT then return U.Err("item_not_found", "That item is not equipped.") end
    local characterId = item.characterId
    Shared.stripItemWeapon(ply, item)
    Shared.Storage.Transaction(function()
        local confiscated = Shared.confiscatedContainer(characterId)
        local rect, rotated = nil, false
        if confiscated then
            rect, rotated = Shared.freeRect(confiscated, Shared.rowsToItems(Shared.gridItems(confiscated.id)), item.w, item.h, nil)
        end
        if confiscated and rect then
            Shared.Storage.Query(string.format(
                "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                    .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, revision = revision + 1, updated_at = %d WHERE id = %s",
                Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(confiscated.id), rect.x, rect.y,
                rotated and item.h or item.w, rotated and 1 or 0, Shared.now(), Shared.Storage.Escape(item.id)
            ))
            Shared.bumpContainer(confiscated.id)
        else
            Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, revision = revision + 1, updated_at = "
                .. Shared.now() .. " WHERE id = " .. Shared.Storage.Escape(item.id))
        end
    end)
    Shared.notifyCharacter(characterId)
    return U.Ok({ itemId = item.id })
end

local function restoreConfiscated(characterId)
    local confiscated = Shared.confiscatedContainer(characterId)
    local bag = Shared.bagContainer(characterId)
    if not confiscated or not bag then return U.Ok({ moved = 0, remaining = 0 }) end

    local moved, remaining = 0, 0
    Shared.Storage.Transaction(function()
        local rows = Shared.rowsToItems(Shared.gridItems(bag.id))
        local confiscatedItems = Shared.rowsToItems(Shared.gridItems(confiscated.id))
        for _, item in ipairs(confiscatedItems) do
            local rect, rotated = Shared.freeRect(bag, rows, item.w, item.h, nil)
            if rect then
                Shared.Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, revision = revision + 1, updated_at = %d WHERE id = %s",
                    Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(bag.id), rect.x, rect.y,
                    rotated and item.h or item.w, rotated and item.w or item.h, rotated and 1 or 0,
                    Shared.now(), Shared.Storage.Escape(item.id)
                ))
                rows[#rows + 1] = { id = item.id, w = rect.w, h = rect.h }
                moved = moved + 1
            else
                Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, revision = revision + 1, updated_at = "
                    .. Shared.now() .. " WHERE id = " .. Shared.Storage.Escape(item.id))
                remaining = remaining + 1
            end
        end
        Shared.bumpContainer(bag.id)
        Shared.bumpContainer(confiscated.id)
    end)
    Shared.notifyCharacter(characterId)
    return U.Ok({ moved = moved, remaining = remaining })
end

-- Addon API: trusted server modules can give a character an extra grid
-- container. It appears in snapshots (and therefore in the inventory UI)
-- like any other container, under the given kind label.
local function createCharacterContainer(characterId, kind, cols, rows)
    if type(kind) ~= "string" or not kind:match("^[a-z][a-z0-9_]*$") then
        return U.Err("invalid_container", "Invalid container kind.")
    end
    cols, rows = U.ToInt(cols, 1, 16), U.ToInt(rows, 1, 16)
    if not cols or not rows then return U.Err("invalid_container", "Invalid container size.") end
    local id = kind .. "_" .. characterId
    Shared.Storage.Query(string.format(
        "INSERT OR IGNORE INTO liferp_containers(id, character_id, kind, cols, rows, revision, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %d, 0, %d)",
        Shared.Storage.Escape(id), Shared.Storage.Escape(characterId), Shared.Storage.Escape(kind), cols, rows, Shared.now()
    ))
    Shared.notifyCharacter(characterId)
    return U.Ok({ id = id, kind = kind, cols = cols, rows = rows })
end

Shared.deliverItemTx = deliverItemTx
Shared.takeFromBagTx = takeFromBagTx
Shared.CreateCharacterContainers = createCharacterContainers
Shared.CreateCharacterContainer = createCharacterContainer
Shared.DeliverPurchase = deliverPurchase
Shared.TakeFromBag = takeFromBag
Shared.HasItems = hasItems
Shared.CanDeliver = canDeliver
Shared.ReturnToRecovery = returnToRecovery
Shared.HoldItem = holdItem
Shared.TradeItemSnapshot = tradeItemSnapshot
Shared.DeliverHeldItem = deliverHeldItem
Shared.CountItem = countItem
Shared.ConsumeItem = consumeItem
local function claimRecovery(actor, itemId, requestId, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "inventory.claim")
        if existing then return existing end

        local characterId = Shared.currentCharacter(actor)
        local item = Shared.toItem(Shared.itemRow(itemId))
        if not item or item.characterId ~= characterId then Shared.throw("item_not_found", "The item was not found.") end
        if item.location ~= LOCATION.RECOVERY then Shared.throw("item_unavailable", "That item is not being held.") end

        local target, rect, rotated, stacked
        if data and data.containerId then
            target = Shared.accessibleContainer(characterId, data.containerId)
            if not target then Shared.throw("invalid_container", "That container is unavailable.") end
            local rows = Shared.rowsToItems(Shared.gridItems(target.id))
            if data.x ~= nil and data.y ~= nil then
                local x = U.ToInt(data.x, 0, 15)
                local y = U.ToInt(data.y, 0, 15)
                if x == nil or y == nil then Shared.throw("invalid_position", "Invalid grid position.") end
                if Grid.CanPlace(rows, tonumber(target.cols) or 0, tonumber(target.rows) or 0,
                    x, y, item.w, item.h, nil) then
                    rect = Grid.Rect(x, y, item.w, item.h)
                    rotated = false
                else
                    local other, add = stackFit(item, rows, x, y)
                    if not other then Shared.throw("grid_full", "That grid area is not free.") end
                    stacked = { other = other, add = add, x = x, y = y }
                end
            else
                rect, rotated = Shared.freeRect(target, rows, item.w, item.h, nil)
            end
        end

        if stacked then
            Shared.Storage.Transaction(function()
                applyClaimStack(item, stacked.other, stacked.add)
                Shared.bumpContainer(target.id)
                Shared.storeRequest(requestId, "inventory.claim", actor, characterId, {
                    itemId = stacked.other.id, containerId = target.id,
                    x = stacked.x, y = stacked.y, merged = stacked.add,
                })
            end)
            Shared.notifyCharacter(characterId)
            return U.Ok({
                itemId = stacked.other.id, containerId = target.id,
                x = stacked.x, y = stacked.y, merged = stacked.add,
            })
        end

        local merged = 0
        if not data or not data.containerId then
            Shared.Storage.Transaction(function()
                local stackedTarget
                stackedTarget, merged = fillClaimStacks(characterId, item)
                if item.quantity <= 0 then
                    Shared.storeRequest(requestId, "inventory.claim", actor, characterId, {
                        itemId = item.id, merged = merged,
                    })
                    return
                end
                if merged > 0 then target = stackedTarget end
                for _, container in ipairs(Shared.placementContainers(characterId)) do
                    local rows = Shared.rowsToItems(Shared.gridItems(container.id))
                    rect, rotated = Shared.freeRect(container, rows, item.w, item.h, nil)
                    if rect then
                        target = container
                        break
                    end
                end
                if not target or not rect then
                    if merged > 0 then
                        Shared.storeRequest(requestId, "inventory.claim", actor, characterId, {
                            itemId = item.id, merged = merged,
                        })
                        return
                    end
                    Shared.throw("inventory_full", "There is no space for that item.")
                end
                Shared.Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, grid_w = %d, "
                        .. "grid_h = %d, rotated = %d, slot = NULL, revision = revision + 1, updated_at = %d WHERE id = %s",
                    Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(target.id), rect.x, rect.y, rect.w, rect.h,
                    rotated and 1 or 0, Shared.now(), Shared.Storage.Escape(item.id)
                ))
                Shared.bumpContainer(target.id)
                Shared.storeRequest(requestId, "inventory.claim", actor, characterId, {
                    itemId = item.id, containerId = target.id, x = rect.x, y = rect.y, merged = merged,
                })
            end)
            Shared.notifyCharacter(characterId)
            return U.Ok({
                itemId = item.id, containerId = target and target.id or nil,
                x = rect and rect.x or nil, y = rect and rect.y or nil, merged = merged,
            })
        end
        if not target or not rect then Shared.throw("inventory_full", "There is no space for that item.") end

        Shared.Storage.Transaction(function()
            Shared.Storage.Query(string.format(
                "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, grid_w = %d, "
                    .. "grid_h = %d, rotated = %d, slot = NULL, revision = revision + 1, updated_at = %d WHERE id = %s",
                Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(target.id), rect.x, rect.y, rect.w, rect.h,
                rotated and 1 or 0, Shared.now(), Shared.Storage.Escape(item.id)
            ))
            Shared.bumpContainer(target.id)
            Shared.storeRequest(requestId, "inventory.claim", actor, characterId, {
                itemId = item.id, containerId = target.id, x = rect.x, y = rect.y,
            })
        end)
        Shared.notifyCharacter(characterId)
        return U.Ok({ itemId = item.id, containerId = target.id, x = rect.x, y = rect.y })
    end)
end

Shared.DeliverCrafted = deliverCrafted
Shared.ConfiscateAll = confiscateAll
Shared.RestoreConfiscated = restoreConfiscated
Shared.SeizeEquipmentItem = seizeEquipmentItem
Shared.DeliverToRecovery = deliverToRecovery
Shared.ClaimRecovery = claimRecovery

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Delivery.Start(function()
    Delivery.Action("inventory.claim", function(ply, data)
        return claimRecovery(ply, data.itemId, data.requestId, data)
    end, { rate = { max = 10, window = 10 } })
end)
