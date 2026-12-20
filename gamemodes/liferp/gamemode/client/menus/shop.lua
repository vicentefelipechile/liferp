-- =========================================================================================================
-- LifeRP / client/menus/shop.lua
-- Shop tab content (F4 offer list grouped by visible categories).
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

local ROW_HEIGHT = 84
local ROW_GAP = 92
local HEADER_HEIGHT = 28

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function categoryColor(color)
    color = type(color) == "table" and color or {}
    return Color(color[1] or 160, color[2] or 160, color[3] or 160)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildShop(scroll)
    local content = Shared.makeScrollContent(scroll, 740, 164)
    local width = content:GetWide()
    local search = UI.TextEntry(content)
    search:SetPos(4, 4)
    search:SetSize(width - 12, 34)
    search:SetPlaceholderText("Search items or categories...")
    search:SetUpdateOnType(true)
    local status = UI.Label(content, "Loading shop...", "DermaDefault", UI.Theme.muted)
    status:SetPos(8, 48)
    status:SetSize(width - 16, 22)
    local rows = {}
    local headers = {}

    local function applySearch()
        local query = string.lower(search:GetValue() or "")
        local nextY = 48
        local visibleRows = 0
        for _, header in ipairs(headers) do
            local groupVisible = false
            for _, entry in ipairs(rows) do
                if entry.groupId == header.id then
                    local visible = query == "" or string.find(entry.text, query, 1, true) ~= nil
                    entry.panel:SetVisible(visible)
                    if visible then
                        if not groupVisible then
                            header.panel:SetVisible(true)
                            header.panel:SetPos(4, nextY)
                            nextY = nextY + HEADER_HEIGHT
                            groupVisible = true
                        end
                        entry.panel:SetPos(4, nextY)
                        nextY = nextY + ROW_GAP
                        visibleRows = visibleRows + 1
                    end
                end
            end
            if not groupVisible then header.panel:SetVisible(false) end
        end
        Shared.shopEmpty:SetVisible(visibleRows == 0)
        content:SetTall(math.max(164, nextY + 12))
    end

    Core.Request("categories.shop", {}, function(result)
        if not IsValid(content) then return end
        if IsValid(status) then status:Remove() end
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not open the shop.", "error")
            Shared.shopEmpty = UI.EmptyState(content, "No offers", "The shop could not be loaded.", width, 48)
            return
        end
        local y = 48
        for _, group in ipairs(result.data.groups or {}) do
            local header = UI.Panel(content, 4, y, width - 12, 24)
            local swatch = UI.Panel(header, 8, 4, 16, 16)
            local accent = categoryColor(group.color)
            swatch.Paint = function(_, w, h)
                surface.SetDrawColor(accent)
                surface.DrawRect(0, 0, w, h)
            end
            local title = UI.Label(header, group.name or group.id, "LifeRP.Subtitle", UI.Theme.text)
            title:SetPos(32, 0)
            title:SetSize(width - 52, 24)
            headers[#headers + 1] = { id = group.id, panel = header }
            y = y + HEADER_HEIGHT
            for _, item in ipairs(group.items or {}) do
                local row = UI.Panel(content, 4, y, width - 12, ROW_HEIGHT)
                rows[#rows + 1] = {
                    panel = row,
                    groupId = group.id,
                    text = string.lower((item.name or "") .. " " .. (group.name or "") .. " x" .. tostring(item.quantity or 1)),
                }
                UI.ModelIcon(row, item.model, 10, 10, 64)
                local title = item.name or item.itemId
                if (tonumber(item.quantity) or 1) > 1 then
                    title = string.format("%s x%s", title, tostring(item.quantity))
                end
                local name = UI.Label(row, UI.FitText(title, "LifeRP.Subtitle", width - 236), "LifeRP.Subtitle", UI.Theme.text)
                name:SetPos(84, 6)
                name:SetSize(width - 236, 24)
                local details = UI.Label(row, string.format("%s\n%s", group.name or "Item", item.description or ""),
                    "DermaDefault", UI.Theme.muted)
                details:SetPos(84, 32)
                details:SetSize(width - 236, 46)
                local price = UI.Label(row, UI.Money(item.price), "LifeRP.Subtitle", UI.Theme.good)
                price:SetPos(width - 130, 8)
                price:SetSize(108, 26)
                local buy
                buy = UI.Button(row, "Buy", function()
                    buy:SetEnabled(false)
                    buy:SetText("Buying...")
                    Core.Request("economy.purchase", {
                        offerId = item.offerId,
                        categoryId = item.categoryId,
                        requestId = UI.RequestId(),
                    }, function(purchase)
                        if IsValid(buy) then
                            buy:SetEnabled(true)
                            buy:SetText("Buy")
                        end
                        if not purchase.ok then
                            UI.Notify(purchase.error.message or "Could not buy that item.", "error")
                            return
                        end
                        UI.Notify(string.format("Bought %s for %s.", item.name, UI.Money(purchase.data.price)), "success")
                        if UI.RefreshInventory then UI.RefreshInventory() end
                    end)
                end, "primary")
                buy:SetPos(width - 130, 40)
                buy:SetSize(104, 34)
                y = y + ROW_GAP
            end
        end
        Shared.shopEmpty = UI.EmptyState(content, "No offers", "No offers match your search.", width, 48)
        Shared.shopEmpty:SetVisible(#rows == 0)
        content:SetTall(math.max(164, y + 12))
        applySearch()
    end)

    search.OnValueChange = function()
        if Shared.shopEmpty then applySearch() end
    end
end

Shared.buildShop = buildShop

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Shop.Start(function(ctx)
end)
