-- =========================================================================================================
-- LifeRP / server/inventory/item_use.lua
-- Item use for the inventory category: consuming usable items from carried containers.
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

local ItemUse = LifeRP.Core.Extend("inventory").To("item_use")
local Shared = ItemUse.Category().Shared

local LOCATION = Enums.InventoryLocation
local ITEM_USE = Enums.ItemUse

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function playUseSound(actor, def)
    -- use_sound is an optional catalog field; an empty or missing value stays silent.
    if type(def) == "table" and type(def.use_sound) == "string" and def.use_sound ~= "" then
        actor:EmitSound(def.use_sound)
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function placementClass(def)
    if type(def.place_class) == "string" and def.place_class ~= "" then return def.place_class end
    return nil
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
        local position = trace.Hit and trace.HitPos or actor:GetPos()
        ent:SetPos(Vector(position.x, position.y, position.z + 12))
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

local function placeGenericEntity(actor, item, className, requestId)
    local characterId = Shared.currentCharacter(actor)
    local stored = scripted_ents.GetStored(className)
    if not stored then
        local probe = ents.Create(className)
        if not IsValid(probe) then Shared.throw("spawn_failed", "Could not create the entity.") end
        probe:Remove()
    end

    Shared.Storage.Transaction(function()
        Shared.takeFromBagTx(characterId, item.id, 1)
        Shared.storeRequest(requestId, "inventory.use", actor, characterId, {
            itemId = item.id, entityClass = className, definitionId = item.definitionId,
        })
    end)

    local startPos = actor:GetShootPos()
    local trace = util.TraceLine({
        start = startPos,
        endpos = startPos + actor:GetAimVector() * 90,
        filter = actor,
        mask = MASK_SOLID,
    })
    if not spawnPlacedEntity(actor, className, item.definitionId, characterId, trace) then
        Shared.throw("spawn_failed", "Could not create the entity.")
    end
    Shared.notifyCharacter(characterId)
    Core.Notify(actor, "Placed.", "success")
    return U.Ok({ itemId = item.id, entityClass = className })
end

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
        if def and def.usable == ITEM_USE.PLACE then
            local placedEntityClass = placementClass(def)
            if not placedEntityClass then Shared.throw("not_usable", "That item cannot be placed.") end
            local placedGeneric = placeGenericEntity(actor, item, placedEntityClass, requestId)
            if placedGeneric.ok then playUseSound(actor, def) end
            return placedGeneric
        end
        if def and def.usable == "armor" then
            local armorValue = math.max(0, tonumber(def.use_armor) or 0)
            if armorValue <= 0 then Shared.throw("not_usable", "That item cannot be used.") end
            if actor:Armor() >= armorValue then
                Shared.throw("armor_full", "You already have better armor.")
            end
            Shared.Storage.Transaction(function()
                Shared.takeFromBagTx(characterId, item.id, 1)
                Shared.storeRequest(requestId, "inventory.use", actor, characterId, {
                    itemId = item.id, armor = armorValue, definitionId = item.definitionId,
                })
            end)
            actor:SetArmor(armorValue)
            playUseSound(actor, def)
            Shared.notifyCharacter(characterId)
            Core.Notify(actor, string.format("Equipped %s armor (%d).", def.name or "Kevlar", armorValue), "success")
            return U.Ok({ itemId = item.id, armor = armorValue })
        end
        if def and def.usable == "letter" then
            if not LifeRP.Config.Get("features.letter_enabled") then Shared.throw("disabled", "Letters are disabled on this server.") end
            net.Start("liferp_letter_open")
            net.Send(actor)
            return U.Ok({ itemId = item.id, letter = true })
        end
        if not def or def.usable ~= ITEM_USE.HEAL then Shared.throw("not_usable", "That item cannot be used.") end
        local heal = math.max(0, tonumber(def.use_health) or 0)
        Shared.Storage.Transaction(function()
            Shared.takeFromBagTx(characterId, item.id, 1)
            Shared.storeRequest(requestId, "inventory.use", actor, characterId, {
                itemId = item.id, health = heal, definitionId = item.definitionId,
            })
        end)
        actor:SetHealth(math.min(actor:GetMaxHealth(), actor:Health() + heal))
        playUseSound(actor, def)
        Shared.notifyCharacter(characterId)
        return U.Ok({ itemId = item.id, health = heal })
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

ItemUse.Api("Use", useItem)

ItemUse.Start(function()
    ItemUse.Action("inventory.use", function(ply, data)
        return useItem(ply, data.itemId, data.requestId)
    end, { rate = { max = 8, window = 10 } })
end)
