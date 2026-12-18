-- =========================================================================================================
-- LifeRP / server/inventory/item_use.lua
-- Remaining public operations: use, drop, snapshot, weapon adapters and recovery.
-- =========================================================================================================

function INVENTORY.Use(actor, itemId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = requestResult(requestId, "inventory.use")
        if existing then return existing end

        local characterId = currentCharacter(actor)
        local item = toItem(itemRow(itemId))
        if not item or item.characterId ~= characterId then throw("item_not_found", "The item was not found.") end
        if item.location ~= LOCATION.GRID or not accessibleContainer(characterId, item.containerId) then
            throw("item_unavailable", "The item is not in a carried container.")
        end
        local def = definition(item.definitionId)
        if not def or def.usable ~= ITEM_USE.HEAL then throw("not_usable", "That item cannot be used.") end
        if isRestrictedDefinition(item.definitionId) then
            throw("restricted_item", "Restricted merchandise cannot be consumed or used through common commerce.")
        end
        if actor:Health() >= actor:GetMaxHealth() then throw("full_health", "You are already at full health.") end

        local heal = math.max(0, tonumber(def.use_health) or 0)
        Storage.Transaction(function()
            takeFromBagTx(characterId, item.id, 1)
            storeRequest(requestId, "inventory.use", actor, characterId, {
                itemId = item.id, health = heal, definitionId = item.definitionId,
            })
        end)
        actor:SetHealth(math.min(actor:GetMaxHealth(), actor:Health() + heal))
        notifyCharacter(characterId)
        return U.Ok({ itemId = item.id, health = heal })
    end)
end

function INVENTORY.Drop(actor, itemId, quantity, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local characterId = currentCharacter(actor)
        return dropItem(actor, characterId, itemId, quantity, requestId)
    end)
end

function INVENTORY.Snapshot(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local characterId = currentCharacter(actor)
        return U.Ok(snapshot(characterId))
    end)
end

function INVENTORY.GetDefinition(definitionId)
    return copyDefinition(definitions[definitionId])
end

function INVENTORY.RegisterWeaponAdapter(adapterId, contract)
    if type(adapterId) ~= "string" or not adapterId:match("^[a-z][a-z0-9_%-]*$") then
        return U.Err("invalid_adapter", "Invalid adapter id.")
    end
    if type(contract) ~= "table" or type(contract.Equip) ~= "function" or type(contract.Unequip) ~= "function" then
        return U.Err("invalid_adapter", "Adapters require Equip and Unequip functions.")
    end
    adapters[adapterId] = contract
    return U.Ok(true)
end

function INVENTORY.ValidateConfig(payload)
    local items = type(payload) == "table" and payload.items or {}
    local errors = {}
    for index, item in ipairs(items) do
        if not util.IsValidModel(item.model) then
            errors[#errors + 1] = {
                key = "items[" .. index .. "].model",
                message = "Installed model not found: " .. tostring(item.model),
            }
        end
        local adapterId = item.adapter
        if adapterId == nil or adapterId == "" then adapterId = "swep" end
        if not adapters[adapterId] then
            errors[#errors + 1] = {
                key = "items[" .. index .. "].adapter",
                message = "No weapon adapter is registered as " .. tostring(adapterId) .. ".",
            }
        end
        local containerCols = item.container_cols == nil and 0 or item.container_cols
        local containerRows = item.container_rows == nil and 0 or item.container_rows
        if not U.IsInteger(containerCols) or containerCols < 0 or containerCols > 12 then
            errors[#errors + 1] = {
                key = "items[" .. index .. "].container_cols",
                message = "Container columns must be 0-12 (0 = not a container).",
            }
        end
        if not U.IsInteger(containerRows) or containerRows < 0 or containerRows > 12 then
            errors[#errors + 1] = {
                key = "items[" .. index .. "].container_rows",
                message = "Container rows must be 0-12 (0 = not a container).",
            }
        end
        if ((tonumber(containerCols) or 0) > 0) ~= ((tonumber(containerRows) or 0) > 0) then
            errors[#errors + 1] = {
                key = "items[" .. index .. "].container_cols",
                message = "Container columns and rows must both be set or both be 0.",
            }
        end
        if item.weapon_class and item.weapon_class ~= "" then
            if not U.HasWeaponClass(item.weapon_class) then
                errors[#errors + 1] = {
                    key = "items[" .. index .. "].weapon_class",
                    message = "Installed weapon class not found: " .. tostring(item.weapon_class),
                }
            end
        end
    end
    if #errors > 0 then return U.Err("invalid_config", "Inventory configuration is invalid.", errors) end
    return U.Ok(true)
end

function INVENTORY.Recover(actor, instanceId)
    if not A.Can(actor, Enums.Privilege.INVENTORY_REPAIR) then
        return U.Err("not_authorized", "You are not allowed to repair inventory state.")
    end
    return U.Try(function() return SERVICE.ReturnItemToBag(instanceId) end)
end

function INVENTORY.Inspect(actor, instanceId)
    if not A.Can(actor, Enums.Privilege.INVENTORY_INSPECT) then
        return U.Err("not_authorized", "You are not allowed to inspect inventory state.")
    end
    return U.Try(function() return SERVICE.InspectItem(instanceId) end)
end

function INVENTORY.SyncEquipment(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        if not currentCharacter(actor) then throw("no_character", "Select a character first.") end
        syncEquipment(actor)
        return U.Ok(true)
    end)
end

