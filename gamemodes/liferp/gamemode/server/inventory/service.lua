-- =========================================================================================================
-- LifeRP / server/inventory/service.lua
-- Internal service table of the Inventory module for trusted module callers.
-- =========================================================================================================

SERVICE.CreateCharacterContainers = function(characterId, bagCols, bagRows, confiscatedCols, confiscatedRows)
    if containerRow(characterId, BAG_KIND) then throw("containers_exist", "The character already has containers.") end
    local bagId = "bag_" .. characterId
    local confiscatedId = "conf_" .. characterId
    Storage.Query(string.format(
        "INSERT INTO liferp_containers(id, character_id, kind, cols, rows, revision, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %d, 0, %d)",
        Storage.Escape(bagId), Storage.Escape(characterId), Storage.Escape(BAG_KIND),
        tonumber(bagCols) or 6, tonumber(bagRows) or 4, now()
    ))
    Storage.Query(string.format(
        "INSERT INTO liferp_containers(id, character_id, kind, cols, rows, revision, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %d, 0, %d)",
        Storage.Escape(confiscatedId), Storage.Escape(characterId), Storage.Escape(CONFISCATED_KIND),
        tonumber(confiscatedCols) or 8, tonumber(confiscatedRows) or 8, now()
    ))
    ensurePocketContainer(characterId)
    return true
end

SERVICE.DeliverPurchase = function(characterId, definitionId, quantity)
    local def = definition(definitionId)
    if not def or def.enabled == false then throw("item_unavailable", "That item is not available.") end
    local ids = deliverItemTx(characterId, def, quantity)
    return ids
end

SERVICE.TakeFromBag = function(characterId, instanceId, quantity)
    local item = takeFromBagTx(characterId, instanceId, quantity)
    return item
end

SERVICE.SessionCleanup = function(ply)
    if not IsValid(ply) then return end
    for _, weapon in ipairs(ply:GetWeapons()) do
        if IsValid(weapon) and weapon.LifeRPInstanceId then
            weapon.LifeRPInstanceId = nil
            weapon:SetNWString("LifeRP.ItemInstance", "")
            weapon:Remove()
        end
    end
end

SERVICE.SyncEquipment = function(ply) return syncEquipment(ply) end
SERVICE.HasItems = function(characterId, required)
    if type(required) ~= "table" or #required == 0 then return true, {} end
    local counts = {}
    for _, container in ipairs(accessibleContainers(characterId)) do
        for _, item in ipairs(rowsToItems(gridItems(container.id))) do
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
SERVICE.CanDeliver = function(characterId, definitionId, quantity)
    local def = definitions[definitionId]
    if not def or def.enabled == false then return false, "item_unavailable" end
    if not bagContainer(characterId) then return false, "no_bag" end
    local resultOk, probeError = pcall(function()
        Storage.Transaction(function()
            deliverItemTx(characterId, def, quantity or 1)
            error(U.Thrown("capacity_probe", "probe"), 0)
        end)
    end)
    if resultOk then return false, "capacity_probe_failed" end
    if U.IsThrown(probeError) and probeError.code == "capacity_probe" then return true end
    if U.IsThrown(probeError) then return false, probeError.code end
    return false, "capacity_probe_failed"
end

SERVICE.ReturnToRecovery = function(characterId, snapshot)
    if type(characterId) ~= "string" or type(snapshot) ~= "table" or type(snapshot.id) ~= "string" then
        throw("invalid_snapshot", "Storage snapshot is invalid.")
    end
    if itemRow(snapshot.id) then return false end
    local timestamp = now()
    local quantity = math.max(1, tonumber(snapshot.quantity) or 1)
    Storage.Query(string.format(
        "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, container_id, "
            .. "grid_x, grid_y, grid_w, grid_h, rotated, slot, world_x, world_y, world_z, world_ang, "
            .. "world_map, world_entity, op_id, revision, metadata, created_at, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %s, NULL, 0, 0, %d, %d, %d, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0, %s, %d, %d)",
        Storage.Escape(snapshot.id), Storage.Escape(characterId), Storage.Escape(snapshot.definitionId), quantity,
        Storage.Escape(LOCATION.RECOVERY), math.max(1, tonumber(snapshot.w) or 1), math.max(1, tonumber(snapshot.h) or 1),
        snapshot.rotated and 1 or 0, Storage.Escape(Storage.JsonEncode(snapshot.metadata or {})),
        tonumber(snapshot.createdAt) or timestamp, timestamp
    ))
    return true
