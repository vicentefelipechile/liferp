-- =========================================================================================================
-- LifeRP / server/inventory/world.lua
-- World items for the inventory category: durable drop/pickup operations over
-- world entities, pocket store/drop, reconciliation and death drops.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
Enums.Define("OperationKind", { "drop", "pickup" })
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local World = LifeRP.Core.Extend("inventory").To("world")
local Shared = World.Category().Shared

local LOCATION = Enums.InventoryLocation
local POCKET_DEFINITION = "pocket"
local RESPAWN_DELAY = 3

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function operationRow(operationId)
    return Shared.Storage.Row("SELECT * FROM liferp_operations WHERE id = " .. Shared.Storage.Escape(operationId))
end

local function updateOperation(operationId, status, errorMessage)
    Shared.Storage.Query("UPDATE liferp_operations SET status = " .. Shared.Storage.Escape(status)
        .. ", error = " .. Shared.Storage.Escape(errorMessage)
        .. ", updated_at = " .. Shared.now()
        .. " WHERE id = " .. Shared.Storage.Escape(operationId))
end

local function worldPosition(ply)
    local range = LifeRP.Config.Get("inventory.drop_range") or 150
    local eye = ply:GetEyeTrace()
    local position
    if eye.Hit and eye.HitPos:Distance(ply:GetPos()) <= range then
        position = eye.HitPos + Vector(0, 0, 10)
    else
        position = ply:GetPos() + ply:GetAimVector() * 48 + Vector(0, 0, 16)
    end
    if position:Distance(ply:GetPos()) > range then
        position = ply:GetPos() + Vector(0, 0, 16)
    end
    return position
end

local function spawnWorldEntity(item)
    local existing = Shared.worldEntities[item.id]
    if IsValid(existing) then return existing end
    local entities = ents.FindByClass("liferp_item")
    for _, ent in ipairs(entities) do
        if IsValid(ent) and ent.LifeRPInstanceId == item.id then
            Shared.worldEntities[item.id] = ent
            return ent
        end
    end

    if #entities >= LifeRP.Config.Get("inventory.max_world_items") then
        Core.Diagnostics.Report("Inventory", "world_entity_limit", "World item capacity reached; pending operations will retry.")
        return nil
    end

    local def = Shared.definition(item.definitionId)
    local ent = ents.Create("liferp_item")
    if not IsValid(ent) then
        Core.Diagnostics.Report("Inventory", "world_entity_create_failed", "liferp_item is not registered")
        return nil
    end

    ent.LifeRPInstanceId = item.id
    ent.LifeRPItemName = def and def.name or "Unknown item"
    ent:SetPos(Vector(item.worldX or 0, item.worldY or 0, item.worldZ or 0))
    ent:SetAngles(Angle(0, item.worldAng or 0, 0))
    ent:SetModel(Shared.itemModel(def))
    ent:Spawn()
    ent:Activate()
    ent:SetNWString("LifeRP.ItemInstance", item.id)
    ent:SetNWString("LifeRP.ItemName", ent.LifeRPItemName)
    Shared.worldEntities[item.id] = ent
    return ent
end

