-- =========================================================================================================
-- LifeRP / client/menus/shop.lua
-- Shop tab content (F4 offer list).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Shop = LifeRP.Core.Extend("menus").To("shop")
local Shared = Shop.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildShop(scroll)
    local offers = LifeRP.Config.Get("offers") or {}
    local items = Shared.itemIndex()
    local content = Shared.makeScrollContent(scroll, 740, math.max(164, #offers * 92 + 60))
    local width = content:GetWide()
    local search = UI.TextEntry(content)
    search:SetPos(4, 4)
    search:SetSize(width - 12, 34)
    search:SetPlaceholderText("Search items or categories...")
    search:SetUpdateOnType(true)
    local rows = {}
    local y = 48
    for _, offer in ipairs(offers) do
        local item = items[offer.item_id]
        if offer.enabled ~= false and item then
            local row = UI.Panel(content, 4, y, width - 12, 84)
            rows[#rows + 1] = { panel = row, text = string.lower(item.name .. " " .. (item.category or "")) }
            UI.ModelIcon(row, item.model, 10, 10, 64)

            local title = UI.Label(row, UI.FitText(item.name, "LifeRP.Subtitle", width - 236), "LifeRP.Subtitle", UI.Theme.text)
            title:SetPos(84, 6)
            title:SetSize(width - 236, 24)

            local details = UI.Label(row, string.format("%s\n%s", item.category or "Item", item.description or ""),
                "DermaDefault", UI.Theme.muted)
            details:SetPos(84, 32)
            details:SetSize(width - 236, 46)

            local price = UI.Label(row, UI.Money(offer.price), "LifeRP.Subtitle", UI.Theme.good)
            price:SetPos(width - 130, 8)
            price:SetSize(108, 26)

            local buy
            buy = UI.Button(row, "Buy", function()
                buy:SetEnabled(false)
                buy:SetText("Buying...")
                Core.Request("economy.purchase", {
                    offerId = offer.id,
                    requestId = UI.RequestId(),
                }, function(result)
                    if IsValid(buy) then
                        buy:SetEnabled(true)
                        buy:SetText("Buy")
                    end
                    if not result.ok then
                        UI.Notify(result.error.message or "Could not buy that item.", "error")
                        return
                    end
                    UI.Notify(string.format("Bought %s for %s.", item.name, UI.Money(result.data.price)), "success")
                    if UI.RefreshInventory then UI.RefreshInventory() end
                end)
            end, "primary")
            buy:SetPos(width - 130, 40)
            buy:SetSize(104, 34)

            y = y + 92
        end
    end
    local empty = UI.EmptyState(content, "No offers", "No offers match your search.", width, 48)
    empty:SetVisible(#rows == 0)
    content:SetTall(math.max(164, y + 12))
    search.OnValueChange = function(self)
        local query = string.lower(self:GetValue())
        local nextY = 48
        for _, entry in ipairs(rows) do
            local visible = string.find(entry.text, query, 1, true) ~= nil
            entry.panel:SetVisible(visible)
            if visible then
                entry.panel:SetPos(4, nextY)
                nextY = nextY + 92
            end
        end
        empty:SetVisible(nextY == 48)
        content:SetTall(math.max(164, nextY + 12))
    end
end

Shared.buildShop = buildShop

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Shop.Start(function(ctx)
end)
