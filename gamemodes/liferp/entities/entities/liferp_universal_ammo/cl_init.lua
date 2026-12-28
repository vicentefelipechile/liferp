-- =========================================================================================================
-- LifeRP / entities/liferp_universal_ammo/cl_init.lua
-- Client universal ammo resupply: model only.
-- =========================================================================================================

include("shared.lua")

function ENT:Draw()
    self:DrawModel()
    local player = LocalPlayer()
    if not IsValid(player) then return end
    if player:GetPos():Distance(self:GetPos()) > 400 then return end
    local text = string.upper(self.PrintName or "")
    local position = self:GetPos() + Vector(0, 0, 36)
    local angle = Angle(0, EyeAngles().y - 90, 90)
    cam.Start3D2D(position, angle, 0.06)
        surface.SetFont("DermaDefaultBold")
        local width, height = surface.GetTextSize(text)
        surface.SetDrawColor(0, 0, 0, 170)
        surface.DrawRect(-width / 2 - 4, -height / 2 - 3, width + 8, height + 6)
        surface.SetTextColor(255, 255, 255, 255)
        surface.SetTextPos(-width / 2, -height / 2)
        surface.DrawText(text)
    cam.End3D2D()
end
