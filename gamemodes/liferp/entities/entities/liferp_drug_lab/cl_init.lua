-- =========================================================================================================
-- LifeRP / entities/liferp_drug_lab/cl_init.lua
-- Client drug lab: model plus a large 3D2D cooldown/status panel.
-- =========================================================================================================

include("shared.lua")

function ENT:Draw()
    self:DrawModel()
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return end
    if ply:GetPos():Distance(self:GetPos()) > 700 then return end
    local WL = LifeRP.WorldLabels
    if not WL then return end

    local cooldown = math.max(0, tonumber(self:GetNWFloat("LifeRP.DrugLabCooldown", 0)) or 0)
    local cooking = cooldown > 0
    local accent = cooking and Color(255, 176, 64, 255) or Color(86, 190, 176, 255)
    local pos, angle, panelScale = WL.BillboardPosition(self, ply, 4)
    WL.DrawPanel({
        pos = pos, angle = angle, scale = panelScale, width = 450, height = 288,
        title = "LifeRP", subtitle = "LABORATORIO DE DROGAS", accent = accent,
        gauge = { label = "ESTADO", value = cooking and "..." or "LISTO", fraction = cooking and 0.5 or 1, color = accent },
        boxes = {
            { title = "ENFRIAMIENTO", value = WL.FormatTime(cooldown), big = true },
            { title = "USO", value = "Usa E para cocinar" },
        },
        footer = "Produce 2 paquetes por uso (solo el dueño)",
    })
end
