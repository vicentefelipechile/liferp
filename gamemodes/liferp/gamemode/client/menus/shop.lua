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

local ROW_HEIGHT = 76
local ICON_SIZE = 56
local BUY_WIDTH = 150
local SEARCH_TALL = 32
local CHIP_GAP = 6

local livePage = nil
local buyButtons = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function itemDef(itemId)
    return Shared.itemIndex()[itemId]
end

local function itemSize(itemId)
    local definition = itemDef(itemId)
    return (definition and definition.width) or 1, (definition and definition.height) or 1
end

local function cash()
    return tonumber(UI.State.cash or UI.State.balance) or 0
end

local function containersOf(snapshot)
    if snapshot.containers and #snapshot.containers > 0 then return snapshot.containers end
    if snapshot.bag then
        return { {
            id = snapshot.bag.id,
            cols = snapshot.bag.cols,
            rows = snapshot.bag.rows,
        } }
    end
    return {}
end

local function fits(snapshot, container, x, y, w, h)
    if x < 0 or y < 0 or x + w > container.cols or y + h > container.rows then return false end
    for _, item in ipairs(snapshot.items or {}) do
        if item.location == "grid" and item.containerId == container.id and item.x and item.y then
            if x < item.x + item.width and item.x < x + w and y < item.y + item.height and item.y < y + h then
                return false
            end
        end
    end
    return true
end

local function isWeaponBatch(definition)
    if type(definition) ~= "table" then return false end
    if type(definition.weapon_class) ~= "string" or definition.weapon_class == "" then return false end
    if definition.weapon_batch == false then return false end
    if definition.weapon_batch == true then return true end
    return definition.purchasable ~= false or definition.sellable ~= false
end

local function hasSpace(snapshot, itemId)
    local definition = itemDef(itemId)
    if definition and type(definition.place_class) == "string" and definition.place_class ~= "" then
        return true
    end
    -- Shop weapons spawn as a world crate, so bag space is irrelevant.
    if isWeaponBatch(definition) then return true end
    local width, height = itemSize(itemId)
    if definition and definition.stackable then
        for _, item in ipairs(snapshot.items or {}) do
            if item.definitionId == itemId and (item.quantity or 1) < (definition.max_stack or 1) then
                return true
            end
        end
    end
    for _, container in ipairs(containersOf(snapshot)) do
        for y = 0, container.rows - height do
            for x = 0, container.cols - width do
                if fits(snapshot, container, x, y, width, height) then return true end
            end
        end
        if width ~= height then
            for y = 0, container.rows - width do
                for x = 0, container.cols - height do
                    if fits(snapshot, container, x, y, height, width) then return true end
                end
            end
        end
    end
    return false
end

