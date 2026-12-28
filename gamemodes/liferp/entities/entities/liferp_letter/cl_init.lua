-- =========================================================================================================
-- LifeRP / entities/entities/liferp_letter/cl_init.lua
-- Client letter: write panel opened from the inventory letter item.
-- =========================================================================================================

include("shared.lua")

local writeFrame = nil

local function openWritePanel()
    if IsValid(writeFrame) then writeFrame:Remove() end

    local frame = vgui.Create("DFrame")
    frame:SetSize(460, 220)
    frame:Center()
    frame:SetTitle("Write a letter")
    frame:MakePopup()
    writeFrame = frame

    local entry = vgui.Create("DTextEntry", frame)
    entry:SetPlaceholderText("Message for whoever finds this letter")
    entry:SetMultiline(true)
    entry:Dock(FILL)
    entry:DockMargin(10, 10, 10, 10)

    local send = vgui.Create("DButton", frame)
    send:SetText("Write and drop")
    send:Dock(BOTTOM)
    send:DockMargin(10, 0, 10, 10)
    send:SetTall(30)
    send.DoClick = function()
        net.Start("liferp_letter_write")
        net.WriteString(entry:GetText() or "")
        net.SendToServer()
        frame:Close()
    end
end

net.Receive("liferp_letter_open", openWritePanel)

function ENT:Draw()
    self:DrawModel()
end
