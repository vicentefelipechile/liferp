-- =========================================================================================================
-- LifeRP / server/inventory.lua
-- Inventory category root: shared item/container helpers, definitions, config application and service surface.
-- Children (inventory.grid, inventory.equipment, inventory.delivery, inventory.world, inventory.repair,
-- inventory.item_use, inventory.shipments) implement operations via their own handles and publish onto Shared.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Grid = LifeRP.Internal.Grid

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Inventory = LifeRP.Core.Extend("inventory")
local Shared = Inventory.Shared

Inventory.Requires("Storage", "Config", "Players")

local LOCATION = Enums.InventoryLocation
local BAG_KIND = Enums.ContainerKind.BAG
local POCKET_KIND = Enums.ContainerKind.POCKET
local ATTACHED_KIND = Enums.ContainerKind.ATTACHED
local CONFISCATED_KIND = Enums.ContainerKind.CONFISCATED
local POCKET_DEFINITION = "pocket"
local FALLBACK_MODEL = "models/props_junk/cardboard_box004a.mdl"
local RECONCILE_INTERVAL = 60
local WEAPON_BATCH_MAX_STACK = 10
local SHIPMENT_CLASS = "liferp_shipment"
-- Free loadout and locker weapons have no inventory row: they must never be
-- dropped or picked up as transferable world weapons (AGENTS.md §6.2).
local UNLINKED_WEAPON_CLASSES = {
    gmod_tool = true, weapon_physgun = true, weapon_physcannon = true,
    weapon_empty_hands = true, fesi_moneygiver = true, gmod_camera = true,
    liferp_stunstick = true, liferp_arreststick = true, liferp_unarreststick = true,
    liferp_medkit = true, liferp_keypadcracker = true,
}

-- State lives on the stable category holder so reloads keep table identity.
-- Tables are only ever mutated in place, never replaced.
Shared.definitions = Shared.definitions or {}
Shared.adapters = Shared.adapters or {}
Shared.worldEntities = Shared.worldEntities or {}
Shared.reconciling = Shared.reconciling or false
Shared.shuttingDown = Shared.shuttingDown or false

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
    local characterId = players.GetCharacterId(actor)
    if not characterId then throw("no_character", "Select a character first.") end
    return characterId
end

local function isRestrictedDefinition(definitionId)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = 'restricted_goods'")
    if not row then return false end
    local map = Shared.Storage.JsonDecode(row.value, {})
    return type(map) == "table" and map[definitionId] ~= nil
end

local function itemRow(instanceId)
    if type(instanceId) ~= "string" or instanceId == "" then return nil end
    return Shared.Storage.Row("SELECT * FROM liferp_items WHERE id = " .. Shared.Storage.Escape(instanceId))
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
        metadata = Shared.Storage.JsonDecode(row.metadata, {}),
        createdAt = tonumber(row.created_at) or 0,
        updatedAt = tonumber(row.updated_at) or 0,
    }
end

local function definition(definitionId, payload)
    if payload then
        local source = {}
        for _, item in ipairs(payload.items or {}) do source[item.id] = item end
        return source[definitionId]
    end
    return Shared.definitions[definitionId]
end

local function copyDefinition(value)
    return value and U.Copy(value) or nil
end

local function refreshDefinitions(payload)
    for key in pairs(Shared.definitions) do Shared.definitions[key] = nil end
    local list = payload and payload.items or LifeRP.Config.Get("items")
    for _, item in ipairs(list or {}) do
        Shared.definitions[item.id] = item
    end
end

local function containerRow(characterId, kind)
    return Shared.Storage.Row("SELECT * FROM liferp_containers WHERE character_id = " .. Shared.Storage.Escape(characterId)
        .. " AND kind = " .. Shared.Storage.Escape(kind))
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
    return Shared.Storage.Query("SELECT * FROM liferp_containers WHERE character_id = " .. Shared.Storage.Escape(characterId)
        .. " ORDER BY kind, id")
end

