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
local MERGE_RANGE = 48
local USE_RANGE_FALLBACK = 120
local SPAWN_FORWARD = 48
local SPAWN_HEIGHT = 16
local FALLBACK_AMMO = 12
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
    if not players or not players.GetPlayerByCharacterId then return nil end
    return players.GetPlayerByCharacterId(characterId)
end

local function spawnPosition(ply)
    if not IsValid(ply) then return Vector(0, 0, 0), 0 end
    local position = ply:GetPos() + ply:GetAimVector() * SPAWN_FORWARD + Vector(0, 0, SPAWN_HEIGHT)
    return position, ply:EyeAngles().y
end

local function useRange()
    return LifeRP.Config.Get("inventory.pickup_range") or USE_RANGE_FALLBACK
end

local function worldEntityOf(item)
    local existing = Shared.worldEntities[item.id]
    if IsValid(existing) then return existing end
    if Shared.spawnWorldEntity then return Shared.spawnWorldEntity(item) end
    return nil
end

local function persistWorldPose(itemId, entity)
    if not IsValid(entity) then return end
    local pos = entity:GetPos()
    Shared.Storage.Query(string.format(
        "UPDATE liferp_items SET world_x = %s, world_y = %s, world_z = %s, world_ang = %s, "
            .. "world_entity = %s, updated_at = %d WHERE id = %s",
        Shared.Storage.Escape(pos.x), Shared.Storage.Escape(pos.y), Shared.Storage.Escape(pos.z),
        Shared.Storage.Escape(entity:GetAngles().y), Shared.Storage.Escape(entity:EntIndex()),
        Shared.now(), Shared.Storage.Escape(itemId)
    ))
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

local function giveWeaponFromBatch(ply, characterId, def)
    local class = def.weapon_class
    if ply:HasWeapon(class) or equippedWeaponItem(characterId, class) then
        giveAmmo(ply, class)
        return "ammo"
    end

    local instanceId = Shared.insertItemTx(characterId, def, 1, LOCATION.EQUIPMENT, {
        containerId = Shared.equipmentContainerId(characterId),
        slot = nil,
    })
    Shared.Storage.Query("UPDATE liferp_items SET slot = " .. Shared.Storage.Escape(instanceId)
        .. " WHERE id = " .. Shared.Storage.Escape(instanceId))
    local item = Shared.toItem(Shared.itemRow(instanceId))
    local contract = Shared.adapterFor(item, def)
    if not contract or not contract.Equip then
        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(instanceId))
        Shared.throw("adapter_missing", "This item has no weapon adapter.")
    end
    local ok, weapon = pcall(contract.Equip, ply, item, def)
    if not ok or not IsValid(weapon) then
        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(instanceId))
        Shared.throw("equip_failed", "The weapon could not be given.")
    end
    Shared.linkWeapon(ply, item, weapon)
    giveAmmo(ply, class)
    return "weapon"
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

local function consumeWorldUnit(item, entity)
    if item.quantity <= 1 then
        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(item.id))
        if IsValid(entity) then
            entity._lrpRemoving = true
            Shared.worldEntities[item.id] = nil
            entity:Remove()
        end
        return 0
    end
    local remaining = item.quantity - 1
    Shared.Storage.Query("UPDATE liferp_items SET quantity = " .. remaining
        .. ", revision = revision + 1, updated_at = " .. Shared.now()
        .. " WHERE id = " .. Shared.Storage.Escape(item.id))
    if IsValid(entity) then
        persistWorldPose(item.id, entity)
        if Shared.configureWorldEntity then
            Shared.configureWorldEntity(entity, Shared.toItem(Shared.itemRow(item.id)))
        end
    end
    return remaining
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
        entity:SetNWString(NW_ITEM_NAME, (def and def.name or "Weapon") .. " shipment")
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
    if Shared.countWorldEntities and Shared.countWorldEntities() >= LifeRP.Config.Get("inventory.max_world_items") then
        Shared.throw("world_limit", "The world item limit is reached. Try again later.")
    end

    local ply = playerByCharacter(characterId)
    if not IsValid(ply) then Shared.throw("invalid_actor", "The buyer is not available.") end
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
        worldX = position.x,
        worldY = position.y,
        worldZ = position.z,
        worldAng = heading,
        worldMap = game.GetMap(),
        metadata = metadata,
    })
    local item = Shared.toItem(Shared.itemRow(instanceId))
    local entity = Shared.spawnWorldEntity and Shared.spawnWorldEntity(item)
    if not IsValid(entity) then
        Shared.Storage.Query("DELETE FROM liferp_items WHERE id = " .. Shared.Storage.Escape(instanceId))
        Shared.throw("world_spawn_failed", "The supply crate could not be created.")
    end
    persistWorldPose(instanceId, entity)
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
    local result = giveWeaponFromBatch(ply, characterId, def)
    consumeWorldUnit(item, entity)
    Shared.notifyCharacter(characterId)
    return result
