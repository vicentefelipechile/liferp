-- =========================================================================================================
-- LifeRP / server/inventory/shipments.lua
-- Weapon supply crates and droppable weapon batches for the inventory category.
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

local Shipments = LifeRP.Core.Extend("inventory").To("shipments")
local Shared = Shipments.Category().Shared

local LOCATION = Enums.InventoryLocation
local SHIPMENT_CLASS = "liferp_shipment"
local SHIPMENT_MODEL = "models/items/item_item_crate.mdl"
local FALLBACK_CRATE_MODEL = "models/props_junk/cardboard_box004a.mdl"
local CRATE_HEALTH = 50
local SHIPMENT_WIDTH = 2
local SHIPMENT_HEIGHT = 2
local MERGE_RANGE = 48
local USE_RANGE_FALLBACK = 120
local SPAWN_FORWARD = 48
local SPAWN_HEIGHT = 16
local FALLBACK_AMMO = 12
local DROP_HEIGHT = 40
local SHIPMENT_META_KEY = "shipment"
local HEALTH_META_KEY = "health"
local ENTITY_META_KEY = "entity"
local NW_ITEM_NAME = "LifeRP.ItemName"
local NW_ITEM_QUANTITY = "LifeRP.ItemQuantity"
local NW_WEAPON_MODEL = "LifeRP.WeaponModel"
local NW_SHIPMENT_REMAINING = "LifeRP.ShipmentRemaining"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function isWeaponBatch(def)
    return Shared.isWeaponBatch(def)
end

local function isShipment(item)
    local metadata = item and item.metadata
    return type(metadata) == "table" and metadata[SHIPMENT_META_KEY] == true
end

local function crateModel()
    if util.IsValidModel(SHIPMENT_MODEL) then return SHIPMENT_MODEL end
    return FALLBACK_CRATE_MODEL
end

local function playerByCharacter(characterId)
    local players = Core.Service("Players")
    return players.GetPlayerByCharacterId(characterId)
end

local function spawnPosition(ply)
    if not IsValid(ply) then return Vector(0, 0, 0), 0 end
    local position = ply:GetPos() + ply:GetAimVector() * SPAWN_FORWARD + Vector(0, 0, SPAWN_HEIGHT)
    return position, ply:EyeAngles().y
end

local function useRange()
    return LifeRP.Config.Get("inventory.pickup_range")
end

local function worldEntityOf(item)
    local existing = Shared.worldEntities[item.id]
    if IsValid(existing) then return existing end
    return Shared.spawnWorldEntity(item)
end

local function writeMetadata(itemId, metadata)
    Shared.Storage.Query("UPDATE liferp_items SET metadata = " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(metadata))
        .. ", revision = revision + 1, updated_at = " .. Shared.now()
        .. " WHERE id = " .. Shared.Storage.Escape(itemId))
end

local function ammoForClass(class)
    if type(class) ~= "string" or class == "" then return nil, 0 end
    if not weapons or type(weapons.Get) ~= "function" then return nil, FALLBACK_AMMO end
    local ok, weapon = pcall(weapons.Get, class)
    if not ok or type(weapon) ~= "table" or type(weapon.Primary) ~= "table" then
        return nil, FALLBACK_AMMO
    end
    local ammoType = weapon.Primary.Ammo
    if type(ammoType) ~= "string" or ammoType == "" or ammoType == "none" then
        return nil, 0
    end
    local clip = tonumber(weapon.Primary.DefaultClip) or tonumber(weapon.Primary.ClipSize) or FALLBACK_AMMO
    if clip <= 0 then clip = FALLBACK_AMMO end
    return ammoType, clip
end

local function giveAmmo(ply, class)
    local ammoType, clip = ammoForClass(class)
    if not ammoType or clip <= 0 then return 0 end
    ply:GiveAmmo(clip, ammoType, true)
    return clip
end

local function equippedWeaponItem(characterId, class)
    for _, item in ipairs(Shared.rowsToItems(Shared.equipmentItems(characterId))) do
        local def = Shared.definition(item.definitionId)
        if Shared.weaponClassFor(item, def) == class then return item end
    end
    return nil
end

