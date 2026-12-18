-- =========================================================================================================
-- LifeRP / server/inventory/repair.lua
-- Repair without SQL: search, preview and token-checked commit with audit.
-- =========================================================================================================

ITEM_FINGERPRINT_FIELDS = {
    "id", "character_id", "definition_id", "quantity", "location", "container_id",
    "grid_x", "grid_y", "grid_w", "grid_h", "rotated", "slot",
    "world_x", "world_y", "world_z", "world_ang", "world_map", "world_entity", "op_id", "revision",
}
OPERATION_FINGERPRINT_FIELDS = {
    "id", "kind", "character_id", "payload", "status", "error", "created_at", "updated_at",
}
CONTAINER_FINGERPRINT_FIELDS = { "id", "character_id", "kind", "cols", "rows", "revision" }

function repairRowString(row, fields)
    local parts = {}
    for _, key in ipairs(fields) do
        local value = row and row[key]
        if value == nil then value = "nil" end
        parts[#parts + 1] = tostring(value)
    end
    return table.concat(parts, "|")
end

function repairToken(text)
    local ok, hash = pcall(util.SHA1, tostring(text))
    if ok and type(hash) == "string" and #hash == 40 then return hash end
    return string.format("%08x%08x", #text, os.time())
end

function repairHistory(targetId)
    local rows = Storage.Query("SELECT ts, actor, action, target, details FROM liferp_audit WHERE target = "
        .. Storage.Escape(targetId) .. " ORDER BY id DESC LIMIT 10")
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

function repairFindCharacter(characterId)
    return Storage.Row("SELECT * FROM liferp_characters WHERE id = " .. Storage.Escape(characterId))
end

function repairFindItem(itemId)
    return Storage.Row("SELECT * FROM liferp_items WHERE id = " .. Storage.Escape(itemId))
end

function repairNull(value)
    return value == nil or value == "NULL" or value == ""
end

function repairPreviewItem(itemId)
    local item = repairFindItem(itemId)
    if not item then return U.Err("not_found", "No item instance matches that identifier.") end
    local character = repairFindCharacter(item.character_id)
    local bag = bagContainer(item.character_id)
    local op = (not repairNull(item.op_id)) and operationRow(item.op_id) or nil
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
            local rows = rowsToItems(gridItems(bag.id))
            local width = tonumber(item.grid_w) or 1
            local height = tonumber(item.grid_h) or 1
            local rect, rotated = freeRect(bag, rows, width, height, nil)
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
        kind = "item",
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

function repairPreviewOperation(operationId)
    local op = operationRow(operationId)
    if not op then return U.Err("not_found", "No operation matches that identifier.") end
    local payload = Storage.JsonDecode(op.payload, {}) or {}
    local item = payload.itemId and repairFindItem(payload.itemId) or nil
    local character = repairFindCharacter(op.character_id)
    local bag = bagContainer(op.character_id)
    local pending = op.status == Enums.OperationStatus.PENDING
    local effect
    if pending then
        local expected = "operation resolved once"
        if op.kind == "drop" then
            expected = "item moved to the world with one entity and the operation marked done"
        elseif op.kind == "pickup" then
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
        kind = "operation",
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

function repairPreviewCharacter(characterId)
    local character = repairFindCharacter(characterId)
    if not character then return U.Err("not_found", "No character matches that identifier.") end
    local account = Storage.Row("SELECT balance, revision FROM liferp_accounts WHERE character_id = "
        .. Storage.Escape(characterId))
    local items = Storage.Query("SELECT id, definition_id, quantity, location, container_id, grid_x, grid_y, revision "
        .. "FROM liferp_items WHERE character_id = " .. Storage.Escape(characterId) .. " ORDER BY id LIMIT 100")
    local operations = Storage.Query("SELECT id, kind, status, error, updated_at FROM liferp_operations WHERE character_id = "
        .. Storage.Escape(characterId) .. " ORDER BY updated_at DESC LIMIT 20")
    local itemList, opList, fingerprint = {}, {}, repairRowString(character, { "id", "steamid", "name", "job_id", "revision" })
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
    return U.Ok({
        kind = "character",
        id = character.id,
        targetId = character.id,
        characterId = character.id,
        name = character.name,
        jobId = character.job_id,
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

SERVICE.RepairSearch = function(query)
    query = U.Trim(tostring(query or ""))
    if #query < 2 or #query > 80 then
        return U.Err("invalid_query", "Enter 2-80 characters to search characters, item instances or operations.")
    end
    local q = Storage.Escape(query)
    local results = {}
    for _, row in ipairs(Storage.Query("SELECT id, name, job_id FROM liferp_characters WHERE instr(lower(id), lower("
        .. q .. ")) > 0 OR instr(lower(name), lower(" .. q .. ")) > 0 OR steamid = " .. q .. " ORDER BY id LIMIT 10")) do
        local itemCount = tonumber(Storage.Scalar("SELECT COUNT(*) FROM liferp_items WHERE character_id = " .. Storage.Escape(row.id))) or 0
        local opCount = tonumber(Storage.Scalar("SELECT COUNT(*) FROM liferp_operations WHERE character_id = " .. Storage.Escape(row.id) .. " AND status = '" .. Enums.OperationStatus.PENDING .. "'")) or 0
        results[#results + 1] = {
            kind = "character", id = row.id,
            summary = string.format("%s | job %s | %d item(s) | %d pending operation(s)", tostring(row.name), tostring(row.job_id), itemCount, opCount),
        }
    end
    for _, row in ipairs(Storage.Query("SELECT id, character_id, definition_id, quantity, location, container_id, grid_x, grid_y "
        .. "FROM liferp_items WHERE instr(lower(id), lower(" .. q .. ")) > 0 OR instr(lower(character_id), lower(" .. q
        .. ")) > 0 OR instr(lower(definition_id), lower(" .. q .. ")) > 0 ORDER BY id LIMIT 20")) do
        local where = tostring(row.location)
        if row.container_id and row.container_id ~= "NULL" then where = where .. " / " .. tostring(row.container_id) end
        if row.grid_x and row.grid_x ~= "NULL" then where = where .. string.format(" @ (%s,%s)", tostring(row.grid_x), tostring(row.grid_y)) end
        results[#results + 1] = {
            kind = "item", id = row.id,
            summary = string.format("%s x%s | %s | character %s", tostring(row.definition_id), tostring(row.quantity), where, tostring(row.character_id)),
        }
    end
    for _, row in ipairs(Storage.Query("SELECT id, kind, character_id, status, error, updated_at FROM liferp_operations WHERE instr(lower(id), lower("
        .. q .. ")) > 0 OR instr(lower(character_id), lower(" .. q .. ")) > 0 OR instr(lower(kind), lower(" .. q
        .. ")) > 0 ORDER BY updated_at DESC LIMIT 20")) do
        results[#results + 1] = {
            kind = "operation", id = row.id,
            summary = string.format("%s | %s%s | character %s | updated %s", tostring(row.kind), tostring(row.status),
                row.error and row.error ~= "NULL" and (" | " .. tostring(row.error)) or "", tostring(row.character_id), tostring(row.updated_at)),
        }
    end
    return U.Ok({ query = query, results = results })
end

SERVICE.RepairPreview = function(_, request)
    if type(request) ~= "table" then return U.Err("invalid_request", "Invalid repair preview request.") end
    local id = type(request.id) == "string" and string.Trim(request.id) or ""
    if id == "" or #id > 128 then return U.Err("invalid_target", "A character, item instance or operation id is required.") end
    local kind = type(request.kind) == "string" and string.lower(request.kind) or "auto"
    if kind == "auto" or kind == "" then
        if repairFindCharacter(id) then kind = "character"
        elseif repairFindItem(id) then kind = "item"
        elseif operationRow(id) then kind = "operation"
        else return U.Err("not_found", "No character, item instance or operation matches that identifier.") end
    end
    if kind == "character" then return repairPreviewCharacter(id) end
    if kind == "item" then return repairPreviewItem(id) end
    if kind == "operation" then return repairPreviewOperation(id) end
    return U.Err("invalid_target", "Target kind must be character, item, operation or auto.")
end

SERVICE.RepairCommit = function(actor, data)
    if type(data) ~= "table" then return U.Err("invalid_request", "Invalid repair request.") end
    if not U.ValidateRequestId(data.requestId) then return U.Err("invalid_request", "A valid request id is required.") end
    local existing = requestResult(data.requestId, "admin.repair")
    if existing then return existing end
    local reason = U.SanitizeChat(tostring(data.reason or ""), 160)
    if type(reason) ~= "string" or #string.Trim(reason) < 3 then
        return U.Err("invalid_reason", "Enter a repair reason (3-160 characters).")
    end
    reason = string.Trim(reason)
    local preview = SERVICE.RepairPreview(actor, { kind = data.kind, id = data.id })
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
        local ok, response = pcall(SERVICE.ReturnItemToBag, plan.id)
        if ok then result = response else
            result = U.IsThrown(response) and U.FromThrown(response) or U.Err("internal_error", tostring(response))
        end
    elseif plan.action == "reconcile" then
        local opId = plan.operationId or plan.id
        local op = operationRow(opId)
        if not op or op.status ~= Enums.OperationStatus.PENDING then
            result = U.Err("state_changed", "The operation is no longer pending; preview again before repairing.")
        else
            local ok = pcall(SERVICE.ReconcileOperation, op)
            local after = operationRow(opId)
            if ok and after and after.status == Enums.OperationStatus.DONE then
                result = U.Ok({ kind = plan.kind, targetId = plan.id, operationId = opId, action = plan.action, status = "done" })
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
        if not requestResult(data.requestId, "admin.repair") then
            storeRequest(data.requestId, "admin.repair", actor, plan.characterId or "", result.data)
        end
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "inventory.repair", plan.id, {
                kind = plan.kind, action = plan.action, reason = reason,
                requestId = data.requestId, ok = true,
            })
        end
        if plan.characterId then notifyCharacter(plan.characterId) end
    end
    return result
end
