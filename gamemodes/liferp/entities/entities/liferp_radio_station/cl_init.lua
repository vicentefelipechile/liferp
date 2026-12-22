-- =========================================================================================================
-- LifeRP / entities/liferp_radio_station/cl_init.lua
-- Client radio station label.
-- =========================================================================================================

include("shared.lua")

local DRAW_RANGE = 400

function ENT:Draw()
    self:DrawModel()
    local player = LocalPlayer()
    if not IsValid(player) then return end
    if player:GetPos():Distance(self:GetPos()) > DRAW_RANGE then return end
    local owner = self:GetOwnerName()
    if owner == "" then owner = "Radio Station" end
    local position = self:GetPos() + Vector(0, 0, 22)
    local angle = Angle(0, EyeAngles().y - 90, 90)
    cam.Start3D2D(position, angle, 0.08)
        surface.SetFont("DermaDefaultBold")
        local width, height = surface.GetTextSize(owner)
        surface.SetDrawColor(0, 0, 0, 180)
        surface.DrawRect(-width / 2 - 4, -height - 4, width + 8, height + 6)
        surface.SetTextColor(235, 235, 235, 255)
        surface.SetTextPos(-width / 2, -height - 1)
        surface.DrawText(owner)
    cam.End3D2D()
end
