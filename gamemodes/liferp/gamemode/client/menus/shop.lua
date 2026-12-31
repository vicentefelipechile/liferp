-- =========================================================================================================
-- LifeRP / client/menus/shop.lua
-- F4 catalog pages: one shop page per registered catalog category (Entity, Shipments, Ammo, Vehicles).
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

local CARD_HEIGHT = 92
local CARD_GAP = 8
local CARD_MIN_W = 252
local CARD_PAD = 8
local ICON_H = 56
local ICON_SIZE = 48
local BUY_WIDTH = 110
local BUY_HEIGHT = 32
local SEARCH_TALL = 32

local livePages = {}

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
    local value = tonumber(UI.State.cash or UI.State.balance)
    if value == nil then return math.huge end
    return value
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

local function hasSpace(snapshot, itemId)
    local definition = itemDef(itemId)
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

local function buyItem(item, buy)
    buy:SetEnabled(false)
    Core.Request("economy.purchase", {
        itemId = item.itemId,
        requestId = UI.RequestId(),
    }, function(purchase)
        if purchase.ok and purchase.data and purchase.data.balance ~= nil then
            UI.State.cash = purchase.data.balance
            UI.State.balance = purchase.data.balance
        end
        if IsValid(buy) then buy:SetEnabled(true) end
        if not purchase.ok then
            UI.Notify(purchase.error.message or "Could not buy that item.", "error")
            return
        end
        UI.Notify(string.format("Bought %s for %s.", item.name, UI.Money(purchase.data.price)), "success")
        UI.RefreshInventory()
    end)
end

local function itemTitle(item)
    local titleText = item.name or "Item"
    if (tonumber(item.quantity) or 1) > 1 then
        titleText = string.format("%s  x%s", titleText, tostring(item.quantity))
    end
    return titleText
end