local function finalizeDrop(operationId, characterId, itemId, position, entity)
    Shared.Storage.Transaction(function()
        Shared.Storage.Query(string.format(
            "UPDATE liferp_items SET location = %s, container_id = NULL, grid_x = NULL, grid_y = NULL, "
                .. "slot = NULL, world_x = %s, world_y = %s, world_z = %s, world_ang = %s, world_map = %s, "
                .. "world_entity = %s, op_id = NULL, revision = revision + 1, updated_at = %d WHERE id = %s",
            Shared.Storage.Escape(LOCATION.WORLD), Shared.Storage.Escape(position.x), Shared.Storage.Escape(position.y),
            Shared.Storage.Escape(position.z), Shared.Storage.Escape(position.ang), Shared.Storage.Escape(game.GetMap()),
            Shared.Storage.Escape(IsValid(entity) and entity:EntIndex() or nil), Shared.now(), Shared.Storage.Escape(itemId)
        ))
        updateOperation(operationId, Enums.OperationStatus.DONE, nil)
        Shared.storeRequest(operationId, "inventory.drop", "system", characterId, {
            itemId = itemId,
            location = LOCATION.WORLD,
            x = position.x,
            y = position.y,
            z = position.z,
        })
    end)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function dropItem(ply, characterId, instanceId, quantity, requestId)
    local existing = Shared.requestResult(requestId, "inventory.drop")
    if existing then return existing end

    local operation = operationRow(requestId)
    if operation then
        if operation.status == Enums.OperationStatus.PENDING then
            local reconcile = Shared.ReconcileOperation
            local ok, err = false, "reconcile unavailable"
            if reconcile then ok, err = pcall(reconcile, operation) end
            if not ok then
                Core.Diagnostics.Report("Inventory", "drop_reconcile_failed", tostring(err))
                return U.Err("operation_pending", "The drop is still being reconciled.")
            end
        elseif operation.status == Enums.OperationStatus.FAILED then
            return U.Err("operation_failed", operation.error or "The drop failed.")
        end
        local reconciled = Shared.requestResult(requestId, "inventory.drop")
        if reconciled then return reconciled end
        return U.Err("operation_pending", "The drop is still being reconciled.")
    end

    local item = Shared.toItem(Shared.itemRow(instanceId))
    if not item or item.characterId ~= characterId then return U.Err("item_not_found", "The item was not found.") end
    if item.definitionId == POCKET_DEFINITION then
        return U.Err("pocket_permanent", "Your pocket cannot be dropped.")
    end
    local isEquipped = item.location == LOCATION.EQUIPMENT
    if item.location == LOCATION.GRID then
        if not Shared.accessibleContainer(characterId, item.containerId) then
            return U.Err("item_unavailable", "The item is not in a carried container.")
        end
    elseif not isEquipped then
        return U.Err("item_unavailable", "The item cannot be dropped from its current location.")
    end

    quantity = U.ToInt(quantity, 1, item.quantity)
    if not quantity then return U.Err("invalid_quantity", "Invalid quantity.") end
    if #ents.FindByClass("liferp_item") >= LifeRP.Config.Get("inventory.max_world_items") then
        return U.Err("world_limit", "The world item limit is reached. Your item remains stored; try again later.")
    end
    local def = Shared.definition(item.definitionId)
    -- A worn container holder can only leave worn with empty contents:
    -- they move to the bag first, or the drop is refused without moving anything.
    if isEquipped and quantity >= item.quantity and Shared.containerDefOf(def) then
        if not Shared.vacateAttached(characterId, item.id) then
            return U.Err("container_full", "Empty your container into the bag first.")
        end
    end
    local position = worldPosition(ply)
    local partial = quantity < item.quantity
    local dropId = partial and Shared.Storage.GenerateId("item") or item.id
    local payload = {
        itemId = dropId,
        quantity = quantity,
        x = position.x,
        y = position.y,
        z = position.z,
        ang = ply:EyeAngles().y,
        map = game.GetMap(),
        characterId = characterId,
    }

    Shared.Storage.Transaction(function()
        Shared.Storage.Query(string.format(
            "INSERT INTO liferp_operations(id, kind, character_id, payload, status, created_at, updated_at) "
                .. "VALUES(%s, %s, %s, %s, %s, %d, %d)",
            Shared.Storage.Escape(requestId), Shared.Storage.Escape("drop"), Shared.Storage.Escape(characterId),
            Shared.Storage.Escape(Shared.Storage.JsonEncode(payload)), Shared.Storage.Escape(Enums.OperationStatus.PENDING), Shared.now(), Shared.now()
        ))

        if partial then
            Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity - " .. quantity
                .. ", revision = revision + 1, updated_at = " .. Shared.now()
                .. " WHERE id = " .. Shared.Storage.Escape(item.id))
            Shared.Storage.Query(string.format(
                "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, grid_w, grid_h, "
                    .. "world_x, world_y, world_z, world_ang, world_map, op_id, revision, metadata, created_at, updated_at) "
                    .. "VALUES(%s, %s, %s, %d, %s, %d, %d, %s, %s, %s, %s, %s, %s, 0, %s, %d, %d)",
                Shared.Storage.Escape(dropId), Shared.Storage.Escape(characterId), Shared.Storage.Escape(item.definitionId), quantity,
                Shared.Storage.Escape(LOCATION.TRANSIT), item.w, item.h,
                Shared.Storage.Escape(position.x), Shared.Storage.Escape(position.y), Shared.Storage.Escape(position.z),
                Shared.Storage.Escape(ply:EyeAngles().y), Shared.Storage.Escape(game.GetMap()), Shared.Storage.Escape(requestId),
                Shared.Storage.Escape(Shared.Storage.JsonEncode(item.metadata)), Shared.now(), Shared.now()
            ))
        else
            Shared.Storage.Query(string.format(
                "UPDATE liferp_items SET location = %s, op_id = %s, world_x = %s, world_y = %s, world_z = %s, "
                    .. "world_ang = %s, world_map = %s, revision = revision + 1, updated_at = %d WHERE id = %s",
                Shared.Storage.Escape(LOCATION.TRANSIT), Shared.Storage.Escape(requestId),
                Shared.Storage.Escape(position.x), Shared.Storage.Escape(position.y), Shared.Storage.Escape(position.z),
                Shared.Storage.Escape(ply:EyeAngles().y), Shared.Storage.Escape(game.GetMap()), Shared.now(), Shared.Storage.Escape(item.id)
            ))
        end
    end)

    if isEquipped then Shared.stripItemWeapon(ply, item) end

    local dropItemRow = Shared.toItem(Shared.itemRow(dropId))
    if not dropItemRow then
        updateOperation(requestId, Enums.OperationStatus.FAILED, "Item vanished before world creation.")
        return U.Err("item_not_found", "The item vanished before it could be dropped.")
    end
    if partial and def then
        dropItemRow.definitionId = item.definitionId
    end

    local entity = spawnWorldEntity(dropItemRow)
    if not IsValid(entity) then
        local reconcile = Shared.ReconcileOperation
        if reconcile then
            local ok, err = pcall(reconcile, operationRow(requestId))
            if not ok then Core.Diagnostics.Report("Inventory", "drop_reconcile_failed", tostring(err)) end
        end
        return U.Err("world_spawn_failed", "The world item could not be created; it will be retried.")
    end

    local ok, err = pcall(finalizeDrop, requestId, characterId, dropId, {
        x = position.x, y = position.y, z = position.z, ang = ply:EyeAngles().y,
    }, entity)
    if not ok then
        Core.Diagnostics.Report("Inventory", "drop_finalize_failed", tostring(err))
        return U.Err("operation_pending", "The drop is pending reconciliation.")
    end

    Shared.notifyCharacter(characterId)
    return Shared.requestResult(requestId, "inventory.drop") or U.Ok({ itemId = dropId })
