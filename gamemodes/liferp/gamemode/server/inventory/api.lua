-- =========================================================================================================
-- LifeRP / server/inventory/api.lua
-- Public inventory operations: move, stack, equip, unequip and snapshot.
-- =========================================================================================================

function INVENTORY.Move(actor, request)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if type(request) ~= "table" then return U.Err("invalid_request", "Invalid request.") end
    if not U.ValidateRequestId(request.requestId) then return U.Err("invalid_request", "Invalid request id.") end
    if type(request.itemId) ~= "string" then return U.Err("invalid_request", "Invalid item.") end

    return U.Try(function()
        local existing = requestResult(request.requestId, "inventory.move")
        if existing then return existing end

        local characterId = currentCharacter(actor)
        local item = toItem(itemRow(request.itemId))
        if not item or item.characterId ~= characterId then throw("item_not_found", "The item was not found.") end
        if item.location ~= LOCATION.GRID then throw("item_unavailable", "Unequip the item before moving it.") end
        local source = accessibleContainer(characterId, item.containerId)
        if not source then throw("item_unavailable", "The item is not in a carried container.") end
        local target = source
        if request.containerId ~= nil then
            target = accessibleContainer(characterId, request.containerId)
            if not target then throw("invalid_container", "That container is unavailable.") end
        end

        local quantity = U.ToInt(request.quantity, 1, item.quantity) or item.quantity
        local rotate = request.rotate == true
        local width, height = item.w, item.h
        if rotate then width, height = height, width end
        local rows = rowsToItems(gridItems(target.id))
        local fullMove = quantity >= item.quantity
        local rect, rotated

        if request.x ~= nil or request.y ~= nil then
            local x = U.ToInt(request.x, 0, 15)
            local y = U.ToInt(request.y, 0, 15)
            if x == nil or y == nil then throw("invalid_position", "Invalid grid position.") end
            if not Grid.CanPlace(rows, tonumber(target.cols) or 0, tonumber(target.rows) or 0, x, y, width, height,
                fullMove and source.id == target.id and item.id or nil) then
                throw("grid_full", "That grid area is not free.")
            end
            rect = Grid.Rect(x, y, width, height)
            rotated = rotate
        else
            rect, rotated = freeRect(target, rows, width, height,
                fullMove and source.id == target.id and item.id or nil)
            if not rect then throw("inventory_full", "That container has no space for that move.") end
        end

        if fullMove then
            Storage.Transaction(function()
                Storage.Query(string.format(
                    "UPDATE liferp_items SET container_id = %s, grid_x = %d, grid_y = %d, grid_w = %d, grid_h = %d, rotated = %d, "
                        .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                    Storage.Escape(target.id), rect.x, rect.y, rect.w, rect.h, rotated and 1 or 0, now(), Storage.Escape(item.id)
                ))
                bumpContainer(target.id)
                if source.id ~= target.id then bumpContainer(source.id) end
                storeRequest(request.requestId, "inventory.move", actor, characterId, {
                    itemId = item.id, quantity = quantity, containerId = target.id,
                    x = rect.x, y = rect.y, width = rect.w, height = rect.h,
                })
            end)
            notifyCharacter(characterId)
            return U.Ok({
                itemId = item.id, containerId = target.id,
                x = rect.x, y = rect.y, width = rect.w, height = rect.h, quantity = quantity,
            })
        end

        local newId = Storage.GenerateId("item")
        Storage.Transaction(function()
            Storage.Query("UPDATE liferp_items SET quantity = quantity - " .. quantity
                .. ", revision = revision + 1, updated_at = " .. now() .. " WHERE id = " .. Storage.Escape(item.id))
            Storage.Query(string.format(
                "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, container_id, "
                    .. "grid_x, grid_y, grid_w, grid_h, rotated, revision, metadata, created_at, updated_at) "
                    .. "VALUES(%s, %s, %s, %d, %s, %s, %d, %d, %d, %d, %d, 0, %s, %d, %d)",
                Storage.Escape(newId), Storage.Escape(characterId), Storage.Escape(item.definitionId), quantity,
                Storage.Escape(LOCATION.GRID), Storage.Escape(target.id), rect.x, rect.y, rect.w, rect.h,
                rotated and 1 or 0, Storage.Escape(Storage.JsonEncode(item.metadata)), now(), now()
            ))
            bumpContainer(target.id)
            if source.id ~= target.id then bumpContainer(source.id) end
            storeRequest(request.requestId, "inventory.move", actor, characterId, {
                itemId = newId, quantity = quantity, containerId = target.id,
                x = rect.x, y = rect.y, width = rect.w, height = rect.h,
            })
        end)
        notifyCharacter(characterId)
        return U.Ok({
            itemId = newId, containerId = target.id,
            x = rect.x, y = rect.y, width = rect.w, height = rect.h, quantity = quantity,
        })
    end)