end

SERVICE.HoldItem = function(characterId, instanceId)
    local item = toItem(itemRow(instanceId))
    if not item or item.characterId ~= characterId then throw("item_not_found", "The item was not found.") end
    if item.location ~= LOCATION.GRID then throw("item_unavailable", "Only carried bag items can be stored.") end
    if not accessibleContainer(characterId, item.containerId) then
        throw("item_unavailable", "The item is not in a carried container.")
    end
    local snapshot = {
        id = item.id, definitionId = item.definitionId, quantity = item.quantity,
        w = item.w, h = item.h, rotated = item.rotated, metadata = item.metadata,
        createdAt = item.createdAt, updatedAt = item.updatedAt,
    }
    Storage.Query("DELETE FROM liferp_items WHERE id = " .. Storage.Escape(item.id))
    bumpContainer(item.containerId)
    return snapshot
end

SERVICE.NotifyInventory = function(characterId)
    local ok, err = pcall(notifyCharacter, characterId)
    return ok
end

SERVICE.TradeItemSnapshot = function(characterId, instanceId)
    local row = itemRow(instanceId)
    local item = toItem(row)
    if not item or item.characterId ~= characterId then throw("item_not_found", "The offered item does not exist.") end
    if item.location ~= LOCATION.GRID then throw("item_unavailable", "Only bag items can be offered in a trade.") end
    if not accessibleContainer(characterId, item.containerId) then
        throw("item_unavailable", "The offered item is not in a carried container.")
    end
    if row.op_id ~= nil and tostring(row.op_id) ~= "" and tostring(row.op_id) ~= "NULL" then
        throw("item_committed", "That item is committed to another pending operation.")
    end
    if isRestrictedDefinition(item.definitionId) then
        throw("restricted_item", "Restricted merchandise cannot be exchanged in common trade or contracts.")
    end
    return {
        id = item.id, definitionId = item.definitionId, quantity = item.quantity,
        w = item.w, h = item.h, rotated = item.rotated, metadata = item.metadata,
        createdAt = item.createdAt, updatedAt = item.updatedAt,
    }
end

SERVICE.DeliverHeldItem = function(characterId, snapshot)
    if type(snapshot) ~= "table" or type(snapshot.id) ~= "string" then
        throw("invalid_snapshot", "Trade item snapshot is invalid.")
    end
    if itemRow(snapshot.id) then throw("item_exists", "The traded item already exists.") end
    local bag = bagContainer(characterId)
    if not bag then throw("no_bag", "The character has no bag container.") end
    local def = definitions[snapshot.definitionId]
    local width = math.max(1, (def and tonumber(def.width)) or (snapshot.rotated and snapshot.h or snapshot.w) or 1)
    local height = math.max(1, (def and tonumber(def.height)) or (snapshot.rotated and snapshot.w or snapshot.h) or 1)
    local placed = false
    for _, container in ipairs(placementContainers(characterId)) do
        local rows = rowsToItems(gridItems(container.id))
        local rect, rotated = freeRect(container, rows, width, height)
        if rect then
            local timestamp = now()
            local gridW, gridH = width, height
            if rotated then gridW, gridH = height, width end
            Storage.Query(string.format(
                "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, container_id, "
                    .. "grid_x, grid_y, grid_w, grid_h, rotated, slot, world_x, world_y, world_z, world_ang, "
                    .. "world_map, world_entity, op_id, revision, metadata, created_at, updated_at) "
                    .. "VALUES(%s, %s, %s, %d, %s, %s, %d, %d, %d, %d, %d, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0, %s, %s, %d)",
                Storage.Escape(snapshot.id), Storage.Escape(characterId), Storage.Escape(snapshot.definitionId),
                math.max(1, tonumber(snapshot.quantity) or 1), Storage.Escape(LOCATION.GRID),
                Storage.Escape(container.id), rect.x, rect.y, gridW, gridH, rotated and 1 or 0,
                Storage.Escape(Storage.JsonEncode(snapshot.metadata or {})),
                Storage.Escape(snapshot.createdAt or timestamp), timestamp
            ))
            bumpContainer(container.id)
            placed = true
            break
        end
    end
    if not placed then throw("inventory_full", "The receiving bag has no space for the traded items.") end
    return snapshot.id
