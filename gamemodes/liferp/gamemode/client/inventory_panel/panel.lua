-- =========================================================================================================
-- LifeRP / client/inventory_panel/panel.lua
-- Inventory panel open/refresh lifecycle and push subscription.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Panel = LifeRP.Core.Extend("inventory_panel").To("panel")
local Shared = Panel.Category().Shared

local FRAME_WIDTH = 1160
local FRAME_HEIGHT = 560
local LEFT_WIDTH = 220
local RIGHT_WIDTH = 248
local EQUIP_HEIGHT = 86
local MODEL_FOV = 36
local STATUS_HEIGHT = 48
local RETRY_WIDTH = 120

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function hasInventoryWeapon()
    local ply = LocalPlayer()
    return IsValid(ply) and ply:Alive() and ply:HasWeapon("liferp_pocket")
end

local function frameModel(panel)
    local ent = panel.Entity
    if not IsValid(ent) then return false end
    local mins, maxs = ent:GetRenderBounds()
    local center = (mins + maxs) * 0.5
    local height = math.max(36, maxs.z - mins.z)
    panel:SetLookAt(center + Vector(0, 0, height * 0.04))
    panel:SetCamPos(center + Vector(height * 1.12, height * 0.18, height * 0.06))
    panel:SetFOV(MODEL_FOV)
    return true
end

local function applyPlayerModel(panel)
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    panel:SetModel(ply:GetModel())
    local ent = panel.Entity
    if not IsValid(ent) then return end
    ent:SetSkin(ply:GetSkin())
    for i = 0, ply:GetNumBodyGroups() - 1 do
        ent:SetBodygroup(i, ply:GetBodygroup(i))
    end
    panel.framed = false
    frameModel(panel)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.OpenInventory()
    if not hasInventoryWeapon() then
        UI.Notify("You can't open your inventory without your pocket weapon.", "error")
        return
    end
    if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end
    if IsValid(Shared.Inv.frame) and not Shared.Inv.frame:IsMarkedForDeletion() then
        Shared.Inv.frame:MakePopup()
        Shared.Inv.frame:SetKeyboardInputEnabled(false)
        Shared.requestRefresh()
        Shared.RequestBodygroups()
        return
    end
    Shared.Inv.open = true

    local frame = UI.Frame("Inventory", FRAME_WIDTH, FRAME_HEIGHT)
    -- Movement and voice stay available while the mouse works the grids.
    frame:SetKeyboardInputEnabled(false)
    Shared.Inv.frame = frame
    UI.InventoryFrame = frame

    local left = UI.Card(frame)
    left:Dock(LEFT)
    left:SetWide(LEFT_WIDTH)
    left:DockMargin(0, 0, UI.Spacing.sm, 0)
    Shared.Inv.left = left

    local equipped = vgui.Create("DPanel", left)
    equipped:Dock(BOTTOM)
    equipped:SetTall(EQUIP_HEIGHT)
    equipped:DockMargin(0, UI.Spacing.sm, 0, 0)
    equipped.Paint = function() end
    Shared.Inv.equipped = equipped

    local bodygroupPanel = vgui.Create("DPanel", left)
    bodygroupPanel:Dock(BOTTOM)
    bodygroupPanel:SetTall(0)
    bodygroupPanel:SetVisible(false)
    bodygroupPanel:DockMargin(0, UI.Spacing.sm, 0, UI.Spacing.sm)
    bodygroupPanel.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end
    Shared.Inv.bodygroupPanel = bodygroupPanel

    local modelPanel = vgui.Create("DModelPanel", left)
    modelPanel:Dock(FILL)
    modelPanel:SetFOV(MODEL_FOV)
    modelPanel:SetAmbientLight(Color(80, 80, 80))
    modelPanel:SetDirectionalLight(BOX_TOP, Color(255, 255, 255))
    modelPanel.LayoutEntity = function() end
    modelPanel.Think = function(self)
        if self.framed then return end
        if frameModel(self) then self.framed = true end
    end
    applyPlayerModel(modelPanel)
    Shared.Inv.model = modelPanel

    local right = vgui.Create("DPanel", frame)
    right:Dock(RIGHT)
    right:SetWide(RIGHT_WIDTH)
    right:DockMargin(UI.Spacing.sm, 0, 0, 0)
    right.Paint = function() end
    Shared.Inv.right = right

    local scroll = UI.Scroll(frame)
    scroll:Dock(FILL)
    Shared.Inv.scroll = scroll

    frame.OnRemove = function(self)
        Shared.cancelDrag()
        if Shared.Inv.frame == self then
            Shared.Inv.frame = nil
            Shared.Inv.open = false
            Shared.Inv.scroll = nil
            Shared.Inv.left = nil
            Shared.Inv.right = nil
            Shared.Inv.model = nil
            Shared.Inv.equipped = nil
            Shared.Inv.inspectorPanel = nil
            Shared.Inv.inspector = nil
            Shared.Inv.equipKey = nil
            Shared.Inv.equipRow = nil
            Shared.Inv.bodygroupPanel = nil
        end
        if UI.InventoryFrame == self then UI.InventoryFrame = nil end
    end

    local loading = UI.FillScroll(scroll)
    Shared.Inv.content = loading
    Shared.Inv.status = UI.Label(loading, "Loading...", "LifeRP.Subtitle")
    Shared.Inv.status:Dock(TOP)
    Shared.Inv.status:SetTall(STATUS_HEIGHT)
    Shared.Inv.retry = UI.Button(loading, "Retry", Shared.requestRefresh)
    Shared.Inv.retry:Dock(TOP)
    Shared.Inv.retry:SetWide(RETRY_WIDTH)
    frame.Think = Shared.dragThink
    frame:InvalidateLayout(true)
    Shared.requestRefresh()
    Shared.RequestBodygroups()
end

function UI.ToggleInventory()
    -- A frame already marked for deletion is closing, so toggling again opens a new one.
    if IsValid(Shared.Inv.frame) and not Shared.Inv.frame:IsMarkedForDeletion() then
        Shared.Inv.frame:Remove()
        return
    end
    UI.OpenInventory()
end

function UI.InventoryKey()
    if IsValid(Shared.Inv.frame) and (Shared.Inv.selectedId or Shared.Inv.drag) then return end
    UI.ToggleInventory()
end

function UI.RefreshInventory()
    if IsValid(Shared.Inv.frame) then Shared.requestRefresh() end
end

Shared.ApplyPlayerModel = applyPlayerModel

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Panel.Start(function(ctx)
    Panel.OnPush("inventory.changed", function(data)
        if not IsValid(Shared.Inv.frame) then return end
        if type(data) ~= "table" or type(data.bag) ~= "table" then
            Shared.requestRefresh()
            return
        end
        if not Shared.snapshotNewer(Shared.Inv.snapshot, data) then return end
        Shared.Inv.snapshot = data
        if Shared.Inv.selectedId and not Shared.selectedItem() then Shared.Inv.selectedId = nil end
        UI.BuildInventory()
    end)
end)
