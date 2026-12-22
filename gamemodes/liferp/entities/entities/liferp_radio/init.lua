-- =========================================================================================================
-- LifeRP / entities/liferp_radio/init.lua
-- Server portable radio: physics and use.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

local RADIO_MODEL = "models/props_lab/citizenradio.mdl"
local FALLBACK_MODEL = "models/props_lab/reciever01b.mdl"

local function rebuildPhysics(ent)
    ent:PhysicsInit(SOLID_VPHYSICS)
    ent:SetMoveType(MOVETYPE_VPHYSICS)
    ent:SetSolid(SOLID_VPHYSICS)
    local physics = ent:GetPhysicsObject()
    if IsValid(physics) then
        physics:Wake()
        physics:EnableMotion(true)
        return
    end
    local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
    ent:PhysicsInitBox(mins, maxs)
    ent:SetCollisionBounds(mins, maxs)
    physics = ent:GetPhysicsObject()
    if IsValid(physics) then physics:Wake() end
end

function ENT:Initialize()
    local model = util.IsValidModel(RADIO_MODEL) and RADIO_MODEL or FALLBACK_MODEL
    if not util.IsValidModel(model) then model = "models/props_c17/consolebox01a.mdl" end
    self:SetModel(model)
    self:SetUseType(SIMPLE_USE)
    self:SetPowered(true)
    rebuildPhysics(self)
end

function ENT:RebuildRadioPhysics()
    rebuildPhysics(self)
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    LifeRP.Core.Service("radio.station").OpenRadio(activator, self)
    return true
end