end

SERVICE.CountItem = function(characterId, definitionId)
    local total = 0
    for _, container in ipairs(accessibleContainers(characterId)) do
        for _, item in ipairs(rowsToItems(gridItems(container.id))) do
            if item.definitionId == definitionId then total = total + (tonumber(item.quantity) or 0) end
        end
    end
    return total
end

SERVICE.ConsumeItem = function(characterId, definitionId, quantity)
    if isRestrictedDefinition(definitionId) then
        throw("restricted_item", "Restricted merchandise cannot be consumed.")
    end
    quantity = math.max(1, math.floor(tonumber(quantity) or 1))
    local remaining = quantity
    local touched = {}
    for _, container in ipairs(accessibleContainers(characterId)) do
        if remaining <= 0 then break end
        for _, item in ipairs(rowsToItems(gridItems(container.id))) do
            if remaining <= 0 then break end
            if item.definitionId == definitionId then
                local take = math.min(remaining, tonumber(item.quantity) or 0)
                if take > 0 then
                    if take >= (tonumber(item.quantity) or 0) then
                        Storage.Query("DELETE FROM liferp_items WHERE id = " .. Storage.Escape(item.id))
                    else
                        Storage.Query("UPDATE liferp_items SET quantity = quantity - " .. take
                            .. ", revision = revision + 1, updated_at = " .. now()
                            .. " WHERE id = " .. Storage.Escape(item.id))
                    end
                    remaining = remaining - take
                    touched[container.id] = true
                end
            end
        end
    end
    if remaining > 0 then throw("insufficient_material", "Not enough crafting materials in carried containers.") end
    for containerId in pairs(touched) do bumpContainer(containerId) end
    return true
end

