-- =========================================================================================================
-- LifeRP / entities/liferp_lawboard/cl_init.lua
-- Client law board: model plus the current city laws floating in front of it.
-- =========================================================================================================

include("shared.lua")

local DRAW_RANGE = 600

function ENT:Draw()
    self:DrawModel()
    local player = LocalPlayer()
    if not IsValid(player) then return end
    if player:GetPos():Distance(self:GetPos()) > DRAW_RANGE then return end

    local text = self:GetNW2String("LifeRP_Laws", "")
    if text == "" then return end

    local position = self:GetPos() + Vector(0, 0, 55)
    local angle = Angle(0, EyeAngles().y - 90, 90)

    cam.Start3D2D(position, angle, 0.09)
        surface.SetFont("DermaDefaultBold")
        local lines = string.Split(text, "\n")
        local width = 0
        for _, line in ipairs(lines) do
            width = math.max(width, surface.GetTextSize(line))
        end
        local height = #lines * 22
        surface.SetDrawColor(0, 0, 0, 170)
        surface.DrawRect(-width / 2 - 8, -height / 2 - 4, width + 16, height + 8)
        surface.SetTextColor(255, 255, 255, 255)
        for i, line in ipairs(lines) do
            local lineWidth = surface.GetTextSize(line)
            surface.SetTextPos(-lineWidth / 2, -height / 2 + (i - 1) * 22)
            surface.DrawText(line)
        end
    cam.End3D2D()
end
