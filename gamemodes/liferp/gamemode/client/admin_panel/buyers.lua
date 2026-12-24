-- =========================================================================================================
-- LifeRP / client/admin_panel/buyers.lua
-- Buyer points tab of the admin panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Buyers = LifeRP.Core.Extend("admin_panel").To("buyers")
local Shared = Buyers.Category().Shared

local NAME_WIDTH = 180
local COMBO_WIDTH = 200
local PRICE_WIDTH = 110
local PLACE_WIDTH = 140
local REMOVE_WIDTH = 88
local ROW_HEIGHT = 64
local PICKER_HEIGHT = 52

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function goodsText(buyer)
    local goods = {}
    for _, good in ipairs(buyer.items or {}) do
        goods[#goods + 1] = tostring(good.itemName) .. "  " .. UI.Money(tonumber(good.price) or 0)
    end
    if #goods == 0 then return "No goods yet" end
    return table.concat(goods, "   ·   ")
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildBuyers(sheet)
    local scroll = UI.Scroll(sheet)
    sheet:AddSheet("Buyers", scroll, "icon16/money.png")
    local content = Shared.createContent(scroll)

    local picker = UI.Toolbar(content)
    picker:SetTall(PICKER_HEIGHT)
    local nameEntry = UI.TextEntry(picker)
    nameEntry:SetWide(NAME_WIDTH)
    nameEntry:SetPlaceholderText("Buyer name")
    nameEntry:SetText("Buyer")

    local items = {}
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do
        if item.enabled ~= false then items[#items + 1] = item end
    end
    local selectedItemId = items[1] and items[1].id or nil
    local combo = UI.ComboBox(picker)
    combo:SetWide(COMBO_WIDTH)
    for index, item in ipairs(items) do
        combo:AddChoice(item.name or "Item", item.id)
        if index == 1 then combo:ChooseOptionID(1) end
    end
    combo.OnSelect = function(_, _, value) selectedItemId = value end

    local priceEntry = UI.TextEntry(picker)
    priceEntry:SetWide(PRICE_WIDTH)
    priceEntry:SetPlaceholderText("Price")
    priceEntry:SetText("25")

    local place = UI.Button(picker, "Place here", function()
        if not selectedItemId then UI.Notify("Select an item.", "error") return end
        Core.Request("admin.buyerPlace", {
            name = nameEntry:GetValue(),
            itemId = selectedItemId,
            price = tonumber(priceEntry:GetValue()),
        }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not save buyer.", "error")
                return
            end
            UI.Notify("Buyer saved.", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    place:SetWide(PLACE_WIDTH)

    local list = vgui.Create("DPanel", content)
    list:Dock(TOP)
    list.Paint = function() end
    list.PerformLayout = function(self) self:SizeToChildren(false, true) end

    Core.Request("economy.buyers", {}, function(result)
        if not IsValid(list) then return end
        for _, child in ipairs(list:GetChildren()) do child:Remove() end
        if not result.ok then
            UI.Empty(list, "Could not load buyers", result.error and result.error.message or "")
            return
        end
        local buyers = result.data and result.data.buyers or {}
        if #buyers == 0 then
            UI.Empty(list, "No buyers", "Stand where the buyer should be and place one.")
            return
        end
        for _, buyer in ipairs(buyers) do
            local row = UI.ItemRow(list)
            row:SetTall(ROW_HEIGHT)
            row:SetTitle(tostring(buyer.name))
            row:SetDetail(goodsText(buyer))
            local edit = UI.Button(row, "Use", function()
                nameEntry:SetText(tostring(buyer.name or "Buyer"))
            end)
            row:AddAction(edit, 72)
            local remove = UI.Button(row, "Remove", function()
                Core.Request("admin.buyerRemove", { buyerId = buyer.id }, function(res)
                    if not res.ok then
                        UI.Notify(res.error and res.error.message or "Could not remove buyer.", "error")
                        return
                    end
                    UI.Notify("Buyer removed.", "success")
                    UI.OpenAdminPanel(true)
                end)
            end, "danger")
            row:AddAction(remove, REMOVE_WIDTH)
        end
    end)
end

Shared.buildBuyers = buildBuyers

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Buyers.Start(function(ctx)
end)