end

local function pickupItem(ply, instanceId, requestId, forcedContainerId)
    local existing = Shared.requestResult(requestId, "inventory.pickup")
    if existing then return existing end

    local operation = operationRow(requestId)
    if operation then
        if operation.status == Enums.OperationStatus.PENDING then
            local reconcile = Shared.ReconcileOperation
            if reconcile then
                local ok, err = pcall(reconcile, operation)
                if not ok then Core.Diagnostics.Report("Inventory", "pickup_reconcile_failed", tostring(err)) end
            end
        end
        return Shared.requestResult(requestId, "inventory.pickup") or U.Err("operation_pending", "The pickup is pending reconciliation.")
    end

    local characterId = Shared.currentCharacter(ply)
    local item = Shared.toItem(Shared.itemRow(instanceId))
    if not item then return U.Err("item_not_found", "The item was not found.") end
    if item.location ~= LOCATION.WORLD then return U.Err("item_unavailable", "The item is not in the world.") end
    if item.worldMap and item.worldMap ~= game.GetMap() then
        return U.Err("wrong_map", "The item belongs to another map.")
    end

    local range = LifeRP.Config.Get("inventory.pickup_range") or 120
    local entity = Shared.worldEntities[item.id]
    local position = IsValid(entity) and entity:GetPos() or Vector(item.worldX or 0, item.worldY or 0, item.worldZ or 0)
    if ply:GetPos():Distance(position) > range then
        return U.Err("too_far", "The item is too far away.")
    end

    if not Shared.bagContainer(characterId) then return U.Err("no_bag", "The character has no bag container.") end
    Shared.ensureCharacterContainers(characterId)
    local width, height = item.w, item.h
    local targetRow
    if forcedContainerId then
        targetRow = Shared.accessibleContainer(characterId, forcedContainerId)
        if not targetRow then return U.Err("invalid_container", "That container is unavailable.") end
        if not Shared.freeRect(targetRow, Shared.rowsToItems(Shared.gridItems(targetRow.id)), width, height, nil) then
            return U.Err("inventory_full", "That container has no space for that item.")
        end
    elseif not Shared.choosePlacement(characterId, width, height, nil) then
        return U.Err("inventory_full", "Your containers have no space for that item.")
    end

    Shared.Storage.Transaction(function()
        Shared.Storage.Query(string.format(
            "INSERT INTO liferp_operations(id, kind, character_id, payload, status, created_at, updated_at) "
                .. "VALUES(%s, %s, %s, %s, %s, %d, %d)",
            Shared.Storage.Escape(requestId), Shared.Storage.Escape("pickup"), Shared.Storage.Escape(characterId),
            Shared.Storage.Escape(Shared.Storage.JsonEncode({
                itemId = item.id, characterId = characterId,
                containerId = targetRow and targetRow.id or nil,
                forced = forcedContainerId ~= nil,
            })),
            Shared.Storage.Escape(Enums.OperationStatus.PENDING), Shared.now(), Shared.now()
        ))
        Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.TRANSIT)
            .. ", op_id = " .. Shared.Storage.Escape(requestId) .. ", world_entity = NULL, revision = revision + 1, updated_at = " .. Shared.now()
            .. " WHERE id = " .. Shared.Storage.Escape(item.id))
    end)

    if IsValid(entity) then
        entity._lrpRemoving = true
        Shared.worldEntities[item.id] = nil
        entity:Remove()
    end

    local ok, err = pcall(function()
        Shared.Storage.Transaction(function()
            local current = Shared.toItem(Shared.itemRow(item.id))
            if not current then Shared.throw("item_not_found", "The item vanished during pickup.") end
            local liveRow, rect, rotated
            if forcedContainerId then
                liveRow = Shared.accessibleContainer(characterId, forcedContainerId)
                if liveRow then
                    rect, rotated = Shared.freeRect(liveRow, Shared.rowsToItems(Shared.gridItems(liveRow.id)), current.w, current.h, nil)
                end
            else
                liveRow, rect, rotated = Shared.choosePlacement(characterId, current.w, current.h, nil)
            end
            if liveRow and rect then
                Shared.Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, world_x = NULL, world_y = NULL, "
                        .. "world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, "
                        .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                    Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(liveRow.id), rect.x, rect.y,
                    rotated and current.h or current.w, rotated and current.w or current.h, rotated and 1 or 0,
                    Shared.now(), Shared.Storage.Escape(current.id)
                ))
            else
                Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, world_x = NULL, world_y = NULL, "
                    .. "world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, revision = revision + 1, updated_at = " .. Shared.now()
                    .. " WHERE id = " .. Shared.Storage.Escape(current.id))
            end
            if liveRow and rect then Shared.bumpContainer(liveRow.id) else
                local bag = Shared.bagContainer(characterId)
                if bag then Shared.bumpContainer(bag.id) end
            end
            updateOperation(requestId, Enums.OperationStatus.DONE, nil)
            Shared.storeRequest(requestId, "inventory.pickup", ply, characterId, {
                itemId = item.id,
                location = rect and LOCATION.GRID or LOCATION.RECOVERY,
                containerId = liveRow and liveRow.id or nil,
            })
        end)
    end)

    if not ok then
        Core.Diagnostics.Report("Inventory", "pickup_finalize_failed", tostring(err))
        return U.Err("operation_pending", "The pickup is pending reconciliation.")
    end

    Shared.notifyCharacter(characterId)
    return Shared.requestResult(requestId, "inventory.pickup") or U.Err("operation_pending", "The pickup is pending.")