SERVICE.DeliverCrafted = function(characterId, results)
    local ids = {}
    for _, result in ipairs(results or {}) do
        local def = definitions[result.itemId]
        if not def or def.enabled == false then throw("item_unavailable", "Craft result item is unavailable.") end
        local delivered = deliverItemTx(characterId, def, math.max(1, tonumber(result.quantity) or 1))
        for _, id in ipairs(delivered) do ids[#ids + 1] = id end
    end
    return ids
end

SERVICE.DropAll = function(ply, reason)
    if not IsValid(ply) then return U.Err("invalid_actor", "Invalid player.") end
    local characterId = currentCharacter(ply)
    ensureCharacterContainers(characterId)
    local rows = {}
    for _, container in ipairs(accessibleContainers(characterId)) do
        for _, row in ipairs(gridItems(container.id)) do rows[#rows + 1] = toItem(row) end
    end
    for _, row in ipairs(equipmentItems(characterId)) do
        local equipped = toItem(row)
        -- The pocket tool is intrinsic: it survives death, its contents do not.
        if equipped.definitionId ~= POCKET_DEFINITION then rows[#rows + 1] = equipped end
    end

    local dropped, failed, recovered = 0, 0, 0
    for _, item in ipairs(rows) do
        local requestId = Storage.GenerateId("drop")
        local result = dropItem(ply, characterId, item.id, item.quantity, requestId)
        if result.ok then
            dropped = dropped + 1
        elseif result.error.code == "world_limit" then
            -- A full world must not turn death into a retained free loadout.
            Storage.Transaction(function()
                Storage.Query("UPDATE liferp_items SET location = " .. Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, op_id = NULL, "
                    .. "world_entity = NULL, revision = revision + 1, updated_at = " .. now()
                    .. " WHERE id = " .. Storage.Escape(item.id))
                if item.location == LOCATION.EQUIPMENT and containerDefOf(definition(item.definitionId)) then
                    local attached = containerRow(characterId, attachedKind(item.id))
                    if attached and #gridItems(attached.id) == 0 then
                        Storage.Query("DELETE FROM liferp_containers WHERE id = " .. Storage.Escape(attached.id))
                    end
                end
                if item.containerId then bumpContainer(item.containerId) end
            end)
            if item.location == LOCATION.EQUIPMENT then stripItemWeapon(ply, item) end
            recovered = recovered + 1
        else
            failed = failed + 1
        end
    end
    if recovered > 0 then notifyCharacter(characterId) end
    return U.Ok({ dropped = dropped, failed = failed, recovered = recovered, reason = reason })
end

SERVICE.ConfiscateAll = function(actor, characterId)
    local targetPlayer = nil
    local players = Core.Service("Players")
    if players and players.GetPlayerByCharacterId then targetPlayer = players.GetPlayerByCharacterId(characterId) end

    local equipment = rowsToItems(equipmentItems(characterId))
    for _, item in ipairs(equipment) do
        if IsValid(targetPlayer) and item.definitionId ~= POCKET_DEFINITION then
            stripItemWeapon(targetPlayer, item)
        end
    end

    local moved, recovered = 0, 0
    Storage.Transaction(function()
        local confiscated = confiscatedContainer(characterId)
        if not confiscated then throw("no_container", "The character has no confiscated container.") end
        local bag = bagContainer(characterId)
        local bagItems = {}
        for _, container in ipairs(accessibleContainers(characterId)) do
            for _, carried in ipairs(rowsToItems(gridItems(container.id))) do
                bagItems[#bagItems + 1] = carried
            end
        end
        local rows = rowsToItems(gridItems(confiscated.id))
        for _, item in ipairs(bagItems) do
            local rect, rotated = freeRect(confiscated, rows, item.w, item.h, nil)
            if rect then
                Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, revision = revision + 1, updated_at = %d "
                        .. "WHERE id = %s",
                    Storage.Escape(LOCATION.GRID), Storage.Escape(confiscated.id), rect.x, rect.y,
                    rotated and item.h or item.w, rotated and item.w or item.h, rotated and 1 or 0,
                    now(), Storage.Escape(item.id)
                ))
                rows[#rows + 1] = { id = item.id, w = rect.w, h = rect.h }
                moved = moved + 1
            else
                Storage.Query("UPDATE liferp_items SET location = " .. Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, revision = revision + 1, updated_at = "
                    .. now() .. " WHERE id = " .. Storage.Escape(item.id))
                recovered = recovered + 1
            end
        end

        for _, item in ipairs(equipment) do
            if item.definitionId ~= POCKET_DEFINITION then
                local rect, rotated = freeRect(confiscated, rows, item.w, item.h, nil)
                if rect then
                    Storage.Query(string.format(
                        "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                            .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, revision = revision + 1, updated_at = %d "
                            .. "WHERE id = %s",
                        Storage.Escape(LOCATION.GRID), Storage.Escape(confiscated.id), rect.x, rect.y,
                        rotated and item.h or item.w, rotated and item.w or item.h, rotated and 1 or 0,
                        now(), Storage.Escape(item.id)
                    ))
                    rows[#rows + 1] = { id = item.id, w = rect.w, h = rect.h }
                    moved = moved + 1
                else
                    Storage.Query("UPDATE liferp_items SET location = " .. Storage.Escape(LOCATION.RECOVERY)
                        .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, revision = revision + 1, updated_at = "
                        .. now() .. " WHERE id = " .. Storage.Escape(item.id))
                    recovered = recovered + 1
                end
            end
        end

        if bag then bumpContainer(bag.id) end
        bumpContainer(confiscated.id)
    end)

    notifyCharacter(characterId)
    return U.Ok({ moved = moved, recovered = recovered })
end

SERVICE.RestoreConfiscated = function(characterId)
    local confiscated = confiscatedContainer(characterId)
    local bag = bagContainer(characterId)
    if not confiscated or not bag then return U.Ok({ moved = 0, remaining = 0 }) end

    local moved, remaining = 0, 0
    Storage.Transaction(function()
        local rows = rowsToItems(gridItems(bag.id))
        local confiscatedItems = rowsToItems(gridItems(confiscated.id))
        for _, item in ipairs(confiscatedItems) do
            local rect, rotated = freeRect(bag, rows, item.w, item.h, nil)
            if rect then
                Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, revision = revision + 1, updated_at = %d WHERE id = %s",
                    Storage.Escape(LOCATION.GRID), Storage.Escape(bag.id), rect.x, rect.y,
                    rotated and item.h or item.w, rotated and item.w or item.h, rotated and 1 or 0,
                    now(), Storage.Escape(item.id)
                ))
                rows[#rows + 1] = { id = item.id, w = rect.w, h = rect.h }
                moved = moved + 1
            else
                remaining = remaining + 1
            end
        end
        bumpContainer(bag.id)
        bumpContainer(confiscated.id)
    end)
    notifyCharacter(characterId)
    return U.Ok({ moved = moved, remaining = remaining })
end

SERVICE.InspectItem = function(instanceId)
    local row = itemRow(instanceId)
    if not row then return U.Err("item_not_found", "The item was not found.") end
    local item = toItem(row)
    return U.Ok({
        item = item,
        definition = copyDefinition(definition(item.definitionId)),
        character = (function()
            local players = Core.Service("Players")
            return players and players.GetCharacterById and players.GetCharacterById(item.characterId) or nil
        end)(),
    })
end

SERVICE.ReturnItemToBag = function(instanceId)
    local item = toItem(itemRow(instanceId))
    if not item then return U.Err("item_not_found", "The item was not found.") end
    if item.location == LOCATION.TRANSIT then return U.Err("item_pending", "The item has a pending operation.") end

    local bag = bagContainer(item.characterId)
    if not bag then return U.Err("no_bag", "The owning character has no bag.") end
    local rows = rowsToItems(gridItems(bag.id))
    local rect, rotated = freeRect(bag, rows, item.w, item.h, nil)
    if not rect then return U.Err("inventory_full", "The owner's bag is full.") end

    if item.location == LOCATION.EQUIPMENT then
        local players = Core.Service("Players")
        local ply = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(item.characterId) or nil
        if IsValid(ply) then stripItemWeapon(ply, item) end
    elseif item.location == LOCATION.WORLD then
        local ent = worldEntities[item.id]
        if IsValid(ent) then
            ent._lrpRemoving = true
            worldEntities[item.id] = nil
            ent:Remove()
        end
    end

    Storage.Transaction(function()
        Storage.Query(string.format(
            "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, grid_w = %d, "
                .. "grid_h = %d, rotated = %d, slot = NULL, world_x = NULL, world_y = NULL, world_z = NULL, "
                .. "world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, revision = revision + 1, "
                .. "updated_at = %d WHERE id = %s",
            Storage.Escape(LOCATION.GRID), Storage.Escape(bag.id), rect.x, rect.y, rect.w, rect.h,
            rotated and 1 or 0, now(), Storage.Escape(item.id)
        ))
        bumpContainer(bag.id)
    end)
    notifyCharacter(item.characterId)
    return U.Ok({ itemId = item.id, containerId = bag.id, x = rect.x, y = rect.y })
end

SERVICE.OnWorldEntityRemoved = function(instanceId)
    worldEntities[instanceId] = nil
    if shuttingDown then return end
    if respawnQueue[instanceId] then return end
    respawnQueue[instanceId] = true
    timer.Simple(3, function()
        respawnQueue[instanceId] = nil
        if shuttingDown then return end
        local item = toItem(itemRow(instanceId))
        if item and item.location == LOCATION.WORLD and item.worldMap == game.GetMap() then
            spawnWorldEntity(item)
        end
    end)
end

SERVICE.PickupWorld = function(ply, instanceId)
    if not IsValid(ply) or not ply:Alive() then return U.Err("invalid_actor", "Invalid player.") end
    local requestId = Storage.GenerateId("pickup")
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

SERVICE.GetDefinition = function(definitionId) return copyDefinition(definitions[definitionId]) end
SERVICE.GetItem = function(instanceId) return toItem(itemRow(instanceId)) end
SERVICE.NotifyCharacter = function(characterId) notifyCharacter(characterId) end
