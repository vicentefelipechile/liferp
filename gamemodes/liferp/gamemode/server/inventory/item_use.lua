-- =========================================================================================================
-- LifeRP / server/inventory/item_use.lua
-- Item use entry point for the inventory category: delegates usable items to their catalog category module.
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

local ItemUse = LifeRP.Core.Extend("inventory").To("item_use")
local Shared = ItemUse.Category().Shared

local LOCATION = Enums.InventoryLocation
local PLACE_RANGE = 120
local PLACE_FORWARD = 72
local FLOOR_SCAN_HEIGHT = 96
local FLOOR_SCAN_DEPTH = 256
local SPAWN_LIFT = 12

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function placementTrace(actor)
    local startPos = actor:GetShootPos()
    local trace = util.TraceLine({
        start = startPos,
        endpos = startPos + actor:GetAimVector() * PLACE_RANGE,
        filter = actor,
        mask = MASK_SOLID,
    })
    if trace.Hit then return trace end
    -- Aiming forward into open space should place the item on the floor ahead, not at the feet.
    local forward = Angle(0, actor:EyeAngles().y, 0):Forward()
    local probe = actor:GetPos() + forward * PLACE_FORWARD
    local floorTrace = util.TraceLine({
        start = probe + Vector(0, 0, FLOOR_SCAN_HEIGHT),
        endpos = probe - Vector(0, 0, FLOOR_SCAN_DEPTH),
        filter = actor,
        mask = MASK_SOLID,
    })
    if floorTrace.Hit then return floorTrace end
    trace.Hit = true
    trace.HitPos = probe
    trace.HitNormal = Vector(0, 0, 1)
    trace.HitWorld = true
    return trace
end

local function spawnPlacedEntity(actor, className, definitionId, characterId, trace)
    local stored = scripted_ents.GetStored(className)
    local ent
    if stored and type(stored.t.SpawnFunction) == "function" then
        stored.t.ClassName = stored.t.ClassName or className
        local ok, spawned = pcall(stored.t.SpawnFunction, stored.t, actor, trace, className)
        if ok then ent = spawned end
    end
    if not IsValid(ent) then
        ent = ents.Create(className)
        if not IsValid(ent) then return nil end
        local position = trace.HitPos or (actor:GetPos() + Angle(0, actor:EyeAngles().y, 0):Forward() * PLACE_FORWARD)
        ent:SetPos(Vector(position.x, position.y, position.z + SPAWN_LIFT))
        ent:SetAngles(Angle(0, actor:EyeAngles().y, 0))
        ent:Spawn()
        ent:Activate()
    end
    if not IsValid(ent) then return nil end
    ent.LifeRPCharacterId = characterId
    ent.LifeRPItemDefinition = definitionId
    if ent.CPPISetOwner then ent:CPPISetOwner(actor) end
    return ent
end

local function placeInventoryItem(actor, item, entityClass, requestId, sound)
    if type(entityClass) ~= "string" or entityClass == "" then
        Shared.throw("not_usable", "That item cannot be placed.")
    end
    local characterId = Shared.currentCharacter(actor)
    local stored = scripted_ents.GetStored(entityClass)
    if not stored then
        local probe = ents.Create(entityClass)
        if not IsValid(probe) then Shared.throw("spawn_failed", "Could not create the entity.") end
        probe:Remove()
    end

    Shared.Storage.Transaction(function()
        Shared.takeFromBagTx(characterId, item.id, 1)
        Shared.storeRequest(requestId, "inventory.use", actor, characterId, {
            itemId = item.id, entityClass = entityClass, definitionId = item.definitionId,
        })
    end)

    local trace = placementTrace(actor)
    if not spawnPlacedEntity(actor, entityClass, item.definitionId, characterId, trace) then
        Shared.throw("spawn_failed", "Could not create the entity.")
    end
    if type(sound) == "string" and sound ~= "" then actor:EmitSound(sound) end
    Shared.notifyCharacter(characterId)
    Core.Notify(actor, "Placed.", "success")
    return U.Ok({ itemId = item.id, entityClass = entityClass })
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function useItem(actor, itemId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "inventory.use")
        if existing then return existing end

        local characterId = Shared.currentCharacter(actor)
        local item = Shared.toItem(Shared.itemRow(itemId))
        if not item or item.characterId ~= characterId then Shared.throw("item_not_found", "The item was not found.") end
        if item.location ~= LOCATION.GRID or not Shared.accessibleContainer(characterId, item.containerId) then
            Shared.throw("item_unavailable", "The item is not in a carried container.")
        end
        local def = Shared.definition(item.definitionId)
        if not def then Shared.throw("not_usable", "That item cannot be used.") end
        local category = CatalogInternal.CategoryOfItem(def)
        if not category or not category.useItem then
            Shared.throw("not_usable", "That item cannot be used.")
        end
        return category.useItem({
            actor = actor,
            item = item,
            def = def,
            characterId = characterId,
            requestId = requestId,
        })
    end)
end

Shared.PlaceInventoryItem = placeInventoryItem

-- =========================================================================================================
-- Registration
-- =========================================================================================================

ItemUse.Api("Use", useItem)

ItemUse.Start(function()
    ItemUse.Action("inventory.use", function(ply, data)
        return useItem(ply, data and data.itemId, data and data.requestId)
    end, { rate = { max = 8, window = 10 } })
end)