end

function INVENTORY.Stack(actor, itemId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = requestResult(requestId, "inventory.stack")
        if existing then return existing end

        local characterId = currentCharacter(actor)
        local item = toItem(itemRow(itemId))
        if not item or item.characterId ~= characterId then throw("item_not_found", "The item was not found.") end
        local container = item.location == LOCATION.GRID and accessibleContainer(characterId, item.containerId)
        if not container then
            throw("item_unavailable", "The item is not in a carried container.")
        end
        local def = definition(item.definitionId)
        if not def or not def.stackable then throw("not_stackable", "That item cannot be stacked.") end

        local max = maxStack(def)
        local remaining = item.quantity
        local merged = 0

        Storage.Transaction(function()
            local rows = gridItems(container.id)
            for _, row in ipairs(rows) do
                if remaining <= 0 then break end
                local other = toItem(row)
                if other.id ~= item.id and other.definitionId == item.definitionId
                    and other.quantity < max and other.w == item.w and other.h == item.h then
                    local add = math.min(max - other.quantity, remaining)
                    if add > 0 then
                        Storage.Query("UPDATE liferp_items SET quantity = quantity + " .. add
                            .. ", revision = revision + 1, updated_at = " .. now()
                            .. " WHERE id = " .. Storage.Escape(other.id))
                        remaining = remaining - add
                        merged = merged + add
                    end
                end
            end

            if remaining <= 0 then
                Storage.Query("DELETE FROM liferp_items WHERE id = " .. Storage.Escape(item.id))
            else
                Storage.Query("UPDATE liferp_items SET quantity = " .. remaining
                    .. ", revision = revision + 1, updated_at = " .. now()
                    .. " WHERE id = " .. Storage.Escape(item.id))
            end
            bumpContainer(container.id)
            storeRequest(requestId, "inventory.stack", actor, characterId, { itemId = item.id, merged = merged })
        end)

        notifyCharacter(characterId)
        return U.Ok({ itemId = item.id, merged = merged })
    end)
end

