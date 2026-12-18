-- =========================================================================================================
-- LifeRP / server/inventory/operations.lua
-- Durable drop and pickup operations over world entities.
-- =========================================================================================================

function operationRow(operationId)
    return Storage.Row("SELECT * FROM liferp_operations WHERE id = " .. Storage.Escape(operationId))
end

function updateOperation(operationId, status, errorMessage)
    Storage.Query("UPDATE liferp_operations SET status = " .. Storage.Escape(status)
        .. ", error = " .. Storage.Escape(errorMessage)
        .. ", updated_at = " .. now()
        .. " WHERE id = " .. Storage.Escape(operationId))
end

function worldPosition(ply)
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

function spawnWorldEntity(item)
    local existing = worldEntities[item.id]
    if IsValid(existing) then return existing end
    local entities = ents.FindByClass("liferp_item")
    for _, ent in ipairs(entities) do
        if IsValid(ent) and ent.LifeRPInstanceId == item.id then
            worldEntities[item.id] = ent
            return ent
        end
    end

    if #entities >= LifeRP.Config.Get("inventory.max_world_items") then
        Core.Diagnostics.Report("Inventory", "world_entity_limit", "World item capacity reached; pending operations will retry.")
        return nil
    end

    local def = definition(item.definitionId)
    local ent = ents.Create("liferp_item")
    if not IsValid(ent) then
        Core.Diagnostics.Report("Inventory", "world_entity_create_failed", "liferp_item is not registered")
        return nil
    end

    ent.LifeRPInstanceId = item.id
    ent.LifeRPItemName = def and def.name or "Unknown item"
    ent:SetPos(Vector(item.worldX or 0, item.worldY or 0, item.worldZ or 0))
    ent:SetAngles(Angle(0, item.worldAng or 0, 0))
    ent:SetModel(itemModel(def))
    ent:Spawn()
    ent:Activate()
    ent:SetNWString("LifeRP.ItemInstance", item.id)
    ent:SetNWString("LifeRP.ItemName", ent.LifeRPItemName)
    worldEntities[item.id] = ent
    return ent
end

function finalizeDrop(operationId, characterId, itemId, position, entity)
    Storage.Transaction(function()
        Storage.Query(string.format(
            "UPDATE liferp_items SET location = %s, container_id = NULL, grid_x = NULL, grid_y = NULL, "
                .. "slot = NULL, world_x = %s, world_y = %s, world_z = %s, world_ang = %s, world_map = %s, "
                .. "world_entity = %s, op_id = NULL, revision = revision + 1, updated_at = %d WHERE id = %s",
            Storage.Escape(LOCATION.WORLD), Storage.Escape(position.x), Storage.Escape(position.y),
            Storage.Escape(position.z), Storage.Escape(position.ang), Storage.Escape(game.GetMap()),
            Storage.Escape(IsValid(entity) and entity:EntIndex() or nil), now(), Storage.Escape(itemId)
        ))
        updateOperation(operationId, Enums.OperationStatus.DONE, nil)
        storeRequest(operationId, "inventory.drop", "system", characterId, {
            itemId = itemId,
            location = LOCATION.WORLD,
            x = position.x,
            y = position.y,
            z = position.z,
        })
    end)
end

