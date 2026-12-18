-- =========================================================================================================
-- LifeRP / client/inventory_panel/panel.lua
-- Inventory panel open/refresh lifecycle and push subscription.
-- =========================================================================================================

-- The pocket SWEP (slot 2, free loadout) is the inventory key: every entry
-- point (chat command, pocket attack, R) goes through OpenInventory.
function hasInventoryWeapon()
    local ply = LocalPlayer()
    return IsValid(ply) and ply:Alive() and ply:HasWeapon("liferp_pocket")
end

function UI.OpenInventory()
    if not hasInventoryWeapon() then
        UI.Notify("You can't open your inventory without your pocket weapon.", "error")
        return
    end
    if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end
    if IsValid(Inv.frame) then
        requestRefresh()
        return
    end
    Inv.open = true

    local theme = UI.Theme
    local leftW = math.floor(ScrW() * 0.2)
    local frame = vgui.Create("DFrame")
    frame:SetSize(ScrW(), ScrH())
    frame:SetPos(0, 0)
    frame:SetTitle("")
    frame:SetDraggable(false)
    frame:SetSizable(false)
    frame:SetPaintShadow(false)
    frame:ShowCloseButton(false)
    frame:MakePopup()
    -- Keyboard stays with the game: WASD movement and voice keep working
    -- while the mouse drives the panel.
    frame:SetKeyboardInputEnabled(false)
    frame.Paint = function(self, w, h)
        -- Linear veil left-to-right: 10% opaque at both edges (alpha 26),
        -- ramping to a 70% opaque plateau (alpha 179) between 20% and 80%.
        -- Built from the stock vgui gradient textures so the falloff is a
        -- single smooth ramp with no strip seams; the 26 base plus 170 top
        -- layers composite to the exact stops above.
        surface.SetMaterial(Material("vgui/white"))
        surface.SetDrawColor(0, 0, 0, 26)
        surface.DrawRect(0, 32, w, h - 32)
        surface.SetDrawColor(0, 0, 0, 170)
        surface.DrawRect(w * 0.2, 32, w * 0.6, h - 32)
        surface.SetMaterial(Material("vgui/gradient-r"))
        surface.DrawTexturedRect(0, 32, w * 0.2, h - 32)
        surface.SetMaterial(Material("vgui/gradient-l"))
        surface.DrawTexturedRect(w * 0.8, 32, w * 0.2, h - 32)
        surface.SetDrawColor(theme.panelAlt.r, theme.panelAlt.g, theme.panelAlt.b, 200)
        surface.DrawRect(0, 0, w, 32)
        draw.SimpleText("Inventory", "LifeRP.Subtitle", 12, 8, theme.text)
        surface.SetDrawColor(theme.border)
        surface.DrawRect(leftW, 32, 1, h - 32)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        surface.DrawLine(0, 32, w, 32)
    end
    local close = vgui.Create("DButton", frame)
    close:SetText("")
    close:SetTooltip("Close")
    close:SetPos(frame:GetWide() - 42, 2)
    close:SetSize(36, 28)
    close.Paint = function(self, w, h)
        surface.SetDrawColor(self:IsHovered() and theme.accentDark or theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        draw.SimpleText("x", "LifeRP.Subtitle", w / 2, h / 2, theme.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    close.DoClick = function() frame:Close() end
    Inv.frame = frame
    UI.InventoryFrame = frame

    local ply = LocalPlayer()
    local modelPanel = vgui.Create("DModelPanel", frame)
    modelPanel:SetPos(0, 32)
    modelPanel:SetSize(leftW, ScrH() - 32 - 8)
    modelPanel:SetModel(ply:GetModel())
    local ent = modelPanel.Entity
    if IsValid(ent) then
        ent:SetSkin(ply:GetSkin())
        for i = 0, ply:GetNumBodyGroups() - 1 do
            ent:SetBodygroup(i, ply:GetBodygroup(i))
        end
        ent:SetAngles(Angle(0, 0, 0))
    end
    modelPanel.LayoutEntity = function() end
    modelPanel:SetLookAt(Vector(0, 0, 48))
    modelPanel:SetCamPos(Vector(72, 0, 52))
    modelPanel:SetFOV(38)

    Inv.scroll = UI.CreateScroll(frame)
    Inv.scroll:SetPos(leftW + 14, 44)
    Inv.scroll:SetSize(ScrW() - leftW - 28, ScrH() - 58)
    frame.OnRemove = function(self)
        cancelDrag()
        if Inv.frame == self then
            Inv.frame = nil
            Inv.open = false
        end
        if UI.InventoryFrame == self then UI.InventoryFrame = nil end
    end
    Inv.status = UI.Label(Inv.scroll, "Loading your belongings...", "LifeRP.Title")
    Inv.status:SetPos(12, 12)
    Inv.status:SetSize(Inv.scroll:GetWide() - 24, 80)
    Inv.retry = UI.Button(Inv.scroll, "Retry", requestRefresh)
    Inv.retry:SetPos(12, 100)
    Inv.retry:SetSize(140, 36)
    frame.Think = dragThink
    requestRefresh()
end

function UI.ToggleInventory()
    if IsValid(Inv.frame) then
        Inv.frame:Remove()
        return
    end
    UI.OpenInventory()
end

function UI.InventoryKey()
    -- While the inventory is open, R rotates the selected/dragged item in
    -- dragThink; only close on R when there is nothing to rotate.
    if IsValid(Inv.frame) and (Inv.selectedId or Inv.drag) then return end
    UI.ToggleInventory()
end

function UI.RefreshInventory()
    if IsValid(Inv.frame) then requestRefresh() end
end

if UI.InventoryChangedUnsubscribe then UI.InventoryChangedUnsubscribe() end
UI.InventoryChangedUnsubscribe = Core.On("inventory.changed", function(data)
    if not IsValid(Inv.frame) then return end
    if type(data) ~= "table" or type(data.bag) ~= "table" then
        requestRefresh()
        return
    end
    if not snapshotNewer(Inv.snapshot, data) then return end
    Inv.snapshot = data
    if Inv.selectedId and not selectedItem() then Inv.selectedId = nil end
    UI.BuildInventory()
end)