-- Only containers the owner can currently read/write: bag, pocket, addon
-- containers and attached containers whose holder is equipped right now.
-- Confiscated is police storage, never accessible here.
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
    local cols = LifeRP.Config.Get("inventory.pocket_cols")
    local rows = LifeRP.Config.Get("inventory.pocket_rows")
    Shared.Storage.Query(string.format(
        "INSERT OR IGNORE INTO liferp_containers(id, character_id, kind, cols, rows, revision, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %d, 0, %d)",
        Shared.Storage.Escape("pocket_" .. characterId), Shared.Storage.Escape(characterId), Shared.Storage.Escape(POCKET_KIND),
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
    Shared.Storage.Query(string.format(
        "INSERT OR IGNORE INTO liferp_containers(id, character_id, kind, cols, rows, revision, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %d, 0, %d)",
        Shared.Storage.Escape("att_" .. holderItemId), Shared.Storage.Escape(characterId), Shared.Storage.Escape(kind),
        cols, rows, now()
    ))
    return containerRow(characterId, kind)
end

local function gridItems(containerId)
    return Shared.Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Shared.Storage.Escape(LOCATION.GRID)
        .. " AND container_id = " .. Shared.Storage.Escape(containerId))
end

local function equipmentItems(characterId)
    return Shared.Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Shared.Storage.Escape(LOCATION.EQUIPMENT)
        .. " AND character_id = " .. Shared.Storage.Escape(characterId) .. " ORDER BY id")
end

