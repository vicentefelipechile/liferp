-- =========================================================================================================
-- LifeRP / entities/entities/liferp_billboard/init.lua
-- Server billboard: owner (or admin) sets the message through the client panel.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

util.AddNetworkString("liferp_billboard_open")
util.AddNetworkString("liferp_billboard_set")

local MAX_TEXT_LENGTH = 120
local USE_RANGE = 250

local function canEdit(ply, ent)
    if ply:IsAdmin() then return true end
    local record = LifeRP.Core.Service("Protection").GetOwner(ent)
    return record ~= nil and record.steamid == ply:SteamID64()
end

function ENT:Initialize()
    self:SetModel("models/props_lab/monitor01a.mdl")
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    self:SetModelScale(2.5, 0)
    self:SetNW2String("LifeRPBillboardText", "")
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then physics:EnableMotion(false) end
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    if not LifeRP.Core.ClaimUse(activator) then return false end
    if not LifeRP.Config.Get("features.billboard_enabled") then
        LifeRP.Core.Notify(activator, "Billboards are disabled on this server.", "error")
        return false
    end
    if not canEdit(activator, self) then
        LifeRP.Core.Notify(activator, "Only the billboard owner can edit it.", "error")
        return false
    end
    net.Start("liferp_billboard_open")
    net.WriteEntity(self)
    net.WriteString(self:GetNW2String("LifeRPBillboardText", ""))
    net.Send(activator)
    return true
end

net.Receive("liferp_billboard_set", function(_, ply)
    local ent = net.ReadEntity()
    local text = net.ReadString() or ""
    if not IsValid(ent) or ent:GetClass() ~= "liferp_billboard" then return end
    if not LifeRP.Config.Get("features.billboard_enabled") then
        LifeRP.Core.Notify(ply, "Billboards are disabled on this server.", "error")
        return
    end
    if not canEdit(ply, ent) then
        LifeRP.Core.Notify(ply, "Only the billboard owner can edit it.", "error")
        return
    end
    if ply:GetPos():Distance(ent:GetPos()) > USE_RANGE then
        LifeRP.Core.Notify(ply, "Move closer to the billboard.", "error")
        return
    end
    ent:SetNW2String("LifeRPBillboardText", string.sub(LifeRP.Internal.Util.SanitizeChat(text, MAX_TEXT_LENGTH) or "", 1, MAX_TEXT_LENGTH))
end)
