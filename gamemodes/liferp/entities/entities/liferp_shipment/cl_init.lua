-- =========================================================================================================
-- LifeRP / entities/liferp_shipment/cl_init.lua
-- Client supply crate: floating weapon model and remaining count. Never decides contents.
-- =========================================================================================================

include("shared.lua")

local DRAW_RANGE = 400
local FLOAT_HEIGHT = 22
local SPIN_SPEED = 40

function ENT:Initialize()
    self.WeaponPreview = nil
end

local function clearPreview(ent)
    if IsValid(ent.WeaponPreview) then
        ent.WeaponPreview:Remove()
    end
    ent.WeaponPreview = nil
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
    self.WeaponPreview:SetPos(self:GetPos() + Vector(0, 0, FLOAT_HEIGHT + bob))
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

    local name = self:GetNWString("LifeRP.ItemName", "Supply crate")
    local remaining = self:GetNWInt("LifeRP.ShipmentRemaining", 0)
    local label = name .. " (" .. remaining .. ")"
    local position = self:GetPos() + Vector(0, 0, 36)
    local angle = Angle(0, EyeAngles().y - 90, 90)

    cam.Start3D2D(position, angle, 0.08)
        surface.SetFont("DermaDefaultBold")
        local width, height = surface.GetTextSize(label)
        surface.SetDrawColor(0, 0, 0, 170)
        surface.DrawRect(-width / 2 - 4, -height / 2 - 3, width + 8, height + 6)
        surface.SetTextColor(235, 235, 235, 255)
        surface.SetTextPos(-width / 2, -height / 2)
        surface.DrawText(label)
    cam.End3D2D()
end

function ENT:OnRemove()
    clearPreview(self)
end
