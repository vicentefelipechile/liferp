-- =========================================================================================================
-- LifeRP / client/inventory_panel/operations.lua
-- Inventory operations: move, rotate, prompts and item context menus.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local Enums = LifeRP.Enums
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Operations = LifeRP.Core.Extend("inventory_panel").To("operations")
local Shared = Operations.Category().Shared

local DIALOG_WIDTH = 440
local DIALOG_HEIGHT = 220
local LABEL_HEIGHT = 24
local ACTION_WIDTH = 140
local ICON_INSET = 3
local ICON_PAD = 10
local ICON_MAX = 96
local ICON_MIN = 14
local LABEL_BAND = 16
local QTY_BADGE_WIDTH = 32
local QTY_BADGE_HEIGHT = 16

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function promptQuantity(title, callback)
    local owner = Shared.Inv.frame
    local dialog = UI.Frame(title, DIALOG_WIDTH, DIALOG_HEIGHT)
    local label = UI.Label(dialog, "How many items?", "LifeRP.Subtitle")
    label:Dock(TOP)
    label:SetTall(LABEL_HEIGHT)
    local entry = UI.TextEntry(dialog)
    entry:Dock(TOP)
    entry:DockMargin(0, UI.Spacing.sm, 0, 0)
    entry:SetText("1")
    local actions = UI.Toolbar(dialog)
    actions:Dock(BOTTOM)
    actions:DockMargin(0, UI.Spacing.sm, 0, 0)
    local accept = UI.Button(actions, "Continue", function()
        if not IsValid(dialog) or not IsValid(owner) then return end
        local quantity = tonumber(entry:GetValue())
        if not quantity or quantity < 1 or quantity % 1 ~= 0 then
            UI.Notify("Invalid quantity.", "error")
            return
        end
        dialog:Remove()
        callback(math.floor(quantity))
    end, "primary")
    accept:SetWide(ACTION_WIDTH)
    local cancel = UI.Button(actions, "Cancel", function() dialog:Remove() end)
    cancel:SetWide(ACTION_WIDTH)
    local think = dialog.Think
    dialog.Think = function(self)
        if think then think(self) end
        if not IsValid(owner) then dialog:Remove() end
    end
end

local function splitHalf(item)
    if not item or (item.quantity or 1) < 2 then return end
    local quantity = math.floor(item.quantity / 2)
    Core.Request("inventory.move", {
        requestId = UI.RequestId(), itemId = item.id, quantity = quantity,
    }, function(result) Shared.afterOperation(result, "Stack split.") end)
end

local function holderHasItems(item)
    if not item or (item.containerCols or 0) <= 0 then return false end
    local attachedId = "att_" .. item.id
    for _, carried in ipairs((Shared.Inv.snapshot and Shared.Inv.snapshot.items) or {}) do
        if carried.containerId == attachedId then return true end
    end
    return false
end

local function requestUnequip(item)
    local function send(dropContents)
        Core.Request("inventory.unequip", {
            itemId = item.id,
            requestId = UI.RequestId(),
            dropContents = dropContents and true or false,
        }, function(result)
            Shared.afterOperation(result, "Item unequipped.")
        end)
    end
    if holderHasItems(item) then
        UI.ConfirmAction(Shared.Inv.frame, "Taking off the backpack will drop everything inside.", function()
            send(true)
        end, { title = "Take off backpack", confirm = "Drop and take off", cancel = "No", danger = true })
        return
    end
    send(false)
