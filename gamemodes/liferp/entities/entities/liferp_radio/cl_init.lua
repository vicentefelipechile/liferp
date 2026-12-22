-- =========================================================================================================
-- LifeRP / entities/liferp_radio/cl_init.lua
-- Client portable radio label and power state.
-- =========================================================================================================

include("shared.lua")

local DRAW_RANGE = 300

function ENT:Draw()
    self:DrawModel()
    local player = LocalPlayer()
    if not IsValid(player) then return end
    if player:GetPos():Distance(self:GetPos()) > DRAW_RANGE then return end
    local label = self:GetPowered() and "Radio on" or "Radio off"
    local position = self:GetPos() + Vector(0, 0, 16)
    local angle = Angle(0, EyeAngles().y - 90, 90)
    cam.Start3D2D(position, angle, 0.08)
        surface.SetFont("DermaDefaultBold")
        local width, height = surface.GetTextSize(label)
        surface.SetDrawColor(0, 0, 0, 180)
        surface.DrawRect(-width / 2 - 4, -height - 4, width + 8, height + 6)
        surface.SetTextColor(self:GetPowered() and 80 or 200, self:GetPowered() and 200 or 80, 90, 255)
        surface.SetTextPos(-width / 2, -height - 1)
        surface.DrawText(label)
    cam.End3D2D()
end
