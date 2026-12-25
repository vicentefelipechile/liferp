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
            local placed = Core.Service("radio.station").PlaceFromInventory(actor, item, requestId)
            if placed.ok then playUseSound(actor, def) end
            return placed
        end
        if not def or def.usable ~= ITEM_USE.HEAL then Shared.throw("not_usable", "That item cannot be used.") end
        if Shared.isRestrictedDefinition(item.definitionId) then
            Shared.throw("restricted_item", "Restricted merchandise cannot be consumed or used through common commerce.")
        end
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