end

local function notifyTake(ply, result, fromCrate)
    if not IsValid(ply) then return end
    if result.ok then
        if result.data and result.data.result == "ammo" then
            Core.Notify(ply, fromCrate and "You received ammunition from the supply crate."
                or "You received ammunition from the weapon batch.", "success")
        else
            Core.Notify(ply, fromCrate and "You took a weapon from the supply crate."
                or "You took a weapon from the weapon batch.", "success")
        end
        return
    end
    Core.Notify(ply, result.error and result.error.message or "Could not take that weapon.", "error")
end

local function takeFromCrate(ply, instanceId)
    local result = U.Try(function()
        local item = Shared.toItem(Shared.itemRow(instanceId))
        if not item or not isShipment(item) then Shared.throw("item_not_found", "The supply crate was not found.") end
        local taken = takeFromWorldWeapon(ply, instanceId)
        return U.Ok({ itemId = instanceId, result = taken })
    end)
    notifyTake(ply, result, true)
    return result
end

local function takeFromBatch(ply, instanceId)
    local result = U.Try(function()
        local item = Shared.toItem(Shared.itemRow(instanceId))
        if not item or isShipment(item) then Shared.throw("item_not_found", "The weapon batch was not found.") end
        local taken = takeFromWorldWeapon(ply, instanceId)
        return U.Ok({ itemId = instanceId, result = taken })
    end)
    notifyTake(ply, result, false)
    return result
end

-- A broken crate can hold more weapons than one batch stack allows.
local function spawnSplitBatches(item)
    local def = Shared.definition(item.definitionId)
    if not def then
        if Shared.spawnWorldEntity then Shared.spawnWorldEntity(item) end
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
        if row and Shared.spawnWorldEntity then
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

    Shared.Storage.Transaction(function()
        writeMetadata(item.id, metadata)
        Shared.Storage.Query(string.format(
            "UPDATE liferp_items SET world_x = %s, world_y = %s, world_z = %s, world_ang = %s, "
                .. "world_entity = NULL, revision = revision + 1, updated_at = %d WHERE id = %s",
            Shared.Storage.Escape(pos.x), Shared.Storage.Escape(pos.y), Shared.Storage.Escape(pos.z),
            Shared.Storage.Escape(heading), Shared.now(), Shared.Storage.Escape(item.id)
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
    persistWorldPose(item.id, entity)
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

local function persistCrate(entity)
    if not IsValid(entity) or not entity.LifeRPInstanceId then return end
    persistWorldPose(entity.LifeRPInstanceId, entity)
end

local function useWorld(ply, instanceId)
    if not IsValid(ply) or not ply:Alive() then return U.Err("invalid_actor", "Invalid player.") end
    local item = Shared.toItem(Shared.itemRow(instanceId))
    if not item then return U.Err("item_not_found", "The item was not found.") end
    if isShipment(item) then return takeFromCrate(ply, instanceId) end
    local def = Shared.definition(item.definitionId)
    if isWeaponBatch(def) then return takeFromBatch(ply, instanceId) end
    if Shared.PickupWorld then return Shared.PickupWorld(ply, instanceId) end
    return U.Err("module_unavailable", "Inventory pickup is unavailable.")
end

Shared.isShipment = isShipment
Shared.configureWorldEntity = configureWorldEntity
Shared.mergeNearbyBatches = mergeNearbyBatches
Shared.SpawnWeaponShipment = spawnWeaponShipment
Shared.TakeFromCrate = takeFromCrate
Shared.TakeFromBatch = takeFromBatch
Shared.BreakCrate = breakCrate
Shared.ApplyCrateDamage = applyCrateDamage
Shared.PersistCrate = persistCrate
Shared.UseWorld = useWorld

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Shipments.Start(function()
end)
