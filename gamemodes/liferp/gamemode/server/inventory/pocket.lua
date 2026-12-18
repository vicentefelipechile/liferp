-- =========================================================================================================
-- LifeRP / server/inventory/pocket.lua
-- Pocket weapon coupling: external pocket item handling.
-- =========================================================================================================

function pocketRowFor(ply)
    if not IsValid(ply) or not ply:Alive() then return nil, nil end
    local weapon = ply:GetActiveWeapon()
    if not IsValid(weapon) or weapon:GetClass() ~= "liferp_pocket" or not weapon.LifeRPInstanceId then
        return nil, nil
    end
    local characterId = currentCharacter(ply)
    ensurePocketContainer(characterId)
    return characterId, containerRow(characterId, POCKET_KIND)
end

-- External entities are never pocketed implicitly. The server owner may opt
-- classes in via inventory.pocketable_entities; each listed class converts
-- into the item definition with the same id and the entity is consumed.
function pocketExternal(ply, characterId, pocket, entity)
    local class = entity:GetClass()
    local allowed = false
    for _, allowedClass in ipairs(LifeRP.Config.Get("inventory.pocketable_entities") or {}) do
        if allowedClass == class then allowed = true break end
    end
    local def = allowed and definition(class)
    if not def or def.enabled == false then
        return U.Err("entity_not_pocketable", "That cannot be pocketed.")
    end
    local result = U.Try(function()
        local rows = rowsToItems(gridItems(pocket.id))
        local rect, rotated = freeRect(pocket, rows, def.width, def.height)
        if not rect then throw("inventory_full", "Your pocket is full.") end
        local instanceId
        Storage.Transaction(function()
            instanceId = insertItemTx(characterId, def, 1, LOCATION.GRID, {
                containerId = pocket.id,
                x = rect.x, y = rect.y,
                w = rotated and def.height or def.width,
                h = rotated and def.width or def.height,
                rotated = rotated,
            })
            bumpContainer(pocket.id)
        end)
        entity:Remove()
        notifyCharacter(characterId)
        Core.Notify(ply, (def.name or "Item") .. " pocketed.", "success")
        return U.Ok({ itemId = instanceId, entityClass = class })
    end)
    if not result.ok then
        Core.Notify(ply, result.error.message or "Could not pocket that item.", "error")
    end
    return result
end

-- DarkRP-style pocket: store the world item under the crosshair, or take the
-- most recently pocketed item back out into the world.
SERVICE.PocketStore = function(ply)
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
    local item = toItem(itemRow(entity.LifeRPInstanceId))
    if not item or item.location ~= LOCATION.WORLD then
        return U.Err("no_target", "That item cannot be pocketed.")
    end
    local result = U.Try(function()
        return pickupItem(ply, item.id, Storage.GenerateId("pickup"), pocket.id)
    end)
    local def = definition(item.definitionId)
    if result.ok then
        Core.Notify(ply, (def and def.name or "Item") .. " pocketed.", "success")
    else
        Core.Notify(ply, result.error.message or "Could not pocket that item.", "error")
    end
    return result
end

SERVICE.PocketDrop = function(ply)
    if not IsValid(ply) or not ply:Alive() then return U.Err("invalid_actor", "Invalid player.") end
    local characterId, pocket = pocketRowFor(ply)
    if not pocket then return U.Err("not_pocket", "Equip your pocket first.") end
    local items = rowsToItems(gridItems(pocket.id))
    if #items == 0 then
        Core.Notify(ply, "Your pocket is empty.", "warning")
        return U.Err("pocket_empty", "Your pocket is empty.")
    end
    table.sort(items, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)
    local item = items[1]
    local result = U.Try(function()
        return dropItem(ply, characterId, item.id, item.quantity, Storage.GenerateId("drop"))
    end)
    local def = definition(item.definitionId)
    if result.ok then
        Core.Notify(ply, (def and def.name or "Item") .. " taken out of your pocket.", "success")
    else
        Core.Notify(ply, result.error.message or "Could not take that item out.", "error")
    end
    return result
end

-- Addon API: trusted server modules can give a character an extra grid
-- container. It appears in snapshots (and therefore in the inventory UI)
-- like any other container, under the given kind label.
SERVICE.CreateCharacterContainer = function(characterId, kind, cols, rows)
    if type(kind) ~= "string" or not kind:match("^[a-z][a-z0-9_]*$") then
        return U.Err("invalid_container", "Invalid container kind.")
    end
    cols, rows = U.ToInt(cols, 1, 16), U.ToInt(rows, 1, 16)
    if not cols or not rows then return U.Err("invalid_container", "Invalid container size.") end
    local id = kind .. "_" .. characterId
    Storage.Query(string.format(
        "INSERT OR IGNORE INTO liferp_containers(id, character_id, kind, cols, rows, revision, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %d, 0, %d)",
        Storage.Escape(id), Storage.Escape(characterId), Storage.Escape(kind), cols, rows, now()
    ))
    notifyCharacter(characterId)
    return U.Ok({ id = id, kind = kind, cols = cols, rows = rows })
