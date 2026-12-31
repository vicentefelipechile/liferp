-- =========================================================================================================
-- LifeRP / entities/liferp_money_printer/cl_init.lua
-- Client money printer: model plus a large 3D2D heat/status panel.
-- =========================================================================================================

include("shared.lua")

function ENT:Draw()
    self:DrawModel()
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return end
    if ply:GetPos():Distance(self:GetPos()) > 700 then return end
    local WL = LifeRP.WorldLabels
    if not WL then return end

    local heat = math.Clamp(tonumber(self:GetNWFloat("LifeRP.PrinterHeat", 0)) or 0, 0, 100)
    local nextPrint = math.max(0, tonumber(self:GetNWFloat("LifeRP.PrinterNext", 0)) or 0)
    local hot = heat >= 70
    local accent = hot and Color(255, 82, 70, 255) or Color(255, 180, 70, 255)
    local heatColor = heat >= 85 and Color(255, 70, 60, 255) or (heat >= 55 and Color(255, 190, 60, 255) or Color(90, 215, 130, 255))
    local pos, angle, panelScale = WL.BillboardPosition(self, ply, 4)
    WL.DrawPanel({
        pos = pos, angle = angle, scale = panelScale, width = 450, height = 288,
        title = "LifeRP", subtitle = "IMPRESORA DE DINERO", accent = accent,
        gauge = { label = "CALOR", value = tostring(math.floor(heat)) .. "%", fraction = heat / 100, color = heatColor },
        boxes = {
            { title = "PRÓXIMO BILLETE", value = WL.FormatTime(nextPrint), big = true },
            { title = "ESTADO", value = hot and "¡Sobrecargada!" or "Imprimiendo" },
        },
        footer = "Se destruye si llega al 100% de calor",
    })
end