local function requireNearWorldItem(ply, item)
    if not IsValid(ply) or not ply:Alive() then Shared.throw("invalid_actor", "Invalid player.") end
    if not item or item.location ~= LOCATION.WORLD then Shared.throw("item_unavailable", "The item is not in the world.") end
    if item.worldMap and item.worldMap ~= game.GetMap() then Shared.throw("wrong_map", "The item belongs to another map.") end
    local entity = worldEntityOf(item)
    local position = IsValid(entity) and entity:GetPos() or Vector(item.worldX or 0, item.worldY or 0, item.worldZ or 0)
    if ply:GetPos():Distance(position) > useRange() then Shared.throw("too_far", "The item is too far away.") end
    return entity
end

local function restoreWorldUnit(item)
    Shared.Storage.Transaction(function()
        if item.quantity <= 1 then
            Shared.Storage.Query(string.format(
                "INSERT INTO liferp_items(id, character_id, definition_id, quantity, location, world_x, world_y, world_z, world_ang, world_map, metadata, created_at, updated_at) "
                    .. "VALUES(%s, %s, %s, 1, %s, %s, %s, %s, %s, %s, %s, %d, %d)",
                Shared.Storage.Escape(item.id), Shared.Storage.Escape(item.characterId), Shared.Storage.Escape(item.definitionId),
                Shared.Storage.Escape(LOCATION.WORLD), Shared.Storage.Escape(item.worldX), Shared.Storage.Escape(item.worldY),
                Shared.Storage.Escape(item.worldZ), Shared.Storage.Escape(item.worldAng), Shared.Storage.Escape(item.worldMap),
                Shared.Storage.Escape(Shared.Storage.JsonEncode(item.metadata or {})), Shared.now(), Shared.now()))
        else
            Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity + 1, revision = revision + 1, updated_at = "
                .. Shared.now() .. " WHERE id = " .. Shared.Storage.Escape(item.id))
        end
    end)
    if item.quantity <= 1 then
        local restored = Shared.toItem(Shared.itemRow(item.id))
        if restored then Shared.spawnWorldEntity(restored) end
    end
end

local function nearbyBatch(item, entity)
    local origin = IsValid(entity) and entity:GetPos() or Vector(item.worldX or 0, item.worldY or 0, item.worldZ or 0)
    local rows = Shared.Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Shared.Storage.Escape(LOCATION.WORLD)
        .. " AND definition_id = " .. Shared.Storage.Escape(item.definitionId)
        .. " AND world_map = " .. Shared.Storage.Escape(game.GetMap()))
    local max = Shared.maxStack(Shared.definition(item.definitionId))
    for _, row in ipairs(rows) do
        local other = Shared.toItem(row)
        if other.id ~= item.id and not isShipment(other) and other.quantity < max then
            local otherEnt = worldEntityOf(other)
            local otherPos = IsValid(otherEnt) and otherEnt:GetPos()
                or Vector(other.worldX or 0, other.worldY or 0, other.worldZ or 0)
            if origin:Distance(otherPos) <= MERGE_RANGE then
                return other, otherEnt
            end
        end
    end
    return nil, nil
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function configureWorldEntity(entity, item)
    if not IsValid(entity) or not item then return end
    local def = Shared.definition(item.definitionId)
    if isShipment(item) then
        local health = tonumber(item.metadata and item.metadata[HEALTH_META_KEY]) or CRATE_HEALTH
        entity.LifeRPShipmentHealth = health
        entity:SetMaxHealth(CRATE_HEALTH)
        entity:SetHealth(health)
        entity:SetNWInt(NW_SHIPMENT_REMAINING, item.quantity)
        entity:SetNWString(NW_WEAPON_MODEL, Shared.itemModel(def))
        entity:SetNWString(NW_ITEM_NAME, def and def.name or "Weapon")
        return
    end
    entity:SetNWInt(NW_ITEM_QUANTITY, item.quantity)
    if isWeaponBatch(def) then
        local label = (def and def.name or "Weapon") .. " batch"
        if item.quantity > 1 then label = label .. " x" .. item.quantity end
        entity.LifeRPItemName = label
        entity:SetNWString(NW_ITEM_NAME, label)
        entity:SetNWString(NW_WEAPON_MODEL, Shared.itemModel(def))
    end
end

