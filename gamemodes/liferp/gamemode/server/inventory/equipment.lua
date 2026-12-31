-- =========================================================================================================
-- LifeRP / server/inventory/equipment.lua
-- Equipment handling for the inventory category: equip/unequip, weapon sync,
-- attached containers, item serialization and the character snapshot.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local CatalogInternal = LifeRP.Internal.Catalog

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Equipment = LifeRP.Core.Extend("inventory").To("equipment")
local Shared = Equipment.Category().Shared

local LOCATION = Enums.InventoryLocation
local POCKET_DEFINITION = "pocket"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function syncEquipment(ply)
    if not IsValid(ply) then return false end
    local characterId = Shared.currentCharacter(ply)
    if characterId then Shared.ensureCharacterContainers(characterId) end
    local rows = Shared.rowsToItems(Shared.equipmentItems(characterId))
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
        if not IsValid(Shared.findWeaponByInstance(ply, item.id)) then
            local def = Shared.definition(item.definitionId)
            local class = Shared.weaponClassFor(item, def)
            local contract = Shared.adapterFor(item, def)
            if class and class ~= "" and contract and contract.Equip then
                if ply:HasWeapon(class) then ply:StripWeapon(class) end
                local ok, weapon = pcall(contract.Equip, ply, item, def)
                if ok and IsValid(weapon) then
                    Shared.linkWeapon(ply, item, weapon)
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
local function ensureCharacterContainers(characterId)
    Shared.ensurePocketContainer(characterId)
    for _, item in ipairs(Shared.rowsToItems(Shared.equipmentItems(characterId))) do
        if Shared.containerDefOf(Shared.definition(item.definitionId)) then Shared.ensureAttachedContainer(characterId, item.id) end
    end
    local existing = Shared.Storage.Row("SELECT id, location FROM liferp_items WHERE character_id = " .. Shared.Storage.Escape(characterId)
        .. " AND definition_id = " .. Shared.Storage.Escape(POCKET_DEFINITION) .. " LIMIT 1")
    if not existing then
        local def = Shared.definition(POCKET_DEFINITION)
        if def then
            local instanceId = Shared.insertItemTx(characterId, def, 1, LOCATION.EQUIPMENT,
                { containerId = Shared.equipmentContainerId(characterId) })
            Shared.Storage.Query("UPDATE liferp_items SET slot = " .. Shared.Storage.Escape(instanceId)
                .. " WHERE id = " .. Shared.Storage.Escape(instanceId))
            local players = Core.Service("Players")
            local ply = players.GetPlayerByCharacterId(characterId)
            if ply then
                local ok, err, captured = Core.Diagnostics.Capture(syncEquipment, ply)
                if not ok then Core.Diagnostics.ReportCaptured("Inventory", "equipment_sync_failed", captured, "equipment sync raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "syncEquipment(ply) completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
            end
        end
    elseif existing.location ~= LOCATION.EQUIPMENT then
        -- Self-heal: a stray pocket (bag/world/recovery) goes back to equipped
        -- so the player can never lose inventory access to it.
        Shared.Storage.Query(string.format(
            "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = 0, grid_y = 0, "
                .. "slot = %s, revision = revision + 1, updated_at = %d WHERE id = %s",
            Shared.Storage.Escape(LOCATION.EQUIPMENT), Shared.Storage.Escape(Shared.equipmentContainerId(characterId)),
            Shared.Storage.Escape(existing.id), Shared.now(), Shared.Storage.Escape(existing.id)))
        local players = Core.Service("Players")
        local ply = players.GetPlayerByCharacterId(characterId)
        if ply then
            local ok, err, captured = Core.Diagnostics.Capture(syncEquipment, ply)
            if not ok then Core.Diagnostics.ReportCaptured("Inventory", "equipment_sync_failed", captured, "equipment sync raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "syncEquipment(ply) completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
        end
    end
end

local function choosePlacement(characterId, width, height, excludeId)
    for _, container in ipairs(Shared.placementContainers(characterId)) do
        local rows = Shared.rowsToItems(Shared.gridItems(container.id))
        local rect, rotated = Shared.freeRect(container, rows, width, height, excludeId)
        if rect then return container, rect, rotated end
    end
    return nil
end

-- Plans moving every item out of a worn holder's attached container into a
-- target container. Returns nil when there is no attached container, false
-- when the target cannot fit all contents, or the container row, planned
-- moves and the resulting packed rows when everything fits. No query mutates
-- inventory state until the caller commits the whole plan.
local function planVacateAttached(characterId, holderItemId, target, initialRows)
    local row = Shared.containerRow(characterId, Shared.attachedKind(holderItemId))
    local rows = initialRows or Shared.rowsToItems(Shared.gridItems(target.id))
    if not row then return nil, {}, rows end
    local moves = {}
    for _, item in ipairs(Shared.rowsToItems(Shared.gridItems(row.id))) do
        local rect, rotated = Shared.freeRect(target, rows, item.w, item.h, nil)
        if not rect then return false end
        moves[#moves + 1] = { item = item, rect = rect, rotated = rotated }
        rows[#rows + 1] = { id = item.id, w = rect.w, h = rect.h }
    end
    return row, moves, rows
end

local function applyVacateMoves(target, row, moves)
    for _, move in ipairs(moves) do
        Shared.Storage.Query(string.format(
            "UPDATE liferp_items SET container_id = %s, grid_x = %d, grid_y = %d, grid_w = %d, grid_h = %d, "
                .. "rotated = %d, revision = revision + 1, updated_at = %d WHERE id = %s",
            Shared.Storage.Escape(target.id), move.rect.x, move.rect.y, move.rect.w, move.rect.h,
            move.rotated and 1 or 0, Shared.now(), Shared.Storage.Escape(move.item.id)
        ))
    end
    if row then Shared.Storage.Query("DELETE FROM liferp_containers WHERE id = " .. Shared.Storage.Escape(row.id)) end
end

-- Moves every item out of a worn holder's attached container into the bag.
-- Returns false (moving nothing) when the bag cannot hold the contents.
local function vacateAttached(characterId, holderItemId)
    local row = Shared.containerRow(characterId, Shared.attachedKind(holderItemId))
    if not row then return true end
    local target = Shared.bagContainer(characterId)
    if not target then return false end
    local contents = Shared.rowsToItems(Shared.gridItems(row.id))
    if #contents == 0 then
        Shared.Storage.Query("DELETE FROM liferp_containers WHERE id = " .. Shared.Storage.Escape(row.id))
        return true
    end
    local plannedRow, moves = planVacateAttached(characterId, holderItemId, target)
    if plannedRow == false or not plannedRow then return plannedRow ~= false end
    Shared.Storage.Transaction(function()
        applyVacateMoves(target, plannedRow, moves)
        Shared.bumpContainer(target.id)
    end)
    return true
end

local function serializeItem(item)
    local def = Shared.definition(item.definitionId)
    return {
        id = item.id,
        definitionId = item.definitionId,
        name = def and def.name or "Unknown item",
        category = def and def.category or "Unknown",
        description = def and def.description
            or "Definition missing from active configuration. Restore the item definition or return this instance from the admin panel.",
        model = Shared.itemModel(def),
        canUse = CatalogInternal.CanUseItem(def),
        weaponClass = Shared.weaponClassFor(item, def),
        width = item.w,
        height = item.h,
        rotated = item.rotated,
        quantity = item.quantity,
        stackable = Shared.isStackable(def),
        maxStack = Shared.maxStack(def),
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

local function serializeContainer(row)
    local holderItemId = Shared.attachedHolderId(row.kind)
    local label
    if row.kind == Shared.BAG_KIND then
        label = "Bag"
    elseif row.kind == Shared.POCKET_KIND then
        label = "Pocket"
    elseif holderItemId then
        local holder = Shared.toItem(Shared.itemRow(holderItemId))
        local def = holder and Shared.definition(holder.definitionId)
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

local function snapshot(characterId)
    ensureCharacterContainers(characterId)
    local bag = Shared.bagContainer(characterId)
    local confiscated = Shared.confiscatedContainer(characterId)
    if not bag then Shared.throw("no_bag", "The character has no bag container.") end

    local containers = {}
    local items = {}
    for _, row in ipairs(Shared.accessibleContainers(characterId)) do
        containers[#containers + 1] = serializeContainer(row)
        for _, item in ipairs(Shared.rowsToItems(Shared.gridItems(row.id))) do items[#items + 1] = serializeItem(item) end
    end
    if confiscated then
        for _, item in ipairs(Shared.rowsToItems(Shared.gridItems(confiscated.id))) do items[#items + 1] = serializeItem(item) end
    end

    local equipment = {}
    for _, item in ipairs(Shared.rowsToItems(Shared.equipmentItems(characterId))) do
        local serialized = serializeItem(item)
        serialized.location = LOCATION.EQUIPMENT
        equipment[#equipment + 1] = serialized
    end

    local recovery = {}
    local recoveryRows = Shared.Storage.Query("SELECT * FROM liferp_items WHERE character_id = " .. Shared.Storage.Escape(characterId)
        .. " AND location = " .. Shared.Storage.Escape(LOCATION.RECOVERY))
    for _, item in ipairs(Shared.rowsToItems(recoveryRows)) do recovery[#recovery + 1] = serializeItem(item) end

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

local function equipItem(actor, itemId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "inventory.equip")
        if existing then return existing end

        local characterId = Shared.currentCharacter(actor)
        local item = Shared.toItem(Shared.itemRow(itemId))
        if not item or item.characterId ~= characterId then Shared.throw("item_not_found", "The item was not found.") end
        local def = Shared.definition(item.definitionId)
        local class = Shared.weaponClassFor(item, def)
        local isHolder = Shared.containerDefOf(def) ~= nil
        if (not class or class == "") and not isHolder then
            Shared.throw("not_equippable", "That item has no weapon class and grants no container.")
        end
        local contract = Shared.adapterFor(item, def)
        if class and class ~= "" and not contract then Shared.throw("adapter_missing", "This item has no weapon adapter.") end

        if item.location == LOCATION.EQUIPMENT then
            syncEquipment(actor)
            Shared.storeRequest(requestId, "inventory.equip", actor, characterId, { itemId = item.id })
            return U.Ok({ itemId = item.id, alreadyEquipped = true })
        end
        local source = item.location == LOCATION.GRID and Shared.accessibleContainer(characterId, item.containerId)
        if not source then
            Shared.throw("item_unavailable", "The item is not in a carried container.")
        end

        local equipContainer = Shared.equipmentContainerId(characterId)
        if class ~= "" and actor:HasWeapon(class) then Shared.throw("weapon_in_use", "That weapon class is already in use.") end

        -- Weapons used from the inventory are consumed: the item disappears from
        -- the bag/pocket and the SWEP is added to the player's loadout. Items
        -- flagged single_use (credit shop SWEPs) last only for the current life.
        if class ~= "" and item.definitionId ~= POCKET_DEFINITION then
            local playersService = Core.Service("Players")
            local singleUse = type(item.metadata) == "table" and item.metadata.single_use == true
            if not singleUse and playersService and playersService.GetLoadoutWeapons then
                for _, unlocked in ipairs(playersService.GetLoadoutWeapons(characterId)) do
                    if unlocked == class then
                        Shared.throw("already_in_loadout", "That weapon is already in your loadout.")
                    end
                end
            end
            local okGive, weapon = pcall(contract.Equip, actor, item, def)
            if not okGive or not IsValid(weapon) then
                return U.Err("equip_failed", "The weapon adapter rejected the equip: " .. tostring(weapon))
            end
            local okConsume, consumeErr = pcall(function()
                Shared.Storage.Transaction(function()
                    local fresh = Shared.toItem(Shared.itemRow(item.id))
                    if not fresh or fresh.characterId ~= characterId then Shared.throw("item_not_found", "The item was not found.") end
                    if fresh.location ~= LOCATION.GRID or not Shared.accessibleContainer(characterId, fresh.containerId) then
                        Shared.throw("item_unavailable", "The item is not in a carried container.")
                    end
                    if not singleUse and playersService and playersService.AddLoadoutWeapon then
                        playersService.AddLoadoutWeapon(characterId, class)
                    end
                    if fresh.quantity > 1 then
                        Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity - 1"
                            .. ", revision = revision + 1, updated_at = " .. Shared.now()
                            .. " WHERE id = " .. Shared.Storage.Escape(fresh.id))
                    else
                        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(fresh.id))
                    end
                    Shared.bumpContainer(fresh.containerId)
                    Shared.storeRequest(requestId, "inventory.equip", actor, characterId, {
                        itemId = fresh.id, weaponClass = class, loadout = not singleUse, singleUse = singleUse,
                    })
                end)
            end)
            if not okConsume then
                if IsValid(weapon) then weapon:Remove() end
                if U.IsThrown(consumeErr) then error(consumeErr, 0) end
                error(consumeErr, 0)
            end
            weapon.LifeRPLoadoutWeapon = not singleUse
            weapon.LifeRPOneUse = singleUse
            weapon.LifeRPInstanceId = nil
            weapon:SetNWString("LifeRP.ItemInstance", "")
            Shared.notifyCharacter(characterId)
            if singleUse then
                Core.Notify(actor, string.format("Usaste %s (un solo uso).", def.name or class), "success")
            else
                Core.Notify(actor, string.format("%s añadida a tu loadout.", def.name or class), "success")
            end
            return U.Ok({ itemId = item.id, weaponClass = class, loadout = not singleUse, singleUse = singleUse })
        end

        -- A stacked batch stays in the bag; only one weapon is equipped from it.
        local splitFromId = nil
        if Shared.isWeaponBatch(def) and item.quantity > 1 then
            local equippedId
            splitFromId = item.id
            Shared.Storage.Transaction(function()
                Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity - 1"
                    .. ", revision = revision + 1, updated_at = " .. Shared.now()
                    .. " WHERE id = " .. Shared.Storage.Escape(item.id))
                equippedId = Shared.insertItemTx(characterId, def, 1, LOCATION.EQUIPMENT, {
                    containerId = equipContainer,
                })
                Shared.Storage.Query("UPDATE liferp_items SET slot = " .. Shared.Storage.Escape(equippedId)
                    .. " WHERE id = " .. Shared.Storage.Escape(equippedId))
                Shared.bumpContainer(source.id)
            end)
            item = Shared.toItem(Shared.itemRow(equippedId))
        else
            Shared.Storage.Transaction(function()
                Shared.Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, slot = %s, grid_x = NULL, grid_y = NULL, "
                        .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                    Shared.Storage.Escape(LOCATION.EQUIPMENT), Shared.Storage.Escape(equipContainer), Shared.Storage.Escape(item.id),
                    Shared.now(), Shared.Storage.Escape(item.id)
                ))
                Shared.bumpContainer(source.id)
            end)
        end

        if class == "" then
            -- Container-only holder (backpack): wearing it opens its grid.
            Shared.ensureAttachedContainer(characterId, item.id)
            Shared.Storage.Transaction(function()
                Shared.storeRequest(requestId, "inventory.equip", actor, characterId, { itemId = item.id })
            end)
            Shared.notifyCharacter(characterId)
            return U.Ok({ itemId = item.id })
        end

        local ok, weapon = pcall(contract.Equip, actor, item, def)
        if not ok or not IsValid(weapon) then
            local rollbackOk, rollbackErr = pcall(function()
                Shared.Storage.Transaction(function()
                    if splitFromId then
                        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
                        Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity + 1"
                            .. ", revision = revision + 1, updated_at = " .. Shared.now()
                            .. " WHERE id = " .. Shared.Storage.Escape(splitFromId))
                    else
                        Shared.Storage.Query(string.format(
                            "UPDATE liferp_items SET location = %s, container_id = %s, slot = NULL, "
                                .. "grid_x = %d, grid_y = %d, grid_w = %d, grid_h = %d, rotated = %d, "
                                .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                            Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(source.id), tonumber(item.x) or 0,
                            tonumber(item.y) or 0, item.w, item.h, item.rotated and 1 or 0,
                            Shared.now(), Shared.Storage.Escape(item.id)
                        ))
                    end
                    Shared.bumpContainer(source.id)
                end)
            end)
            if not rollbackOk then Core.Diagnostics.Report("Inventory", "equip_rollback_failed", tostring(rollbackErr)) end
            return U.Err("equip_failed", "The weapon adapter rejected the equip: " .. tostring(weapon))
        end

        Shared.linkWeapon(actor, item, weapon)
        Shared.Storage.Transaction(function()
            Shared.storeRequest(requestId, "inventory.equip", actor, characterId, { itemId = item.id })
        end)
        Shared.notifyCharacter(characterId)
        return U.Ok({ itemId = item.id })
    end)
end

local function dropAttachedContents(actor, characterId, holderItemId)
    local row = Shared.containerRow(characterId, Shared.attachedKind(holderItemId))
    if not row then return end
    for _, content in ipairs(Shared.rowsToItems(Shared.gridItems(row.id))) do
        local result = Shared.dropItem(actor, characterId, content.id, content.quantity, Shared.Storage.GenerateId("drop"))
        if not result or not result.ok then
            local err = result and result.error or {}
            Shared.throw(err.code or "drop_failed", err.message or "Could not drop the backpack contents.")
        end
    end
end

local function unequipItem(actor, itemId, requestId, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "inventory.unequip")
        if existing then return existing end

        local characterId = Shared.currentCharacter(actor)
        local item = Shared.toItem(Shared.itemRow(itemId))
        if not item or item.characterId ~= characterId then Shared.throw("item_not_found", "The item was not found.") end
        if item.definitionId == POCKET_DEFINITION then
            Shared.throw("pocket_permanent", "Your pocket cannot be removed.")
        end
        local bag = Shared.bagContainer(characterId)
        if item.location ~= LOCATION.EQUIPMENT then
            if item.location == LOCATION.GRID and Shared.accessibleContainer(characterId, item.containerId) then
                return U.Ok({ itemId = item.id, alreadyInBag = true })
            end
            Shared.throw("item_unavailable", "The item is not equipped.")
        end
        if not bag then Shared.throw("no_bag", "The character has no bag container.") end
        local rows = Shared.rowsToItems(Shared.gridItems(bag.id))
        local holderRow, holderMoves
        if Shared.containerDefOf(Shared.definition(item.definitionId)) then
            if data and data.dropContents then
                dropAttachedContents(actor, characterId, item.id)
            end
            local plannedRow, moves, packedRows = planVacateAttached(characterId, item.id, bag, rows)
            if plannedRow == false then
                Shared.throw("container_full", "The bag has no space for this container and all of its contents.")
            end
            holderRow, holderMoves = plannedRow, moves
            rows = packedRows or rows
        end

        local stackedInto = nil
        if Shared.isWeaponBatch(Shared.definition(item.definitionId)) then
            local max = Shared.maxStack(Shared.definition(item.definitionId))
            for _, carried in ipairs(rows) do
                if carried.definitionId == item.definitionId and carried.quantity < max
                    and carried.w == item.w and carried.h == item.h then
                    stackedInto = carried
                    break
                end
            end
        end

        local rect, rotated = Shared.freeRect(bag, rows, item.w, item.h, nil)
        if not stackedInto and not rect then Shared.throw("inventory_full", "The bag has no space for that item.") end

        Shared.stripItemWeapon(actor, item)

        Shared.Storage.Transaction(function()
            if holderRow then applyVacateMoves(bag, holderRow, holderMoves) end
            if stackedInto then
                Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity + 1"
                    .. ", revision = revision + 1, updated_at = " .. Shared.now()
                    .. " WHERE id = " .. Shared.Storage.Escape(stackedInto.id))
                Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
            else
                Shared.Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, revision = revision + 1, updated_at = %d "
                        .. "WHERE id = %s",
                    Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(bag.id), rect.x, rect.y,
                    rotated and item.h or item.w, rotated and item.w or item.h, rotated and 1 or 0,
                    Shared.now(), Shared.Storage.Escape(item.id)
                ))
            end
            Shared.bumpContainer(bag.id)
            Shared.storeRequest(requestId, "inventory.unequip", actor, characterId, {
                itemId = stackedInto and stackedInto.id or item.id,
                x = rect and rect.x or stackedInto.x,
                y = rect and rect.y or stackedInto.y,
                width = rect and rect.w or item.w,
                height = rect and rect.h or item.h,
            })
        end)

        Shared.notifyCharacter(characterId)
        return U.Ok({
            itemId = stackedInto and stackedInto.id or item.id,
            x = rect and rect.x or (stackedInto and stackedInto.x),
            y = rect and rect.y or (stackedInto and stackedInto.y),
        })
    end)
