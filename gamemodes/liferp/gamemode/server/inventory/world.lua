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
local CatalogInternal = LifeRP.Internal.Catalog

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local World = LifeRP.Core.Extend("inventory").To("world")
local Shared = World.Category().Shared

local LOCATION = Enums.InventoryLocation
local POCKET_DEFINITION = "pocket"
local groundPurged = false
local WORLD_ITEM_CLASS = "liferp_item"
local SHIPMENT_CLASS = "liferp_shipment"
local ENTITY_META_KEY = "entity"
local NW_ITEM_INSTANCE = "LifeRP.ItemInstance"
local NW_ITEM_NAME = "LifeRP.ItemName"
local KIND_STRING = "string"
local KIND_NUMBER = "number"
local KIND_BOOL = "bool"
local KIND_VECTOR = "vector"
local KIND_ANGLE = "angle"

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
    local range = LifeRP.Config.Get("inventory.drop_range")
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

local function isReservedNwKey(key)
    return key == NW_ITEM_INSTANCE or key == NW_ITEM_NAME
end

local function encodeNetworkValue(value)
    if isvector(value) then
        return { kind = KIND_VECTOR, value = { x = value.x, y = value.y, z = value.z } }
    end
    if isangle(value) then
        return { kind = KIND_ANGLE, value = { p = value.p, y = value.y, r = value.r } }
    end
    -- Entity handles cannot survive JSON or a later respawn.
    if isentity(value) then return nil end
    local kind = type(value)
    if kind == "string" then return { kind = KIND_STRING, value = value } end
    if kind == "number" then return { kind = KIND_NUMBER, value = value } end
    if kind == "boolean" then return { kind = KIND_BOOL, value = value } end
    return nil
end

local function decodeNetworkValue(entry)
    if type(entry) ~= "table" then return nil end
    local kind = entry.kind
    local value = entry.value
    if kind == KIND_STRING and type(value) == "string" then return value end
    if kind == KIND_NUMBER and type(value) == "number" then return value end
    if kind == KIND_BOOL and type(value) == "boolean" then return value end
    if kind == KIND_VECTOR and type(value) == "table" then
        local x = tonumber(value.x) or 0
        local y = tonumber(value.y) or 0
        local z = tonumber(value.z) or 0
        return Vector(x, y, z)
    end
    if kind == KIND_ANGLE and type(value) == "table" then
        local p = tonumber(value.p) or 0
        local yaw = tonumber(value.y) or 0
        local r = tonumber(value.r) or 0
        return Angle(p, yaw, r)
    end
    return nil
end

local function encodeVarTable(source, skipReserved)
    local encoded = {}
    if type(source) ~= "table" then return encoded end
    for key, value in pairs(source) do
        if type(key) == "string" and key ~= "" and not (skipReserved and isReservedNwKey(key)) then
            local packed = encodeNetworkValue(value)
            if packed then encoded[key] = packed end
        end
    end
    return encoded
end

local function captureEntityState(entity)
    if not IsValid(entity) then return nil end
    local network = {}
    local ok, vars = pcall(entity.GetNetworkVars, entity)
    if ok then network = encodeVarTable(vars, false) end
    local nw = {}
    -- GetNWVarTable is the NW/SetNW* store. NW2 is intentionally ignored.
    local ok, vars = pcall(entity.GetNWVarTable, entity)
    if ok then nw = encodeVarTable(vars, true) end
    return {
        class = entity:GetClass(),
        model = entity:GetModel() or "",
        skin = entity:GetSkin() or 0,
        network = network,
        nw = nw,
    }
end

local function entitySnapshotOf(item)
    local metadata = item and item.metadata
    if type(metadata) ~= "table" then return nil end
    local snapshot = metadata[ENTITY_META_KEY]
    if type(snapshot) ~= "table" then return nil end
    if type(snapshot.class) ~= "string" or snapshot.class == "" then return nil end
    return snapshot
end

local function applyNwValue(entity, key, decoded, kind)
    if kind == KIND_STRING then
        entity:SetNWString(key, decoded)
        return
    end
    if kind == KIND_BOOL then
        entity:SetNWBool(key, decoded)
        return
    end
    if kind == KIND_VECTOR then
        entity:SetNWVector(key, decoded)
        return
    end
    if kind == KIND_ANGLE then
        entity:SetNWAngle(key, decoded)
        return
    end
    if kind ~= KIND_NUMBER then return end
    if decoded == math.floor(decoded) then
        entity:SetNWInt(key, decoded)
        return
    end
    entity:SetNWFloat(key, decoded)