local function mergeNearbyBatches(item)
    if not item or item.location ~= LOCATION.WORLD then return item end
    local def = Shared.definition(item.definitionId)
    if not isWeaponBatch(def) or isShipment(item) then return item end
    local entity = worldEntityOf(item)
    local other, otherEnt = nearbyBatch(item, entity)
    if not other then return item end

    local max = Shared.maxStack(def)
    local space = max - other.quantity
    local moved = math.min(space, item.quantity)
    if moved <= 0 then return item end

    Shared.Storage.Transaction(function()
        Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity + " .. moved
            .. ", revision = revision + 1, updated_at = " .. Shared.now()
            .. " WHERE id = " .. Shared.Storage.Escape(other.id))
        if moved >= item.quantity then
            Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
        else
            Shared.Storage.Query("UPDATE liferp_items SET quantity = quantity - " .. moved
                .. ", revision = revision + 1, updated_at = " .. Shared.now()
                .. " WHERE id = " .. Shared.Storage.Escape(item.id))
        end
    end)

    if moved >= item.quantity then
        if IsValid(entity) then
            entity._lrpRemoving = true
            Shared.worldEntities[item.id] = nil
            entity:Remove()
        end
        local merged = Shared.toItem(Shared.itemRow(other.id))
        if IsValid(otherEnt) then configureWorldEntity(otherEnt, merged) end
        return merged
    end

    local leftover = Shared.toItem(Shared.itemRow(item.id))
    local merged = Shared.toItem(Shared.itemRow(other.id))
    if IsValid(entity) then configureWorldEntity(entity, leftover) end
    if IsValid(otherEnt) then configureWorldEntity(otherEnt, merged) end
    return leftover
end

local function spawnWeaponShipment(characterId, def, quantity)
    quantity = U.ToInt(quantity, 1, 999)
    if not quantity then Shared.throw("invalid_quantity", "Invalid quantity.") end
    if not isWeaponBatch(def) then Shared.throw("not_weapon", "Only weapons are delivered in a supply crate.") end
    if Shared.countWorldEntities() >= LifeRP.Config.Get("inventory.max_world_items") then
        Shared.throw("world_limit", "The world item limit is reached. Try again later.")
    end

    local ply = playerByCharacter(characterId)
    if not ply then Shared.throw("invalid_actor", "The buyer is not available.") end
    local position, heading = spawnPosition(ply)
    local metadata = Shared.metadataForDefinition(def)
    metadata[SHIPMENT_META_KEY] = true
    metadata[HEALTH_META_KEY] = CRATE_HEALTH
    metadata[ENTITY_META_KEY] = {
        class = SHIPMENT_CLASS,
        model = crateModel(),
        skin = 0,
        network = {},
        nw = {},
    }

    local instanceId = Shared.insertItemTx(characterId, def, quantity, LOCATION.WORLD, {
        w = SHIPMENT_WIDTH,
        h = SHIPMENT_HEIGHT,
        worldX = position.x,
        worldY = position.y,
        worldZ = position.z,
        worldAng = heading,
        worldMap = game.GetMap(),
        metadata = metadata,
    })
    local item = Shared.toItem(Shared.itemRow(instanceId))
    local entity = Shared.spawnWorldEntity(item)
    if not IsValid(entity) then
        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(instanceId))
        Shared.throw("world_spawn_failed", "The supply crate could not be created.")
    end
    configureWorldEntity(entity, item)
    return instanceId
end