end

local function pocketRowFor(ply)
    if not IsValid(ply) or not ply:Alive() then return nil, nil end
    local weapon = ply:GetActiveWeapon()
    if not IsValid(weapon) or weapon:GetClass() ~= "liferp_pocket" or not weapon.LifeRPInstanceId then
        return nil, nil
    end
    local characterId = Shared.currentCharacter(ply)
    Shared.ensurePocketContainer(characterId)
    return characterId, Shared.containerRow(characterId, Shared.POCKET_KIND)
end

-- External entities are never pocketed implicitly. The server owner may opt
-- classes in via inventory.pocketable_entities; each listed class converts
-- into the item definition with the same id and the entity is consumed.
local function pocketExternal(ply, characterId, pocket, entity)
    local class = entity:GetClass()
    local allowed = false
    for _, allowedClass in ipairs(LifeRP.Config.Get("inventory.pocketable_entities") or {}) do
        if allowedClass == class then allowed = true break end
    end
    local def = allowed and Shared.definition(class)
    if not def or def.enabled == false then
        return U.Err("entity_not_pocketable", "That cannot be pocketed.")
    end
    local result = U.Try(function()
        local rows = Shared.rowsToItems(Shared.gridItems(pocket.id))
        local rect, rotated = Shared.freeRect(pocket, rows, def.width, def.height)
        if not rect then Shared.throw("inventory_full", "Your pocket is full.") end
        local instanceId
        Shared.Storage.Transaction(function()
            instanceId = Shared.insertItemTx(characterId, def, 1, LOCATION.GRID, {
                containerId = pocket.id,
                x = rect.x, y = rect.y,
                w = rotated and def.height or def.width,
                h = rotated and def.width or def.height,
                rotated = rotated,
            })
            Shared.bumpContainer(pocket.id)
        end)
        entity:Remove()
        Shared.notifyCharacter(characterId)
        Core.Notify(ply, (def.name or "Item") .. " pocketed.", "success")
        return U.Ok({ itemId = instanceId, entityClass = class })
    end)
    if not result.ok then
        Core.Notify(ply, result.error.message or "Could not pocket that item.", "error")
    end
    return result
