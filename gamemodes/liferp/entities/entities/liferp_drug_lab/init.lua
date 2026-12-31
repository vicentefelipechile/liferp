-- =========================================================================================================
-- LifeRP / entities/liferp_drug_lab/init.lua
-- Server drug lab: the owner cooks drug packs into the world next to the lab.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local COOK_COOLDOWN = 15
local PACKS_PER_COOK = 2
local HEALTH = 200

function ENT:Initialize()
    self:SetModel(util.IsValidModel(self.Model) and self.Model or "models/props_junk/wood_crate001a.mdl")
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    self:SetHealth(HEALTH)
    self.NextCook = 0
    self:SetNWFloat("LifeRP.DrugLabCooldown", 0)
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then physics:Wake() end
    self:NextThink(CurTime() + 1)
end

function ENT:Think()
    self:SetNWFloat("LifeRP.DrugLabCooldown", math.max(0, (self.NextCook or 0) - CurTime()))
    self:NextThink(CurTime() + 1)
    return true
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    if not LifeRP.Core.ClaimUse(activator) then return false end
    local players = LifeRP.Core.Service("Players")
    local character = players.GetCharacter(activator)
    if not character then
        LifeRP.Core.Notify(activator, "Select a character first.", "error")
        return false
    end
    if self.LifeRPCharacterId ~= character.id then
        LifeRP.Core.Notify(activator, "This is not your lab.", "warning")
        return false
    end
    if character.arrested then
        LifeRP.Core.Notify(activator, "You cannot cook while arrested.", "error")
        return false
    end
    if CurTime() < self.NextCook then
        LifeRP.Core.Notify(activator, "The lab is still cooking.", "warning")
        return false
    end
    self.NextCook = CurTime() + COOK_COOLDOWN

    local ok, err = pcall(function()
        local inventory = LifeRP.Core.Service("Inventory")
        local def = inventory.GetDefinition("drugs")
        if not def then error("drugs definition missing") end
        for _ = 1, PACKS_PER_COOK do
            local pos = self:GetPos() + Vector(math.random(-35, 35), math.random(-35, 35), 40)
            local instanceId = inventory.insertItemTx(character.id, def, 1, "world", {
                worldX = pos.x,
                worldY = pos.y,
                worldZ = pos.z,
                worldAng = math.random(0, 360),
                worldMap = game.GetMap(),
            })
            local row = inventory.itemRow(instanceId)
            if row then
                local item = inventory.toItem(row)
                if item then inventory.spawnWorldEntity(item) end
            end
        end
    end)
    if not ok then
        LifeRP.Core.Diagnostics.Report("DrugLab", "cook_failed", tostring(err))
        LifeRP.Core.Notify(activator, "The lab failed to cook anything.", "error")
        return false
    end

    self:EmitSound("ambient/machines/steam_release1.wav", 65, 100, 0.6)
    LifeRP.Core.Notify(activator, string.format("Cooked %d drug pack(s) next to the lab.", PACKS_PER_COOK), "success")
    return true
end

function ENT:OnTakeDamage(dmginfo)
    if self:Health() <= 0 then return end
    self:SetHealth(self:Health() - dmginfo:GetDamage())
    if self:Health() <= 0 then self:Remove() end
end