local function takeFromWorldWeapon(ply, instanceId)
    local characterId = Shared.currentCharacter(ply)
    local item = Shared.toItem(Shared.itemRow(instanceId))
    if not item then Shared.throw("item_not_found", "The item was not found.") end
    local def = Shared.definition(item.definitionId)
    if not isWeaponBatch(def) then Shared.throw("not_weapon", "That is not a weapon batch.") end
    local entity = requireNearWorldItem(ply, item)
    local class = CatalogInternal.WeaponClass(def)
    local alreadyHas = ply:HasWeapon(class) or equippedWeaponItem(characterId, class)
    local remaining = item.quantity - 1
    local equipmentId = nil
    Shared.Storage.Transaction(function()
        if remaining <= 0 then
            Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
        else
            Shared.Storage.Query("UPDATE liferp_items SET quantity = " .. remaining
                .. ", revision = revision + 1, updated_at = " .. Shared.now()
                .. " WHERE id = " .. Shared.Storage.Escape(item.id))
        end
        if not alreadyHas then
            equipmentId = Shared.insertItemTx(characterId, def, 1, LOCATION.EQUIPMENT, {
                containerId = Shared.equipmentContainerId(characterId),
            })
            Shared.Storage.Query("UPDATE liferp_items SET slot = " .. Shared.Storage.Escape(equipmentId)
                .. " WHERE id = " .. Shared.Storage.Escape(equipmentId))
        end
    end)
    if remaining <= 0 then
        if IsValid(entity) then
            entity._lrpRemoving = true
            Shared.worldEntities[item.id] = nil
            entity:Remove()
        end
    elseif IsValid(entity) then
        configureWorldEntity(entity, Shared.toItem(Shared.itemRow(item.id)))
    end
    if alreadyHas then
        giveAmmo(ply, class)
        Shared.notifyCharacter(characterId)
        return "ammo"
    end
    local failTake = function(code, message)
        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(equipmentId))
        restoreWorldUnit(item)
        Shared.throw(code, message)
    end
    local eqItem = Shared.toItem(Shared.itemRow(equipmentId))
    local contract = Shared.adapterFor(eqItem, def)
    if not contract or not contract.Equip then failTake("adapter_missing", "This item has no weapon adapter.") end
    local ok, weapon = pcall(contract.Equip, ply, eqItem, def)
    if not ok or not IsValid(weapon) then failTake("equip_failed", "The weapon could not be given.") end
    Shared.linkWeapon(ply, eqItem, weapon)
    giveAmmo(ply, class)
    Shared.notifyCharacter(characterId)
    return "weapon"
end

local function notifyTake(ply, result)
    if not IsValid(ply) then return end
    if result.ok then
        if result.data.result == "ammo" then
            Core.Notify(ply, "You received ammunition from the weapon batch.", "success")
        else
            Core.Notify(ply, "You took a weapon from the weapon batch.", "success")
        end
        return
    end
    Core.Notify(ply, result.error.message, "error")
end

local function ejectWeapon(instanceId)
    local item = Shared.toItem(Shared.itemRow(instanceId))
    if not item or not isShipment(item) then Shared.throw("item_not_found", "The supply crate was not found.") end
    local def = Shared.definition(item.definitionId)
    if not isWeaponBatch(def) then Shared.throw("not_weapon", "Only weapons are delivered in a supply crate.") end
    if Shared.countWorldEntities() >= LifeRP.Config.Get("inventory.max_world_items") then
        Shared.throw("world_limit", "The world item limit is reached. Try again later.")
    end

    local entity = worldEntityOf(item)
    local position, heading
    if IsValid(entity) then
        local mins, maxs = entity:OBBMins(), entity:OBBMaxs()
        local center = entity:LocalToWorld((mins + maxs) * 0.5)
        position = center + entity:GetUp() * ((maxs.z - mins.z) * 0.5 + DROP_HEIGHT)
        heading = entity:GetAngles().y
    else
        position = Vector(item.worldX or 0, item.worldY or 0, item.worldZ or 0) + Vector(0, 0, DROP_HEIGHT)
        heading = item.worldAng or 0
    end
    local remaining = item.quantity - 1
    local dropId

    Shared.Storage.Transaction(function()
        if remaining <= 0 then
            Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
        else
            Shared.Storage.Query("UPDATE liferp_items SET quantity = " .. remaining
                .. ", revision = revision + 1, updated_at = " .. Shared.now()
                .. " WHERE id = " .. Shared.Storage.Escape(item.id))
        end
        dropId = Shared.insertItemTx(item.characterId, def, 1, LOCATION.WORLD, {
            worldX = position.x,
            worldY = position.y,
            worldZ = position.z,
            worldAng = heading,
            worldMap = game.GetMap(),
            metadata = Shared.metadataForDefinition(def),
        })
    end)

    local dropped = Shared.spawnWorldEntity(Shared.toItem(Shared.itemRow(dropId)))
    if not IsValid(dropped) then
        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(dropId))
        restoreWorldUnit(item)
        if IsValid(entity) then configureWorldEntity(entity, Shared.toItem(Shared.itemRow(item.id))) end
        Shared.throw("world_spawn_failed", "The weapon could not be dropped.")
    end

    if remaining <= 0 then
        if IsValid(entity) then
            entity._lrpRemoving = true
            Shared.worldEntities[item.id] = nil
            entity:Remove()
        end
    elseif IsValid(entity) then
        configureWorldEntity(entity, Shared.toItem(Shared.itemRow(item.id)))
    end

    mergeNearbyBatches(Shared.toItem(Shared.itemRow(dropId)))
    return U.Ok({ itemId = instanceId, dropId = dropId })
