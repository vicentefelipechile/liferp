-- =========================================================================================================
-- LifeRP / server/inventory/delivery.lua
-- Item delivery, bag takes, request receipts and per-character notifications.
-- =========================================================================================================

function deliverItemTx(characterId, def, quantity)
    quantity = U.ToInt(quantity, 1, 999)
    if not quantity then throw("invalid_quantity", "Invalid quantity.") end
    if not bagContainer(characterId) then throw("no_bag", "The character has no bag container.") end

    -- Fill stacks and free cells container by container (bag, worn, pocket)
    -- so a full bag spills into a backpack instead of aborting the purchase.
    local remaining = quantity
    local ids = {}
    local max = maxStack(def)
    local touched = {}

    for _, container in ipairs(placementContainers(characterId)) do
        if remaining <= 0 then break end
        local rows = rowsToItems(gridItems(container.id))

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
                    Storage.Query("UPDATE liferp_items SET quantity = " .. item.quantity
                        .. ", revision = revision + 1, updated_at = " .. now()
                        .. " WHERE id = " .. Storage.Escape(item.id))
                end
            end
        end

        while remaining > 0 do
            local chunk = math.min(remaining, max)
            local rect, rotated = freeRect(container, rows, def.width, def.height)
            if not rect then break end
            local instanceId = insertItemTx(characterId, def, chunk, LOCATION.GRID, {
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

    if remaining > 0 then throw("inventory_full", "Your containers have no space for that item.") end
    for containerId in pairs(touched) do bumpContainer(containerId) end
    return ids
end

function takeFromBagTx(characterId, instanceId, quantity)
    local item = toItem(itemRow(instanceId))
    if not item or item.characterId ~= characterId then throw("item_not_found", "The item was not found.") end
    if item.location ~= LOCATION.GRID or not accessibleContainer(characterId, item.containerId) then
        throw("item_unavailable", "The item is not in a carried container.")
    end
    quantity = U.ToInt(quantity, 1, item.quantity)
    if not quantity then throw("invalid_quantity", "Invalid quantity.") end
    if quantity >= item.quantity then
        Storage.Query("DELETE FROM liferp_items WHERE id = " .. Storage.Escape(item.id))
    else
        Storage.Query("UPDATE liferp_items SET quantity = quantity - " .. quantity
            .. ", revision = revision + 1, updated_at = " .. now()
            .. " WHERE id = " .. Storage.Escape(item.id))
    end
    bumpContainer(item.containerId)
    return item, quantity
end

function requestResult(requestId, kind)
    local row = Storage.Row("SELECT kind, result FROM liferp_requests WHERE id = " .. Storage.Escape(requestId))
    if not row then return nil end
    if row.kind ~= kind then
        return U.Err("request_conflict", "That request id was already used for another operation.")
    end
    return U.Ok(Storage.JsonDecode(row.result, {}))
end

function storeRequest(requestId, kind, actor, characterId, result)
    Storage.Query(string.format(
        "INSERT OR IGNORE INTO liferp_requests(id, kind, actor, character_id, result, created_at) VALUES(%s, %s, %s, %s, %s, %d)",
        Storage.Escape(requestId), Storage.Escape(kind), Storage.Escape(actorLabel(actor)),
        Storage.Escape(characterId), Storage.Escape(Storage.JsonEncode(result)), now()
    ))
end

function notifyCharacter(characterId)
    local players = Core.Service("Players")
    if not players or not players.GetPlayerByCharacterId then return end
    local ply = players.GetPlayerByCharacterId(characterId)
    if IsValid(ply) then
        local ok, state = pcall(snapshot, characterId)
        if not ok then
            Core.Diagnostics.Report("Inventory", "snapshot_push_failed", tostring(state))
            Core.Push(ply, "inventory.changed", {})
            return
        end
        Core.Push(ply, "inventory.changed", state)
    end
end

function notifyItemOwner(item)
    if item and item.characterId then notifyCharacter(item.characterId) end
end

function findWeaponByInstance(ply, instanceId)
    if not IsValid(ply) then return nil end
    for _, weapon in ipairs(ply:GetWeapons()) do
        if IsValid(weapon) and weapon.LifeRPInstanceId == instanceId then return weapon end
    end
    return nil
end

function adapterFor(item, def)
    local adapterId = (def and def.adapter) or (item.metadata and item.metadata.adapter) or ""
    if adapterId == "" then adapterId = "swep" end
    return adapters[adapterId], adapterId
end

function weaponClassFor(item, def)
    local class = def and def.weapon_class or nil
    if type(class) ~= "string" or class == "" then
        class = item.metadata and item.metadata.weapon_class
    end
    return class
end

function stripItemWeapon(ply, item)
    if not IsValid(ply) then return end
    local weapon = findWeaponByInstance(ply, item.id)
    if IsValid(weapon) then
        weapon.LifeRPInstanceId = nil
        weapon:SetNWString("LifeRP.ItemInstance", "")
        weapon:Remove()
        return
    end
    local def = definition(item.definitionId)
    local class = weaponClassFor(item, def)
    if class and class ~= "" and ply:HasWeapon(class) then
        ply:StripWeapon(class)
    end
end

function linkWeapon(ply, item, weapon)
    if not IsValid(weapon) then return end
    weapon.LifeRPInstanceId = item.id
    weapon:SetNWString("LifeRP.ItemInstance", item.id)
end