function dropItem(ply, characterId, instanceId, quantity, requestId)
    local existing = requestResult(requestId, "inventory.drop")
    if existing then return existing end

    local operation = operationRow(requestId)
    if operation then
        if operation.status == Enums.OperationStatus.PENDING then
            local ok = pcall(function() SERVICE.ReconcileOperation(operation) end)
            if not ok then return U.Err("operation_pending", "The drop is still being reconciled.") end
        elseif operation.status == Enums.OperationStatus.FAILED then
            return U.Err("operation_failed", operation.error or "The drop failed.")
        end
        local reconciled = requestResult(requestId, "inventory.drop")
        if reconciled then return reconciled end
        return U.Err("operation_pending", "The drop is still being reconciled.")
    end

    local item = toItem(itemRow(instanceId))
    if not item or item.characterId ~= characterId then return U.Err("item_not_found", "The item was not found.") end
    if item.definitionId == POCKET_DEFINITION then
        return U.Err("pocket_permanent", "Your pocket cannot be dropped.")
    end
    local isEquipped = item.location == LOCATION.EQUIPMENT
    if item.location == LOCATION.GRID then
        if not accessibleContainer(characterId, item.containerId) then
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
    local def = definition(item.definitionId)
    -- A worn container holder can only leave worn with empty contents:
    -- they move to the bag first, or the drop is refused without moving anything.
    if isEquipped and quantity >= item.quantity and containerDefOf(def) then
        if not vacateAttached(characterId, item.id) then
            return U.Err("container_full", "Empty your container into the bag first.")
        end
    end
    local position = worldPosition(ply)
    local partial = quantity < item.quantity
    local dropId = partial and Storage.GenerateId("item") or item.id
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

    Storage.Transaction(function()
        Storage.Query(string.format(
            "INSERT INTO liferp_operations(id, kind, character_id, payload, status, created_at, updated_at) "
                .. "VALUES(%s, %s, %s, %s, %s, %d, %d)",
            Storage.Escape(requestId), Storage.Escape("drop"), Storage.Escape(characterId),
            Storage.Escape(Storage.JsonEncode(payload)), Storage.Escape(Enums.OperationStatus.PENDING), now(), now()
        ))

        if partial then
            Storage.Query("UPDATE liferp_items SET quantity = quantity - " .. quantity
                .. ", revision = revision + 1, updated_at = " .. now()
                .. " WHERE id = " .. Storage.Escape(item.id))
            Storage.Query(string.format(
                "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, grid_w, grid_h, "
                    .. "world_x, world_y, world_z, world_ang, world_map, op_id, revision, metadata, created_at, updated_at) "
                    .. "VALUES(%s, %s, %s, %d, %s, %d, %d, %s, %s, %s, %s, %s, %s, 0, %s, %d, %d)",
                Storage.Escape(dropId), Storage.Escape(characterId), Storage.Escape(item.definitionId), quantity,
                Storage.Escape(LOCATION.TRANSIT), item.w, item.h,
                Storage.Escape(position.x), Storage.Escape(position.y), Storage.Escape(position.z),
                Storage.Escape(ply:EyeAngles().y), Storage.Escape(game.GetMap()), Storage.Escape(requestId),
                Storage.Escape(Storage.JsonEncode(item.metadata)), now(), now()
            ))
        else
            Storage.Query(string.format(
                "UPDATE liferp_items SET location = %s, op_id = %s, world_x = %s, world_y = %s, world_z = %s, "
                    .. "world_ang = %s, world_map = %s, revision = revision + 1, updated_at = %d WHERE id = %s",
                Storage.Escape(LOCATION.TRANSIT), Storage.Escape(requestId),
                Storage.Escape(position.x), Storage.Escape(position.y), Storage.Escape(position.z),
                Storage.Escape(ply:EyeAngles().y), Storage.Escape(game.GetMap()), now(), Storage.Escape(item.id)
            ))
        end
    end)

    if isEquipped then stripItemWeapon(ply, item) end

    local dropItemRow = toItem(itemRow(dropId))
    if not dropItemRow then
        updateOperation(requestId, Enums.OperationStatus.FAILED, "Item vanished before world creation.")
        return U.Err("item_not_found", "The item vanished before it could be dropped.")
    end
    if partial and def then
        dropItemRow.definitionId = item.definitionId
    end

    local entity = spawnWorldEntity(dropItemRow)
    if not IsValid(entity) then
        pcall(function()
            SERVICE.ReconcileOperation(operationRow(requestId))
        end)
        return U.Err("world_spawn_failed", "The world item could not be created; it will be retried.")
    end

    local ok, err = pcall(finalizeDrop, requestId, characterId, dropId, {
        x = position.x, y = position.y, z = position.z, ang = ply:EyeAngles().y,
    }, entity)
    if not ok then
        Core.Diagnostics.Report("Inventory", "drop_finalize_failed", tostring(err))
        return U.Err("operation_pending", "The drop is pending reconciliation.")
    end

    notifyCharacter(characterId)
    return requestResult(requestId, "inventory.drop") or U.Ok({ itemId = dropId })
end