local function rowsToItems(rows)
    local items = {}
    for _, row in ipairs(rows or {}) do items[#items + 1] = toItem(row) end
    return items
end

local function bumpContainer(containerId)
    Shared.Storage.Query("UPDATE liferp_containers SET revision = revision + 1, updated_at = " .. now()
        .. " WHERE id = " .. Shared.Storage.Escape(containerId))
end

local function metadataForDefinition(def)
    return {
        adapter = def.adapter or "",
        weapon_class = def.weapon_class or "",
    }
end

local function insertItemTx(characterId, def, quantity, location, fields)
    fields = fields or {}
    local instanceId = Shared.Storage.GenerateId("item")
    local width = U.ToInt(fields.w, 1, 8) or U.ToInt(def.width, 1, 8) or 1
    local height = U.ToInt(fields.h, 1, 8) or U.ToInt(def.height, 1, 8) or 1
    local metadata = fields.metadata or metadataForDefinition(def)
    Shared.Storage.Query(string.format(
        "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, container_id, "
            .. "grid_x, grid_y, grid_w, grid_h, rotated, slot, world_x, world_y, world_z, world_ang, "
            .. "world_map, world_entity, op_id, revision, metadata, created_at, updated_at) "
            .. "VALUES(%s, %s, %s, %d, %s, %s, %d, %d, %d, %d, %d, %s, %s, %s, %s, %s, %s, %s, %s, 0, %s, %d, %d)",
        Shared.Storage.Escape(instanceId), Shared.Storage.Escape(characterId), Shared.Storage.Escape(def.id), quantity,
        Shared.Storage.Escape(location), Shared.Storage.Escape(fields.containerId),
        tonumber(fields.x) or 0, tonumber(fields.y) or 0, width, height,
        fields.rotated and 1 or 0, Shared.Storage.Escape(fields.slot),
        Shared.Storage.Escape(fields.worldX), Shared.Storage.Escape(fields.worldY), Shared.Storage.Escape(fields.worldZ),
        Shared.Storage.Escape(fields.worldAng), Shared.Storage.Escape(fields.worldMap), Shared.Storage.Escape(fields.worldEntity),
        Shared.Storage.Escape(fields.opId), Shared.Storage.Escape(Shared.Storage.JsonEncode(metadata)), now(), now()
    ))
    return instanceId
end

-- Catalog flag decides batch behavior so addons do not need gamemode id checks.
local function isWeaponBatch(def)
    if type(def) ~= "table" then return false end
    if type(def.weapon_class) ~= "string" or def.weapon_class == "" then return false end
    if def.weapon_batch == false then return false end
    if def.weapon_batch == true then return true end
    -- Older catalogs omit the flag: shop weapons are batches; loadout-only tools are not.
    return def.purchasable ~= false or def.sellable ~= false
end

local function isStackable(def)
    if isWeaponBatch(def) then return true end
    return def and def.stackable or false
end

local function maxStack(def)
    if isWeaponBatch(def) then
        if def.stackable then return math.max(1, tonumber(def.max_stack) or WEAPON_BATCH_MAX_STACK) end
        return WEAPON_BATCH_MAX_STACK
    end
    if not def or not def.stackable then return 1 end
    return math.max(1, tonumber(def.max_stack) or 1)
end

local function freeRect(container, items, width, height, excludeId)
    return Grid.FindFreeRotated(items, tonumber(container.cols) or 0, tonumber(container.rows) or 0,
        width, height, excludeId)
end

local function requestResult(requestId, kind)
    local row = Shared.Storage.Row("SELECT kind, result FROM liferp_requests WHERE id = " .. Shared.Storage.Escape(requestId))
    if not row then return nil end
    if row.kind ~= kind then
        return U.Err("request_conflict", "That request id was already used for another operation.")
    end
    return U.Ok(Shared.Storage.JsonDecode(row.result, {}))
end

local function storeRequest(requestId, kind, actor, characterId, result)
    Shared.Storage.Query(string.format(
        "INSERT OR IGNORE INTO liferp_requests(id, kind, actor, character_id, result, created_at) VALUES(%s, %s, %s, %s, %s, %d)",
        Shared.Storage.Escape(requestId), Shared.Storage.Escape(kind), Shared.Storage.Escape(actorLabel(actor)),
        Shared.Storage.Escape(characterId), Shared.Storage.Escape(Shared.Storage.JsonEncode(result)), now()
    ))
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
    return Shared.adapters[adapterId], adapterId
end

local function weaponClassFor(item, def)
    local class = def and def.weapon_class or nil
    if type(class) ~= "string" or class == "" then
        class = item.metadata and item.metadata.weapon_class
    end
    return class
end

local function linkWeapon(ply, item, weapon)
    if not IsValid(weapon) then return end
    weapon.LifeRPInstanceId = item.id
    weapon:SetNWString("LifeRP.ItemInstance", item.id)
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

local function itemModel(def)
    local model = def and def.model
    if type(model) == "string" and util.IsValidModel(model) then return model end
    Core.Diagnostics.Report("Inventory", "item_model_missing", tostring(model))
    return FALLBACK_MODEL
end

local function notifyCharacter(characterId)
    local ok, pushed, captured = Core.Diagnostics.Capture(function()
        local players = Core.Service("Players")
        local ply = players.GetPlayerByCharacterId(characterId)
        if not ply then return false end
        -- Snapshot lives in inventory.equipment; resolve it at call time so
        -- load order and per-file reloads cannot leave a stale or nil alias.
        local snapshot = Shared.snapshot
        local snapOk, state, snapCaptured = Core.Diagnostics.Capture(snapshot, characterId)
        if not snapOk then
            Core.Diagnostics.ReportCaptured("Inventory", "snapshot_push_failed", snapCaptured,
                "inventory snapshot for character " .. tostring(characterId) .. " raised: "
                    .. Core.Diagnostics.ErrorText(snapCaptured.error), {
                    characterId = characterId,
                    expected = "inventory snapshot function returns the character snapshot table",
                    found = Core.Diagnostics.ErrorText(snapCaptured.error),
                    error = snapCaptured.error,
                })
            Core.Push(ply, "inventory.changed", {})
            return false
        end
        Core.Push(ply, "inventory.changed", state)
        return true
    end)
    if not ok then
        Core.Diagnostics.ReportCaptured("Inventory", "notify_failed", captured,
            "inventory notify for character " .. tostring(characterId) .. " raised: "
                .. Core.Diagnostics.ErrorText(captured.error), {
                characterId = characterId,
                expected = "online player for the character receives the inventory.changed push",
                found = Core.Diagnostics.ErrorText(captured.error),
                error = captured.error,
            })
        return false
    end
    return pushed == true
end

local function notifyItemOwner(item)
    if item and item.characterId then notifyCharacter(item.characterId) end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function applyContainerSizes(payload)
    local bagCols = tonumber(payload.inventory.bag_cols) or 6
    local bagRows = tonumber(payload.inventory.bag_rows) or 4
    local pocketCols = tonumber(payload.inventory.pocket_cols) or 4
    local pocketRows = tonumber(payload.inventory.pocket_rows) or 2
    local confCols = tonumber(payload.inventory.confiscated_cols) or 8
    local confRows = tonumber(payload.inventory.confiscated_rows) or 8
    local changedCharacters = {}

    Shared.Storage.Transaction(function()
        local containers = Shared.Storage.Query("SELECT * FROM liferp_containers")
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
                Shared.Storage.Query(string.format(
                    "UPDATE liferp_containers SET cols = %d, rows = %d, revision = revision + 1, updated_at = %d WHERE id = %s",
                    targetCols, targetRows, now(), Shared.Storage.Escape(container.id)
                ))
                local items = Shared.Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Shared.Storage.Escape(LOCATION.GRID)
                    .. " AND container_id = " .. Shared.Storage.Escape(container.id))
                local rows = rowsToItems(items)
                for _, item in ipairs(Grid.Overflowing(rows, targetCols, targetRows)) do
                    Shared.Storage.Query("UPDATE liferp_items SET location = " .. Shared.Storage.Escape(LOCATION.RECOVERY)
                        .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, revision = revision + 1, updated_at = "
                        .. now() .. " WHERE id = " .. Shared.Storage.Escape(item.id))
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

local function getDefinition(definitionId)
    return copyDefinition(Shared.definitions[definitionId])
end

local function getItem(instanceId)
    return toItem(itemRow(instanceId))
end

local function notifyInventory(characterId)
    -- notifyCharacter reports its own failures with character context.
    return notifyCharacter(characterId)
end

local function registerWeaponAdapter(adapterId, contract)
    if type(adapterId) ~= "string" or not adapterId:match("^[a-z][a-z0-9_%-]*$") then
        return U.Err("invalid_adapter", "Invalid adapter id.")
    end
    if type(contract) ~= "table" or type(contract.Equip) ~= "function" or type(contract.Unequip) ~= "function" then
        return U.Err("invalid_adapter", "Adapters require Equip and Unequip functions.")
    end
    Shared.adapters[adapterId] = contract
    return U.Ok(true)
end

local function validateConfig(payload)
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
        if not Shared.adapters[adapterId] then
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

local function canReload()
    local pending = tonumber(Shared.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_operations WHERE status = "
        .. Shared.Storage.Escape(Enums.OperationStatus.PENDING))) or 0
    if pending > 0 then return false, "pending operations need reconciliation" end
    local transit = tonumber(Shared.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_items WHERE location = "
        .. Shared.Storage.Escape(LOCATION.TRANSIT))) or 0
    if transit > 0 then return false, "items are in transit" end
    return true
