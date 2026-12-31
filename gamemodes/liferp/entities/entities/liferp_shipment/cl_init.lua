-- =========================================================================================================
-- LifeRP / entities/liferp_shipment/cl_init.lua
-- Client supply crate: floating weapon model and a simple label oriented with the crate.
-- =========================================================================================================

include("shared.lua")

local DRAW_RANGE = 400
local FLOAT_HEIGHT = 22
local SPIN_SPEED = 40
local LABEL_FONT = "LifeRP.Subtitle"
local LABEL_SCALE = 0.16
local LABEL_OFFSET = 8
local LABEL_BG = Color(120, 10, 10, 200)
local LABEL_TEXT = Color(255, 255, 255, 255)

function ENT:Initialize()
    self.WeaponPreview = nil
end

local function clearPreview(ent)
    if IsValid(ent.WeaponPreview) then
        ent.WeaponPreview:Remove()
    end
    ent.WeaponPreview = nil
end

local function crateTopCenter(ent)
    local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
    local center = ent:LocalToWorld((mins + maxs) * 0.5)
    local halfHeight = (maxs.z - mins.z) * 0.5
    return center, ent:GetUp(), halfHeight
end

function ENT:Think()
    local model = self:GetNWString("LifeRP.WeaponModel", "")
    if model == "" then
        clearPreview(self)
        return
    end
    if not IsValid(self.WeaponPreview) or self.WeaponPreview:GetModel() ~= model then
        clearPreview(self)
        self.WeaponPreview = ClientsideModel(model, RENDERGROUP_OPAQUE)
        if IsValid(self.WeaponPreview) then
            self.WeaponPreview:SetNoDraw(true)
        end
    end
    if not IsValid(self.WeaponPreview) then return end
    local bob = math.sin(CurTime() * 2) * 2
    local center, up, halfHeight = crateTopCenter(self)
    self.WeaponPreview:SetPos(center + up * (halfHeight + FLOAT_HEIGHT + 12 + bob))
    self.WeaponPreview:SetAngles(Angle(0, CurTime() * SPIN_SPEED, 0))
    self:NextThink(CurTime())
    return true
end

function ENT:Draw()
    self:DrawModel()
    if IsValid(self.WeaponPreview) then
        self.WeaponPreview:DrawModel()
    end

    local player = LocalPlayer()
    if not IsValid(player) then return end
    if player:GetPos():Distance(self:GetPos()) > DRAW_RANGE then return end

    local center, up, halfHeight = crateTopCenter(self)
    local name = self:GetNWString("LifeRP.ItemName", "Weapon")
    local remaining = self:GetNWInt("LifeRP.ShipmentRemaining", 0)
    local label = string.format("%s  x%d", name, remaining)
    surface.SetFont(LABEL_FONT)
    local textWidth, textHeight = surface.GetTextSize(label)
    cam.Start3D2D(center + up * (halfHeight + LABEL_OFFSET), self:GetAngles(), LABEL_SCALE)
        draw.WordBox(2, -textWidth * 0.5, -textHeight * 0.5, label, LABEL_FONT, LABEL_BG, LABEL_TEXT)
    cam.End3D2D()
end

function ENT:OnRemove()
    clearPreview(self)
end
