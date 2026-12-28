-- =========================================================================================================
-- LifeRP / entities/entities/liferp_microwave/init.lua
-- Server microwave: use it with raw meat in your inventory to cook a meal.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local RAW_ITEM = "raw_meat"
local COOKED_ITEM = "cooked_meat"
local USE_RANGE = 200

function ENT:Initialize()
    self:SetModel("models/props_c17/microwave01a.mdl")
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then physics:EnableMotion(false) end
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    if not LifeRP.Core.ClaimUse(activator) then return false end
    if not LifeRP.Config.Get("cooking.enabled") then
        LifeRP.Core.Notify(activator, "Cooking is disabled on this server.", "error")
        return false
    end
    if activator:GetPos():Distance(self:GetPos()) > USE_RANGE then
        LifeRP.Core.Notify(activator, "Move closer to the microwave.", "error")
        return false
    end
    if self.Cooking then
        LifeRP.Core.Notify(activator, "The microwave is already cooking.", "warning")
        return false
    end

    local players = LifeRP.Core.Service("Players")
    local inventory = LifeRP.Core.Service("Inventory")
    local character = players.GetCharacter(activator)
    if not character then
        LifeRP.Core.Notify(activator, "Select a character first.", "error")
        return false
    end
    if inventory.CountItem(character.id, RAW_ITEM) <= 0 then
        LifeRP.Core.Notify(activator, "You have no raw meat to cook.", "warning")
        return false
    end

    inventory.ConsumeItem(character.id, RAW_ITEM, 1)
    self.Cooking = true
    self:EmitSound("ambient/machines/ding1.wav", 70, 100, 0.6)
    LifeRP.Core.Notify(activator, "Cooking...", "info")
    timer.Simple(LifeRP.Config.Get("cooking.cook_time"), function()
        if not IsValid(self) then return end
        self.Cooking = false
        inventory.DeliverPurchase(character.id, COOKED_ITEM, 1)
        if IsValid(activator) then
            LifeRP.Core.Notify(activator, "Your meal is ready.", "success")
        end
    end)
    return true
end