end

local function pocketStore(ply)
    if not IsValid(ply) or not ply:Alive() then return U.Err("invalid_actor", "Invalid player.") end
    local characterId, pocket = pocketRowFor(ply)
    if not pocket then return U.Err("not_pocket", "Equip your pocket first.") end
    -- GetEyeTrace skips COLLISION_GROUP_DEBRIS entities (all world items), so
    -- trace the aim vector explicitly instead.
    local range = LifeRP.Config.Get("inventory.pickup_range") or 120
    local eye = ply:EyePos()
    local trace = util.TraceLine({
        start = eye,
        endpos = eye + ply:GetAimVector() * (range + 32),
        mask = MASK_ALL,
        filter = ply,
    })
    local entity = trace.Entity
    if IsValid(entity) and entity:GetClass() ~= "liferp_item" then
        return pocketExternal(ply, characterId, pocket, entity)
    end
    if not IsValid(entity) or not entity.LifeRPInstanceId then
        return U.Err("no_target", "Look at an item on the ground to pocket it.")
    end
    local item = Shared.toItem(Shared.itemRow(entity.LifeRPInstanceId))
    if not item or item.location ~= LOCATION.WORLD then
        return U.Err("no_target", "That item cannot be pocketed.")
    end
    local result = U.Try(function()
        return pickupItem(ply, item.id, Shared.Storage.GenerateId("pickup"), pocket.id)
    end)
    local def = Shared.definition(item.definitionId)
    if result.ok then
        Core.Notify(ply, (def and def.name or "Item") .. " pocketed.", "success")
    else
        Core.Notify(ply, result.error.message or "Could not pocket that item.", "error")
    end
    return result
end