end

local function applyEntityState(entity, snapshot)
    if not IsValid(entity) or type(snapshot) ~= "table" then return end
    if type(snapshot.model) == "string" and snapshot.model ~= "" and entity.SetModel then
        entity:SetModel(snapshot.model)
    end
    if snapshot.skin ~= nil and entity.SetSkin then
        entity:SetSkin(tonumber(snapshot.skin) or 0)
    end

    local network = {}
    if type(snapshot.network) == "table" then
        for key, entry in pairs(snapshot.network) do
            local decoded = decodeNetworkValue(entry)
            if decoded ~= nil then network[key] = decoded end
        end
    end
    -- RestoreNetworkVars is optional on GMod entities; NetworkVar still generates Set<Name>.
    local ok, err = pcall(entity.RestoreNetworkVars, entity, network)
    if not ok then
        for key, value in pairs(network) do
            local setterOk, setterErr = pcall(entity["Set" .. key], entity, value)
            if not setterOk then
                Core.Diagnostics.Report("Inventory", "networkvar_restore_failed", tostring(setterErr or err))
            end
        end
    end

    if type(snapshot.nw) ~= "table" then return end
    for key, entry in pairs(snapshot.nw) do
        if type(key) == "string" and not isReservedNwKey(key) then
            local decoded = decodeNetworkValue(entry)
            if decoded ~= nil then
                local ok, err, captured = Core.Diagnostics.Capture(applyNwValue, entity, key, decoded, entry.kind)
                if not ok then Core.Diagnostics.ReportCaptured("Inventory", "nw_restore_failed", captured, "NW restore of key " .. tostring(key) .. " raised: " .. Core.Diagnostics.ErrorText(captured.error), { key = key, expected = "applyNwValue applies the decoded NW value", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
            end
        end
    end
end

local function worldClassOf(item)
    local snapshot = entitySnapshotOf(item)
    if snapshot and snapshot.class ~= "" then return snapshot.class end
    return WORLD_ITEM_CLASS
end

local function findWorldEntity(item)
    local existing = Shared.worldEntities[item.id]
    if IsValid(existing) then return existing end
    local className = worldClassOf(item)
    for _, ent in ipairs(ents.FindByClass(className)) do
        if IsValid(ent) and ent.LifeRPInstanceId == item.id then
            Shared.worldEntities[item.id] = ent
            return ent
        end
    end
    if className ~= WORLD_ITEM_CLASS then
        for _, ent in ipairs(ents.FindByClass(WORLD_ITEM_CLASS)) do
            if IsValid(ent) and ent.LifeRPInstanceId == item.id then
                Shared.worldEntities[item.id] = ent
                return ent
            end
        end
    end
    return nil
end

local function countWorldEntities()
    local count = 0
    local seen = {}
    for _, ent in ipairs(ents.FindByClass(WORLD_ITEM_CLASS)) do
        if IsValid(ent) then
            count = count + 1
            seen[ent] = true
        end
    end
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and not seen[ent] and ent.LifeRPInstanceId and not ent:IsWeapon() and not ent:IsPlayer() then
            count = count + 1
        end
    end
    return count
end

local function spawnWorldEntity(item)
    local existing = findWorldEntity(item)
    if IsValid(existing) then return existing end

    if countWorldEntities() >= LifeRP.Config.Get("inventory.max_world_items") then
        Core.Diagnostics.Report("Inventory", "world_entity_limit", "World item capacity reached; pending operations will retry.")
        return nil
    end

    local def = Shared.definition(item.definitionId)
    local snapshot = entitySnapshotOf(item)
    local className = snapshot and snapshot.class or WORLD_ITEM_CLASS
    local ent = ents.Create(className)
    if not IsValid(ent) then
        Core.Diagnostics.Report("Inventory", "world_entity_create_failed", tostring(className) .. " is not registered")
        return nil
    end

    ent.LifeRPInstanceId = item.id
    ent.LifeRPItemName = def and def.name or "Unknown item"
    ent:SetPos(Vector(item.worldX or 0, item.worldY or 0, item.worldZ or 0))
    ent:SetAngles(Angle(0, item.worldAng or 0, 0))
    if snapshot and type(snapshot.model) == "string" and snapshot.model ~= "" then
        ent:SetModel(snapshot.model)
    else
        ent:SetModel(Shared.itemModel(def))
    end
    ent:Spawn()
    ent:Activate()
    if snapshot then applyEntityState(ent, snapshot) end
    if className == WORLD_ITEM_CLASS then
        ent:SetNWString(NW_ITEM_INSTANCE, item.id)
        ent:SetNWString(NW_ITEM_NAME, ent.LifeRPItemName)
    end
    Shared.configureWorldEntity(ent, item)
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
            local ok, err, captured = false, "reconcile unavailable", nil
            if reconcile then ok, err, captured = Core.Diagnostics.Capture(reconcile, operation) end
            if not ok then
                if captured then
                    Core.Diagnostics.ReportCaptured("Inventory", "drop_reconcile_failed", captured,
                        "drop reconcile for request " .. tostring(requestId) .. " raised: " .. Core.Diagnostics.ErrorText(captured.error), {
                            requestId = requestId,
                            expected = "Shared.ReconcileOperation completes the pending drop operation",
                            found = Core.Diagnostics.ErrorText(captured.error),
                            error = captured.error,
                        })
                else
                    Core.Diagnostics.Report("Inventory", "drop_reconcile_failed",
                        "drop operation " .. tostring(requestId) .. " has no ReconcileOperation available", {
                            requestId = requestId,
                            expected = "Shared.ReconcileOperation is set before a pending drop is reconciled",
                            found = "nil",
                        })
                end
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
    if countWorldEntities() >= LifeRP.Config.Get("inventory.max_world_items") then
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
            local ok, err, captured = Core.Diagnostics.Capture(reconcile, operationRow(requestId))
            if not ok then Core.Diagnostics.ReportCaptured("Inventory", "drop_reconcile_failed", captured, "drop reconcile for request " .. tostring(requestId) .. " raised: " .. Core.Diagnostics.ErrorText(captured.error), { requestId = requestId, expected = "Shared.ReconcileOperation completes the pending drop operation", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
        end
        return U.Err("world_spawn_failed", "The world item could not be created; it will be retried.")
    end

    local ok, err, captured = Core.Diagnostics.Capture(finalizeDrop, requestId, characterId, dropId, {
        x = position.x, y = position.y, z = position.z, ang = ply:EyeAngles().y,
    }, entity)
    if not ok then
        Core.Diagnostics.ReportCaptured("Inventory", "drop_finalize_failed", captured,
            "drop finalize for request " .. tostring(requestId) .. " raised: " .. Core.Diagnostics.ErrorText(captured.error), {
                requestId = requestId,
                itemId = dropId,
                expected = "finalizeDrop spawns the world item and marks the operation done",
                found = Core.Diagnostics.ErrorText(captured.error),
                error = captured.error,
            })
        return U.Err("operation_pending", "The drop is pending reconciliation.")
    end

    local dropped = Shared.toItem(Shared.itemRow(dropId))
    if dropped then Shared.mergeNearbyBatches(dropped) end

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
                local ok, err, captured = Core.Diagnostics.Capture(reconcile, operation)
                if not ok then Core.Diagnostics.ReportCaptured("Inventory", "pickup_reconcile_failed", captured, "pickup reconcile for request " .. tostring(requestId) .. " raised: " .. Core.Diagnostics.ErrorText(captured.error), { requestId = requestId, expected = "Shared.ReconcileOperation completes the pending pickup operation", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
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

    local range = LifeRP.Config.Get("inventory.pickup_range")
    local entity = Shared.worldEntities[item.id]
    if not IsValid(entity) then entity = findWorldEntity(item) end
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

    local ok, err, captured = Core.Diagnostics.Capture(function()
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
                    "UPDATE liferp_items SET location = %s, character_id = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, world_x = NULL, world_y = NULL, "
                        .. "world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, "
                        .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                    Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(characterId), Shared.Storage.Escape(liveRow.id), rect.x, rect.y,
                    rotated and current.h or current.w, rotated and current.w or current.h, rotated and 1 or 0,
                    Shared.now(), Shared.Storage.Escape(current.id)
                ))
            else
                Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                    .. ", character_id = " .. Shared.Storage.Escape(characterId)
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
        Core.Diagnostics.ReportCaptured("Inventory", "pickup_finalize_failed", captured, "pickup finalize raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "pickup closure completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error })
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

local function storePlacedEntity(ply, characterId, pocket, entity)
    local definitionId = entity.LifeRPItemDefinition
    local def = definitionId and Shared.definition(definitionId)
    if not def or not CatalogInternal.CanStorePlacedEntity(def) then
        Shared.throw("item_not_found", "That entity has no inventory item.")
    end
    if entity.LifeRPCharacterId ~= characterId then
        Shared.throw("not_owner", "Only its owner can store that entity.")
    end
    if entity.Cooking then
        Shared.throw("busy", "Wait until it finishes before storing it.")
    end
    if entity.MaxUses and entity.UsesLeft and entity.UsesLeft < entity.MaxUses then
        Shared.throw("item_used", "That item has already been used.")
    end

    local width = math.max(1, tonumber(def.width) or 1)
    local height = math.max(1, tonumber(def.height) or 1)
    local rows = Shared.rowsToItems(Shared.gridItems(pocket.id))
    local rect, rotated = Shared.freeRect(pocket, rows, width, height, nil)
    if not rect then return U.Err("inventory_full", "Your pocket has no space for that item.") end

    local itemId
    Shared.Storage.Transaction(function()
        itemId = Shared.insertItemTx(characterId, def, 1, LOCATION.GRID, {
            containerId = pocket.id,
            x = rect.x,
            y = rect.y,
            w = rotated and height or width,
            h = rotated and width or height,
            rotated = rotated,
        })
        Shared.bumpContainer(pocket.id)
    end)
    entity:Remove()
    Shared.notifyCharacter(characterId)
    Core.Notify(ply, (def.name or "Item") .. " pocketed.", "success")
    return U.Ok({ itemId = itemId, containerId = pocket.id })
end

local function pocketStore(ply)
    if not IsValid(ply) or not ply:Alive() then return U.Err("invalid_actor", "Invalid player.") end
    local characterId, pocket = pocketRowFor(ply)
    if not pocket then return U.Err("not_pocket", "Equip your pocket first.") end
    -- Trace the aim vector explicitly so the aimed item is found even when it
    -- overlaps other geometry or sits against the player.
    local range = LifeRP.Config.Get("inventory.pickup_range")
    local eye = ply:EyePos()
    local trace = util.TraceLine({
        start = eye,
        endpos = eye + ply:GetAimVector() * (range + 32),
        mask = MASK_ALL,
        filter = ply,
    })
    local entity = trace.Entity
    if IsValid(entity) and entity.LifeRPItemDefinition then
        local result = U.Try(function()
            return storePlacedEntity(ply, characterId, pocket, entity)
        end)
        if not result.ok then
            Core.Notify(ply, result.error.message or "Could not pocket that item.", "error")
        end
        return result
    end
    -- Restored pocketed entities keep their original class and inventory id.
    if IsValid(entity) and entity.LifeRPInstanceId then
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
    return U.Err("no_target", "Look at an item on the ground to pocket it.")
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
            local dropped = Shared.toItem(Shared.itemRow(item.id))
            if dropped then Shared.mergeNearbyBatches(dropped) end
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
        if not IsValid(entity) then entity = findWorldEntity(item) end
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
                    "UPDATE liferp_items SET location = %s, character_id = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, world_x = NULL, world_y = NULL, "
                        .. "world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, "
                        .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                    Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(characterId), Shared.Storage.Escape(liveRow.id), rect.x, rect.y,
                    rotated and item.h or item.w, rotated and item.w or item.h, rotated and 1 or 0,
                    Shared.now(), Shared.Storage.Escape(item.id)
                ))
            else
                Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                    .. ", character_id = " .. Shared.Storage.Escape(characterId)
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

    local ok, err, captured = Core.Diagnostics.Capture(function()
        local pending = Shared.Storage.Query("SELECT * FROM liferp_operations WHERE status = "
            .. Shared.Storage.Escape(Enums.OperationStatus.PENDING) .. " ORDER BY created_at ASC LIMIT 100")
        for _, operation in ipairs(pending) do
            local opOk, opErr, opCaptured = Core.Diagnostics.Capture(reconcileOperation, operation)
            if not opOk then
                Core.Diagnostics.ReportCaptured("Inventory", "operation_reconcile_failed", opCaptured, "reconcile of operation " .. tostring(operation.id) .. " raised: " .. Core.Diagnostics.ErrorText(opCaptured.error), { operationId = operation.id, expected = "reconcileOperation completes one pending operation", found = Core.Diagnostics.ErrorText(opCaptured.error), error = opCaptured.error })
                local retryOk, _, retryCaptured = Core.Diagnostics.Capture(updateOperation, operation.id,
                    Enums.OperationStatus.PENDING, "Reconciliation failed; will retry.")
                if not retryOk then
                    Core.Diagnostics.ReportCaptured("Inventory", "operation_retry_mark_failed", retryCaptured,
                        "could not mark operation " .. tostring(operation.id) .. " PENDING for retry: "
                            .. Core.Diagnostics.ErrorText(retryCaptured.error), {
                            operationId = operation.id,
                            expected = "updateOperation writes the PENDING retry marker for the failed operation",
                            error = retryCaptured.error,
                        })
                end
            end
        end

        local map = game.GetMap()
        -- Ground items are session-only (AGENTS.md §6.2): the first reconcile after
        -- boot deletes every world row; a paid, unclaimed shipment is the only
        -- exception and goes to its buyer's recovery instead of being deleted.
        if not groundPurged then
            groundPurged = true
            local worldItems = Shared.Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Shared.Storage.Escape(LOCATION.WORLD))
            for _, row in ipairs(worldItems) do
                local item = Shared.toItem(row)
                local entity = Shared.worldEntities[item.id]
                if IsValid(entity) then
                    entity._lrpRemoving = true
                    Shared.worldEntities[item.id] = nil
                    entity:Remove()
                end
                if Shared.isShipment(item) then
                    Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                        .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, world_x = NULL, world_y = NULL, world_z = NULL, "
                        .. "world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, revision = revision + 1, "
                        .. "updated_at = " .. Shared.now() .. " WHERE id = " .. Shared.Storage.Escape(item.id))
                else
                    Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
                end
                Shared.notifyCharacter(item.characterId)
            end
        else
            local worldItems = Shared.Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Shared.Storage.Escape(LOCATION.WORLD)
                .. " AND world_map <> " .. Shared.Storage.Escape(map))
            for _, row in ipairs(worldItems) do
                local item = Shared.toItem(row)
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
            end
        end

        local seen = {}
        local candidates = ents.GetAll()
        for _, ent in ipairs(candidates) do
            if IsValid(ent) and ent.LifeRPInstanceId and not ent:IsWeapon() and not ent:IsPlayer() then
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
        Core.Diagnostics.ReportCaptured("Inventory", "reconcile_failed", captured, "inventory reconciliation raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "reconciliation closure completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error })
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
    -- Ground entities are session-only: a removed entity is not recreated.
    Shared.worldEntities[instanceId] = nil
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
Shared.countWorldEntities = countWorldEntities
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
Shared.CaptureEntityState = captureEntityState
Shared.ApplyEntityState = applyEntityState

-- =========================================================================================================
-- Registration
-- =========================================================================================================

World.Api("Drop", dropApi)

World.Start(function()
    World.Hook("EntityRemoved", function(ent)
        -- EntityRemoved runs after the entity is already invalid, so read the Lua fields directly.
        if not ent or not ent.LifeRPInstanceId or ent._lrpRemoving then return end
        if ent:IsWeapon() then return end
        if ent:GetClass() == WORLD_ITEM_CLASS or ent:GetClass() == SHIPMENT_CLASS then return end
        onWorldEntityRemoved(ent.LifeRPInstanceId)
    end)

    World.Action("inventory.drop", function(ply, data)
        return dropApi(ply, data.itemId, data.quantity, data.requestId)
    end, { rate = { max = 8, window = 10 } })

    World.Action("admin.reconcile", function(ply)
        return function(done)
            A.Check(ply, Enums.Privilege.INVENTORY_REPAIR, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to reconcile inventory.")) return end
                local result = reconcile()
                LifeRP.Admin.Audit(ply, "inventory.reconcile", nil, { ok = result.ok })
                done(result)
            end)
        end
    end, { rate = { max = 2, window = 30 } })
end)
