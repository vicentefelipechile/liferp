-- =========================================================================================================
-- LifeRP / entities/liferp_item/cl_init.lua
-- Client representation for world items. Never decides ownership or pickup.
-- =========================================================================================================

ENT = ENT or {}
ENT.Type = "anim"
ENT.Base = "base_anim"

function ENT:Draw()
    self:DrawModel()

    local player = LocalPlayer()
    if not IsValid(player) then return end
    if player:GetPos():Distance(self:GetPos()) > 400 then return end

    local name = self:GetNWString("LifeRP.ItemName", "Item")
    local quantity = self:GetNWInt("LifeRP.ItemQuantity", 1)
    if quantity > 1 and not string.find(name, " x", 1, true) then
        name = name .. " x" .. quantity
    end
    local position = self:GetPos() + Vector(0, 0, 18)
    local angle = Angle(0, EyeAngles().y - 90, 90)

    cam.Start3D2D(position, angle, 0.08)
        surface.SetFont("DermaDefaultBold")
        local width, height = surface.GetTextSize(name)
        surface.SetDrawColor(0, 0, 0, 170)
        surface.DrawRect(-width / 2 - 4, -height / 2 - 3, width + 8, height + 6)
        surface.SetTextColor(235, 235, 235, 255)
        surface.SetTextPos(-width / 2, -height / 2)
        surface.DrawText(name)
    cam.End3D2D()
end
