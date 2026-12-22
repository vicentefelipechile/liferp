-- =========================================================================================================
-- LifeRP / entities/liferp_radio_camera/cl_init.lua
-- Client broadcast camera live marker.
-- =========================================================================================================

include("shared.lua")

local DRAW_RANGE = 400

function ENT:Draw()
    self:DrawModel()
    local radio = LifeRP.Core.Extend("radio")
    local state = radio.Shared.state or {}
    local live = state.enabled ~= false and radio.Shared.live == true
    local player = LocalPlayer()
    if not IsValid(player) then return end
    if player:GetPos():Distance(self:GetPos()) > DRAW_RANGE then return end
    local label = live and "LIVE" or "Camera"
    local position = self:GetPos() + Vector(0, 0, 14)
    local angle = Angle(0, EyeAngles().y - 90, 90)
    cam.Start3D2D(position, angle, 0.08)
        surface.SetFont("DermaDefaultBold")
        local width, height = surface.GetTextSize(label)
        surface.SetDrawColor(0, 0, 0, 180)
        surface.DrawRect(-width / 2 - 4, -height - 4, width + 8, height + 6)
        surface.SetTextColor(live and 220 or 235, live and 60 or 235, live and 60 or 235, 255)
        surface.SetTextPos(-width / 2, -height - 1)
        surface.DrawText(label)
    cam.End3D2D()
end