local function pocketDrop(ply)
    if not IsValid(ply) or not ply:Alive() then return U.Err("invalid_actor", "Invalid player.") end
    local characterId, pocket = pocketRowFor(ply)
    if not pocket then return U.Err("not_pocket", "Equip your pocket first.") end
    local items = Shared.rowsToItems(Shared.gridItems(pocket.id))
    if #items == 0 then
        Core.Notify(ply, "Your pocket is empty.", "warning")
        return U.Err("pocket_empty", "Your pocket is empty.")
    end
    table.sort(items, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)
    local item = items[1]
    local result = U.Try(function()
        return dropItem(ply, characterId, item.id, item.quantity, Shared.Storage.GenerateId("drop"))
    end)
    local def = Shared.definition(item.definitionId)
    if result.ok then
        Core.Notify(ply, (def and def.name or "Item") .. " taken out of your pocket.", "success")
    else
        Core.Notify(ply, result.error.message or "Could not take that item out.", "error")
    end
    return result
end

local function reconcileOperation(operation)
    if type(operation) ~= "table" then return false end
    local payload = Shared.Storage.JsonDecode(operation.payload, {})
    local kind = operation.kind
    local characterId = operation.character_id

    if kind == Enums.OperationKind.DROP then
        local item = Shared.toItem(Shared.itemRow(payload.itemId))
        if not item then
            updateOperation(operation.id, Enums.OperationStatus.FAILED, "Item no longer exists.")
            return false
        end
        if item.location == LOCATION.TRANSIT then
            local entity = spawnWorldEntity({
                id = item.id,
                definitionId = item.definitionId,
                worldX = payload.x,
                worldY = payload.y,
                worldZ = payload.z,
                worldAng = payload.ang,
            })
            if not IsValid(entity) then return false end
            finalizeDrop(operation.id, characterId, item.id, {
                x = payload.x, y = payload.y, z = payload.z, ang = payload.ang,
            }, entity)
            Shared.notifyCharacter(characterId)
            return true
        end
        if item.location == LOCATION.WORLD then
            local entity = Shared.worldEntities[item.id]
            if not IsValid(entity) then entity = spawnWorldEntity(item) end
            if not IsValid(entity) then return false end
            finalizeDrop(operation.id, characterId, item.id, {
                x = item.worldX or payload.x, y = item.worldY or payload.y, z = item.worldZ or payload.z,
                ang = item.worldAng or payload.ang,
            }, entity)
            return true
        end
        updateOperation(operation.id, Enums.OperationStatus.FAILED, "Item is no longer in transit.")
        return false
    end

    if kind == Enums.OperationKind.PICKUP then
        local item = Shared.toItem(Shared.itemRow(payload.itemId))
        if not item then
            updateOperation(operation.id, Enums.OperationStatus.FAILED, "Item no longer exists.")
            return false
        end
        local bag = Shared.bagContainer(characterId)
        if not bag then
            updateOperation(operation.id, Enums.OperationStatus.FAILED, "Character has no bag.")
            return false
        end
        local entity = Shared.worldEntities[item.id]
        if IsValid(entity) then
            entity._lrpRemoving = true
            Shared.worldEntities[item.id] = nil
            entity:Remove()
        end
        local liveRow, rect, rotated
        if payload.forced and payload.containerId then
            liveRow = Shared.accessibleContainer(characterId, payload.containerId)
            if liveRow then
                rect, rotated = Shared.freeRect(liveRow, Shared.rowsToItems(Shared.gridItems(liveRow.id)), item.w, item.h, nil)
            end
        else
            liveRow, rect, rotated = Shared.choosePlacement(characterId, item.w, item.h, nil)
        end
        Shared.Storage.Transaction(function()
            if liveRow and rect then
                Shared.Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, world_x = NULL, world_y = NULL, "
                        .. "world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, "
                        .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                    Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(liveRow.id), rect.x, rect.y,
                    rotated and item.h or item.w, rotated and item.w or item.h, rotated and 1 or 0,
                    Shared.now(), Shared.Storage.Escape(item.id)
                ))
            else
                Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, world_x = NULL, world_y = NULL, "
                    .. "world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, revision = revision + 1, updated_at = " .. Shared.now()
                    .. " WHERE id = " .. Shared.Storage.Escape(item.id))
            end
            if liveRow and rect then Shared.bumpContainer(liveRow.id) else Shared.bumpContainer(bag.id) end
            updateOperation(operation.id, Enums.OperationStatus.DONE, nil)
            if not Shared.requestResult(operation.id, "inventory.pickup") then
                Shared.storeRequest(operation.id, "inventory.pickup", "system", characterId, {
                    itemId = item.id,
                    location = rect and LOCATION.GRID or LOCATION.RECOVERY,
                    containerId = liveRow and liveRow.id or nil,
                })
            end
        end)
        Shared.notifyCharacter(characterId)
        return true
    end

    updateOperation(operation.id, Enums.OperationStatus.FAILED, "Unknown operation kind.")
    return false
