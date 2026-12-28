-- =========================================================================================================
-- LifeRP / server/inventory/drop_active.lua
-- Drop the currently held inventory weapon as a world item (settings action).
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
local DropActive = LifeRP.Core.Extend("inventory").To("drop_active")
local Shared = DropActive.Category().Shared

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
local function dropActiveWeapon(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local characterId = Shared.currentCharacter(actor)
        local weapon = actor:GetActiveWeapon()
        if not IsValid(weapon) then Shared.throw("no_weapon", "You are not holding a weapon.") end
        local moneyGiver = Core.Service("economy.money_giver")
        if moneyGiver.IsUtilityWeapon(weapon) then
            Shared.throw("utility_weapon", "That tool cannot be dropped.")
        end
        local class = weapon:GetClass()
        local rows = Shared.Storage.Query("SELECT * FROM liferp_items WHERE character_id = "
            .. Shared.Storage.Escape(characterId) .. " AND location = " .. Shared.Storage.Escape(Enums.InventoryLocation.EQUIPMENT))
        local target = nil
        for _, row in ipairs(rows) do
            local item = Shared.toItem(row)
            if item and item.weaponClass == class then
                target = item
                break
            end
        end
        if not target then Shared.throw("not_droppable", "That weapon cannot be dropped.") end
        local result = Shared.dropItem(actor, characterId, target.id, target.quantity, requestId)
        if result.ok then
            local inventory = Core.Service("Inventory")
            inventory.SyncEquipment(actor)
        end
        return result
    end)
end

Shared.DropActiveWeapon = dropActiveWeapon

-- =========================================================================================================
-- Registration
-- =========================================================================================================
DropActive.Api("DropActiveWeapon", dropActiveWeapon)

DropActive.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

DropActive.Start(function()
    DropActive.Action("inventory.dropActive", function(ply, data)
        return dropActiveWeapon(ply, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })
end)