end

local function ejectFromCrate(instanceId)
    return U.Try(function()
        return ejectWeapon(instanceId)
    end)
end

local function dropFromCrate(ply, instanceId)
    local result = U.Try(function()
        if not IsValid(ply) or not ply:Alive() then Shared.throw("invalid_actor", "Invalid player.") end
        local item = Shared.toItem(Shared.itemRow(instanceId))
        if not item or not isShipment(item) then Shared.throw("item_not_found", "The supply crate was not found.") end
        requireNearWorldItem(ply, item)
        return ejectWeapon(instanceId)
    end)
    if not result.ok and IsValid(ply) then
        Core.Notify(ply, result.error.message, "error")
    end
    return result
end

local function mergeShipments(first, second)
    if not IsValid(first) or not IsValid(second) or first == second then return false end
    if first._lrpMerging or second._lrpMerging then return false end
    if first._lrpShipmentBusy or second._lrpShipmentBusy then return false end
    local firstId, secondId = first.LifeRPInstanceId, second.LifeRPInstanceId
    if not firstId or not secondId or firstId == secondId then return false end
    local itemA = Shared.toItem(Shared.itemRow(firstId))
    local itemB = Shared.toItem(Shared.itemRow(secondId))
    if not isShipment(itemA) or not isShipment(itemB) then return false end
    if itemA.definitionId ~= itemB.definitionId then return false end
    if itemA.location ~= LOCATION.WORLD or itemB.location ~= LOCATION.WORLD then return false end
    if itemA.worldMap ~= itemB.worldMap then return false end

    first._lrpMerging = true
    second._lrpMerging = true
    local total = itemA.quantity + itemB.quantity
    local metadata = itemA.metadata or {}
    local healthA = tonumber(metadata[HEALTH_META_KEY]) or CRATE_HEALTH
    local healthB = tonumber(itemB.metadata and itemB.metadata[HEALTH_META_KEY]) or CRATE_HEALTH
    metadata[SHIPMENT_META_KEY] = true
    metadata[HEALTH_META_KEY] = math.floor((healthA * itemA.quantity + healthB * itemB.quantity) / total)
    Shared.Storage.Transaction(function()
        writeMetadata(itemA.id, metadata)
        Shared.Storage.Query("UPDATE liferp_items SET quantity = " .. total
            .. ", revision = revision + 1, updated_at = " .. Shared.now()
            .. " WHERE id = " .. Shared.Storage.Escape(itemA.id))
        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(itemB.id))
    end)
    second._lrpRemoving = true
    Shared.worldEntities[itemB.id] = nil
    second:Remove()
    first._lrpMerging = nil
    configureWorldEntity(first, Shared.toItem(Shared.itemRow(itemA.id)))
    return true
end

local function takeFromBatch(ply, instanceId)
    local result = U.Try(function()
        local item = Shared.toItem(Shared.itemRow(instanceId))
        if not item or isShipment(item) then Shared.throw("item_not_found", "The weapon batch was not found.") end
        local taken = takeFromWorldWeapon(ply, instanceId)
        return U.Ok({ itemId = instanceId, result = taken })
    end)
    notifyTake(ply, result)
    return result
end

-- A broken crate can hold more weapons than one batch stack allows.
local function spawnSplitBatches(item)
    local def = Shared.definition(item.definitionId)
    if not def then
        Shared.spawnWorldEntity(item)
        return
    end
    local max = Shared.maxStack(def)
    local remaining = item.quantity
    local ids = { item.id }
    if remaining > max then
        Shared.Storage.Query("UPDATE liferp_items SET quantity = " .. max
            .. ", revision = revision + 1, updated_at = " .. Shared.now()
            .. " WHERE id = " .. Shared.Storage.Escape(item.id))
        remaining = remaining - max
        while remaining > 0 do
            local chunk = math.min(remaining, max)
            ids[#ids + 1] = Shared.insertItemTx(item.characterId, def, chunk, LOCATION.WORLD, {
                worldX = item.worldX,
                worldY = item.worldY,
                worldZ = item.worldZ,
                worldAng = item.worldAng,
                worldMap = item.worldMap,
                metadata = item.metadata,
            })
            remaining = remaining - chunk
        end
    end
    for _, id in ipairs(ids) do
        local row = Shared.toItem(Shared.itemRow(id))
        if row then
            Shared.spawnWorldEntity(row)
            mergeNearbyBatches(row)
        end
    end