end

local function reconcile()
    if Shared.reconciling then return U.Ok({ skipped = true }) end
    Shared.reconciling = true

    local ok, err = pcall(function()
        local pending = Shared.Storage.Query("SELECT * FROM liferp_operations WHERE status = "
            .. Shared.Storage.Escape(Enums.OperationStatus.PENDING) .. " ORDER BY created_at ASC LIMIT 100")
        for _, operation in ipairs(pending) do
            local opOk, opErr = pcall(reconcileOperation, operation)
            if not opOk then
                Core.Diagnostics.Report("Inventory", "operation_reconcile_failed", tostring(opErr))
                pcall(updateOperation, operation.id, Enums.OperationStatus.PENDING, "Reconciliation failed; will retry.")
            end
        end

        local map = game.GetMap()
        local worldItems = Shared.Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Shared.Storage.Escape(LOCATION.WORLD))
        for _, row in ipairs(worldItems) do
            local item = Shared.toItem(row)
            if item.worldMap and item.worldMap ~= map then
                local entity = Shared.worldEntities[item.id]
                if IsValid(entity) then
                    entity._lrpRemoving = true
                    Shared.worldEntities[item.id] = nil
                    entity:Remove()
                end
                Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, world_x = NULL, world_y = NULL, world_z = NULL, "
                    .. "world_ang = NULL, world_map = NULL, world_entity = NULL, revision = revision + 1, "
                    .. "updated_at = " .. Shared.now() .. " WHERE id = " .. Shared.Storage.Escape(item.id))
                Shared.notifyCharacter(item.characterId)
            else
                local entity = Shared.worldEntities[item.id]
                if not IsValid(entity) then spawnWorldEntity(item) end
            end
        end

        local seen = {}
        for _, ent in ipairs(ents.FindByClass("liferp_item")) do
            if IsValid(ent) and ent.LifeRPInstanceId then
                local id = ent.LifeRPInstanceId
                local item = Shared.toItem(Shared.itemRow(id))
                if not item or item.location ~= LOCATION.WORLD or item.worldMap ~= map or seen[id] then
                    ent._lrpRemoving = true
                    ent:Remove()
                else
                    seen[id] = true
                    Shared.worldEntities[id] = ent
                end
            end
        end
    end)

    Shared.reconciling = false
    if not ok then
        Core.Diagnostics.Report("Inventory", "reconcile_failed", tostring(err))
        return U.Err("reconcile_failed", "Inventory reconciliation failed.")
    end
    return U.Ok(true)
end

