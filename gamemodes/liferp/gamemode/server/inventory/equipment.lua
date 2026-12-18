-- =========================================================================================================
-- LifeRP / server/inventory/equipment.lua
-- Equipment sync, placement planning and attached-container handling.
-- =========================================================================================================

function syncEquipment(ply)
    if not IsValid(ply) then return false end
    local characterId = currentCharacter(ply)
    if characterId then ensureCharacterContainers(characterId) end
    local rows = rowsToItems(equipmentItems(characterId))
    local expected = {}
    for _, item in ipairs(rows) do expected[item.id] = item end

    for _, weapon in ipairs(ply:GetWeapons()) do
        if IsValid(weapon) and weapon.LifeRPInstanceId then
            if not expected[weapon.LifeRPInstanceId] then
                weapon.LifeRPInstanceId = nil
                weapon:SetNWString("LifeRP.ItemInstance", "")
                weapon:Remove()
            end
        end
    end

    for _, item in ipairs(rows) do
        if not IsValid(findWeaponByInstance(ply, item.id)) then
            local def = definition(item.definitionId)
            local class = weaponClassFor(item, def)
            local contract = adapterFor(item, def)
            if class and class ~= "" and contract and contract.Equip then
                if ply:HasWeapon(class) then ply:StripWeapon(class) end
                local ok, weapon = pcall(contract.Equip, ply, item, def)
                if ok and IsValid(weapon) then
                    linkWeapon(ply, item, weapon)
                else
                    Core.Diagnostics.Report("Inventory", "equipment_sync_failed", tostring(weapon))
                end
            elseif class and class ~= "" then
                -- Container-only holders (backpacks) intentionally have no weapon.
                Core.Diagnostics.Report("Inventory", "equipment_adapter_missing", item.definitionId)
            end
        end
    end
    return true
end

-- Lazily creates the pocket container, attached containers for worn holders
-- and the pocket item itself (slot 2 SWEP) for characters created before
-- those existed. Idempotent; called on every snapshot.
function ensureCharacterContainers(characterId)
    ensurePocketContainer(characterId)
    for _, item in ipairs(rowsToItems(equipmentItems(characterId))) do
        if containerDefOf(definition(item.definitionId)) then ensureAttachedContainer(characterId, item.id) end
    end
    local existing = Storage.Row("SELECT id, location FROM liferp_items WHERE character_id = " .. Storage.Escape(characterId)
        .. " AND definition_id = " .. Storage.Escape(POCKET_DEFINITION) .. " LIMIT 1")
    if not existing then
        local def = definition(POCKET_DEFINITION)
        if def then
            local instanceId = insertItemTx(characterId, def, 1, LOCATION.EQUIPMENT,
                { containerId = equipmentContainerId(characterId) })
            Storage.Query("UPDATE liferp_items SET slot = " .. Storage.Escape(instanceId)
                .. " WHERE id = " .. Storage.Escape(instanceId))
            local players = Core.Service("Players")
            local ply = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(characterId)
            if IsValid(ply) then pcall(function() syncEquipment(ply) end) end
        end
    elseif existing.location ~= LOCATION.EQUIPMENT then
        -- Self-heal: a stray pocket (bag/world/recovery) goes back to equipped
        -- so the player can never lose inventory access to it.
        Storage.Query(string.format(
            "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = 0, grid_y = 0, "
                .. "slot = %s, revision = revision + 1, updated_at = %d WHERE id = %s",
            Storage.Escape(LOCATION.EQUIPMENT), Storage.Escape(equipmentContainerId(characterId)),
            Storage.Escape(existing.id), now(), Storage.Escape(existing.id)))
        local players = Core.Service("Players")
        local ply = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(characterId)
        if IsValid(ply) then pcall(function() syncEquipment(ply) end) end
    end
end

function choosePlacement(characterId, width, height, excludeId)
    for _, container in ipairs(placementContainers(characterId)) do
        local rows = rowsToItems(gridItems(container.id))
        local rect, rotated = freeRect(container, rows, width, height, excludeId)
        if rect then return container, rect, rotated end
    end
    return nil
end