local function buyOffer(item, buy)
    buy:SetEnabled(false)
    Core.Request("economy.purchase", {
        offerId = item.offerId,
        categoryId = item.categoryId,
        requestId = UI.RequestId(),
    }, function(purchase)
        if purchase.ok and purchase.data and purchase.data.balance ~= nil then
            UI.State.cash = purchase.data.balance
            UI.State.balance = purchase.data.balance
        end
        if IsValid(buy) then buy:SetEnabled(cash() >= (tonumber(item.price) or 0)) end
        if not purchase.ok then
            UI.Notify(purchase.error.message or "Could not buy that item.", "error")
            return
        end
        UI.Notify(string.format("Bought %s for %s.", item.name, UI.Money(purchase.data.price)), "success")
        UI.RefreshInventory()
    end)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildShop(page)
    page:Clear()
    local catalog = {}

    local search = UI.TextEntry(page)
    search:Dock(TOP)
    search:SetTall(SEARCH_TALL)
    search:DockMargin(0, 0, 0, UI.Spacing.sm)
    search:SetPlaceholderText("Search the shop")

    local scroll = UI.Scroll(page)
    scroll:Dock(FILL)

    local function rebuild(query)
        buyButtons = {}
        scroll:Clear()
        local content = Shared.makeScrollContent(scroll)
        local visible = 0
        query = string.lower(query or "")
        for _, group in ipairs(catalog) do
            local matches = {}
            for _, item in ipairs(group.items or {}) do
                local hay = string.lower((item.name or "") .. " " .. (item.description or ""))
                if query == "" or string.find(hay, query, 1, true) then
                    matches[#matches + 1] = item
                end
            end
            if #matches > 0 then
                local accent = Shared.categoryColor(group.color)
                local category = UI.Category(content, group.name or "Shop", accent)
                local body = category:GetBody()
                for _, item in ipairs(matches) do
                    local row = UI.ItemRow(body)
                    row:SetTall(ROW_HEIGHT)
                    row:SetLeadWidth(ICON_SIZE)
                    UI.ModelIcon(row:GetLead(), item.model, ICON_SIZE)
                    local titleText = item.name or "Item"
                    if (tonumber(item.quantity) or 1) > 1 then
                        titleText = string.format("%s  x%s", titleText, tostring(item.quantity))
                    end
                    row:SetTitle(titleText)
                    row:SetDetail(item.description or "")
                    local chips = vgui.Create("DPanel", row:GetBody())
                    chips:Dock(BOTTOM)
                    chips:SetTall(22)
                    chips.Paint = function() end
                    local width, height = itemSize(item.itemId)
                    local sizeChip = UI.Chip(chips, string.format("%dx%d", width, height), UI.Theme.panelAlt)
                    sizeChip:Dock(LEFT)
                    sizeChip:DockMargin(0, 0, CHIP_GAP, 0)
                    local price = tonumber(item.price) or 0
                    local buy
                    buy = UI.Button(row, "Buy for " .. UI.Money(price), function()
                        if cash() < price then
                            UI.Notify("You do not have enough money.", "error")
                            return
                        end
                        Core.Request("inventory.snapshot", {}, function(result)
                            local function proceed()
                                buyOffer(item, buy)
                            end
                            if result.ok and not hasSpace(result.data, item.itemId) and not UI.State.skipFullBagConfirm then
                                UI.ConfirmAction(page, "Your inventory is full. Buy " .. (item.name or "this item") .. " anyway?", proceed, {
                                    title = "Inventory full",
                                    confirm = "Yes",
                                    cancel = "No",
                                    third = "Don't ask again",
                                    onThird = function()
                                        UI.State.skipFullBagConfirm = true
                                        proceed()
                                    end,
                                })
                                return
                            end
                            proceed()
                        end)
                    end, "primary")
                    row:AddAction(buy, BUY_WIDTH)
                    local normalPaint = buy.Paint
                    local function setAffordable(cashNow)
                        buy:SetEnabled(cashNow >= price)
                        if cashNow >= price then
                            buy.Paint = normalPaint
                        else
                            buy.Paint = function(self, w, h)
                                surface.SetDrawColor(18, 18, 18, 255)
                                surface.DrawRect(0, 0, w, h)
                                surface.SetDrawColor(UI.Theme.border)
                                surface.DrawOutlinedRect(0, 0, w, h, 1)
                                draw.SimpleText(self:GetText(), "LifeRP.Body", w / 2, h / 2, UI.Theme.muted, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
                                return true
                            end
                        end
                    end
                    buyButtons[#buyButtons + 1] = { button = buy, setAffordable = setAffordable }
                    setAffordable(cash())
                    visible = visible + 1
                end
            end
        end
        if visible == 0 then
            UI.Empty(content, "No offers", "")
        end
        content:InvalidateLayout(true)
    end

    local function loadCatalog()
        Core.Request("categories.shop", {}, function(result)
            if not IsValid(page) then return end
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not open the shop.", "error")
                return
            end
            catalog = result.data.groups or {}
            rebuild(search:GetValue())
        end)
    end

    livePage = page
    Shared.refreshShop = loadCatalog
    loadCatalog()

    Shared.bindSearch(search, rebuild)
end

Shared.buildShop = buildShop

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Shop.Start(function(ctx)
    -- Balance changes only flip Buy buttons in place; the shop itself is not rebuilt.
    Shop.OnPush("economy.state", function(data)
        if type(data) ~= "table" then return end
        local cashNow = tonumber(data.cash or data.balance)
        if cashNow == nil then return end
        for _, entry in ipairs(buyButtons) do
            if IsValid(entry.button) then entry.setAffordable(cashNow) end
        end
    end)

    -- A published price change refetches the catalog into the still-open shop.
    -- livePage and refreshShop are only set together, by buildShop.
    LifeRP.Config.OnChange("menus.shop", function()
        if IsValid(livePage) then Shared.refreshShop() end
    end)
    Shop.OnCleanup(function()
        LifeRP.Config.OnChange("menus.shop", nil)
    end)
end)
