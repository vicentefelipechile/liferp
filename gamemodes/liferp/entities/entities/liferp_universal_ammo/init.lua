-- =========================================================================================================
-- LifeRP / entities/liferp_universal_ammo/init.lua
-- Server universal ammo resupply: using it grants magazines of the held weapon.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local FALLBACK_MODEL = "models/props_c17/suitcase001a.mdl"

function ENT:Initialize()
    local model = util.IsValidModel(self.Model) and self.Model or FALLBACK_MODEL
    self:SetModel(model)
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    self:SetHealth(50)
    self.UsesLeft = self.MaxUses or 1
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then physics:Wake() end
end

local function magazineFor(weapon, secondary)
    if not IsValid(weapon) then return nil, nil end
    if secondary then
        local clip = weapon:GetMaxClip2()
        local ammoType = weapon:GetSecondaryAmmoType()
        if clip and clip > 0 and ammoType and ammoType ~= "" and ammoType ~= "none" then
            return clip, ammoType
        end
        local maxAmmo = weapon.Secondary and tonumber(weapon.Secondary.MaxAmmo) or nil
        if maxAmmo and maxAmmo > 0 and ammoType and ammoType ~= "" and ammoType ~= "none" then
            return maxAmmo, ammoType
        end
        return nil, nil
    end
    local clip = weapon:GetMaxClip1()
    local ammoType = weapon:GetPrimaryAmmoType()
    if clip and clip > 0 and ammoType and ammoType ~= "" and ammoType ~= "none" then
        return clip, ammoType
    end
    local maxAmmo = weapon.Secondary and tonumber(weapon.Secondary.MaxAmmo) or nil
    local secondaryType = weapon:GetSecondaryAmmoType()
    if maxAmmo and maxAmmo > 0 and secondaryType and secondaryType ~= "" and secondaryType ~= "none" then
        return maxAmmo, secondaryType
    end
    return nil, nil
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
    if character.arrested then
        LifeRP.Core.Notify(activator, "You cannot resupply while arrested.", "error")
        return false
    end

    local weapon = activator:GetActiveWeapon()
    local magSize, ammoType = magazineFor(weapon, false)
    if not magSize then
        LifeRP.Core.Notify(activator, "Hold a weapon with ammo first.", "warning")
        return false
    end

    if self.MaxReserveMags and self.MaxReserveMags > 0
        and activator:GetAmmoCount(ammoType) >= magSize * self.MaxReserveMags then
        LifeRP.Core.Notify(activator, "Your reserve is already full.", "warning")
        return false
    end

    local given = activator:GiveAmmo(magSize * (self.Mags or 1), ammoType, true)
    if not given or given <= 0 then
        LifeRP.Core.Notify(activator, "You cannot carry more of that ammo.", "warning")
        return false
    end

    if self.GiveSecondary then
        local magSize2, ammoType2 = magazineFor(weapon, true)
        if magSize2 and ammoType2 and ammoType2 ~= ammoType then
            activator:GiveAmmo(magSize2 * (self.Mags or 1), ammoType2, true)
        end
    end

    self:EmitSound("items/ammopickup.wav", 70, 100, 0.7)
    self.UsesLeft = (self.UsesLeft or 1) - 1
    if self.UsesLeft <= 0 then
        self:SetRenderMode(RENDERMODE_TRANSALPHA)
        self:SetColor(Color(255, 255, 255, 60))
        local ent = self
        timer.Simple(0.4, function()
            if IsValid(ent) then ent:Remove() end
        end)
    end
    return true
end

function ENT:OnTakeDamage(dmginfo)
    if self:Health() <= 0 then return end
    self:SetHealth(self:Health() - dmginfo:GetDamage())
    if self:Health() <= 0 then self:Remove() end
end
