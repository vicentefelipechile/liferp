-- =========================================================================================================
-- LifeRP / server/inventory/helpers.lua
-- Inventory helpers: definitions, containers, rows and delivery primitives.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Grid = LifeRP.Internal.Grid
local A = LifeRP.Internal.Admin
local Internal = LifeRP.Modules.Folder("inventory")
local INVENTORY = LifeRP.Modules.Table("inventory", "INVENTORY")
local SERVICE = LifeRP.Modules.Table("inventory", "SERVICE")
local definitions = LifeRP.Modules.Table("inventory", "definitions")
local adapters = LifeRP.Modules.Table("inventory", "adapters")
local worldEntities = LifeRP.Modules.Table("inventory", "worldEntities")
local respawnQueue = LifeRP.Modules.Table("inventory", "respawnQueue")
Internal.reconciling = false
Internal.shuttingDown = false

local LOCATION = Enums.InventoryLocation
local BAG_KIND = Enums.ContainerKind.BAG
local POCKET_KIND = Enums.ContainerKind.POCKET
local ATTACHED_KIND = Enums.ContainerKind.ATTACHED
local CONFISCATED_KIND = Enums.ContainerKind.CONFISCATED
local ITEM_USE = Enums.ItemUse
local POCKET_DEFINITION = "pocket"

local function throw(code, message, fields)
    error(U.Thrown(code, message, fields), 0)
end

local function now()
    return os.time()
end

local function isRestrictedDefinition(definitionId)
    local row = Storage.Row("SELECT value FROM liferp_meta WHERE key = 'restricted_goods'")
    if not row then return false end
    local map = Storage.JsonDecode(row.value, {})
    return type(map) == "table" and map[definitionId] ~= nil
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
function placementContainers(characterId)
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

function ensurePocketContainer(characterId)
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

function containerDefOf(def)
    local cols = tonumber(def and def.container_cols) or 0
    local rows = tonumber(def and def.container_rows) or 0
    if cols > 0 and rows > 0 then return cols, rows end
    return nil
end

function ensureAttachedContainer(characterId, holderItemId)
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


function gridItems(containerId)
    return Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Storage.Escape(LOCATION.GRID)
        .. " AND container_id = " .. Storage.Escape(containerId))
end

function equipmentItems(characterId)
    return Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Storage.Escape(LOCATION.EQUIPMENT)
        .. " AND character_id = " .. Storage.Escape(characterId) .. " ORDER BY id")
end

function rowsToItems(rows)
    local items = {}
    for _, row in ipairs(rows or {}) do items[#items + 1] = toItem(row) end
    return items
end

function bumpContainer(containerId)
    Storage.Query("UPDATE liferp_containers SET revision = revision + 1, updated_at = " .. now()
        .. " WHERE id = " .. Storage.Escape(containerId))
end

function metadataForDefinition(def)
    return {
        adapter = def.adapter or "",
        weapon_class = def.weapon_class or "",
    }
end

function insertItemTx(characterId, def, quantity, location, fields)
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

function maxStack(def)
    if not def or not def.stackable then return 1 end
    return math.max(1, tonumber(def.max_stack) or 1)
end

function freeRect(container, items, width, height, excludeId)
    return Grid.FindFreeRotated(items, tonumber(container.cols) or 0, tonumber(container.rows) or 0,
        width, height, excludeId)
end

