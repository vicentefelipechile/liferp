-- =========================================================================================================
-- LifeRP / entities/entities/liferp_letter/init.lua
-- Server letter: writing consumes a letter item and drops the note in the world.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

util.AddNetworkString("liferp_letter_open")
util.AddNetworkString("liferp_letter_write")

local LETTER_ITEM = "letter"
local MAX_TEXT_LENGTH = 500
local DROP_RANGE = 400

function ENT:Initialize()
    self:SetModel("models/props_lab/manual01.mdl")
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    if not LifeRP.Core.ClaimUse(activator) then return false end
    local text = self:GetNW2String("LifeRPLetterText", "")
    if text == "" then
        LifeRP.Core.Notify(activator, "This letter is blank.", "warning")
    else
        activator:ChatPrint(string.format("[Letter] %s", text))
    end
    return true
end

net.Receive("liferp_letter_write", function(_, ply)
    if not LifeRP.Config.Get("features.letter_enabled") then
        LifeRP.Core.Notify(ply, "Letters are disabled on this server.", "error")
        return
    end
    local rawText = net.ReadString() or ""
    local text = LifeRP.Internal.Util.SanitizeChat(rawText, MAX_TEXT_LENGTH)
    if not text then
        LifeRP.Core.Notify(ply, "Write a message first.", "error")
        return
    end

    local players = LifeRP.Core.Service("Players")
    local inventory = LifeRP.Core.Service("Inventory")
    local character = players.GetCharacter(ply)
    if not character then
        LifeRP.Core.Notify(ply, "Select a character first.", "error")
        return
    end
    if inventory.CountItem(character.id, LETTER_ITEM) <= 0 then
        LifeRP.Core.Notify(ply, "You have no letter to write on.", "error")
        return
    end

    local trace = ply:GetEyeTrace()
    if not trace.Hit or trace.HitPos:Distance(ply:GetPos()) > DROP_RANGE then
        LifeRP.Core.Notify(ply, "Aim at a spot within reach to drop the letter.", "error")
        return
    end

    inventory.ConsumeItem(character.id, LETTER_ITEM, 1)
    local ent = ents.Create("liferp_letter")
    if not IsValid(ent) then
        LifeRP.Core.Notify(ply, "Could not drop the letter.", "error")
        return
    end
    ent:SetNW2String("LifeRPLetterText", text)
    ent:SetPos(Vector(trace.HitPos.x, trace.HitPos.y, trace.HitPos.z + 4))
    ent:SetAngles(Angle(0, ply:EyeAngles().y, 0))
    ent:Spawn()
    ent:Activate()
    if ent.CPPISetOwner then ent:CPPISetOwner(ply) end
    LifeRP.Core.Notify(ply, "Letter dropped.", "success")
end)