local function dropAll(ply, reason)
    if not IsValid(ply) then return U.Err("invalid_actor", "Invalid player.") end
    local characterId = Shared.currentCharacter(ply)
    Shared.ensureCharacterContainers(characterId)
    local rows = {}
    for _, container in ipairs(Shared.accessibleContainers(characterId)) do
        for _, row in ipairs(Shared.gridItems(container.id)) do rows[#rows + 1] = Shared.toItem(row) end
    end
    for _, row in ipairs(Shared.equipmentItems(characterId)) do
        local equipped = Shared.toItem(row)
        -- The pocket tool is intrinsic: it survives death, its contents do not.
        if equipped.definitionId ~= POCKET_DEFINITION then rows[#rows + 1] = equipped end
    end

    local dropped, failed, recovered = 0, 0, 0
    for _, item in ipairs(rows) do
        local requestId = Shared.Storage.GenerateId("drop")
        local result = dropItem(ply, characterId, item.id, item.quantity, requestId)
        if result.ok then
            dropped = dropped + 1
        elseif result.error.code == "world_limit" then
            -- A full world must not turn death into a retained free loadout.
            Shared.Storage.Transaction(function()
                Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, op_id = NULL, "
                    .. "world_entity = NULL, revision = revision + 1, updated_at = " .. Shared.now()
                    .. " WHERE id = " .. Shared.Storage.Escape(item.id))
                if item.location == LOCATION.EQUIPMENT and Shared.containerDefOf(Shared.definition(item.definitionId)) then
                    local attached = Shared.containerRow(characterId, Shared.attachedKind(item.id))
                    if attached and #Shared.gridItems(attached.id) == 0 then
                        Shared.Storage.Query("DELETE FROM liferp_containers WHERE id = " .. Shared.Storage.Escape(attached.id))
                    end
                end
                if item.containerId then Shared.bumpContainer(item.containerId) end
            end)
            if item.location == LOCATION.EQUIPMENT then Shared.stripItemWeapon(ply, item) end
            recovered = recovered + 1
        else
            failed = failed + 1
        end
    end
    if recovered > 0 then Shared.notifyCharacter(characterId) end
    return U.Ok({ dropped = dropped, failed = failed, recovered = recovered, reason = reason })
end

local function onWorldEntityRemoved(instanceId)
    Shared.worldEntities[instanceId] = nil
    if Shared.shuttingDown then return end
    if Shared.respawnQueue[instanceId] then return end
    Shared.respawnQueue[instanceId] = true
    World.TimerSimple(RESPAWN_DELAY, function()
        Shared.respawnQueue[instanceId] = nil
        if Shared.shuttingDown then return end
        local item = Shared.toItem(Shared.itemRow(instanceId))
        if item and item.location == LOCATION.WORLD and item.worldMap == game.GetMap() then
            spawnWorldEntity(item)
        end
    end)
end

local function pickupWorld(ply, instanceId)
    if not IsValid(ply) or not ply:Alive() then return U.Err("invalid_actor", "Invalid player.") end
    local requestId = Shared.Storage.GenerateId("pickup")
    local result = U.Try(function() return pickupItem(ply, instanceId, requestId) end)
    if IsValid(ply) then
        if result.ok then
            Core.Notify(ply, "Item picked up.", "success")
        else
            Core.Notify(ply, result.error.message or "Could not pick up the item.", "error")
        end
    end
    return result
end

local function dropApi(actor, itemId, quantity, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local characterId = Shared.currentCharacter(actor)
        return dropItem(actor, characterId, itemId, quantity, requestId)
    end)
end

Shared.operationRow = operationRow
Shared.updateOperation = updateOperation
Shared.spawnWorldEntity = spawnWorldEntity
Shared.finalizeDrop = finalizeDrop
Shared.dropItem = dropItem
Shared.pickupItem = pickupItem
Shared.ReconcileOperation = reconcileOperation
Shared.Reconcile = reconcile
Shared.DropAll = dropAll
Shared.PocketStore = pocketStore
Shared.PocketDrop = pocketDrop
Shared.OnWorldEntityRemoved = onWorldEntityRemoved
Shared.PickupWorld = pickupWorld

-- =========================================================================================================
-- Registration
-- =========================================================================================================

World.Api("Drop", dropApi)

World.Start(function()
    World.Action("inventory.drop", function(ply, data)
        return dropApi(ply, data.itemId, data.quantity, data.requestId)
    end, { rate = { max = 8, window = 10 } })

    World.Action("admin.reconcile", function(ply)
        return function(done)
            A.Check(ply, Enums.Privilege.INVENTORY_REPAIR, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to reconcile inventory.")) return end
                local result = reconcile()
                if LifeRP.Admin and LifeRP.Admin.Audit then
                    pcall(LifeRP.Admin.Audit, ply, "inventory.reconcile", nil, { ok = result.ok })
                end
                done(result)
            end)
        end
    end, { rate = { max = 2, window = 30 } })
end)