function pickupItem(ply, instanceId, requestId, forcedContainerId)
    local existing = requestResult(requestId, "inventory.pickup")
    if existing then return existing end

    local operation = operationRow(requestId)
    if operation then
        if operation.status == Enums.OperationStatus.PENDING then
            pcall(function() SERVICE.ReconcileOperation(operation) end)
        end
        return requestResult(requestId, "inventory.pickup") or U.Err("operation_pending", "The pickup is pending reconciliation.")
    end

    local characterId = currentCharacter(ply)
    local item = toItem(itemRow(instanceId))
    if not item then return U.Err("item_not_found", "The item was not found.") end
    if item.location ~= LOCATION.WORLD then return U.Err("item_unavailable", "The item is not in the world.") end
    if item.worldMap and item.worldMap ~= game.GetMap() then
        return U.Err("wrong_map", "The item belongs to another map.")
    end

    local range = LifeRP.Config.Get("inventory.pickup_range") or 120
    local entity = worldEntities[item.id]
    local position = IsValid(entity) and entity:GetPos() or Vector(item.worldX or 0, item.worldY or 0, item.worldZ or 0)
    if ply:GetPos():Distance(position) > range then
        return U.Err("too_far", "The item is too far away.")
    end

    if not bagContainer(characterId) then return U.Err("no_bag", "The character has no bag container.") end
    ensureCharacterContainers(characterId)
    local width, height = item.w, item.h
    local targetRow
    if forcedContainerId then
        targetRow = accessibleContainer(characterId, forcedContainerId)
        if not targetRow then return U.Err("invalid_container", "That container is unavailable.") end
        if not freeRect(targetRow, rowsToItems(gridItems(targetRow.id)), width, height, nil) then
            return U.Err("inventory_full", "That container has no space for that item.")
        end
    elseif not choosePlacement(characterId, width, height, nil) then
        return U.Err("inventory_full", "Your containers have no space for that item.")
    end

    Storage.Transaction(function()
        Storage.Query(string.format(
            "INSERT INTO liferp_operations(id, kind, character_id, payload, status, created_at, updated_at) "
                .. "VALUES(%s, %s, %s, %s, %s, %d, %d)",
            Storage.Escape(requestId), Storage.Escape("pickup"), Storage.Escape(characterId),
            Storage.Escape(Storage.JsonEncode({
                itemId = item.id, characterId = characterId,
                containerId = targetRow and targetRow.id or nil,
                forced = forcedContainerId ~= nil,
            })),
            Storage.Escape(Enums.OperationStatus.PENDING), now(), now()
        ))
        Storage.Query("UPDATE liferp_items SET location = " .. Storage.Escape(LOCATION.TRANSIT)
            .. ", op_id = " .. Storage.Escape(requestId) .. ", world_entity = NULL, revision = revision + 1, updated_at = " .. now()
            .. " WHERE id = " .. Storage.Escape(item.id))
    end)

    if IsValid(entity) then
        entity._lrpRemoving = true
        worldEntities[item.id] = nil
        entity:Remove()
    end

    local ok, err = pcall(function()
        Storage.Transaction(function()
            local current = toItem(itemRow(item.id))
            if not current then throw("item_not_found", "The item vanished during pickup.") end
            local liveRow, rect, rotated
            if forcedContainerId then
                liveRow = accessibleContainer(characterId, forcedContainerId)
                if liveRow then
                    rect, rotated = freeRect(liveRow, rowsToItems(gridItems(liveRow.id)), current.w, current.h, nil)
                end
            else
                liveRow, rect, rotated = choosePlacement(characterId, current.w, current.h, nil)
            end
            if liveRow and rect then
                Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, world_x = NULL, world_y = NULL, "
                        .. "world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, "
                        .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                    Storage.Escape(LOCATION.GRID), Storage.Escape(liveRow.id), rect.x, rect.y,
                    rotated and current.h or current.w, rotated and current.w or current.h, rotated and 1 or 0,
                    now(), Storage.Escape(current.id)
                ))
            else
                Storage.Query("UPDATE liferp_items SET location = " .. Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, world_x = NULL, "
                    .. "world_y = NULL, world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, "
                    .. "op_id = NULL, revision = revision + 1, updated_at = " .. now()
                    .. " WHERE id = " .. Storage.Escape(current.id))
            end
            if liveRow and rect then bumpContainer(liveRow.id) else
                local bag = bagContainer(characterId)
                if bag then bumpContainer(bag.id) end
            end
            updateOperation(requestId, Enums.OperationStatus.DONE, nil)
            storeRequest(requestId, "inventory.pickup", ply, characterId, {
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

    notifyCharacter(characterId)
    return requestResult(requestId, "inventory.pickup") or U.Err("operation_pending", "The pickup is pending.")
end