local function itemDetail(item)
    local width, height = itemSize(item.itemId)
    return string.format("%s · %dx%d", UI.Money(item.price or 0), width, height)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildShop(page, tabId)
    page:Clear()
    local buyButtons = {}
    local cardEntries = {}
    local sortMode = "order"
    local contentPanel, grid, emptyPanel, applyFilters, rebuildCards, loadCatalog

    local search = UI.TextEntry(page)
    search:Dock(TOP)
    search:SetTall(SEARCH_TALL)
    search:DockMargin(0, 0, 0, UI.Spacing.sm)
    search:SetPlaceholderText("Search by name")

    local toolbar = vgui.Create("DPanel", page)
    toolbar:Dock(TOP)
    toolbar:SetTall(32)
    toolbar:DockMargin(0, 0, 0, UI.Spacing.sm)
    toolbar.Paint = function() end

    local sortCombo = UI.ComboBox(toolbar)
    sortCombo:Dock(LEFT)
    sortCombo:SetWide(170)
    sortCombo:AddChoice("Default sort", "order")
    sortCombo:AddChoice("Price: low to high", "price_asc")
    sortCombo:AddChoice("Price: high to low", "price_desc")
    sortCombo:AddChoice("Name", "name")
    sortCombo:SetValue("Default sort")

    local refresh = UI.Button(toolbar, "Refresh", function() loadCatalog() end)
    refresh:Dock(RIGHT)
    refresh:SetWide(110)

    local scroll = UI.Scroll(page)
    scroll:Dock(FILL)
    contentPanel = Shared.makeScrollContent(scroll)
    emptyPanel = UI.Empty(contentPanel, "Nothing for sale", "No items are available in this tab for your job.")
    emptyPanel:SetVisible(false)

    grid = vgui.Create("DPanel", contentPanel)
    grid:Dock(TOP)
    grid.Paint = function() end

    local function createCard(parent, item)
        local card = vgui.Create("DPanel", parent)
        card:SetSize(200, CARD_HEIGHT)
        card.Paint = function(self, w, h)
            surface.SetDrawColor(self:IsHovered() and UI.Theme.panelAlt or UI.Theme.panel)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(UI.Theme.accent)
            surface.DrawRect(0, 0, 3, h)
            surface.SetDrawColor(UI.Theme.border)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
        end

        local iconHost = vgui.Create("DPanel", card)
        iconHost.Paint = function(_, w, h)
            surface.SetDrawColor(UI.Theme.background)
            surface.DrawRect(0, 0, w, h)
        end
        iconHost:SetMouseInputEnabled(false)
        local icon = UI.ModelIcon(iconHost, item.model, ICON_SIZE)
        if icon then
            icon:Dock(FILL)
            icon:SetMouseInputEnabled(false)
        end

        local nameLabel = UI.Label(card, itemTitle(item), "LifeRP.Subtitle")
        nameLabel:SetMouseInputEnabled(false)
        nameLabel:SetWrap(false)

        local detail = UI.Label(card, itemDetail(item), "LifeRP.Small", UI.Theme.muted)
        detail:SetMouseInputEnabled(false)
        detail:SetWrap(false)

        local buy
        buy = UI.Button(card, "Buy", function()
            local function proceed()
                buyItem(item, buy)
            end
            if not LifeRP.Catalog.NeedsBagSpace(tabId, item.itemId) then
                proceed()
                return
            end
            Core.Request("inventory.snapshot", {}, function(result)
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

        local normalPaint = buy.Paint
        local function setAffordable(cashNow)
            if cashNow >= (tonumber(item.price) or 0) then
                buy.Paint = normalPaint
            else
                buy.Paint = function(self, w, h)
                    surface.SetDrawColor(18, 18, 20, 255)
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

        card.nameLabel = nameLabel
        card.detailLabel = detail
        card.buyButton = buy
        card.PerformLayout = function(self, w, h)
            local textX = CARD_PAD + ICON_H + UI.Spacing.sm
            iconHost:SetPos(CARD_PAD, math.floor((h - ICON_H) / 2))
            iconHost:SetSize(ICON_H, ICON_H)
            local nameW = math.max(40, w - textX - CARD_PAD * 2)
            local detailW = math.max(40, w - textX - CARD_PAD * 2)
            nameLabel:SetPos(textX, CARD_PAD)
            nameLabel:SetSize(nameW, 22)
            nameLabel:SetText(UI.FitText(itemTitle(item), "LifeRP.Subtitle", nameW))
            detail:SetPos(textX, CARD_PAD + 24)
            detail:SetSize(detailW, 20)
            detail:SetText(UI.FitText(itemDetail(item), "LifeRP.Small", detailW))
            buy:SetPos(w - BUY_WIDTH - CARD_PAD, h - BUY_HEIGHT - CARD_PAD)
            buy:SetSize(BUY_WIDTH, BUY_HEIGHT)
        end

        return card
    end

    local function sortEntries()
        local mode = sortMode or "order"
        table.sort(cardEntries, function(a, b)
            if mode == "price_asc" then return (a.item.price or 0) < (b.item.price or 0) end
            if mode == "price_desc" then return (a.item.price or 0) > (b.item.price or 0) end
            if mode == "name" then return tostring(a.item.name or "") < tostring(b.item.name or "") end
            return a.order < b.order
        end)
    end

    applyFilters = function()
        local query = string.lower(search:GetValue() or "")
        sortEntries()
        local visible = 0
        for _, entry in ipairs(cardEntries) do
            local show = query == "" or string.find(entry.searchText, query, 1, true) ~= nil
            if IsValid(entry.card) then entry.card:SetVisible(show) end
            if show then visible = visible + 1 end
        end
        if IsValid(emptyPanel) then
            emptyPanel:SetVisible(visible == 0)
            emptyPanel.title:SetText(query == "" and "Nothing for sale" or "No matches")
            emptyPanel.message:SetText(query == "" and "No items are available in this tab for your job." or "Try another search.")
        end
        if IsValid(grid) then
            grid:InvalidateLayout(true)
            grid:SetTall(visible > 0 and math.ceil(visible / math.max(1, grid.cols or 1)) * (CARD_HEIGHT + CARD_GAP) or 0)
        end
        if IsValid(contentPanel) then contentPanel:InvalidateLayout(true) end
    end

    grid.PerformLayout = function(self)
        local width = self:GetWide()
        if width < 10 then width = 400 end
        local cols = math.max(1, math.floor((width + CARD_GAP) / (CARD_MIN_W + CARD_GAP)))
        self.cols = cols
        local cardW = math.floor((width - (cols - 1) * CARD_GAP) / cols)
        local visibleIndex = 0
        for _, entry in ipairs(cardEntries) do
            if IsValid(entry.card) and entry.card:IsVisible() then
                local col = visibleIndex % cols
                local row = math.floor(visibleIndex / cols)
                entry.card:SetWide(cardW)
                entry.card:SetPos(col * (cardW + CARD_GAP), row * (CARD_HEIGHT + CARD_GAP))
                visibleIndex = visibleIndex + 1
            end
        end
        local rows = math.ceil(visibleIndex / cols)
        self:SetTall(rows > 0 and (rows * CARD_HEIGHT + (rows - 1) * CARD_GAP) or 0)
    end

    rebuildCards = function(items)
        for _, entry in ipairs(cardEntries) do
            if IsValid(entry.card) then entry.card:Remove() end
        end
        cardEntries = {}
        buyButtons = {}
        for index, item in ipairs(items or {}) do
            local card = createCard(grid, item)
            cardEntries[#cardEntries + 1] = {
                card = card,
                item = item,
                nameLabel = card.nameLabel,
                detailLabel = card.detailLabel,
                buyButton = card.buyButton,
                order = index,
                searchText = string.lower((item.name or "") .. " " .. (item.description or "")),
            }
        end
        applyFilters()
    end

    local function updateInPlace(items)
        if #items ~= #cardEntries then return false end
        for index, entry in ipairs(cardEntries) do
            local fresh = items[index]
            if not fresh or fresh.itemId ~= entry.item.itemId or fresh.model ~= entry.item.model then return false end
        end
        for index, entry in ipairs(cardEntries) do
            local fresh = items[index]
            entry.item.price = fresh.price
            entry.item.name = fresh.name
            entry.item.description = fresh.description
            entry.item.quantity = fresh.quantity
            entry.searchText = string.lower((fresh.name or "") .. " " .. (fresh.description or ""))
            if IsValid(entry.detailLabel) then
                local width = math.max(40, entry.detailLabel:GetWide())
                entry.detailLabel:SetText(UI.FitText(itemDetail(entry.item), "LifeRP.Small", width))
            end
            if IsValid(entry.card) then entry.card:InvalidateLayout(true) end
        end
        for _, buttonEntry in ipairs(buyButtons) do
            if IsValid(buttonEntry.button) then buttonEntry.setAffordable(cash()) end
        end
        applyFilters()
        return true
    end

    sortCombo.OnSelect = function(_, _, _, value)
        sortMode = value or "order"
        applyFilters()
    end

    loadCatalog = function()
        Core.Request("catalog.items", { categoryId = tabId }, function(result)
            if not IsValid(page) then return end
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not open the catalog.", "error")
                return
            end
            local items = result.data.items or {}
            if not updateInPlace(items) then rebuildCards(items) end
        end)
    end

    local entry = {
        page = page,
        load = loadCatalog,
        updateCash = function(cashNow)
            for _, buttonEntry in ipairs(buyButtons) do
                if IsValid(buttonEntry.button) then buttonEntry.setAffordable(cashNow) end
            end
        end,
    }
    livePages[tabId] = entry
    page.OnRemove = function()
        if livePages[tabId] == entry then livePages[tabId] = nil end
    end
    loadCatalog()
    Shared.bindSearch(search, function() applyFilters() end)
end

Shared.buildShop = buildShop

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Shop.Start(function()
    Shop.OnPush("economy.state", function(data)
        if type(data) ~= "table" then return end
        local cashNow = tonumber(data.cash or data.balance)
        if cashNow == nil then return end
        for _, entry in pairs(livePages) do
            if IsValid(entry.page) then entry.updateCash(cashNow) end
        end
    end)

    LifeRP.Config.OnChange("menus.shop", function()
        for _, entry in pairs(livePages) do
            if IsValid(entry.page) then entry.load() end
        end
    end)
    Shop.OnCleanup(function()
        for key in pairs(livePages) do livePages[key] = nil end
        LifeRP.Config.OnChange("menus.shop", nil)
    end)
end)