end
local function itemTooltip(item)
    local lines = { item.name or "Unknown item" }
    lines[#lines + 1] = string.format("%s · %dx%d", item.category or "Unknown", item.width or 1, item.height or 1)
    if item.quantity and item.quantity > 1 then lines[#lines + 1] = "Quantity: " .. item.quantity end
    if item.description and item.description ~= "" then lines[#lines + 1] = item.description end
    return table.concat(lines, "\n")
end
local function justDragged()
    return CurTime() - Shared.Inv.lastDragEnd < 0.05
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

-- rotateRequest swaps the stored footprint server-side; w/h are the target
-- effective dimensions the ghost showed.
local function sendMove(item, containerId, x, y, w, h, rotateRequest)
    local container = Shared.containerById(Shared.Inv.snapshot, containerId)
    if not container then return end
    -- Optimistic: reflect the move this frame; a server rejection resyncs.
    local swapped = (w ~= item.width or h ~= item.height)
    item.containerId = containerId
    item.x, item.y = x, y
    item.width, item.height = w, h
    if swapped then item.rotated = not item.rotated end
    Shared.Inv.selectedId = item.id
    UI.BuildInventory()
    Core.Request("inventory.move", {
        requestId = UI.RequestId(),
        itemId = item.id,
        containerId = containerId,
        x = x,
        y = y,
        quantity = item.quantity,
        rotate = rotateRequest and true or false,
    }, function(result) Shared.afterOperation(result) end)
end
local function rotateItem(item)
    if not item or item.location ~= Enums.InventoryLocation.GRID or item.width == item.height then return end
    local container = Shared.containerById(Shared.Inv.snapshot, item.containerId)
    if not container or not item.x or not item.y then return end
    if Shared.fitsClient(container, item.x, item.y, item.height, item.width, item.id) then
        Shared.sendMove(item, container.id, item.x, item.y, item.height, item.width, true)
    else
        UI.Notify("No room to rotate it there.", "warning")
    end
end
local function selectItem(item)
    Shared.Inv.selectedId = Shared.Inv.selectedId == item.id and nil or item.id
    UI.RefreshInventorySelection()
end
local function clearSelection()
    if CurTime() - Shared.Inv.lastDragEnd < 0.05 then return end
    if not Shared.Inv.selectedId then return end
    Shared.Inv.selectedId = nil
    UI.RefreshInventorySelection()
end
local function showItemMenu(item, x, y)
    local inCarried = item.location == Enums.InventoryLocation.GRID and Shared.containerById(Shared.Inv.snapshot, item.containerId) ~= nil
    local isHolder = (item.containerCols or 0) > 0
    local menu = DermaMenu()

    if item.location == Enums.InventoryLocation.RECOVERY then
        menu:AddOption("Take", function()
            Core.Request("inventory.claim", { itemId = item.id, requestId = UI.RequestId() }, function(result)
                Shared.afterOperation(result, "Item taken.")
            end)
        end):SetIcon("icon16/brick_add.png")
        menu:Open(x, y)
        return
    end

    if inCarried and (item.usable == "heal" or item.usable == "place") then
        menu:AddOption("Use", function()
            Core.Request("inventory.use", { itemId = item.id, requestId = UI.RequestId() }, function(result)
                Shared.afterOperation(result, "Item used.")
            end)
        end):SetIcon("icon16/wrench.png")
    end
    if inCarried and ((item.weaponClass and item.weaponClass ~= "") or isHolder) then
        menu:AddOption(isHolder and not item.weaponClass and "Wear" or "Equip", function()
            Core.Request("inventory.equip", { itemId = item.id, requestId = UI.RequestId() }, function(result)
                Shared.afterOperation(result, "Item equipped.")
            end)
        end):SetIcon("icon16/box.png")
    end
    if item.location == Enums.InventoryLocation.EQUIPMENT and item.definitionId ~= "pocket" then
        menu:AddOption("Unequip", function()
            Shared.requestUnequip(item)
        end):SetIcon("icon16/box.png")
    end
    if inCarried and item.width ~= item.height then
        menu:AddOption("Rotate (R)", function() Shared.rotateItem(item) end)
            :SetIcon("icon16/arrow_rotate_clockwise.png")
    end
    if inCarried then
        for _, container in ipairs(Shared.containersOf(Shared.Inv.snapshot)) do
            if container.id ~= item.containerId then
                local freeX, freeY = Shared.freeSpotClient(container, item.width, item.height, item.id)
                if freeX then
                    local target = container
                    menu:AddOption("Move to " .. (target.label or "container"), function()
                        Shared.sendMove(item, target.id, freeX, freeY, item.width, item.height, false)
                    end):SetIcon("icon16/brick_add.png")
                end
            end
        end
    end
    if item.definitionId ~= "pocket" and (inCarried or item.location == Enums.InventoryLocation.EQUIPMENT) then
        menu:AddOption("Drop", function()
            Core.Request("inventory.drop", {
                itemId = item.id, quantity = item.quantity, requestId = UI.RequestId(),
            }, function(result) Shared.afterOperation(result, "Item dropped.") end)
        end)
    end
    if inCarried and item.quantity > 1 then
        menu:AddOption("Split", function()
            Shared.splitHalf(item)
        end):SetIcon("icon16/page_copy.png")
    end
    if inCarried and item.sellable and (item.sellPrice or 0) > 0 then
        menu:AddOption("Sell", function()
            promptQuantity("Sell item", function(quantity)
                Core.Request("economy.sell", {
                    itemId = item.id, quantity = quantity, requestId = UI.RequestId(),
                }, function(result)
                    if not result.ok then
                        UI.Notify(result.error.message or "Could not sell the item.", "error")
                        return
                    end
                    UI.Notify(string.format("Sold for %s.", UI.Money(result.data.amount)), "success")
                end)
            end)
        end)
    end
    if inCarried and item.stackable then
        menu:AddOption("Stack", function()
            Core.Request("inventory.stack", { itemId = item.id, requestId = UI.RequestId() }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not stack the item.", "error")
                    return
                end
                UI.Notify(string.format("Merged %d item(s).", result.data.merged or 0), "success")
            end)
        end):SetIcon("icon16/page_copy.png")
    end
    menu:Open(x, y)
end
-- Item buttons
local function makeItemButton(parent, item, x, y, width, height, readOnly)
    local button = vgui.Create("DButton", parent)
    button:SetPos(x, y)
    button:SetSize(width, height)
    button:SetText("")
    pcall(button.SetTooltip, button, itemTooltip(item))
    button.Paint = function(self, w, h)
        local base = UI.ItemColor(item.category)
        local dragging = Shared.Inv.drag and Shared.Inv.drag.item.id == item.id
        local alpha = dragging and 60 or (self:IsHovered() and 210 or 150)
        surface.SetDrawColor(base.r, base.g, base.b, alpha)
        surface.DrawRect(0, 0, w, h)
        if Shared.Inv.selectedId == item.id then
            surface.SetDrawColor(255, 255, 255)
            surface.DrawOutlinedRect(0, 0, w, h, 2)
        elseif self:IsHovered() then
            surface.SetDrawColor(UI.Theme.text)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
        else
            surface.SetDrawColor(UI.Theme.border)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
        end
    end
    local labelH = item.height >= 2 and LABEL_BAND or 0
    local iconSize = math.max(ICON_MIN, math.min(width - ICON_PAD, height - labelH - 8, ICON_MAX))
    local icon = UI.ModelIcon(button, item.model, iconSize)
    if icon then
        icon:SetPos(math.floor((width - iconSize) / 2), ICON_INSET)
    end
    button.PaintOver = function(_, w, h)
        if labelH > 0 then
            local label = UI.FitText(item.name or "?", "LifeRP.Small", w - ICON_PAD)
            surface.SetDrawColor(0, 0, 0, 120)
            surface.DrawRect(2, h - LABEL_BAND, w - 4, 14)
            draw.SimpleText(label, "LifeRP.Small", 5, h - 15, UI.Theme.text)
        end
        if item.quantity and item.quantity > 1 then
            surface.SetDrawColor(UI.Theme.background)
            surface.DrawRect(math.max(4, w - 36), ICON_INSET, QTY_BADGE_WIDTH, QTY_BADGE_HEIGHT)
            draw.SimpleText("x" .. item.quantity, "LifeRP.Small", w - 5, 4, UI.Theme.accent, TEXT_ALIGN_RIGHT)
        end
    end
    -- Selection is handled on mouse release in dragThink: presses bubble to
    -- parent panels, and any press-time rebuild would destroy this button
    -- before its release could fire DoClick.
    button.DoClick = function() end
    button.DoRightClick = function()
        local mx, my = button:LocalToScreen(button:GetWide(), 0)
        Shared.Inv.selectedId = item.id
        UI.RefreshInventorySelection()
        Shared.showItemMenu(item, mx, my)
    end
    Shared.Inv.clickSelect[button] = item.id
    if readOnly then
        button._lrpReadOnly = true
    else
        Shared.Inv.buttons[button] = item.id
    end
    return button
end

Shared.sendMove = sendMove
Shared.rotateItem = rotateItem
Shared.selectItem = selectItem
Shared.clearSelection = clearSelection
Shared.showItemMenu = showItemMenu
Shared.makeItemButton = makeItemButton
Shared.splitHalf = splitHalf
Shared.requestUnequip = requestUnequip

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Operations.Start(function(ctx)
end)
