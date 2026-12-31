-- =========================================================================================================
-- LifeRP / entities/liferp_gun_lab/cl_init.lua
-- Client gun lab: model plus a large 3D2D cooldown/price panel.
-- =========================================================================================================

include("shared.lua")

function ENT:Draw()
    self:DrawModel()
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return end
    if ply:GetPos():Distance(self:GetPos()) > 700 then return end
    local WL = LifeRP.WorldLabels
    if not WL then return end

    local cooldown = math.max(0, tonumber(self:GetNWFloat("LifeRP.GunLabCooldown", 0)) or 0)
    local cooling = cooldown > 0
    local accent = cooling and Color(255, 176, 64, 255) or Color(86, 190, 176, 255)
    local pos, angle, panelScale = WL.BillboardPosition(self, ply, 4)
    WL.DrawPanel({
        pos = pos, angle = angle, scale = panelScale, width = 450, height = 288,
        title = "LifeRP", subtitle = "FÁBRICA DE ARMAS", accent = accent,
        gauge = { label = "ESTADO", value = cooling and "..." or "LISTA", fraction = cooling and 0.5 or 1, color = accent },
        boxes = {
            { title = "COOLDOWN", value = WL.FormatTime(cooldown), big = true },
            { title = "PRECIO", value = "$100" },
        },
        footer = "Usa E para fabricar una PP-2000",
    })
end
