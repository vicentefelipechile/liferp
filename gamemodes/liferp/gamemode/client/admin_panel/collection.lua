-- =========================================================================================================
-- LifeRP / client/admin_panel/collection.lua
-- Collection resources tab of the admin panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Collection = LifeRP.Core.Extend("admin_panel").To("collection")
local Shared = Collection.Category().Shared

local COMBO_WIDTH = 220
local FIELD_WIDTH = 110
local PLACE_WIDTH = 140
local REMOVE_WIDTH = 88
local ROW_HEIGHT = 64
local PICKER_HEIGHT = 52

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function labeledField(parent, label, default)
    local wrap = vgui.Create("DPanel", parent)
    wrap:Dock(LEFT)
    wrap:SetWide(FIELD_WIDTH)
    wrap:DockMargin(0, 0, UI.Spacing.sm, 0)
    wrap.Paint = function() end
    local caption = UI.Label(wrap, label, "LifeRP.Small", UI.Theme.muted)
    caption:Dock(TOP)
    caption:SetTall(14)
    local entry = UI.TextEntry(wrap)
    entry:Dock(FILL)
    entry:SetText(tostring(default))
    return entry
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildCollection(sheet)
    local scroll = UI.Scroll(sheet)
    sheet:AddSheet("Resources", scroll, "icon16/box.png")
    local content = Shared.createContent(scroll)

    local items = {}
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do
        if item.enabled ~= false then items[#items + 1] = item end
    end
    local selectedItemId = items[1] and items[1].id or nil

    local picker = UI.Toolbar(content)
    picker:SetTall(PICKER_HEIGHT)
    local combo = UI.ComboBox(picker)
    combo:SetWide(COMBO_WIDTH)
    for index, item in ipairs(items) do
        combo:AddChoice(item.name or "Item", item.id)
        if index == 1 then combo:ChooseOptionID(1) end
    end
    combo.OnSelect = function(_, _, value) selectedItemId = value end
    local qty = labeledField(picker, "Stock", 5)
    local duration = labeledField(picker, "Seconds", 3)
    local respawn = labeledField(picker, "Restock", 60)
    local place = UI.Button(picker, "Place here", function()
        if not selectedItemId then UI.Notify("Select an item.", "error") return end
        Core.Request("admin.collectionPlace", {
            itemId = selectedItemId,
            quantity = tonumber(qty:GetValue()),
            duration = tonumber(duration:GetValue()),
            respawn = tonumber(respawn:GetValue()),
        }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not place resource.", "error")
                return
            end
            UI.Notify("Resource placed.", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    place:SetWide(PLACE_WIDTH)

    local list = vgui.Create("DPanel", content)
    list:Dock(TOP)
    list.Paint = function() end
    list.PerformLayout = function(self) self:SizeToChildren(false, true) end

    Core.Request("collection.list", {}, function(result)
        if not IsValid(list) then return end
        for _, child in ipairs(list:GetChildren()) do child:Remove() end
        if not result.ok then
            UI.Empty(list, "Could not load resources", result.error and result.error.message or "")
            return
        end
        local nodes = result.data and result.data.nodes or {}
        if #nodes == 0 then
            UI.Empty(list, "No resources", "Aim at the ground and place one.")
            return
        end
        for _, node in ipairs(nodes) do
            local row = UI.ItemRow(list)
            row:SetTall(ROW_HEIGHT)
            row:SetTitle(tostring(node.itemName or "Resource"))
            row:SetDetail(string.format("%d / %d left", tonumber(node.remaining) or 0, tonumber(node.quantity) or 1))
            local remove = UI.Button(row, "Remove", function()
                Core.Request("admin.collectionRemove", { nodeId = node.id }, function(res)
                    if not res.ok then
                        UI.Notify(res.error and res.error.message or "Could not remove resource.", "error")
                        return
                    end
                    UI.Notify("Resource removed.", "success")
                    UI.OpenAdminPanel(true)
                end)
            end, "danger")
            row:AddAction(remove, REMOVE_WIDTH)
        end
    end)
end

Shared.buildCollection = buildCollection

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Collection.Start(function(ctx)
end)
