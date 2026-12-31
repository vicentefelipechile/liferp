-- =========================================================================================================
-- LifeRP / entities/entities/liferp_billboard/cl_init.lua
-- Client billboard: floating text plus the owner's edit panel.
-- =========================================================================================================

include("shared.lua")

local editFrame = nil

local function openEditPanel(ent, currentText)
    if IsValid(editFrame) then editFrame:Remove() end

    local frame = vgui.Create("DFrame")
    frame:SetSize(420, 150)
    frame:Center()
    frame:SetTitle("Billboard message")
    frame:MakePopup()
    editFrame = frame

    local entry = vgui.Create("DTextEntry", frame)
    entry:SetText(currentText or "")
    entry:SetPlaceholderText("Message shown on the billboard")
    entry:Dock(TOP)
    entry:DockMargin(10, 10, 10, 0)
    entry:SetTall(28)

    local save = vgui.Create("DButton", frame)
    save:SetText("Set message")
    save:Dock(BOTTOM)
    save:DockMargin(10, 0, 10, 10)
    save:SetTall(30)
    save.DoClick = function()
        net.Start("liferp_billboard_set")
        net.WriteEntity(ent)
        net.WriteString(entry:GetText() or "")
        net.SendToServer()
        frame:Close()
    end
end

net.Receive("liferp_billboard_open", function()
    local ent = net.ReadEntity()
    local text = net.ReadString() or ""
    if IsValid(ent) then openEditPanel(ent, text) end
end)

function ENT:Draw()
    self:DrawModel()
    local text = self:GetNW2String("LifeRPBillboardText", "")
    if text == "" then return end

    local pos = self:GetPos() + Vector(0, 0, 70)
    local ang = self:GetAngles()
    ang.p, ang.r = 0, 0
    cam.Start3D2D(pos, ang, 0.25)
        draw.SimpleTextOutlined(text, "LifeRP.Title", 0, 0, Color(255, 255, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 2, Color(0, 0, 0))
    cam.End3D2D()
end