end

local function breakCrate(instanceId, entity)
    local item = Shared.toItem(Shared.itemRow(instanceId))
    if not item or not isShipment(item) then return false end
    if item.quantity <= 0 then
        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
        return true
    end

    local metadata = type(item.metadata) == "table" and item.metadata or {}
    metadata[SHIPMENT_META_KEY] = nil
    metadata[HEALTH_META_KEY] = nil
    metadata[ENTITY_META_KEY] = nil
    local pos = IsValid(entity) and entity:GetPos() or Vector(item.worldX or 0, item.worldY or 0, item.worldZ or 0)
    local heading = IsValid(entity) and entity:GetAngles().y or (item.worldAng or 0)
    local def = Shared.definition(item.definitionId)
    local batchWidth = def and math.max(1, tonumber(def.width) or 1) or 1
    local batchHeight = def and math.max(1, tonumber(def.height) or 1) or 1

    Shared.Storage.Transaction(function()
        writeMetadata(item.id, metadata)
        Shared.Storage.Query(string.format(
            "UPDATE liferp_items SET world_x = %s, world_y = %s, world_z = %s, world_ang = %s, "
                .. "grid_w = %d, grid_h = %d, world_entity = NULL, revision = revision + 1, updated_at = %d WHERE id = %s",
            Shared.Storage.Escape(pos.x), Shared.Storage.Escape(pos.y), Shared.Storage.Escape(pos.z),
            Shared.Storage.Escape(heading), batchWidth, batchHeight, Shared.now(), Shared.Storage.Escape(item.id)
        ))
    end)

    if IsValid(entity) then
        entity._lrpRemoving = true
        Shared.worldEntities[item.id] = nil
        entity:Remove()
    end

    local batch = Shared.toItem(Shared.itemRow(item.id))
    if batch then spawnSplitBatches(batch) end
    return true
end

local function applyCrateDamage(entity, damageInfo)
    if not IsValid(entity) or not entity.LifeRPInstanceId then return end
    local item = Shared.toItem(Shared.itemRow(entity.LifeRPInstanceId))
    if not item or not isShipment(item) then return end
    local damage = 0
    if damageInfo and damageInfo.GetDamage then damage = tonumber(damageInfo:GetDamage()) or 0 end
    local health = (tonumber(entity.LifeRPShipmentHealth) or CRATE_HEALTH) - math.max(0, damage)
    entity.LifeRPShipmentHealth = health
    entity:SetHealth(math.max(0, health))
    local metadata = type(item.metadata) == "table" and item.metadata or {}
    metadata[HEALTH_META_KEY] = math.max(0, health)
    writeMetadata(item.id, metadata)
    if health > 0 then return end
    breakCrate(item.id, entity)
end

local function useWorld(ply, instanceId)
    if not IsValid(ply) or not ply:Alive() then return U.Err("invalid_actor", "Invalid player.") end
    local item = Shared.toItem(Shared.itemRow(instanceId))
    if not item then return U.Err("item_not_found", "The item was not found.") end
    if isShipment(item) then return dropFromCrate(ply, instanceId) end
    local def = Shared.definition(item.definitionId)
    if isWeaponBatch(def) then return takeFromBatch(ply, instanceId) end
    return Shared.PickupWorld(ply, instanceId)
end

Shared.isShipment = isShipment
Shared.configureWorldEntity = configureWorldEntity
Shared.mergeNearbyBatches = mergeNearbyBatches
Shared.SpawnWeaponShipment = spawnWeaponShipment
Shared.DropFromShipment = dropFromCrate
Shared.EjectFromShipment = ejectFromCrate
Shared.MergeShipments = mergeShipments
Shared.TakeFromBatch = takeFromBatch
Shared.BreakCrate = breakCrate
Shared.ApplyCrateDamage = applyCrateDamage
Shared.UseWorld = useWorld

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Shipments.Start(function()
end)