end

Shared.LOCATION = LOCATION
Shared.BAG_KIND = BAG_KIND
Shared.POCKET_KIND = POCKET_KIND
Shared.ATTACHED_KIND = ATTACHED_KIND
Shared.CONFISCATED_KIND = CONFISCATED_KIND
Shared.ITEM_USE = Enums.ItemUse
Shared.POCKET_DEFINITION = POCKET_DEFINITION
Shared.throw = throw
Shared.now = now
Shared.actorLabel = actorLabel
Shared.currentCharacter = currentCharacter
Shared.isRestrictedDefinition = isRestrictedDefinition
Shared.itemRow = itemRow
Shared.toItem = toItem
Shared.definition = definition
Shared.copyDefinition = copyDefinition
Shared.refreshDefinitions = refreshDefinitions
Shared.containerRow = containerRow
Shared.bagContainer = bagContainer
Shared.confiscatedContainer = confiscatedContainer
Shared.equipmentContainerId = equipmentContainerId
Shared.attachedKind = attachedKind
Shared.attachedHolderId = attachedHolderId
Shared.characterContainers = characterContainers
Shared.accessibleContainers = accessibleContainers
Shared.accessibleContainer = accessibleContainer
Shared.placementContainers = placementContainers
Shared.ensurePocketContainer = ensurePocketContainer
Shared.containerDefOf = containerDefOf
Shared.ensureAttachedContainer = ensureAttachedContainer
Shared.gridItems = gridItems
Shared.equipmentItems = equipmentItems
Shared.rowsToItems = rowsToItems
Shared.bumpContainer = bumpContainer
Shared.metadataForDefinition = metadataForDefinition
Shared.insertItemTx = insertItemTx
Shared.maxStack = maxStack
Shared.isWeaponBatch = isWeaponBatch
Shared.isStackable = isStackable
Shared.WEAPON_BATCH_MAX_STACK = WEAPON_BATCH_MAX_STACK
Shared.SHIPMENT_CLASS = SHIPMENT_CLASS
Shared.freeRect = freeRect
Shared.requestResult = requestResult
Shared.storeRequest = storeRequest
Shared.findWeaponByInstance = findWeaponByInstance
Shared.adapterFor = adapterFor
Shared.weaponClassFor = weaponClassFor
Shared.linkWeapon = linkWeapon
Shared.stripItemWeapon = stripItemWeapon
Shared.itemModel = itemModel
Shared.notifyCharacter = notifyCharacter
Shared.notifyItemOwner = notifyItemOwner
Shared.applyContainerSizes = applyContainerSizes
Shared.applyConfig = applyConfig
Shared.GetDefinition = getDefinition
Shared.GetItem = getItem
Shared.NotifyCharacter = notifyCharacter
Shared.NotifyInventory = notifyInventory

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Inventory.RawApi("GetDefinition")
Inventory.Api("GetDefinition", getDefinition)
Inventory.Api("RegisterWeaponAdapter", registerWeaponAdapter)
Inventory.Api("ValidateConfig", validateConfig)

