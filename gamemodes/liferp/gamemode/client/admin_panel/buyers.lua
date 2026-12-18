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


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildBuyers(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Buyers", scroll, "icon16/money.png")
    local content = Shared.createContent(scroll, 900, 520)
    local title = UI.Label(content, "Buyers and accepted goods on this map", "LifeRP.Subtitle", UI.Theme.text)
    title:SetPos(12, 8)
    title:SetSize(860, 24)
    local hint = UI.Label(content, "Places a buyer at your crosshair/aim. Reusing a buyer name adds or updates that accepted item and price.", "DermaDefault", UI.Theme.muted)
    hint:SetPos(12, 32)
    hint:SetSize(860, 22)

    local nameEntry = UI.TextEntry(content)
    nameEntry:SetPos(12, 60)
    nameEntry:SetSize(180, 28)
    nameEntry:SetPlaceholderText("Buyer name")
    nameEntry:SetText("Comprador")

    local items = {}
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do
        if item.enabled ~= false then items[#items + 1] = item end
    end
    local selectedItemId = items[1] and items[1].id or nil
    local combo = vgui.Create("DComboBox", content)
    combo:SetPos(202, 60)
    combo:SetSize(200, 28)
    for index, item in ipairs(items) do
        combo:AddChoice((item.name or item.id) .. " (" .. item.id .. ")", item.id)
        if index == 1 then combo:ChooseOptionID(1) end
    end
    combo.OnSelect = function(_, _, value) selectedItemId = value end

    local priceEntry = UI.TextEntry(content)
    priceEntry:SetPos(412, 60)
    priceEntry:SetSize(110, 28)
    priceEntry:SetPlaceholderText("Price")
    priceEntry:SetText("25")

    local place = UI.Button(content, "Place / update buyer", function()
        if not selectedItemId then UI.Notify("Select an accepted item.", "error") return end
        Core.Request("admin.buyerPlace", {
            name = nameEntry:GetValue(),
            itemId = selectedItemId,
            price = tonumber(priceEntry:GetValue()),
        }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not configure buyer.", "error")
                return
            end
            UI.Notify("Buyer saved: " .. tostring(result.data.name or nameEntry:GetValue()) .. ".", "success")
            UI.OpenAdminPanel(true)
        end)
    end, "primary")
    place:SetPos(532, 60)
    place:SetSize(160, 28)

    local refresh = UI.Button(content, "Refresh list", function() UI.OpenAdminPanel(true) end)
    refresh:SetPos(702, 60)
    refresh:SetSize(120, 28)

    local listTitle = UI.Label(content, "Configured buyers", "LifeRP.Subtitle", UI.Theme.text)
    listTitle:SetPos(12, 102)
    listTitle:SetSize(860, 24)
    local list = UI.Panel(content, 12, 132, 860, 320)
    local loading = UI.Label(list, "Loading...", "DermaDefault", UI.Theme.muted)
    loading:SetPos(8, 8)
    loading:SetSize(840, 22)
    Core.Request("economy.buyers", {}, function(result)
        if not IsValid(list) then return end
        for _, child in ipairs(list:GetChildren()) do child:Remove() end
        if not result.ok then
            local err = UI.Label(list, result.error and result.error.message or "Could not load buyers.", "DermaDefault", UI.Theme.danger)
            err:SetPos(8, 8)
            err:SetSize(840, 22)
            return
        end
        local buyers = result.data and result.data.buyers or {}
        if #buyers == 0 then
            local none = UI.Label(list, "No buyers configured on this map.", "DermaDefault", UI.Theme.muted)
            none:SetPos(8, 8)
            none:SetSize(840, 22)
            return
        end
        for index, buyer in ipairs(buyers) do
            local row = UI.Panel(list, 6, 6 + (index - 1) * 64, 846, 58)
            local goods = {}
            for _, good in ipairs(buyer.items or {}) do
                goods[#goods + 1] = string.format("%s @ %s", tostring(good.itemName), UI.Money(tonumber(good.price) or 0))
            end
            local label = UI.Label(row, tostring(buyer.name), "LifeRP.Body", UI.Theme.text)
            label:SetPos(8, 4)
            label:SetSize(690, 20)
            local goodsLabel = UI.Label(row, "Accepts: " .. table.concat(goods, ", "), "DermaDefault", UI.Theme.muted)
            goodsLabel:SetPos(8, 24)
            goodsLabel:SetSize(740, 18)
            local coords = UI.Label(row, string.format("%.0f, %.0f, %.0f", tonumber(buyer.x) or 0, tonumber(buyer.y) or 0, tonumber(buyer.z) or 0), "LifeRP.Small", UI.Theme.muted)
            coords:SetPos(8, 42)
            coords:SetSize(300, 14)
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
            remove:SetPos(750, 14)
            remove:SetSize(88, 28)
        end
        list:SetTall(math.max(40, 12 + #buyers * 64))
    end)
    content:SetTall(480)
    content.PerformLayout = function(self) self:SizeToChildren(false, true) end
end

Shared.buildBuyers = buildBuyers

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Buyers.Start(function(ctx)
end)
