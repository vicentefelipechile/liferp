-- =========================================================================================================
-- LifeRP / server/inventory/repair.lua
-- Admin repair for the inventory category: search, preview and token-checked
-- commit without SQL, plus item inspection and return-to-bag recovery.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
Enums.Define("RepairTarget", { "auto", "character", "item", "operation" })
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Repair = LifeRP.Core.Extend("inventory").To("repair")
local Shared = Repair.Category().Shared

local LOCATION = Enums.InventoryLocation

local ITEM_FINGERPRINT_FIELDS = {
    "id", "character_id", "definition_id", "quantity", "location", "container_id",
    "grid_x", "grid_y", "grid_w", "grid_h", "rotated", "slot",
    "world_x", "world_y", "world_z", "world_ang", "world_map", "world_entity", "op_id", "revision",
}
local OPERATION_FINGERPRINT_FIELDS = {
    "id", "kind", "character_id", "payload", "status", "error", "created_at", "updated_at",
}
local CONTAINER_FINGERPRINT_FIELDS = { "id", "character_id", "kind", "cols", "rows", "revision" }

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function repairRowString(row, fields)
    local parts = {}
    for _, key in ipairs(fields) do
        local value = row and row[key]
        if value == nil then value = "nil" end
        parts[#parts + 1] = tostring(value)
    end
    return table.concat(parts, "|")
end

local function repairToken(text)
    local ok, hash = pcall(util.SHA1, tostring(text))
    if ok and type(hash) == "string" and #hash == 40 then return hash end
    return string.format("%08x%08x", #text, os.time())
end

local function repairHistory(targetId)
    local rows = Shared.Storage.Query("SELECT ts, actor, action, target, details FROM liferp_audit WHERE target = "
        .. Shared.Storage.Escape(targetId) .. " ORDER BY id DESC LIMIT 10")
    local list = {}
    for _, row in ipairs(rows) do
        list[#list + 1] = {
            timestamp = tonumber(row.ts) or 0,
            actor = tostring(row.actor or ""),
            action = tostring(row.action or ""),
            target = tostring(row.target or ""),
            details = tostring(row.details or ""),
        }
    end
    return list
end

local function repairFindCharacter(characterId)
    return Shared.Storage.Row("SELECT * FROM liferp_characters WHERE id = " .. Shared.Storage.Escape(characterId))
end

local function repairFindItem(itemId)
    return Shared.Storage.Row("SELECT * FROM liferp_items WHERE id = " .. Shared.Storage.Escape(itemId))
end

local function repairNull(value)
    return value == nil or value == "NULL" or value == ""
end

local function repairPreviewItem(itemId)
    local item = repairFindItem(itemId)
    if not item then return U.Err("not_found", "No item instance matches that identifier.") end
    local character = repairFindCharacter(item.character_id)
    local bag = Shared.bagContainer(item.character_id)
    local op = (not repairNull(item.op_id)) and Shared.operationRow(item.op_id) or nil
    local action, canRepair, effect, operationId = "none", false, "", nil
    local location = tostring(item.location or "unknown")
    if not repairNull(item.container_id) then
        location = location .. " / " .. tostring(item.container_id)
    end
    if not repairNull(item.grid_x) then
        location = location .. string.format(" @ (%s,%s)", tostring(item.grid_x), tostring(item.grid_y))
    end
    if not repairNull(item.world_map) then
        location = location .. " on " .. tostring(item.world_map)
    end

    if item.location == LOCATION.TRANSIT or not repairNull(item.op_id) then
        if op and op.status == Enums.OperationStatus.PENDING then
            action = "reconcile"
            operationId = op.id
            canRepair = true
            effect = "Reconcile pending " .. tostring(op.kind) .. " operation " .. tostring(op.id)
                .. "; item " .. tostring(item.id) .. " will be finalized once using its stored payload."
        else
            effect = "Item is in transit without a pending operation; reconcile manually and inspect again."
        end
    elseif item.location == LOCATION.RECOVERY or item.location == LOCATION.WORLD then
        action = "return_to_bag"
        if not bag then
            effect = "The owner has no bag container; automatic return is unavailable."
        else
            local rows = Shared.rowsToItems(Shared.gridItems(bag.id))
            local width = tonumber(item.grid_w) or 1
            local height = tonumber(item.grid_h) or 1
            local rect, rotated = Shared.freeRect(bag, rows, width, height, nil)
            if rect then
                canRepair = true
                effect = string.format("Move %s x%s from %s to owner's bag %s at (%d,%d)%s.",
                    tostring(item.definition_id), tostring(item.quantity), tostring(item.location),
                    tostring(bag.id), rect.x, rect.y, rotated and " rotated" or "")
            else
                effect = "The owner's bag has no free space for this item; free space before repairing."
            end
        end
    elseif item.location == LOCATION.EQUIPMENT then
        effect = "Item is equipped. Use the normal unequip flow; this repair only handles recovery, world or pending transit."
    elseif item.location == LOCATION.GRID then
        effect = "Item is already stored in " .. tostring(repairNull(item.container_id) and "a container" or item.container_id) .. "; no repair is required."
    else
        effect = "No automatic repair is available for location " .. tostring(item.location) .. "."
    end

    local fingerprint = repairRowString(item, ITEM_FINGERPRINT_FIELDS)
    if bag then fingerprint = fingerprint .. "|bag:" .. repairRowString(bag, CONTAINER_FINGERPRINT_FIELDS) end
    if op then fingerprint = fingerprint .. "|op:" .. repairRowString(op, OPERATION_FINGERPRINT_FIELDS) end
    return U.Ok({
        kind = Enums.RepairTarget.ITEM,
        id = item.id,
        targetId = item.id,
        operationId = operationId,
        characterId = item.character_id,
        characterName = character and character.name or nil,
        definitionId = item.definition_id,
        quantity = tonumber(item.quantity),
        location = location,
        locationCode = item.location,
        containerId = item.container_id,
        action = action,
        canRepair = canRepair,
        effect = effect,
        revisionToken = repairToken(fingerprint),
        history = repairHistory(item.id),
    })
end

local function repairPreviewOperation(operationId)
    local op = Shared.operationRow(operationId)
    if not op then return U.Err("not_found", "No operation matches that identifier.") end
    local payload = Shared.Storage.JsonDecode(op.payload, {}) or {}
    local item = payload.itemId and repairFindItem(payload.itemId) or nil
    local character = repairFindCharacter(op.character_id)
    local bag = Shared.bagContainer(op.character_id)
    local pending = op.status == Enums.OperationStatus.PENDING
    local effect
    if pending then
        local expected = "operation resolved once"
        if op.kind == Enums.OperationKind.DROP then
            expected = "item moved to the world with one entity and the operation marked done"
        elseif op.kind == Enums.OperationKind.PICKUP then
            expected = "item placed into the owner's bag/containers (or recovery if full) and the operation marked done"
        end
        effect = "Reconcile pending " .. tostring(op.kind) .. " operation " .. tostring(op.id)
            .. " for item " .. tostring(payload.itemId or "?") .. "; expected: " .. expected .. "."
    else
        effect = "Operation status is " .. tostring(op.status) .. "; there is nothing to reconcile."
    end
    local fingerprint = repairRowString(op, OPERATION_FINGERPRINT_FIELDS)
        .. "|item:" .. (item and repairRowString(item, ITEM_FINGERPRINT_FIELDS) or "missing")
        .. "|bag:" .. (bag and repairRowString(bag, CONTAINER_FINGERPRINT_FIELDS) or "nobag")
    return U.Ok({
        kind = Enums.RepairTarget.OPERATION,
        id = op.id,
        targetId = op.id,
        operationId = op.id,
        characterId = op.character_id,
        characterName = character and character.name or nil,
        operationKind = op.kind,
        operationStatus = op.status,
        itemId = payload.itemId,
        itemDefinitionId = item and item.definition_id or nil,
        itemLocation = item and item.location or nil,
        action = pending and "reconcile" or "none",
        canRepair = pending,
        effect = effect,
        revisionToken = repairToken(fingerprint),
        history = repairHistory(op.id),
    })
end

local function repairPreviewCharacter(characterId)
    local character = repairFindCharacter(characterId)
    if not character then return U.Err("not_found", "No character matches that identifier.") end
    local account = Shared.Storage.Row("SELECT balance, revision FROM liferp_accounts WHERE character_id = "
        .. Shared.Storage.Escape(characterId))
    local items = Shared.Storage.Query("SELECT id, definition_id, quantity, location, container_id, grid_x, grid_y, revision "
        .. "FROM liferp_items WHERE character_id = " .. Shared.Storage.Escape(characterId) .. " ORDER BY id LIMIT 100")
    local operations = Shared.Storage.Query("SELECT id, kind, status, error, updated_at FROM liferp_operations WHERE character_id = "
        .. Shared.Storage.Escape(characterId) .. " ORDER BY updated_at DESC LIMIT 20")
    local itemList, opList, fingerprint = {}, {}, repairRowString(character, { "id", "steamid", "name", "revision" })
    fingerprint = fingerprint .. "|account:" .. repairRowString(account, { "balance", "revision" })
    for _, item in ipairs(items) do
        itemList[#itemList + 1] = {
            id = item.id, definitionId = item.definition_id, quantity = tonumber(item.quantity),
            location = item.location, containerId = item.container_id,
            x = tonumber(item.grid_x), y = tonumber(item.grid_y),
        }
        fingerprint = fingerprint .. "|item:" .. repairRowString(item, { "id", "definition_id", "quantity", "location", "container_id", "grid_x", "grid_y", "revision" })
    end
    for _, op in ipairs(operations) do
        opList[#opList + 1] = { id = op.id, kind = op.kind, status = op.status, error = op.error, updatedAt = tonumber(op.updated_at) }
        fingerprint = fingerprint .. "|op:" .. repairRowString(op, { "id", "kind", "status", "error", "updated_at" })
    end
    local players = Core.Service("Players")
    local onlinePly = players.GetPlayerByCharacterId(character.id)
    local onlineCharacter = onlinePly and players.GetCharacter(onlinePly)
    return U.Ok({
        kind = Enums.RepairTarget.CHARACTER,
        id = character.id,
        targetId = character.id,
        characterId = character.id,
        name = character.name,
        jobId = onlineCharacter and onlineCharacter.jobId or "citizen",
        balance = account and tonumber(account.balance) or nil,
        location = "account and owned instances",
        action = "none",
        canRepair = false,
        effect = "Character overview only; select an item instance or operation result to preview and apply a repair.",
        revisionToken = repairToken(fingerprint),
        items = itemList,
        operations = opList,
        history = repairHistory(character.id),
    })
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function inspectItem(instanceId)
    local row = Shared.itemRow(instanceId)
    if not row then return U.Err("item_not_found", "The item was not found.") end
    local item = Shared.toItem(row)
    return U.Ok({
        item = item,
        definition = Shared.copyDefinition(Shared.definition(item.definitionId)),
        character = (function()
            local players = Core.Service("Players")
            return players.GetCharacterById(item.characterId)
        end)(),
    })
end

local function returnItemToBag(instanceId)
    local item = Shared.toItem(Shared.itemRow(instanceId))
    if not item then return U.Err("item_not_found", "The item was not found.") end
    if item.location == LOCATION.TRANSIT then return U.Err("item_pending", "The item has a pending operation.") end

    local bag = Shared.bagContainer(item.characterId)
    if not bag then return U.Err("no_bag", "The owning character has no bag.") end
    local rows = Shared.rowsToItems(Shared.gridItems(bag.id))
    local rect, rotated = Shared.freeRect(bag, rows, item.w, item.h, nil)
    if not rect then return U.Err("inventory_full", "The owner's bag is full.") end

    if item.location == LOCATION.EQUIPMENT then
        local players = Core.Service("Players")
        local ply = players.GetPlayerByCharacterId(item.characterId)
        if ply then Shared.stripItemWeapon(ply, item) end
    elseif item.location == LOCATION.WORLD then
        local ent = Shared.worldEntities[item.id]
        if IsValid(ent) then
            ent._lrpRemoving = true
            Shared.worldEntities[item.id] = nil
            ent:Remove()
        end
    end

    Shared.Storage.Transaction(function()
        Shared.Storage.Query(string.format(
            "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, grid_w = %d, "
                .. "grid_h = %d, rotated = %d, slot = NULL, world_x = NULL, world_y = NULL, world_z = NULL, "
                .. "world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, revision = revision + 1, "
                .. "updated_at = %d WHERE id = %s",
            Shared.Storage.Escape(LOCATION.GRID), Shared.Storage.Escape(bag.id), rect.x, rect.y, rect.w, rect.h,
            rotated and 1 or 0, Shared.now(), Shared.Storage.Escape(item.id)
        ))
        Shared.bumpContainer(bag.id)
    end)
    Shared.notifyCharacter(item.characterId)
    return U.Ok({ itemId = item.id, containerId = bag.id, x = rect.x, y = rect.y })
end

local function repairSearch(query)
    query = U.Trim(tostring(query or ""))
    if #query < 2 or #query > 80 then
        return U.Err("invalid_query", "Enter 2-80 characters to search characters, item instances or operations.")
    end
    local q = Shared.Storage.Escape(query)
    local results = {}
    local players = Core.Service("Players")
    for _, row in ipairs(Shared.Storage.Query("SELECT id, name FROM liferp_characters WHERE instr(lower(id), lower("
        .. q .. ")) > 0 OR instr(lower(name), lower(" .. q .. ")) > 0 OR steamid = " .. q .. " ORDER BY id LIMIT 10")) do
        local itemCount = tonumber(Shared.Storage.Scalar("SELECT COUNT(*) FROM liferp_items WHERE character_id = " .. Shared.Storage.Escape(row.id))) or 0
        local opCount = tonumber(Shared.Storage.Scalar("SELECT COUNT(*) FROM liferp_operations WHERE character_id = " .. Shared.Storage.Escape(row.id) .. " AND status = '" .. Enums.OperationStatus.PENDING .. "'")) or 0
        local onlinePly = players.GetPlayerByCharacterId(row.id)
        local online = onlinePly and players.GetCharacter(onlinePly)
        results[#results + 1] = {
            kind = Enums.RepairTarget.CHARACTER, id = row.id,
            summary = string.format("%s | job %s | %d item(s) | %d pending operation(s)", tostring(row.name), tostring(online and online.jobId or "citizen"), itemCount, opCount),
        }
    end
    for _, row in ipairs(Shared.Storage.Query("SELECT id, character_id, definition_id, quantity, location, container_id, grid_x, grid_y "
        .. "FROM liferp_items WHERE instr(lower(id), lower(" .. q .. ")) > 0 OR instr(lower(character_id), lower(" .. q
        .. ")) > 0 OR instr(lower(definition_id), lower(" .. q .. ")) > 0 ORDER BY id LIMIT 20")) do
        local where = tostring(row.location)
        if row.container_id and row.container_id ~= "NULL" then where = where .. " / " .. tostring(row.container_id) end
        if row.grid_x and row.grid_x ~= "NULL" then where = where .. string.format(" @ (%s,%s)", tostring(row.grid_x), tostring(row.grid_y)) end
        results[#results + 1] = {
            kind = Enums.RepairTarget.ITEM, id = row.id,
            summary = string.format("%s x%s | %s | character %s", tostring(row.definition_id), tostring(row.quantity), where, tostring(row.character_id)),
        }
    end
    for _, row in ipairs(Shared.Storage.Query("SELECT id, kind, character_id, status, error, updated_at FROM liferp_operations WHERE instr(lower(id), lower("
        .. q .. ")) > 0 OR instr(lower(character_id), lower(" .. q .. ")) > 0 OR instr(lower(kind), lower(" .. q
        .. ")) > 0 ORDER BY updated_at DESC LIMIT 20")) do
        results[#results + 1] = {
            kind = Enums.RepairTarget.OPERATION, id = row.id,
            summary = string.format("%s | %s%s | character %s | updated %s", tostring(row.kind), tostring(row.status),
                row.error and row.error ~= "NULL" and (" | " .. tostring(row.error)) or "", tostring(row.character_id), tostring(row.updated_at)),
        }
    end
    return U.Ok({ query = query, results = results })
end

local function repairPreview(_, request)
    if type(request) ~= "table" then return U.Err("invalid_request", "Invalid repair preview request.") end
    local id = type(request.id) == "string" and string.Trim(request.id) or ""
    if id == "" or #id > 128 then return U.Err("invalid_target", "A character, item instance or operation id is required.") end
    local kind = type(request.kind) == "string" and string.lower(request.kind) or "auto"
    if kind == Enums.RepairTarget.AUTO or kind == "" then
        if repairFindCharacter(id) then kind = Enums.RepairTarget.CHARACTER
        elseif repairFindItem(id) then kind = Enums.RepairTarget.ITEM
        elseif Shared.operationRow(id) then kind = Enums.RepairTarget.OPERATION
        else return U.Err("not_found", "No character, item instance or operation matches that identifier.") end
    end
    if kind == Enums.RepairTarget.CHARACTER then return repairPreviewCharacter(id) end
    if kind == Enums.RepairTarget.ITEM then return repairPreviewItem(id) end
    if kind == Enums.RepairTarget.OPERATION then return repairPreviewOperation(id) end
    return U.Err("invalid_target", "Target kind must be character, item, operation or auto.")
end

local function repairCommit(actor, data)
    if type(data) ~= "table" then return U.Err("invalid_request", "Invalid repair request.") end
    if not U.ValidateRequestId(data.requestId) then return U.Err("invalid_request", "A valid request id is required.") end
    local existing = Shared.requestResult(data.requestId, "admin.repair")
    if existing then return existing end
    local reason = U.SanitizeChat(tostring(data.reason or ""), 160)
    if type(reason) ~= "string" or #string.Trim(reason) < 3 then
        return U.Err("invalid_reason", "Enter a repair reason (3-160 characters).")
    end
    reason = string.Trim(reason)
    local preview = repairPreview(actor, { kind = data.kind, id = data.id })
    if not preview.ok then return preview end
    local plan = preview.data
    if data.token ~= plan.revisionToken then
        return U.Err("state_changed", "The record changed since the preview; preview again before repairing.")
    end
    if not plan.canRepair then
        return U.Err("not_repairable", plan.effect or "No repair is available for this record.")
    end
    if data.action ~= plan.action then
        return U.Err("invalid_action", "The repair action does not match the current preview.")
    end

    local result
    if plan.action == "return_to_bag" then
        local ok, response, captured = Core.Diagnostics.Capture(returnItemToBag, plan.id)
        if ok then result = response else
            if U.IsThrown(captured.error) then
                result = U.FromThrown(captured.error)
            else
                Core.Diagnostics.ReportCaptured("Inventory", "return_to_bag_internal_error", captured,
                    "repair return-to-bag for plan " .. tostring(plan.id) .. " raised: "
                        .. Core.Diagnostics.ErrorText(captured.error), {
                        planId = plan.id,
                        expected = "returnItemToBag moves the item back to the bag or throws a structured repair error",
                        found = Core.Diagnostics.ErrorText(captured.error),
                        error = captured.error,
                    })
                result = U.Err("internal_error", "Returning the item to the bag failed on the server.")
            end
        end
    elseif plan.action == "reconcile" then
        local opId = plan.operationId or plan.id
        local op = Shared.operationRow(opId)
        if not op or op.status ~= Enums.OperationStatus.PENDING then
            result = U.Err("state_changed", "The operation is no longer pending; preview again before repairing.")
        else
            local ok = pcall(Shared.ReconcileOperation, op)
            if not ok then
                Core.Diagnostics.Report("Inventory", "repair_reconcile_failed", opId)
            end
            local after = Shared.operationRow(opId)
            if ok and after and after.status == Enums.OperationStatus.DONE then
                result = U.Ok({ kind = plan.kind, targetId = plan.id, operationId = opId, action = plan.action, status = Enums.OperationStatus.DONE })
            else
                result = U.Err("repair_failed", "The operation could not be completed; inspect the updated record and preview again.")
            end
        end
    else
        result = U.Err("not_repairable", plan.effect or "No repair action is available.")
    end

    if result and result.ok then
        if type(result.data) == "table" then
            result.data.kind = plan.kind
            result.data.targetId = plan.id
            result.data.action = plan.action
            result.data.reason = reason
        end
        if not Shared.requestResult(data.requestId, "admin.repair") then
            Shared.storeRequest(data.requestId, "admin.repair", actor, plan.characterId or "", result.data)
        end
        LifeRP.Admin.Audit(actor, "inventory.repair", plan.id, {
            kind = plan.kind, action = plan.action, reason = reason,
            requestId = data.requestId, ok = true,
        })
        if plan.characterId then Shared.notifyCharacter(plan.characterId) end
    end
    return result
end

local function removeItemInstance(actor, instanceId)
    if not A.Can(actor, Enums.Privilege.INVENTORY_REPAIR) then
        return U.Err("not_authorized", "You are not allowed to modify inventory state.")
    end
    if type(instanceId) ~= "string" or instanceId == "" then
        return U.Err("invalid_item", "Choose an item instance to remove.")
    end
    return U.Try(function()
        local row = Shared.itemRow(instanceId)
        if not row then Shared.throw("item_not_found", "The item was not found.") end
        local item = Shared.toItem(row)
        if item.location == LOCATION.TRANSIT then Shared.throw("item_pending", "The item has a pending operation.") end
        local holderKind = Shared.attachedKind(item.id)
        local holder = Shared.Storage.Row("SELECT * FROM liferp_containers WHERE kind = " .. Shared.Storage.Escape(holderKind))
        local ownerPly = Core.Service("Players").GetPlayerByCharacterId(item.characterId)
        Shared.Storage.Transaction(function()
            if holder then
                Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, revision = revision + 1, updated_at = "
                    .. Shared.now() .. " WHERE container_id = " .. Shared.Storage.Escape(holder.id)
                    .. " AND location = " .. Shared.Storage.Escape(LOCATION.GRID))
                Shared.Storage.Query("DELETE FROM liferp_containers WHERE id = " .. Shared.Storage.Escape(holder.id))
            end
            Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
            if item.containerId and item.location == LOCATION.GRID then
                Shared.Storage.Query("UPDATE liferp_containers SET revision = revision + 1, updated_at = "
                    .. Shared.now() .. " WHERE id = " .. Shared.Storage.Escape(item.containerId))
            end
        end)
        if item.location == LOCATION.EQUIPMENT and IsValid(ownerPly) then Shared.stripItemWeapon(ownerPly, item) end
        if item.location == LOCATION.WORLD then
            local ent = Shared.worldEntities[item.id]
            if IsValid(ent) then
                ent._lrpRemoving = true
                Shared.worldEntities[item.id] = nil
                ent:Remove()
            end
        end
        Shared.notifyCharacter(item.characterId)
        LifeRP.Admin.Audit(actor, "inventory.remove", item.id, { characterId = item.characterId, definitionId = item.definitionId })
        return U.Ok({ itemId = item.id })
    end)
end

local function purgeDefinition(actor, definitionId)
    if not A.Can(actor, Enums.Privilege.INVENTORY_REPAIR) then
        return U.Err("not_authorized", "You are not allowed to repair inventory state.")
    end
    if type(definitionId) ~= "string" or definitionId == "" then
        return U.Err("invalid_item", "Choose an item to remove.")
    end
    return U.Try(function()
        local rows = Shared.Storage.Query("SELECT * FROM liferp_items WHERE definition_id = "
            .. Shared.Storage.Escape(definitionId))
        local owners = {}
        local removed = 0
        for _, row in ipairs(rows or {}) do
            local item = Shared.toItem(row)
            if item.location == LOCATION.TRANSIT then
                Shared.throw("item_pending", "An instance of that item has a pending operation.")
            end
        end
        Shared.Storage.Transaction(function()
            for _, row in ipairs(rows or {}) do
                local item = Shared.toItem(row)
                local holderKind = Shared.attachedKind(item.id)
                local holder = Shared.Storage.Row("SELECT * FROM liferp_containers WHERE kind = "
                    .. Shared.Storage.Escape(holderKind))
                if holder then
                    Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                        .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, revision = revision + 1, updated_at = "
                        .. Shared.now() .. " WHERE container_id = " .. Shared.Storage.Escape(holder.id)
                        .. " AND location = " .. Shared.Storage.Escape(LOCATION.GRID))
                    Shared.Storage.Query("DELETE FROM liferp_containers WHERE id = " .. Shared.Storage.Escape(holder.id))
                end
                Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
                if item.characterId then owners[item.characterId] = true end
                removed = removed + 1
            end
        end)
        for _, row in ipairs(rows or {}) do
            local item = Shared.toItem(row)
            if item.location == LOCATION.EQUIPMENT then
                local players = Core.Service("Players")
                local ply = players.GetPlayerByCharacterId(item.characterId)
                if ply then Shared.stripItemWeapon(ply, item) end
            elseif item.location == LOCATION.WORLD then
                local ent = Shared.worldEntities[item.id]
                if IsValid(ent) then
                    ent._lrpRemoving = true
                    Shared.worldEntities[item.id] = nil
                    ent:Remove()
                end
            end
        end
        for characterId in pairs(owners) do Shared.notifyCharacter(characterId) end
        return U.Ok({ itemId = definitionId, removed = removed })
    end)
end

local function recoverItem(actor, instanceId)
    if not A.Can(actor, Enums.Privilege.INVENTORY_REPAIR) then
        return U.Err("not_authorized", "You are not allowed to repair inventory state.")
    end
    return U.Try(function() return returnItemToBag(instanceId) end)
end

local function inspect(actor, instanceId)
    if not A.Can(actor, Enums.Privilege.INVENTORY_INSPECT) then
        return U.Err("not_authorized", "You are not allowed to inspect inventory state.")
    end
    return U.Try(function() return inspectItem(instanceId) end)
end

Shared.InspectItem = inspectItem
Shared.ReturnItemToBag = returnItemToBag
Shared.RepairSearch = repairSearch
Shared.RepairPreview = repairPreview
Shared.RepairCommit = repairCommit
Shared.PurgeDefinition = purgeDefinition
Shared.RemoveItemInstance = removeItemInstance

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Repair.Api("Recover", recoverItem)
Repair.Api("Inspect", inspect)
Repair.Api("PurgeDefinition", purgeDefinition)

Repair.Start(function()
    Repair.Action("admin.inspectItem", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.INVENTORY_INSPECT, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to inspect items.")) return end
                done(inspectItem(data.itemId))
            end)
        end
    end, { rate = { max = 8, window = 10 } })

    Repair.Action("admin.removeItem", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.INVENTORY_REPAIR, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to modify inventory state.")) return end
                done(removeItemInstance(ply, data and data.itemId))
            end)
        end
    end, { rate = { max = 6, window = 10 } })

    Repair.Action("admin.returnItem", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.INVENTORY_REPAIR, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to repair items.")) return end
                local ok, result, captured = Core.Diagnostics.Capture(returnItemToBag, data.itemId)
                if not ok then
                    if U.IsThrown(captured.error) then
                        result = U.FromThrown(captured.error)
                    else
                        Core.Diagnostics.ReportCaptured("Inventory", "return_item_internal_error", captured,
                            "admin return of item " .. tostring(data.itemId) .. " raised: "
                                .. Core.Diagnostics.ErrorText(captured.error), {
                                itemId = data.itemId,
                                expected = "returnItemToBag moves the item back to the bag or throws a structured repair error",
                                found = Core.Diagnostics.ErrorText(captured.error),
                                error = captured.error,
                            })
                        result = U.Err("internal_error", "Returning the item failed on the server.")
                    end
                end
                LifeRP.Admin.Audit(ply, "inventory.return", data.itemId, { ok = result.ok })
                done(result)
            end)
        end
    end, { rate = { max = 6, window = 10 } })

    Repair.Action("admin.repairSearch", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.INVENTORY_INSPECT, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to inspect inventory.")) return end
                done(repairSearch(data and data.query))
            end)
        end
    end, { rate = { max = 10, window = 10 } })

    Repair.Action("admin.repairPreview", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.INVENTORY_INSPECT, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to inspect inventory.")) return end
                done(repairPreview(ply, data))
            end)
        end
    end, { rate = { max = 10, window = 10 } })

    Repair.Action("admin.repairCommit", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.INVENTORY_REPAIR, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to repair items.")) return end
                local ok, result, captured = Core.Diagnostics.Capture(repairCommit, ply, data)
                if not ok then
                    if U.IsThrown(captured.error) then
                        result = U.FromThrown(captured.error)
                    else
                        Core.Diagnostics.ReportCaptured("Inventory", "repair_commit_internal_error", captured,
                            "repair commit for plan " .. tostring(data and data.planId) .. " raised: "
                                .. Core.Diagnostics.ErrorText(captured.error), {
                                planId = data and data.planId or nil,
                                expected = "repairCommit applies the previewed plan or throws a structured repair error",
                                found = Core.Diagnostics.ErrorText(captured.error),
                                error = captured.error,
                            })
                        result = U.Err("internal_error", "The repair commit failed on the server.")
                    end
                end
                done(result)
            end)
        end
    end, { rate = { max = 4, window = 10 } })
end)
