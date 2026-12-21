-- =========================================================================================================
-- LifeRP / entities/liferp_cheque/cl_init.lua
-- Client cheque: amount and named recipient.
-- =========================================================================================================

include("shared.lua")

local DRAW_RANGE = 400

function ENT:Draw()
    self:DrawModel()
    local player = LocalPlayer()
    if not IsValid(player) then return end
    if player:GetPos():Distance(self:GetPos()) > DRAW_RANGE then return end

    local currency = (LifeRP and LifeRP.Config and LifeRP.Config.Get and LifeRP.Config.Get("economy.currency")) or "$"
    local amount = currency .. tostring(self:GetAmount() or 0)
    local recipient = self:GetRecipientName()
    if recipient == "" then recipient = "Unknown" end
    local title = "Cheque for " .. recipient
    local position = self:GetPos() + Vector(0, 0, 12)
    local angle = Angle(0, EyeAngles().y - 90, 90)

    cam.Start3D2D(position, angle, 0.08)
        surface.SetFont("DermaDefaultBold")
        local titleWidth, titleHeight = surface.GetTextSize(title)
        local amountWidth = surface.GetTextSize(amount)
        surface.SetDrawColor(0, 0, 0, 180)
        surface.DrawRect(-titleWidth / 2 - 4, -titleHeight - 8, titleWidth + 8, titleHeight + 6)
        surface.SetTextColor(235, 235, 235, 255)
        surface.SetTextPos(-titleWidth / 2, -titleHeight - 5)
        surface.DrawText(title)
        surface.DrawRect(-amountWidth / 2 - 4, 2, amountWidth + 8, titleHeight + 6)
        surface.SetTextColor(80, 200, 90, 255)
        surface.SetTextPos(-amountWidth / 2, 5)
        surface.DrawText(amount)
    cam.End3D2D()
end
