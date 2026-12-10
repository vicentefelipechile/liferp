-- =========================================================================================================
-- LifeRP / server/inventory.lua
-- Item definitions, grid instances, containers, equipment, world entities and recovery.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Grid = LifeRP.Internal.Grid
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local INVENTORY = {}
local SERVICE = {}
local Storage
local snapshot
local definitions = {}
local adapters = {}
local worldEntities = {}
local respawnQueue = {}
local reconciling = false
local shuttingDown = false

local LOCATION = Enums.InventoryLocation
local BAG_KIND = Enums.ContainerKind.BAG
local POCKET_KIND = Enums.ContainerKind.POCKET
local ATTACHED_KIND = Enums.ContainerKind.ATTACHED
local CONFISCATED_KIND = Enums.ContainerKind.CONFISCATED
local ITEM_USE = Enums.ItemUse
local POCKET_DEFINITION = "pocket"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function throw(code, message, fields)
    error(U.Thrown(code, message, fields), 0)
end

local function now()
    return os.time()
end

local function actorLabel(actor)
    if actor == Core.Console then return "console" end
    if IsValid(actor) then return tostring(actor:SteamID64()) end
    return "system"
end

local function currentCharacter(actor)
    local players = Core.Service("Players")
    if not players then throw("module_unavailable", "Player state is unavailable.") end
    local characterId = players.GetCharacterId(actor)
    if not characterId then throw("no_character", "Select a character first.") end
    return characterId
end

local function itemRow(instanceId)
    if type(instanceId) ~= "string" or instanceId == "" then return nil end
    return Storage.Row("SELECT * FROM liferp_items WHERE id = " .. Storage.Escape(instanceId))
end

local function toItem(row)
    if not row then return nil end
    return {
        id = row.id,
        characterId = row.character_id,
        definitionId = row.definition_id,
        quantity = tonumber(row.quantity) or 1,
        location = row.location,
        containerId = row.container_id,
        x = tonumber(row.grid_x),
        y = tonumber(row.grid_y),
        w = tonumber(row.grid_w) or 1,
        h = tonumber(row.grid_h) or 1,
        rotated = tonumber(row.rotated) == 1,
        slot = row.slot,
        worldX = tonumber(row.world_x),
        worldY = tonumber(row.world_y),
        worldZ = tonumber(row.world_z),
        worldAng = tonumber(row.world_ang),
        worldMap = row.world_map,
        worldEntity = tonumber(row.world_entity),
        opId = row.op_id,
        revision = tonumber(row.revision) or 0,
        metadata = Storage.JsonDecode(row.metadata, {}),
        createdAt = tonumber(row.created_at) or 0,
        updatedAt = tonumber(row.updated_at) or 0,
    }
end

local function definition(definitionId, payload)
    local source = definitions
    if payload then
        source = {}
        for _, item in ipairs(payload.items or {}) do source[item.id] = item end
    end
    return source[definitionId]
end

local function copyDefinition(value)
    return value and U.Copy(value) or nil
end

local function refreshDefinitions(payload)
    definitions = {}
    local list = payload and payload.items or LifeRP.Config.Get("items")
    for _, item in ipairs(list or {}) do
        definitions[item.id] = item
    end
end

local function containerRow(characterId, kind)
    return Storage.Row("SELECT * FROM liferp_containers WHERE character_id = " .. Storage.Escape(characterId)
        .. " AND kind = " .. Storage.Escape(kind))
end

local function bagContainer(characterId)
    return containerRow(characterId, BAG_KIND)
end

local function confiscatedContainer(characterId)
    return containerRow(characterId, CONFISCATED_KIND)
end

local function equipmentContainerId(characterId)
    return "equip_" .. characterId
end

local function attachedKind(holderItemId)
    return ATTACHED_KIND .. ":" .. holderItemId
end

local function attachedHolderId(kind)
    if type(kind) ~= "string" then return nil end
    return kind:match("^attached:(.+)$")
end

local function characterContainers(characterId)
    return Storage.Query("SELECT * FROM liferp_containers WHERE character_id = " .. Storage.Escape(characterId)
        .. " ORDER BY kind, id")
end