Inventory.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
    Shared.shuttingDown = false
    Shared.adapters.swep = Shared.adapters.swep or {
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
end)

Inventory.Health(function()
    return {
        definitions = U.Count(Shared.definitions),
        adapters = U.Count(Shared.adapters),
        worldEntities = U.Count(Shared.worldEntities),
        worldEntityLimit = LifeRP.Config.Get("inventory.max_world_items"),
    }
end)

Inventory.Start(function(ctx)
    refreshDefinitions(LifeRP.Config.GetAll())

    local configService = Core.Service("Config")
    configService.OnChange("Inventory", applyConfig)
    ctx.OnCleanup(function()
        local live = Core.Service("Config")
        live.OnChange("Inventory", nil)
    end)

    Inventory.Hook("InitPostEntity", function()
        Inventory.TimerSimple(1, function()
            Shared.Reconcile()
        end)
    end)
    Inventory.Hook("PostCleanupMap", function()
        Inventory.TimerSimple(2, function()
            Shared.Reconcile()
        end)
    end)
    Inventory.TimerSimple(1, function()
        Shared.Reconcile()
    end)
    Inventory.Hook("ShutDown", function() Shared.shuttingDown = true end)
    Inventory.Hook("PlayerDroppedWeapon", function(ply, weapon)
        if IsValid(weapon) and weapon.LifeRPInstanceId then return true end
    end)
    Inventory.Hook("canDropWeapon", function(ply, weapon)
        if IsValid(weapon) and (weapon.LifeRPLockerWeapon or UNLINKED_WEAPON_CLASSES[weapon:GetClass()]) then return false end
    end)
    -- Give() also passes through this hook: a just-given loadout weapon has no
    -- owner (or the player as owner) and must be allowed; dropped copies stay
    -- with their owner, and instance/locker weapons never enter through here.
    Inventory.Hook("PlayerCanPickupWeapon", function(ply, weapon)
        if not IsValid(weapon) then return end
        if weapon.LifeRPInstanceId or weapon.LifeRPLockerWeapon then return false end
        if UNLINKED_WEAPON_CLASSES[weapon:GetClass()] then
            local owner = weapon:GetOwner()
            if IsValid(owner) and owner ~= ply then return false end
        end
    end)
    Inventory.Hook("AllowPlayerPickup", function(ply, ent)
        if IsValid(ent) and (ent:GetClass() == "liferp_item" or ent:GetClass() == SHIPMENT_CLASS) then return false end
    end)

    Inventory.Timer(RECONCILE_INTERVAL, 0, function()
        Shared.Reconcile()
    end)

    Inventory.Command("inventory", "Open the inventory.", function(ply)
        Core.OpenMenu(ply, "inventory")
    end)
end)

-- Reload guard: handles expose no CanReload, so publish it on the root desc
-- now that the Api calls above have ensured the desc exists.
local record = Core.GetRecord("inventory")
if record and record.desc then record.desc.canReload = canReload end