end

SERVICE.ReconcileOperation = function(operation)
    if type(operation) ~= "table" then return false end
    local payload = Storage.JsonDecode(operation.payload, {})
    local kind = operation.kind
    local characterId = operation.character_id

    if kind == "drop" then
        local item = toItem(itemRow(payload.itemId))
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
            notifyCharacter(characterId)
            return true
        end
        if item.location == LOCATION.WORLD then
            local entity = worldEntities[item.id]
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

    if kind == "pickup" then
        local item = toItem(itemRow(payload.itemId))
        if not item then
            updateOperation(operation.id, Enums.OperationStatus.FAILED, "Item no longer exists.")
            return false
        end
        local bag = bagContainer(characterId)
        if not bag then
            updateOperation(operation.id, Enums.OperationStatus.FAILED, "Character has no bag.")
            return false
        end
        local entity = worldEntities[item.id]
        if IsValid(entity) then
            entity._lrpRemoving = true
            worldEntities[item.id] = nil
            entity:Remove()
        end
        local liveRow, rect, rotated
        if payload.forced and payload.containerId then
            liveRow = accessibleContainer(characterId, payload.containerId)
            if liveRow then
                rect, rotated = freeRect(liveRow, rowsToItems(gridItems(liveRow.id)), item.w, item.h, nil)
            end
        else
            liveRow, rect, rotated = choosePlacement(characterId, item.w, item.h, nil)
        end
        Storage.Transaction(function()
            if liveRow and rect then
                Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, world_x = NULL, world_y = NULL, "
                        .. "world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, "
                        .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                    Storage.Escape(LOCATION.GRID), Storage.Escape(liveRow.id), rect.x, rect.y,
                    rotated and item.h or item.w, rotated and item.w or item.h, rotated and 1 or 0,
                    now(), Storage.Escape(item.id)
                ))
            else
                Storage.Query("UPDATE liferp_items SET location = " .. Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, world_x = NULL, "
                    .. "world_y = NULL, world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, "
                    .. "op_id = NULL, revision = revision + 1, updated_at = " .. now()
                    .. " WHERE id = " .. Storage.Escape(item.id))
            end
            if liveRow and rect then bumpContainer(liveRow.id) else bumpContainer(bag.id) end
            updateOperation(operation.id, Enums.OperationStatus.DONE, nil)
            if not requestResult(operation.id, "inventory.pickup") then
                storeRequest(operation.id, "inventory.pickup", "system", characterId, {
                    itemId = item.id,
                    location = rect and LOCATION.GRID or LOCATION.RECOVERY,
                    containerId = liveRow and liveRow.id or nil,
                })
            end
        end)
        notifyCharacter(characterId)
        return true
    end

    updateOperation(operation.id, Enums.OperationStatus.FAILED, "Unknown operation kind.")
    return false
end

SERVICE.Reconcile = function()
    if reconciling then return U.Ok({ skipped = true }) end
    reconciling = true

    local ok, err = pcall(function()
        local pending = Storage.Query("SELECT * FROM liferp_operations WHERE status = "
            .. Storage.Escape(Enums.OperationStatus.PENDING) .. " ORDER BY created_at ASC LIMIT 100")
        for _, operation in ipairs(pending) do
            local opOk = pcall(SERVICE.ReconcileOperation, operation)
            if not opOk then
                pcall(updateOperation, operation.id, Enums.OperationStatus.PENDING, "Reconciliation failed; will retry.")
            end
        end

        local map = game.GetMap()
        local worldItems = Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Storage.Escape(LOCATION.WORLD))
        for _, row in ipairs(worldItems) do
            local item = toItem(row)
            if item.worldMap and item.worldMap ~= map then
                local entity = worldEntities[item.id]
                if IsValid(entity) then
                    entity._lrpRemoving = true
                    worldEntities[item.id] = nil
                    entity:Remove()
                end
                Storage.Query("UPDATE liferp_items SET location = " .. Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, world_x = NULL, world_y = NULL, "
                    .. "world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, revision = revision + 1, "
                    .. "updated_at = " .. now() .. " WHERE id = " .. Storage.Escape(item.id))
                notifyCharacter(item.characterId)
            else
                local entity = worldEntities[item.id]
                if not IsValid(entity) then spawnWorldEntity(item) end
            end
        end

        local seen = {}
        for _, ent in ipairs(ents.FindByClass("liferp_item")) do
            if IsValid(ent) and ent.LifeRPInstanceId then
                local id = ent.LifeRPInstanceId
                local item = toItem(itemRow(id))
                if not item or item.location ~= LOCATION.WORLD or item.worldMap ~= map or seen[id] then
                    ent._lrpRemoving = true
                    ent:Remove()
                else
                    seen[id] = true
                    worldEntities[id] = ent
                end
            end
        end
    end)

    reconciling = false
    if not ok then
        Core.Diagnostics.Report("Inventory", "reconcile_failed", tostring(err))
        return U.Err("reconcile_failed", "Inventory reconciliation failed.")
    end
    return U.Ok(true)
end