-- Plans moving every item out of a worn holder's attached container into a
-- target container. Returns nil when there is no attached container, false
-- when the target cannot fit all contents, or the container row, planned
-- moves and the resulting packed rows when everything fits. No query mutates
-- inventory state until the caller commits the whole plan.
function planVacateAttached(characterId, holderItemId, target, initialRows)
    local row = containerRow(characterId, attachedKind(holderItemId))
    local rows = initialRows or rowsToItems(gridItems(target.id))
    if not row then return nil, {}, rows end
    local moves = {}
    for _, item in ipairs(rowsToItems(gridItems(row.id))) do
        local rect, rotated = freeRect(target, rows, item.w, item.h, nil)
        if not rect then return false end
        moves[#moves + 1] = { item = item, rect = rect, rotated = rotated }
        rows[#rows + 1] = { id = item.id, w = rect.w, h = rect.h }
    end
    return row, moves, rows
end

function applyVacateMoves(target, row, moves)
    for _, move in ipairs(moves) do
        Storage.Query(string.format(
            "UPDATE liferp_items SET container_id = %s, grid_x = %d, grid_y = %d, grid_w = %d, grid_h = %d, "
                .. "rotated = %d, revision = revision + 1, updated_at = %d WHERE id = %s",
            Storage.Escape(target.id), move.rect.x, move.rect.y, move.rect.w, move.rect.h,
            move.rotated and 1 or 0, now(), Storage.Escape(move.item.id)
        ))
    end
    if row then Storage.Query("DELETE FROM liferp_containers WHERE id = " .. Storage.Escape(row.id)) end
end

-- Moves every item out of a worn holder's attached container into the bag.
-- Returns false (moving nothing) when the bag cannot hold the contents.
function vacateAttached(characterId, holderItemId)
    local row = containerRow(characterId, attachedKind(holderItemId))
    if not row then return true end
    local target = bagContainer(characterId)
    if not target then return false end
    local contents = rowsToItems(gridItems(row.id))
    if #contents == 0 then
        Storage.Query("DELETE FROM liferp_containers WHERE id = " .. Storage.Escape(row.id))
        return true
    end
    local plannedRow, moves = planVacateAttached(characterId, holderItemId, target)
    if plannedRow == false or not plannedRow then return plannedRow ~= false end
    Storage.Transaction(function()
        applyVacateMoves(target, plannedRow, moves)
        bumpContainer(target.id)
    end)
    return true
end

function itemModel(def)
    local model = def and def.model
    if type(model) == "string" and util.IsValidModel(model) then return model end
    Core.Diagnostics.Report("Inventory", "item_model_missing", tostring(model))
    return "models/props_junk/cardboard_box004a.mdl"
end

function serializeItem(item)
    local def = definition(item.definitionId)
    return {
        id = item.id,
        definitionId = item.definitionId,
        name = def and def.name or "Unknown item",
        category = def and def.category or "Unknown",
        description = def and def.description
            or "Definition missing from active configuration. Restore the item definition or return this instance from the admin panel.",
        model = itemModel(def),
        usable = def and def.usable or ITEM_USE.NONE,
        weaponClass = weaponClassFor(item, def),
        width = item.w,
        height = item.h,
        rotated = item.rotated,
        quantity = item.quantity,
        stackable = def and def.stackable or false,
        maxStack = def and def.max_stack or 1,
        sellPrice = def and def.sell_price or 0,
        sellable = def and def.sellable ~= false,
        enabled = def and def.enabled ~= false,
        location = item.location,
        containerId = item.containerId,
        containerCols = tonumber(def and def.container_cols) or 0,
        containerRows = tonumber(def and def.container_rows) or 0,
        slot = item.slot,
        x = item.location == LOCATION.GRID and item.x or nil,
        y = item.location == LOCATION.GRID and item.y or nil,
    }
end

function serializeContainer(row)
    local holderItemId = attachedHolderId(row.kind)
    local label
    if row.kind == BAG_KIND then
        label = "Bag"
    elseif row.kind == POCKET_KIND then
        label = "Pocket"
    elseif holderItemId then
        local holder = toItem(itemRow(holderItemId))
        local def = holder and definition(holder.definitionId)
        label = (def and def.name) or "Container"
    else
        label = (row.kind:gsub("^%l", string.upper):gsub("_", " "))
    end
    return {
        id = row.id,
        kind = row.kind,
        label = label,
        cols = tonumber(row.cols),
        rows = tonumber(row.rows),
        revision = tonumber(row.revision),
        holderItemId = holderItemId,
    }
end

snapshot = function(characterId)
    ensureCharacterContainers(characterId)
    local bag = bagContainer(characterId)
    local confiscated = confiscatedContainer(characterId)
    if not bag then throw("no_bag", "The character has no bag container.") end

    local containers = {}
    local items = {}
    for _, row in ipairs(accessibleContainers(characterId)) do
        containers[#containers + 1] = serializeContainer(row)
        for _, item in ipairs(rowsToItems(gridItems(row.id))) do items[#items + 1] = serializeItem(item) end
    end
    if confiscated then
        for _, item in ipairs(rowsToItems(gridItems(confiscated.id))) do items[#items + 1] = serializeItem(item) end
    end

    local equipment = {}
    for _, item in ipairs(rowsToItems(equipmentItems(characterId))) do
        local serialized = serializeItem(item)
        serialized.location = LOCATION.EQUIPMENT
        equipment[#equipment + 1] = serialized
    end

    local recovery = {}
    local recoveryRows = Storage.Query("SELECT * FROM liferp_items WHERE character_id = " .. Storage.Escape(characterId)
        .. " AND location = " .. Storage.Escape(LOCATION.RECOVERY))
    for _, item in ipairs(rowsToItems(recoveryRows)) do recovery[#recovery + 1] = serializeItem(item) end

    return {
        bag = { id = bag.id, cols = tonumber(bag.cols), rows = tonumber(bag.rows), revision = tonumber(bag.revision) },
        confiscated = confiscated and {
            id = confiscated.id, cols = tonumber(confiscated.cols), rows = tonumber(confiscated.rows), revision = tonumber(confiscated.revision),
        } or nil,
        containers = containers,
        items = items,
        equipment = equipment,
        recovery = recovery,
    }
end

