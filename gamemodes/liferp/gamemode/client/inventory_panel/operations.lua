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


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function promptQuantity(title, callback)
    local owner = Shared.Inv.frame
    local dialog = UI.CreateFrame(title, 440, 220)
    local label = UI.Label(dialog, "How many items?", "LifeRP.Subtitle")
    label:SetPos(20, 50)
    label:SetSize(360, 24)
    local entry = UI.TextEntry(dialog)
    entry:SetPos(20, 90)
    entry:SetSize(dialog:GetWide() - 40, 36)
    entry:SetText("1")
    local accept = UI.Button(dialog, "Continue", function()
        if not IsValid(dialog) or not IsValid(owner) then return end
        local quantity = tonumber(entry:GetValue())
        if not quantity or quantity < 1 or quantity % 1 ~= 0 then
            UI.Notify("Invalid quantity.", "error")
            return
        end
        dialog:Remove()
        callback(math.floor(quantity))
    end, "primary")
    accept:SetPos(20, 152)
    accept:SetSize(140, 36)
    local cancel = UI.Button(dialog, "Cancel", function() dialog:Remove() end)
    cancel:SetPos(172, 152)
    cancel:SetSize(140, 36)
    local think = dialog.Think
    dialog.Think = function(self)
        if think then think(self) end
        if not IsValid(owner) then dialog:Remove() end
    end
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
    UI.BuildInventory()
end
local function clearSelection()
    if CurTime() - Shared.Inv.lastDragEnd < 0.05 then return end
    if not Shared.Inv.selectedId then return end
    Shared.Inv.selectedId = nil
    UI.BuildInventory()
end
local function showItemMenu(item, x, y)
    local inCarried = item.location == Enums.InventoryLocation.GRID and Shared.containerById(Shared.Inv.snapshot, item.containerId) ~= nil
    local isHolder = (item.containerCols or 0) > 0
    local menu = DermaMenu()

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
            Core.Request("inventory.unequip", { itemId = item.id, requestId = UI.RequestId() }, function(result)
                Shared.afterOperation(result, "Item unequipped.")
            end)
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
            promptQuantity("Split item", function(quantity)
                if quantity >= item.quantity then
                    UI.Notify("Choose a quantity smaller than the stack.", "warning")
                    return
                end
                Core.Request("inventory.move", {
                    requestId = UI.RequestId(), itemId = item.id, quantity = quantity,
                }, function(result) Shared.afterOperation(result, "Stack split.") end)
            end)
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
    local labelH = item.height >= 2 and 16 or 0
    local iconSize = math.max(14, math.min(width - 10, height - labelH - 8, 96))
    UI.ModelIcon(button, item.model, math.floor((width - iconSize) / 2), 3, iconSize)
    button.PaintOver = function(_, w, h)
        if labelH > 0 then
            local label = UI.FitText(item.name or "?", "LifeRP.Small", w - 10)
            surface.SetDrawColor(0, 0, 0, 120)
            surface.DrawRect(2, h - 16, w - 4, 14)
            draw.SimpleText(label, "LifeRP.Small", 5, h - 15, UI.Theme.text)
        end
        if item.quantity and item.quantity > 1 then
            surface.SetDrawColor(UI.Theme.background)
            surface.DrawRect(math.max(4, w - 36), 3, 32, 16)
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
        UI.BuildInventory()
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

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Operations.Start(function(ctx)
end)