function INVENTORY.Equip(actor, itemId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = requestResult(requestId, "inventory.equip")
        if existing then return existing end

        local characterId = currentCharacter(actor)
        local item = toItem(itemRow(itemId))
        if not item or item.characterId ~= characterId then throw("item_not_found", "The item was not found.") end
        local def = definition(item.definitionId)
        local class = weaponClassFor(item, def)
        local isHolder = containerDefOf(def) ~= nil
        if (not class or class == "") and not isHolder then
            throw("not_equippable", "That item has no weapon class and grants no container.")
        end
        local contract = adapterFor(item, def)
        if class and class ~= "" and not contract then throw("adapter_missing", "This item has no weapon adapter.") end

        if item.location == LOCATION.EQUIPMENT then
            syncEquipment(actor)
            storeRequest(requestId, "inventory.equip", actor, characterId, { itemId = item.id })
            return U.Ok({ itemId = item.id, alreadyEquipped = true })
        end
        local source = item.location == LOCATION.GRID and accessibleContainer(characterId, item.containerId)
        if not source then
            throw("item_unavailable", "The item is not in a carried container.")
        end

        local equipContainer = equipmentContainerId(characterId)
        if class ~= "" and actor:HasWeapon(class) then throw("weapon_in_use", "That weapon class is already in use.") end

        Storage.Transaction(function()
            Storage.Query(string.format(
                "UPDATE liferp_items SET location = %s, container_id = %s, slot = %s, grid_x = NULL, grid_y = NULL, "
                    .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                Storage.Escape(LOCATION.EQUIPMENT), Storage.Escape(equipContainer), Storage.Escape(item.id),
                now(), Storage.Escape(item.id)
            ))
            bumpContainer(source.id)
        end)

        if class == "" then
            -- Container-only holder (backpack): wearing it opens its grid.
            ensureAttachedContainer(characterId, item.id)
            Storage.Transaction(function()
                storeRequest(requestId, "inventory.equip", actor, characterId, { itemId = item.id })
            end)
            notifyCharacter(characterId)
            return U.Ok({ itemId = item.id })
        end

        local ok, weapon = pcall(contract.Equip, actor, item, def)
        if not ok or not IsValid(weapon) then
            pcall(function()
                Storage.Transaction(function()
                    Storage.Query(string.format(
                        "UPDATE liferp_items SET location = %s, container_id = %s, slot = NULL, "
                            .. "grid_x = %d, grid_y = %d, grid_w = %d, grid_h = %d, rotated = %d, "
                            .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                        Storage.Escape(LOCATION.GRID), Storage.Escape(source.id), tonumber(item.x) or 0,
                        tonumber(item.y) or 0, item.w, item.h, item.rotated and 1 or 0,
                        now(), Storage.Escape(item.id)
                    ))
                    bumpContainer(source.id)
                end)
            end)
            return U.Err("equip_failed", "The weapon adapter rejected the equip: " .. tostring(weapon))
        end

        linkWeapon(actor, item, weapon)
        Storage.Transaction(function()
            storeRequest(requestId, "inventory.equip", actor, characterId, { itemId = item.id })
        end)
        notifyCharacter(characterId)
        return U.Ok({ itemId = item.id })
    end)
end

function INVENTORY.Unequip(actor, itemId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = requestResult(requestId, "inventory.unequip")
        if existing then return existing end

        local characterId = currentCharacter(actor)
        local item = toItem(itemRow(itemId))
        if not item or item.characterId ~= characterId then throw("item_not_found", "The item was not found.") end
        if item.definitionId == POCKET_DEFINITION then
            throw("pocket_permanent", "Your pocket cannot be removed.")
        end
        local bag = bagContainer(characterId)
        if item.location ~= LOCATION.EQUIPMENT then
            if item.location == LOCATION.GRID and accessibleContainer(characterId, item.containerId) then
                return U.Ok({ itemId = item.id, alreadyInBag = true })
            end
            throw("item_unavailable", "The item is not equipped.")
        end
        if not bag then throw("no_bag", "The character has no bag container.") end
        local rows = rowsToItems(gridItems(bag.id))
        local holderRow, holderMoves
        if containerDefOf(definition(item.definitionId)) then
            local plannedRow, moves, packedRows = planVacateAttached(characterId, item.id, bag, rows)
            if plannedRow == false then
                throw("container_full", "The bag has no space for this container and all of its contents.")
            end
            holderRow, holderMoves = plannedRow, moves
            rows = packedRows or rows
        end

        local rect, rotated = freeRect(bag, rows, item.w, item.h, nil)
        if not rect then throw("inventory_full", "The bag has no space for that item.") end

        stripItemWeapon(actor, item)

        Storage.Transaction(function()
            if holderRow then applyVacateMoves(bag, holderRow, holderMoves) end
            Storage.Query(string.format(
                "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                    .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, revision = revision + 1, updated_at = %d "
                    .. "WHERE id = %s",
                Storage.Escape(LOCATION.GRID), Storage.Escape(bag.id), rect.x, rect.y,
                rotated and item.h or item.w, rotated and item.w or item.h, rotated and 1 or 0,
                now(), Storage.Escape(item.id)
            ))
            bumpContainer(bag.id)
            storeRequest(requestId, "inventory.unequip", actor, characterId, {
                itemId = item.id, x = rect.x, y = rect.y, width = rect.w, height = rect.h,
            })
        end)

        notifyCharacter(characterId)
        return U.Ok({ itemId = item.id, x = rect.x, y = rect.y })
    end)
end