end

local function snapshotApi(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local characterId = Shared.currentCharacter(actor)
        return U.Ok(snapshot(characterId))
    end)
end

local function syncEquipmentApi(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        if not Shared.currentCharacter(actor) then Shared.throw("no_character", "Select a character first.") end
        syncEquipment(actor)
        return U.Ok(true)
    end)
end

local function sessionCleanup(ply)
    if not IsValid(ply) then return end
    for _, weapon in ipairs(ply:GetWeapons()) do
        if IsValid(weapon) and weapon.LifeRPInstanceId then
            weapon.LifeRPInstanceId = nil
            weapon:SetNWString("LifeRP.ItemInstance", "")
            weapon:Remove()
        end
    end
end

Shared.syncEquipment = syncEquipment
Shared.SyncEquipment = syncEquipment
Shared.ensureCharacterContainers = ensureCharacterContainers
Shared.choosePlacement = choosePlacement
Shared.planVacateAttached = planVacateAttached
Shared.applyVacateMoves = applyVacateMoves
Shared.vacateAttached = vacateAttached
Shared.serializeItem = serializeItem
Shared.serializeContainer = serializeContainer
Shared.snapshot = snapshot
Shared.SnapshotCharacter = snapshot
Shared.SessionCleanup = sessionCleanup

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Equipment.Api("Equip", equipItem)
Equipment.Api("Unequip", unequipItem)
Equipment.Api("Snapshot", snapshotApi)
Equipment.Api("SyncEquipment", syncEquipmentApi)

Equipment.Start(function()
    Equipment.Action("inventory.snapshot", function(ply)
        return snapshotApi(ply)
    end, { rate = { max = 10, window = 10 } })

    Equipment.Action("inventory.equip", function(ply, data)
        return equipItem(ply, data.itemId, data.requestId)
    end, { rate = { max = 10, window = 10 } })

    Equipment.Action("inventory.unequip", function(ply, data)
        return unequipItem(ply, data.itemId, data.requestId, data)
    end, { rate = { max = 10, window = 10 } })
end)