-- Containers the owner can currently read/write: the bag, the pocket, addon
-- containers created for the character, and attached containers whose holder
-- item is equipped right now. Confiscated is police storage, never accessible here.
local function accessibleContainers(characterId)
    local rows = {}
    for _, row in ipairs(characterContainers(characterId)) do
        if row.kind == CONFISCATED_KIND then
            -- excluded
        elseif attachedHolderId(row.kind) then
            local holder = toItem(itemRow(attachedHolderId(row.kind)))
            if holder and holder.characterId == characterId and holder.location == LOCATION.EQUIPMENT then
                rows[#rows + 1] = row
            end
        else
            rows[#rows + 1] = row
        end
    end
    local priority = function(kind)
        if kind == BAG_KIND then return 1 end
        if kind == POCKET_KIND then return 2 end
        if attachedHolderId(kind) then return 3 end
        return 4
    end
    table.sort(rows, function(a, b)
        local pa, pb = priority(a.kind), priority(b.kind)
        if pa ~= pb then return pa < pb end
        return a.kind < b.kind
    end)
    return rows
end

local function accessibleContainer(characterId, containerId)
    if type(containerId) ~= "string" or containerId == "" then return nil end
    for _, row in ipairs(accessibleContainers(characterId)) do
        if row.id == containerId then return row end
    end
    return nil
end

-- Placement preference for automatic delivery/pickup: bag, worn containers, pocket.
local function placementContainers(characterId)
    local ordered, seen = {}, {}
    local function push(row)
        if row and not seen[row.id] then
            seen[row.id] = true
            ordered[#ordered + 1] = row
        end
    end
    push(bagContainer(characterId))
    for _, row in ipairs(accessibleContainers(characterId)) do
        if row.kind ~= BAG_KIND and row.kind ~= POCKET_KIND then push(row) end
    end
    push(containerRow(characterId, POCKET_KIND))
    return ordered
end

local function ensurePocketContainer(characterId)
    local row = containerRow(characterId, POCKET_KIND)
    if row then return row end
    local cols = LifeRP.Config.Get("inventory.pocket_cols") or 4
    local rows = LifeRP.Config.Get("inventory.pocket_rows") or 2
    Storage.Query(string.format(
        "INSERT OR IGNORE INTO liferp_containers(id, character_id, kind, cols, rows, revision, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %d, 0, %d)",
        Storage.Escape("pocket_" .. characterId), Storage.Escape(characterId), Storage.Escape(POCKET_KIND),
        tonumber(cols) or 4, tonumber(rows) or 2, now()
    ))
    return containerRow(characterId, POCKET_KIND)
end

local function containerDefOf(def)
    local cols = tonumber(def and def.container_cols) or 0
    local rows = tonumber(def and def.container_rows) or 0
    if cols > 0 and rows > 0 then return cols, rows end
    return nil
end

local function ensureAttachedContainer(characterId, holderItemId)
    local kind = attachedKind(holderItemId)
    local row = containerRow(characterId, kind)
    if row then return row end
    local holder = toItem(itemRow(holderItemId))
    if not holder then return nil end
    local cols, rows = containerDefOf(definition(holder.definitionId))
    if not cols then return nil end
    Storage.Query(string.format(
        "INSERT OR IGNORE INTO liferp_containers(id, character_id, kind, cols, rows, revision, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %d, 0, %d)",
        Storage.Escape("att_" .. holderItemId), Storage.Escape(characterId), Storage.Escape(kind),
        cols, rows, now()
    ))
    return containerRow(characterId, kind)
end


local function gridItems(containerId)
    return Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Storage.Escape(LOCATION.GRID)
        .. " AND container_id = " .. Storage.Escape(containerId))
end

local function equipmentItems(characterId)
    return Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Storage.Escape(LOCATION.EQUIPMENT)
        .. " AND character_id = " .. Storage.Escape(characterId) .. " ORDER BY id")
end

local function rowsToItems(rows)
    local items = {}
    for _, row in ipairs(rows or {}) do items[#items + 1] = toItem(row) end
    return items
end

local function bumpContainer(containerId)
    Storage.Query("UPDATE liferp_containers SET revision = revision + 1, updated_at = " .. now()
        .. " WHERE id = " .. Storage.Escape(containerId))
end

local function metadataForDefinition(def)
    return {
        adapter = def.adapter or "",
        weapon_class = def.weapon_class or "",
    }
end

local function insertItemTx(characterId, def, quantity, location, fields)
    fields = fields or {}
    local instanceId = Storage.GenerateId("item")
    local width = U.ToInt(fields.w, 1, 8) or U.ToInt(def.width, 1, 8) or 1
    local height = U.ToInt(fields.h, 1, 8) or U.ToInt(def.height, 1, 8) or 1
    local metadata = fields.metadata or metadataForDefinition(def)
    Storage.Query(string.format(
        "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, container_id, "
            .. "grid_x, grid_y, grid_w, grid_h, rotated, slot, world_x, world_y, world_z, world_ang, "
            .. "world_map, world_entity, op_id, revision, metadata, created_at, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %s, %s, %d, %d, %d, %d, %d, %s, %s, %s, %s, %s, %s, %s, %s, 0, %s, %d, %d)",
        Storage.Escape(instanceId), Storage.Escape(characterId), Storage.Escape(def.id), quantity,
        Storage.Escape(location), Storage.Escape(fields.containerId),
        tonumber(fields.x) or 0, tonumber(fields.y) or 0, width, height,
        fields.rotated and 1 or 0, Storage.Escape(fields.slot),
        Storage.Escape(fields.worldX), Storage.Escape(fields.worldY), Storage.Escape(fields.worldZ),
        Storage.Escape(fields.worldAng), Storage.Escape(fields.worldMap), Storage.Escape(fields.worldEntity),
        Storage.Escape(fields.opId), Storage.Escape(Storage.JsonEncode(metadata)), now(), now()
    ))
    return instanceId
end

local function maxStack(def)
    if not def or not def.stackable then return 1 end
    return math.max(1, tonumber(def.max_stack) or 1)
end

local function freeRect(container, items, width, height, excludeId)
    return Grid.FindFreeRotated(items, tonumber(container.cols) or 0, tonumber(container.rows) or 0,
        width, height, excludeId)
end

local function deliverItemTx(characterId, def, quantity)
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
            rows[#rows + 1] = { id = instanceId, definitionId = def.id, quantity = chunk, w = rotated and def.height or def.width, h = rotated and def.width or def.height }
            remaining = remaining - chunk
        end
    end

    if remaining > 0 then throw("inventory_full", "Your containers have no space for that item.") end
    for containerId in pairs(touched) do bumpContainer(containerId) end
    return ids
end

local function takeFromBagTx(characterId, instanceId, quantity)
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

local function requestResult(requestId, kind)
    local row = Storage.Row("SELECT kind, result FROM liferp_requests WHERE id = " .. Storage.Escape(requestId))
    if not row then return nil end
    if row.kind ~= kind then
        return U.Err("request_conflict", "That request id was already used for another operation.")
    end
    return U.Ok(Storage.JsonDecode(row.result, {}))
end

local function storeRequest(requestId, kind, actor, characterId, result)
    Storage.Query(string.format(
        "INSERT OR IGNORE INTO liferp_requests(id, kind, actor, character_id, result, created_at) VALUES(%s, %s, %s, %s, %s, %d)",
        Storage.Escape(requestId), Storage.Escape(kind), Storage.Escape(actorLabel(actor)),
        Storage.Escape(characterId), Storage.Escape(Storage.JsonEncode(result)), now()
    ))
end

local function notifyCharacter(characterId)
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

local function notifyItemOwner(item)
    if item and item.characterId then notifyCharacter(item.characterId) end
end

local function findWeaponByInstance(ply, instanceId)
    if not IsValid(ply) then return nil end
    for _, weapon in ipairs(ply:GetWeapons()) do
        if IsValid(weapon) and weapon.LifeRPInstanceId == instanceId then return weapon end
    end
    return nil
end

local function adapterFor(item, def)
    local adapterId = (def and def.adapter) or (item.metadata and item.metadata.adapter) or ""
    if adapterId == "" then adapterId = "swep" end
    return adapters[adapterId], adapterId
end

local function weaponClassFor(item, def)
    local class = def and def.weapon_class or nil
    if type(class) ~= "string" or class == "" then
        class = item.metadata and item.metadata.weapon_class
    end
    return class
end

local function stripItemWeapon(ply, item)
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

local function linkWeapon(ply, item, weapon)
    if not IsValid(weapon) then return end
    weapon.LifeRPInstanceId = item.id
    weapon:SetNWString("LifeRP.ItemInstance", item.id)
end

local ensureCharacterContainers

local function syncEquipment(ply)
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

local function choosePlacement(characterId, width, height, excludeId)
    for _, container in ipairs(placementContainers(characterId)) do
        local rows = rowsToItems(gridItems(container.id))
        local rect, rotated = freeRect(container, rows, width, height, excludeId)
        if rect then return container, rect, rotated end
    end
    return nil
end

-- Moves every item out of a worn holder's attached container into the bag.
-- Returns false (moving nothing) when the bag cannot hold the contents.
local function vacateAttached(characterId, holderItemId)
    local row = containerRow(characterId, attachedKind(holderItemId))
    if not row then return true end
    local target = bagContainer(characterId)
    if not target then return false end
    local contents = rowsToItems(gridItems(row.id))
    if #contents == 0 then
        Storage.Query("DELETE FROM liferp_containers WHERE id = " .. Storage.Escape(row.id))
        return true
    end
    local rows = rowsToItems(gridItems(target.id))
    local moves = {}
    for _, item in ipairs(contents) do
        local rect, rotated = freeRect(target, rows, item.w, item.h, nil)
        if not rect then return false end
        moves[#moves + 1] = { item = item, rect = rect, rotated = rotated }
        rows[#rows + 1] = { id = item.id, w = rect.w, h = rect.h }
    end
    Storage.Transaction(function()
        for _, move in ipairs(moves) do
            Storage.Query(string.format(
                "UPDATE liferp_items SET container_id = %s, grid_x = %d, grid_y = %d, grid_w = %d, grid_h = %d, "
                    .. "rotated = %d, revision = revision + 1, updated_at = %d WHERE id = %s",
                Storage.Escape(target.id), move.rect.x, move.rect.y, move.rect.w, move.rect.h,
                move.rotated and 1 or 0, now(), Storage.Escape(move.item.id)
            ))
        end
        Storage.Query("DELETE FROM liferp_containers WHERE id = " .. Storage.Escape(row.id))
        bumpContainer(target.id)
    end)
    return true
end

local function itemModel(def)
    local model = def and def.model
    if type(model) == "string" and util.IsValidModel(model) then return model end
    Core.Diagnostics.Report("Inventory", "item_model_missing", tostring(model))
    return "models/props_junk/cardboard_box004a.mdl"
end

local function serializeItem(item)
    local def = definition(item.definitionId)
    return {
        id = item.id,
        definitionId = item.definitionId,
        name = def and def.name or "Unknown item",
        category = def and def.category or "Unknown",
        description = def and def.description or "This item definition is missing.",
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

local function serializeContainer(row)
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

-- =========================================================================================================
-- Operations
-- =========================================================================================================

local function operationRow(operationId)
    return Storage.Row("SELECT * FROM liferp_operations WHERE id = " .. Storage.Escape(operationId))
end

local function updateOperation(operationId, status, errorMessage)
    Storage.Query("UPDATE liferp_operations SET status = " .. Storage.Escape(status)
        .. ", error = " .. Storage.Escape(errorMessage)
        .. ", updated_at = " .. now()
        .. " WHERE id = " .. Storage.Escape(operationId))
end

local function worldPosition(ply)
    local range = LifeRP.Config.Get("inventory.drop_range") or 150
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

local function spawnWorldEntity(item)
    local existing = worldEntities[item.id]
    if IsValid(existing) then return existing end
    local entities = ents.FindByClass("liferp_item")
    for _, ent in ipairs(entities) do
        if IsValid(ent) and ent.LifeRPInstanceId == item.id then
            worldEntities[item.id] = ent
            return ent
        end
    end

    if #entities >= LifeRP.Config.Get("inventory.max_world_items") then
        Core.Diagnostics.Report("Inventory", "world_entity_limit", "World item capacity reached; pending operations will retry.")
        return nil
    end

    local def = definition(item.definitionId)
    local ent = ents.Create("liferp_item")
    if not IsValid(ent) then
        Core.Diagnostics.Report("Inventory", "world_entity_create_failed", "liferp_item is not registered")
        return nil
    end

    ent.LifeRPInstanceId = item.id
    ent.LifeRPItemName = def and def.name or "Unknown item"
    ent:SetPos(Vector(item.worldX or 0, item.worldY or 0, item.worldZ or 0))
    ent:SetAngles(Angle(0, item.worldAng or 0, 0))
    ent:SetModel(itemModel(def))
    ent:Spawn()
    ent:Activate()
    ent:SetNWString("LifeRP.ItemInstance", item.id)
    ent:SetNWString("LifeRP.ItemName", ent.LifeRPItemName)
    worldEntities[item.id] = ent
    return ent
end

local function finalizeDrop(operationId, characterId, itemId, position, entity)
    Storage.Transaction(function()
        Storage.Query(string.format(
            "UPDATE liferp_items SET location = %s, container_id = NULL, grid_x = NULL, grid_y = NULL, "
                .. "slot = NULL, world_x = %s, world_y = %s, world_z = %s, world_ang = %s, world_map = %s, "
                .. "world_entity = %s, op_id = NULL, revision = revision + 1, updated_at = %d WHERE id = %s",
            Storage.Escape(LOCATION.WORLD), Storage.Escape(position.x), Storage.Escape(position.y),
            Storage.Escape(position.z), Storage.Escape(position.ang), Storage.Escape(game.GetMap()),
            Storage.Escape(IsValid(entity) and entity:EntIndex() or nil), now(), Storage.Escape(itemId)
        ))
        updateOperation(operationId, Enums.OperationStatus.DONE, nil)
        storeRequest(operationId, "inventory.drop", "system", characterId, {
            itemId = itemId,
            location = LOCATION.WORLD,
            x = position.x,
            y = position.y,
            z = position.z,
        })
    end)
end

local function dropItem(ply, characterId, instanceId, quantity, requestId)
    local existing = requestResult(requestId, "inventory.drop")
    if existing then return existing end

    local operation = operationRow(requestId)
    if operation then
        if operation.status == Enums.OperationStatus.PENDING then
            local ok = pcall(function() SERVICE.ReconcileOperation(operation) end)
            if not ok then return U.Err("operation_pending", "The drop is still being reconciled.") end
        elseif operation.status == Enums.OperationStatus.FAILED then
            return U.Err("operation_failed", operation.error or "The drop failed.")
        end
        local reconciled = requestResult(requestId, "inventory.drop")
        if reconciled then return reconciled end
        return U.Err("operation_pending", "The drop is still being reconciled.")
    end

    local item = toItem(itemRow(instanceId))
    if not item or item.characterId ~= characterId then return U.Err("item_not_found", "The item was not found.") end
    if item.definitionId == POCKET_DEFINITION then
        return U.Err("pocket_permanent", "Your pocket cannot be dropped.")
    end
    local isEquipped = item.location == LOCATION.EQUIPMENT
    if item.location == LOCATION.GRID then
        if not accessibleContainer(characterId, item.containerId) then
            return U.Err("item_unavailable", "The item is not in a carried container.")
        end
    elseif not isEquipped then
        return U.Err("item_unavailable", "The item cannot be dropped from its current location.")
    end

    quantity = U.ToInt(quantity, 1, item.quantity)
    if not quantity then return U.Err("invalid_quantity", "Invalid quantity.") end
    if #ents.FindByClass("liferp_item") >= LifeRP.Config.Get("inventory.max_world_items") then
        return U.Err("world_limit", "The world item limit is reached. Your item remains stored; try again later.")
    end
    local def = definition(item.definitionId)
    -- A worn container holder can only leave worn with empty contents:
    -- they move to the bag first, or the drop is refused without moving anything.
    if isEquipped and quantity >= item.quantity and containerDefOf(def) then
        if not vacateAttached(characterId, item.id) then
            return U.Err("container_full", "Empty your container into the bag first.")
        end
    end
    local position = worldPosition(ply)
    local partial = quantity < item.quantity
    local dropId = partial and Storage.GenerateId("item") or item.id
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

    Storage.Transaction(function()
        Storage.Query(string.format(
            "INSERT INTO liferp_operations(id, kind, character_id, payload, status, created_at, updated_at) "
                .. "VALUES(%s, %s, %s, %s, %s, %d, %d)",
            Storage.Escape(requestId), Storage.Escape("drop"), Storage.Escape(characterId),
            Storage.Escape(Storage.JsonEncode(payload)), Storage.Escape(Enums.OperationStatus.PENDING), now(), now()
        ))

        if partial then
            Storage.Query("UPDATE liferp_items SET quantity = quantity - " .. quantity
                .. ", revision = revision + 1, updated_at = " .. now()
                .. " WHERE id = " .. Storage.Escape(item.id))
            Storage.Query(string.format(
                "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, grid_w, grid_h, "
                    .. "world_x, world_y, world_z, world_ang, world_map, op_id, revision, metadata, created_at, updated_at) "
                    .. "VALUES(%s, %s, %s, %d, %s, %d, %d, %s, %s, %s, %s, %s, %s, 0, %s, %d, %d)",
                Storage.Escape(dropId), Storage.Escape(characterId), Storage.Escape(item.definitionId), quantity,
                Storage.Escape(LOCATION.TRANSIT), item.w, item.h,
                Storage.Escape(position.x), Storage.Escape(position.y), Storage.Escape(position.z),
                Storage.Escape(ply:EyeAngles().y), Storage.Escape(game.GetMap()), Storage.Escape(requestId),
                Storage.Escape(Storage.JsonEncode(item.metadata)), now(), now()
            ))
        else
            Storage.Query(string.format(
                "UPDATE liferp_items SET location = %s, op_id = %s, world_x = %s, world_y = %s, world_z = %s, "
                    .. "world_ang = %s, world_map = %s, revision = revision + 1, updated_at = %d WHERE id = %s",
                Storage.Escape(LOCATION.TRANSIT), Storage.Escape(requestId),
                Storage.Escape(position.x), Storage.Escape(position.y), Storage.Escape(position.z),
                Storage.Escape(ply:EyeAngles().y), Storage.Escape(game.GetMap()), now(), Storage.Escape(item.id)
            ))
        end
    end)

    if isEquipped then stripItemWeapon(ply, item) end

    local dropItemRow = toItem(itemRow(dropId))
    if not dropItemRow then
        updateOperation(requestId, Enums.OperationStatus.FAILED, "Item vanished before world creation.")
        return U.Err("item_not_found", "The item vanished before it could be dropped.")
    end
    if partial and def then
        dropItemRow.definitionId = item.definitionId
    end

    local entity = spawnWorldEntity(dropItemRow)
    if not IsValid(entity) then
        pcall(function()
            SERVICE.ReconcileOperation(operationRow(requestId))
        end)
        return U.Err("world_spawn_failed", "The world item could not be created; it will be retried.")
    end

    local ok, err = pcall(finalizeDrop, requestId, characterId, dropId, {
        x = position.x, y = position.y, z = position.z, ang = ply:EyeAngles().y,
    }, entity)
    if not ok then
        Core.Diagnostics.Report("Inventory", "drop_finalize_failed", tostring(err))
        return U.Err("operation_pending", "The drop is pending reconciliation.")
    end

    notifyCharacter(characterId)
    return requestResult(requestId, "inventory.drop") or U.Ok({ itemId = dropId })
end

local function pickupItem(ply, instanceId, requestId, forcedContainerId)
    local existing = requestResult(requestId, "inventory.pickup")
    if existing then return existing end

    local operation = operationRow(requestId)
    if operation then
        if operation.status == Enums.OperationStatus.PENDING then
            pcall(function() SERVICE.ReconcileOperation(operation) end)
        end
        return requestResult(requestId, "inventory.pickup") or U.Err("operation_pending", "The pickup is pending reconciliation.")
    end

    local characterId = currentCharacter(ply)
    local item = toItem(itemRow(instanceId))
    if not item then return U.Err("item_not_found", "The item was not found.") end
    if item.location ~= LOCATION.WORLD then return U.Err("item_unavailable", "The item is not in the world.") end
    if item.worldMap and item.worldMap ~= game.GetMap() then
        return U.Err("wrong_map", "The item belongs to another map.")
    end

    local range = LifeRP.Config.Get("inventory.pickup_range") or 120
    local entity = worldEntities[item.id]
    local position = IsValid(entity) and entity:GetPos() or Vector(item.worldX or 0, item.worldY or 0, item.worldZ or 0)
    if ply:GetPos():Distance(position) > range then
        return U.Err("too_far", "The item is too far away.")
    end

    if not bagContainer(characterId) then return U.Err("no_bag", "The character has no bag container.") end
    ensureCharacterContainers(characterId)
    local width, height = item.w, item.h
    local targetRow
    if forcedContainerId then
        targetRow = accessibleContainer(characterId, forcedContainerId)
        if not targetRow then return U.Err("invalid_container", "That container is unavailable.") end
        if not freeRect(targetRow, rowsToItems(gridItems(targetRow.id)), width, height, nil) then
            return U.Err("inventory_full", "That container has no space for that item.")
        end
    elseif not choosePlacement(characterId, width, height, nil) then
        return U.Err("inventory_full", "Your containers have no space for that item.")
    end

    Storage.Transaction(function()
        Storage.Query(string.format(
            "INSERT INTO liferp_operations(id, kind, character_id, payload, status, created_at, updated_at) "
                .. "VALUES(%s, %s, %s, %s, %s, %d, %d)",
            Storage.Escape(requestId), Storage.Escape("pickup"), Storage.Escape(characterId),
            Storage.Escape(Storage.JsonEncode({
                itemId = item.id, characterId = characterId,
                containerId = targetRow and targetRow.id or nil,
                forced = forcedContainerId ~= nil,
            })),
            Storage.Escape(Enums.OperationStatus.PENDING), now(), now()
        ))
        Storage.Query("UPDATE liferp_items SET location = " .. Storage.Escape(LOCATION.TRANSIT)
            .. ", op_id = " .. Storage.Escape(requestId) .. ", world_entity = NULL, revision = revision + 1, updated_at = " .. now()
            .. " WHERE id = " .. Storage.Escape(item.id))
    end)

    if IsValid(entity) then
        entity._lrpRemoving = true
        worldEntities[item.id] = nil
        entity:Remove()
    end

    local ok, err = pcall(function()
        Storage.Transaction(function()
            local current = toItem(itemRow(item.id))
            if not current then throw("item_not_found", "The item vanished during pickup.") end
            local liveRow, rect, rotated
            if forcedContainerId then
                liveRow = accessibleContainer(characterId, forcedContainerId)
                if liveRow then
                    rect, rotated = freeRect(liveRow, rowsToItems(gridItems(liveRow.id)), current.w, current.h, nil)
                end
            else
                liveRow, rect, rotated = choosePlacement(characterId, current.w, current.h, nil)
            end
            if liveRow and rect then
                Storage.Query(string.format(
                    "UPDATE liferp_items SET location = %s, container_id = %s, grid_x = %d, grid_y = %d, "
                        .. "grid_w = %d, grid_h = %d, rotated = %d, slot = NULL, world_x = NULL, world_y = NULL, "
                        .. "world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, op_id = NULL, "
                        .. "revision = revision + 1, updated_at = %d WHERE id = %s",
                    Storage.Escape(LOCATION.GRID), Storage.Escape(liveRow.id), rect.x, rect.y,
                    rotated and current.h or current.w, rotated and current.w or current.h, rotated and 1 or 0,
                    now(), Storage.Escape(current.id)
                ))
            else
                Storage.Query("UPDATE liferp_items SET location = " .. Storage.Escape(LOCATION.RECOVERY)
                    .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, slot = NULL, world_x = NULL, "
                    .. "world_y = NULL, world_z = NULL, world_ang = NULL, world_map = NULL, world_entity = NULL, "
                    .. "op_id = NULL, revision = revision + 1, updated_at = " .. now()
                    .. " WHERE id = " .. Storage.Escape(current.id))
            end
            if liveRow and rect then bumpContainer(liveRow.id) else
                local bag = bagContainer(characterId)
                if bag then bumpContainer(bag.id) end
            end
            updateOperation(requestId, Enums.OperationStatus.DONE, nil)
            storeRequest(requestId, "inventory.pickup", ply, characterId, {
                itemId = item.id,
                location = rect and LOCATION.GRID or LOCATION.RECOVERY,
                containerId = liveRow and liveRow.id or nil,
            })
        end)
    end)

    if not ok then
        Core.Diagnostics.Report("Inventory", "pickup_finalize_failed", tostring(err))
        return U.Err("operation_pending", "The pickup is pending reconciliation.")
    end

    notifyCharacter(characterId)
    return requestResult(requestId, "inventory.pickup") or U.Err("operation_pending", "The pickup is pending.")
end

-- =========================================================================================================
-- Public operations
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
        if containerDefOf(definition(item.definitionId)) and not vacateAttached(characterId, item.id) then
            throw("container_full", "Empty your container into the bag first.")
        end

        local rows = rowsToItems(gridItems(bag.id))
        local rect, rotated = freeRect(bag, rows, item.w, item.h, nil)
        if not rect then throw("inventory_full", "The bag has no space for that item.") end

        stripItemWeapon(actor, item)

        Storage.Transaction(function()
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

-- =========================================================================================================
-- Service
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

local function pocketRowFor(ply)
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
local function pocketExternal(ply, characterId, pocket, entity)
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

SERVICE.GetDefinition = function(definitionId) return copyDefinition(definitions[definitionId]) end
SERVICE.GetItem = function(instanceId) return toItem(itemRow(instanceId)) end
SERVICE.NotifyCharacter = function(characterId) notifyCharacter(characterId) end

-- =========================================================================================================
-- Config application
-- =========================================================================================================

local function applyContainerSizes(payload)
    local bagCols = tonumber(payload.inventory.bag_cols) or 6
    local bagRows = tonumber(payload.inventory.bag_rows) or 4
    local pocketCols = tonumber(payload.inventory.pocket_cols) or 4
    local pocketRows = tonumber(payload.inventory.pocket_rows) or 2
    local confCols = tonumber(payload.inventory.confiscated_cols) or 8
    local confRows = tonumber(payload.inventory.confiscated_rows) or 8
    local changedCharacters = {}

    Storage.Transaction(function()
        local containers = Storage.Query("SELECT * FROM liferp_containers")
        for _, container in ipairs(containers) do
            local targetCols, targetRows
            if container.kind == BAG_KIND then
                targetCols, targetRows = bagCols, bagRows
            elseif container.kind == POCKET_KIND then
                targetCols, targetRows = pocketCols, pocketRows
            elseif container.kind == CONFISCATED_KIND then
                targetCols, targetRows = confCols, confRows
            end

            if targetCols and (tonumber(container.cols) ~= targetCols or tonumber(container.rows) ~= targetRows) then
                Storage.Query(string.format(
                    "UPDATE liferp_containers SET cols = %d, rows = %d, revision = revision + 1, updated_at = %d WHERE id = %s",
                    targetCols, targetRows, now(), Storage.Escape(container.id)
                ))
                local items = Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Storage.Escape(LOCATION.GRID)
                    .. " AND container_id = " .. Storage.Escape(container.id))
                local rows = rowsToItems(items)
                for _, item in ipairs(Grid.Overflowing(rows, targetCols, targetRows)) do
                    Storage.Query("UPDATE liferp_items SET location = " .. Storage.Escape(LOCATION.RECOVERY)
                        .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, revision = revision + 1, updated_at = "
                        .. now() .. " WHERE id = " .. Storage.Escape(item.id))
                    changedCharacters[item.characterId] = true
                end
            end
        end
    end)

    for characterId in pairs(changedCharacters) do notifyCharacter(characterId) end
end

local function applyConfig(payload)
    applyContainerSizes(payload)
    refreshDefinitions(payload)
end

-- =========================================================================================================
-- Lifecycle
-- =========================================================================================================

LifeRP.Core.Module("Inventory", {
    version = "0.3.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Storage", "Config", "Players" },
    api = {
        "Move", "Stack", "Equip", "Unequip", "Use", "Drop", "Snapshot",
        "GetDefinition", "RegisterWeaponAdapter", "ValidateConfig", "Recover",
        "Inspect", "SyncEquipment",
    },
    rawApi = { "GetDefinition" },
    reload = "server/inventory.lua",
    description = "Grid inventory, equipment, world items and recovery.",

    init = function(ctx)
        Storage = ctx.Service("Storage")
        adapters.swep = adapters.swep or {
            Equip = function(ply, item, def)
                local class = weaponClassFor(item, def)
                if not class or class == "" then
                    error("Weapon class missing", 0)
                end
                if ply:HasWeapon(class) then
                    error("Weapon class already in use", 0)
                end
                local weapon = ply:Give(class)
                if not IsValid(weapon) then error("Could not give weapon", 0) end
                return weapon
            end,
            Unequip = function(ply, item)
                local weapon = findWeaponByInstance(ply, item.id)
                if IsValid(weapon) then
                    weapon.LifeRPInstanceId = nil
                    weapon:Remove()
                end
            end,
        }

        for _, name in ipairs({
            "Move", "Stack", "Equip", "Unequip", "Use", "Drop", "Snapshot",
            "GetDefinition", "RegisterWeaponAdapter", "ValidateConfig", "Recover",
            "Inspect", "SyncEquipment",
        }) do
            ctx.Api[name] = INVENTORY[name]
        end
        ctx.SetService(SERVICE)
    end,

    canReload = function()
        local pending = tonumber(Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_operations WHERE status = "
            .. Storage.Escape(Enums.OperationStatus.PENDING))) or 0
        if pending > 0 then return false, "pending operations need reconciliation" end
        local transit = tonumber(Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_items WHERE location = "
            .. Storage.Escape(LOCATION.TRANSIT))) or 0
        if transit > 0 then return false, "items are in transit" end
        return true
    end,

    exportState = function()
        return {
            adapters = adapters,
            worldEntities = worldEntities,
        }
    end,

    importState = function(_, state)
        if type(state) == "table" then
            if type(state.adapters) == "table" then adapters = state.adapters end
            if type(state.worldEntities) == "table" then worldEntities = state.worldEntities end
        end
    end,

    start = function(ctx)
        refreshDefinitions(LifeRP.Config.GetAll())


        local configService = Core.Service("Config")
        if configService and configService.OnChange then
            configService.OnChange("Inventory", applyConfig)
            ctx.OnCleanup(function()
                local live = Core.Service("Config")
                if live and live.OnChange then live.OnChange("Inventory", nil) end
            end)
        end

        ctx.Hook("InitPostEntity", function()
            timer.Simple(1, function() SERVICE.Reconcile() end)
        end)
        ctx.Hook("PostCleanupMap", function()
            timer.Simple(2, function() SERVICE.Reconcile() end)
        end)
        timer.Simple(1, function() SERVICE.Reconcile() end)
        ctx.Hook("ShutDown", function() shuttingDown = true end)
        ctx.Hook("PlayerDroppedWeapon", function(ply, weapon)
            if IsValid(weapon) and weapon.LifeRPInstanceId then return true end
        end)
        ctx.Hook("PlayerCanPickupWeapon", function(ply, weapon)
            if IsValid(weapon) and weapon.LifeRPInstanceId then return false end
        end)
        ctx.Hook("AllowPlayerPickup", function(ply, ent)
            if IsValid(ent) and ent:GetClass() == "liferp_item" then return false end
        end)

        ctx.Timer(60, 0, function() SERVICE.Reconcile() end)

        ctx.Command("inventory", "Open the inventory.", function(ply)
            Core.OpenMenu(ply, "inventory")
        end)

        ctx.Action("inventory.snapshot", function(ply)
            return INVENTORY.Snapshot(ply)
        end, { rate = { max = 10, window = 10 } })

        ctx.Action("inventory.move", function(ply, data)
            return INVENTORY.Move(ply, data)
        end, { rate = { max = 40, window = 10 } })

        ctx.Action("inventory.stack", function(ply, data)
            return INVENTORY.Stack(ply, data.itemId, data.requestId)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("inventory.equip", function(ply, data)
            return INVENTORY.Equip(ply, data.itemId, data.requestId)
        end, { rate = { max = 10, window = 10 } })

        ctx.Action("inventory.unequip", function(ply, data)
            return INVENTORY.Unequip(ply, data.itemId, data.requestId)
        end, { rate = { max = 10, window = 10 } })

        ctx.Action("inventory.use", function(ply, data)
            return INVENTORY.Use(ply, data.itemId, data.requestId)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("inventory.drop", function(ply, data)
            return INVENTORY.Drop(ply, data.itemId, data.quantity, data.requestId)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("admin.inspectItem", function(ply, data)
            return function(done)
                A.Check(ply, Enums.Privilege.INVENTORY_INSPECT, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to inspect items.")) return end
                    done(SERVICE.InspectItem(data.itemId))
                end)
            end
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("admin.returnItem", function(ply, data)
            return function(done)
                A.Check(ply, Enums.Privilege.INVENTORY_REPAIR, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to repair items.")) return end
                    local ok, result = pcall(SERVICE.ReturnItemToBag, data.itemId)
                    if not ok then
                        result = U.IsThrown(result) and U.FromThrown(result) or U.Err("internal_error", tostring(result))
                    end
                    if LifeRP.Admin and LifeRP.Admin.Audit then
                        pcall(LifeRP.Admin.Audit, ply, "inventory.return", data.itemId, { ok = result.ok })
                    end
                    done(result)
                end)
            end
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("admin.reconcile", function(ply)
            return function(done)
                A.Check(ply, Enums.Privilege.INVENTORY_REPAIR, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to reconcile inventory.")) return end
                    local result = SERVICE.Reconcile()
                    if LifeRP.Admin and LifeRP.Admin.Audit then
                        pcall(LifeRP.Admin.Audit, ply, "inventory.reconcile", nil, { ok = result.ok })
                    end
                    done(result)
                end)
            end
        end, { rate = { max = 2, window = 30 } })
    end,

    health = function()
        return {
            definitions = U.Count(definitions),
            adapters = U.Count(adapters),
            worldEntities = U.Count(worldEntities),
            worldEntityLimit = LifeRP.Config.Get("inventory.max_world_items"),
        }
    end,
})
