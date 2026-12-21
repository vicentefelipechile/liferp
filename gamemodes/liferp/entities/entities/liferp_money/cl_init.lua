-- =========================================================================================================
-- LifeRP / entities/liferp_money/cl_init.lua
-- Client dropped cash: amount label.
-- =========================================================================================================

include("shared.lua")

local DRAW_RANGE = 400

function ENT:Draw()
    self:DrawModel()
    local player = LocalPlayer()
    if not IsValid(player) then return end
    if player:GetPos():Distance(self:GetPos()) > DRAW_RANGE then return end

    local currency = (LifeRP and LifeRP.Config and LifeRP.Config.Get and LifeRP.Config.Get("economy.currency")) or "$"
    local text = currency .. tostring(self:GetAmount() or 0)
    local position = self:GetPos() + Vector(0, 0, 12)
    local angle = Angle(0, EyeAngles().y - 90, 90)

    cam.Start3D2D(position, angle, 0.08)
        surface.SetFont("DermaDefaultBold")
        local width, height = surface.GetTextSize(text)
        surface.SetDrawColor(0, 0, 0, 170)
        surface.DrawRect(-width / 2 - 4, -height / 2 - 3, width + 8, height + 6)
        surface.SetTextColor(80, 200, 90, 255)
        surface.SetTextPos(-width / 2, -height / 2)
        surface.DrawText(text)
    cam.End3D2D()
end
