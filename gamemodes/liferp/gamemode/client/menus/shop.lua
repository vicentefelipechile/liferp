-- =========================================================================================================
-- LifeRP / client/menus/shop.lua
-- Shop tab content (F4 offer cards grouped by visible categories, split into weapons and entities).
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
local STAR_SIZE = 28
local BUY_WIDTH = 110
local BUY_HEIGHT = 32
local SEARCH_TALL = 32
local SUBTAB_HEIGHT = 30
local SECTION_GAP = 8
local FAVOURITES_COOKIE = "liferp.favourites.shop"
local COLLAPSED_COOKIE = "liferp.collapsed.shop"

local livePage = nil
local buyButtons = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function loadIdList(key)
    local raw = cookie.GetString(key, "")
    if raw == "" then return {} end
    local data = util.JSONToTable(raw)
    if type(data) ~= "table" then return {} end
    local list, seen = {}, {}
    for _, value in ipairs(data) do
        if type(value) == "string" and not seen[value] then
            seen[value] = true
            list[#list + 1] = value
        end
    end
    return list
end

local function saveIdList(key, list)
    cookie.Set(key, util.TableToJSON(list))
end

local favouriteIds = loadIdList(FAVOURITES_COOKIE)
local favouriteSet = {}
for _, offerKey in ipairs(favouriteIds) do favouriteSet[offerKey] = true end

local collapsedIds = loadIdList(COLLAPSED_COOKIE)
local collapsedSet = {}
for _, sectionKey in ipairs(collapsedIds) do collapsedSet[sectionKey] = true end

local function saveFavourites()
    local ordered = {}
    for _, offerKey in ipairs(favouriteIds) do
        if favouriteSet[offerKey] then ordered[#ordered + 1] = offerKey end
    end
    for offerKey in pairs(favouriteSet) do
        local present = false
        for _, existing in ipairs(ordered) do if existing == offerKey then present = true end end
        if not present then ordered[#ordered + 1] = offerKey end
    end
    favouriteIds = ordered
    saveIdList(FAVOURITES_COOKIE, favouriteIds)
end

local function saveCollapsed()
    local ordered = {}
    for _, sectionKey in ipairs(collapsedIds) do
        if collapsedSet[sectionKey] then ordered[#ordered + 1] = sectionKey end
    end
    for sectionKey in pairs(collapsedSet) do
        local present = false
        for _, existing in ipairs(ordered) do if existing == sectionKey then present = true end end
        if not present then ordered[#ordered + 1] = sectionKey end
    end
    collapsedIds = ordered
    saveIdList(COLLAPSED_COOKIE, collapsedIds)
end

local function drawStar(w, h, filled)
    local cx, cy = w / 2, h / 2
    local outerR, innerR = math.min(w, h) / 2 - 2, (math.min(w, h) / 2 - 2) * 0.45
    local points = {}
    for i = 0, 9 do
        local radius = i % 2 == 0 and outerR or innerR
        local angle = math.rad(-90 + i * 36)
        points[#points + 1] = { x = cx + math.cos(angle) * radius, y = cy + math.sin(angle) * radius }
    end
    draw.NoTexture()
    if filled then
        surface.SetDrawColor(UI.Theme.accent)
    else
        surface.SetDrawColor(UI.Theme.muted.r, UI.Theme.muted.g, UI.Theme.muted.b, 120)
    end
    surface.DrawPoly(points)
end

local function itemDef(itemId)
    return Shared.itemIndex()[itemId]
end

local function itemSize(itemId)
    local definition = itemDef(itemId)
    return (definition and definition.width) or 1, (definition and definition.height) or 1
end

local function cash()
    -- Unknown balance (state not synced yet) must not block buying client-side;
    -- the server validates funds on every purchase.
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

local function isWeaponBatch(definition)
    if type(definition) ~= "table" then return false end
    if type(definition.weapon_class) ~= "string" or definition.weapon_class == "" then return false end
    if definition.weapon_batch == false then return false end
    if definition.weapon_batch == true then return true end
    return definition.purchasable ~= false or definition.sellable ~= false
end

local function isWeaponItem(itemId)
    local definition = itemDef(itemId)
    return definition ~= nil and type(definition.weapon_class) == "string" and definition.weapon_class ~= ""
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
        if IsValid(buy) then buy:SetEnabled(true) end
        if not purchase.ok then
            UI.Notify(purchase.error.message or "Could not buy that item.", "error")
            return
        end
        UI.Notify(string.format("Bought %s for %s.", item.name, UI.Money(purchase.data.price)), "success")
        UI.RefreshInventory()
    end)
end

local function offerTitle(item)
    local titleText = item.name or "Item"
    if (tonumber(item.quantity) or 1) > 1 then
        titleText = string.format("%s  x%s", titleText, tostring(item.quantity))
    end
    return titleText
end

local function offerDetail(item)
    local width, height = itemSize(item.itemId)
    return string.format("%s · %dx%d", UI.Money(item.price or 0), width, height)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildShop(page)
    page:Clear()
    buyButtons = {}
    local catalog = {}
    local cardEntries = {}
    local sectionPanels = {}
    local sectionOrder = {}
    local contentPanel = nil
    local emptyPanel = nil
    local sortMode = "order"
    local showFavourites = true
    local subTab = "weapons"
    local buildSections, applyFilters, toggleFavourite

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
    sortCombo:SetWide(150)
    sortCombo:AddChoice("Default sort", "order")
    sortCombo:AddChoice("Price: low to high", "price_asc")
    sortCombo:AddChoice("Price: high to low", "price_desc")
    sortCombo:AddChoice("Name", "name")
    sortCombo:SetValue("Default sort")

    local favouriteToggle = UI.Button(toolbar, "✓ Show favourite")
    favouriteToggle:Dock(RIGHT)
    favouriteToggle:SetWide(150)
    favouriteToggle.LifeRPActive = true

    local subtabHost = vgui.Create("DPanel", page)
    subtabHost:Dock(TOP)
    subtabHost:SetTall(SUBTAB_HEIGHT)
    subtabHost:DockMargin(0, 0, 0, UI.Spacing.sm)
    subtabHost.Paint = function() end

    local subtabButtons = {}
    local function subtabButton(text, kind)
        local button = UI.Button(subtabHost, text)
        button:Dock(LEFT)
        button:SetWide(140)
        button:DockMargin(0, 0, UI.Spacing.xs, 0)
        button.LifeRPActive = kind == subTab
        button.Paint = function(self, w, h)
            local active = self.LifeRPActive == true
            surface.SetDrawColor(active and UI.Theme.accentDark or UI.Theme.panelAlt)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(UI.Theme.border)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
            if active then
                surface.SetDrawColor(UI.Theme.accent)
                surface.DrawRect(0, h - 3, w, 3)
            end
            draw.SimpleText(text, "LifeRP.Body", w / 2, h / 2, UI.Theme.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            return true
        end
        button.DoClick = function()
            subTab = kind
            for _, other in pairs(subtabButtons) do other.LifeRPActive = false end
            button.LifeRPActive = true
            applyFilters()
        end
        subtabButtons[kind] = button
        return button
    end
    subtabButton("WEAPONS", "weapons")
    subtabButton("ENTITIES", "entities")

    local scroll = UI.Scroll(page)
    scroll:Dock(FILL)

    local function createShopCard(parent, item, accent)
        local card = vgui.Create("DPanel", parent)
        card:SetSize(200, CARD_HEIGHT)
        card.Paint = function(self, w, h)
            surface.SetDrawColor(self:IsHovered() and UI.Theme.panelAlt or UI.Theme.panel)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(accent)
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

        local offerKey = item.itemId .. "@" .. item.categoryId
        local star = vgui.Create("DPanel", card)
        star:SetCursor("hand")
        star.Paint = function(self, w, h) drawStar(w, h, favouriteSet[offerKey] == true) end
        star.OnMousePressed = function(_, code)
            if code ~= MOUSE_LEFT then return end
            toggleFavourite(item, offerKey)
        end

        local nameLabel = UI.Label(card, offerTitle(item), "LifeRP.Subtitle")
        nameLabel:SetMouseInputEnabled(false)

        local detail = UI.Label(card, offerDetail(item), "LifeRP.Small", UI.Theme.muted)
        detail:SetMouseInputEnabled(false)

        local buy
        buy = UI.Button(card, "Buy", function()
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

        local normalPaint = buy.Paint
        local function setAffordable(cashNow)
            -- Affordability only dims the button; the server stays the authority and answers with the exact error.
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

        card.detailLabel = detail
        card.nameLabel = nameLabel
        card.buyButton = buy
        card.PerformLayout = function(self, w, h)
            local textX = CARD_PAD + ICON_H + UI.Spacing.sm
            iconHost:SetPos(CARD_PAD, math.floor((h - ICON_H) / 2))
            iconHost:SetSize(ICON_H, ICON_H)
            star:SetPos(w - STAR_SIZE - CARD_PAD, CARD_PAD)
            star:SetSize(STAR_SIZE, STAR_SIZE)
            nameLabel:SetPos(textX, CARD_PAD + 2)
            local nameW = math.max(40, w - textX - STAR_SIZE - CARD_PAD * 2)
            nameLabel:SetSize(nameW, 20)
            nameLabel:SetText(UI.FitText(offerTitle(item), "LifeRP.Subtitle", nameW))
            detail:SetPos(textX, CARD_PAD + 26)
            detail:SetSize(math.max(40, w - textX - BUY_WIDTH - CARD_PAD * 2), 18)
            buy:SetPos(w - BUY_WIDTH - CARD_PAD, h - BUY_HEIGHT - CARD_PAD)
            buy:SetSize(BUY_WIDTH, BUY_HEIGHT)
        end

        return card
    end

    local function addShopCard(sectionKey, item, accent)
        local panels = sectionPanels[sectionKey]
        local card = createShopCard(panels.grid, item, accent)
        local offerKey = item.itemId .. "@" .. item.categoryId
        local entry = {
            offerKey = offerKey,
            item = item,
            sectionKey = sectionKey,
            card = card,
            detailLabel = card.detailLabel,
            nameLabel = card.nameLabel,
            buyButton = card.buyButton,
            order = #cardEntries + 1,
            kind = isWeaponItem(item.itemId) and "weapons" or "entities",
            searchText = string.lower((item.name or "") .. " " .. (item.description or "")),
        }
        cardEntries[#cardEntries + 1] = entry
        return entry
    end

    local function resortCards()
        local grouped = {}
        for _, entry in ipairs(cardEntries) do
            grouped[entry.sectionKey] = grouped[entry.sectionKey] or {}
            local rows = grouped[entry.sectionKey]
            rows[#rows + 1] = entry
        end
        local function comesBefore(left, right)
            if sortMode == "price_asc" then return (left.item.price or 0) < (right.item.price or 0) end
            if sortMode == "price_desc" then return (left.item.price or 0) > (right.item.price or 0) end
            if sortMode == "name" then return (left.item.name or "") < (right.item.name or "") end
            return left.order < right.order
        end
        local reordered = {}
        for _, sectionKey in ipairs(sectionOrder) do
            local rows = grouped[sectionKey]
            if rows then
                table.sort(rows, comesBefore)
                for _, entry in ipairs(rows) do reordered[#reordered + 1] = entry end
            end
        end
        cardEntries = reordered
    end

    local function createSection(sectionKey, title, color)
        local header = vgui.Create("DPanel", contentPanel)
        header:Dock(TOP)
        header:SetTall(30)
        header:DockMargin(0, SECTION_GAP, 0, UI.Spacing.xs)
        header:SetCursor("hand")
        header.Paint = function(_, w, h)
            surface.SetDrawColor(UI.Theme.panelAlt)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(color)
            surface.DrawRect(0, 0, 3, h)
        end
        local titleLabel = UI.Label(header, title, "LifeRP.Subtitle")
        titleLabel:Dock(FILL)
        titleLabel:DockMargin(UI.Spacing.sm, 4, 0, 0)
        titleLabel:SetMouseInputEnabled(false)
        header.OnMousePressed = function(_, code)
            if code ~= MOUSE_LEFT then return end
            if collapsedSet[sectionKey] then
                collapsedSet[sectionKey] = nil
                for index, existing in ipairs(collapsedIds) do
                    if existing == sectionKey then table.remove(collapsedIds, index) break end
                end
            else
                collapsedSet[sectionKey] = true
                collapsedIds[#collapsedIds + 1] = sectionKey
            end
            saveCollapsed()
            applyFilters()
        end

        local grid = vgui.Create("DPanel", contentPanel)
        grid:Dock(TOP)
        grid:SetTall(0)
        grid.Paint = function() end
        grid.PerformLayout = function(self)
            local width = self:GetWide()
            if width < 10 then width = 400 end
            local cols = math.max(1, math.floor((width + CARD_GAP) / (CARD_MIN_W + CARD_GAP)))
            local cardW = math.floor((width - (cols - 1) * CARD_GAP) / cols)
            local visibleIndex = 0
            for _, entry in ipairs(cardEntries) do
                if entry.sectionKey == sectionKey and IsValid(entry.card) and entry.card:IsVisible() then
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

        sectionPanels[sectionKey] = { header = header, grid = grid, title = titleLabel, baseTitle = title }
        sectionOrder[#sectionOrder + 1] = sectionKey
        return sectionPanels[sectionKey]
    end

    toggleFavourite = function(item, offerKey)
        if favouriteSet[offerKey] then
            favouriteSet[offerKey] = nil
        else
            favouriteSet[offerKey] = true
        end
        saveFavourites()
        if favouriteSet[offerKey] then
            addShopCard("favourites", item, UI.Theme.accent)
            resortCards()
        else
            for index, entry in ipairs(cardEntries) do
                if entry.sectionKey == "favourites" and entry.offerKey == offerKey then
                    if IsValid(entry.card) then entry.card:Remove() end
                    for buyIndex, buyEntry in ipairs(buyButtons) do
                        if buyEntry.button == entry.buyButton then
                            table.remove(buyButtons, buyIndex)
                            break
                        end
                    end
                    table.remove(cardEntries, index)
                    break
                end
            end
        end
        applyFilters()
    end

    applyFilters = function()
        local query = string.lower(search:GetValue() or "")
        local sectionHasCards = {}
        for _, entry in ipairs(cardEntries) do
            local visible = entry.kind == subTab
                and (query == "" or string.find(entry.searchText, query, 1, true) ~= nil)
            if IsValid(entry.card) then entry.card:SetVisible(visible) end
            if visible then sectionHasCards[entry.sectionKey] = true end
        end
        local anySection = false
        for _, sectionKey in ipairs(sectionOrder) do
            local panels = sectionPanels[sectionKey]
            local sectionOn = sectionHasCards[sectionKey] == true
            if sectionKey == "favourites" and not showFavourites then sectionOn = false end
            local collapsed = sectionOn and collapsedSet[sectionKey] == true and query == ""
            if IsValid(panels.header) then panels.header:SetVisible(sectionOn) end
            if IsValid(panels.grid) then
                panels.grid:SetVisible(sectionOn and not collapsed)
                if sectionOn and not collapsed then panels.grid:InvalidateLayout(true) end
            end
            if IsValid(panels.title) then
                panels.title:SetText((collapsed and "▸  " or "▾  ") .. panels.baseTitle)
            end
            if sectionOn then anySection = true end
        end
        if IsValid(emptyPanel) then emptyPanel:SetVisible(not anySection) end
        if IsValid(contentPanel) then contentPanel:InvalidateLayout(true) end
    end

    buildSections = function()
        scroll:Clear()
        buyButtons = {}
        sectionPanels = {}
        cardEntries = {}
        sectionOrder = {}
        contentPanel = Shared.makeScrollContent(scroll)
        emptyPanel = UI.Empty(contentPanel, "No offers", "")
        emptyPanel:SetVisible(false)

        local offerByKey = {}
        for _, group in ipairs(catalog) do
            for _, item in ipairs(group.items or {}) do
                offerByKey[item.itemId .. "@" .. item.categoryId] = item
            end
        end

        createSection("favourites", "Favourites", UI.Theme.accent)
        for _, group in ipairs(catalog) do
            if group.items and #group.items > 0 then
                createSection("group:" .. tostring(group.id), group.name or "Shop", Shared.categoryColor(group.color))
            end
        end

        for _, offerKey in ipairs(favouriteIds) do
            if favouriteSet[offerKey] and offerByKey[offerKey] then
                addShopCard("favourites", offerByKey[offerKey], UI.Theme.accent)
            end
        end
        for _, group in ipairs(catalog) do
            local sectionKey = "group:" .. tostring(group.id)
            if sectionPanels[sectionKey] then
                for _, item in ipairs(group.items or {}) do
                    addShopCard(sectionKey, item, Shared.categoryColor(group.color))
                end
            end
        end

        resortCards()
        applyFilters()
    end

    -- A published price change updates the visible cards in place. Only a catalog whose
    -- offer set changed falls back to a structural rebuild.
    local function refreshCatalogPrices(newCatalog)
        if not IsValid(contentPanel) then return false end
        local freshByKey = {}
        for _, group in ipairs(newCatalog) do
            for _, item in ipairs(group.items or {}) do
                freshByKey[item.itemId .. "@" .. item.categoryId] = item
            end
        end
        local groupKeys = {}
        for _, entry in ipairs(cardEntries) do
            if entry.sectionKey ~= "favourites" then groupKeys[entry.offerKey] = true end
        end
        local freshCount = 0
        for _ in pairs(freshByKey) do freshCount = freshCount + 1 end
        local groupCount = 0
        for _ in pairs(groupKeys) do groupCount = groupCount + 1 end
        if freshCount ~= groupCount then return false end
        for _, entry in ipairs(cardEntries) do
            local fresh = freshByKey[entry.offerKey]
            if not fresh or fresh.model ~= entry.item.model then return false end
        end
        for _, entry in ipairs(cardEntries) do
            local fresh = freshByKey[entry.offerKey]
            entry.item.price = fresh.price
            entry.item.name = fresh.name
            entry.item.description = fresh.description
            entry.item.quantity = fresh.quantity
            entry.searchText = string.lower((fresh.name or "") .. " " .. (fresh.description or ""))
            if IsValid(entry.detailLabel) then entry.detailLabel:SetText(offerDetail(entry.item)) end
            if IsValid(entry.card) then entry.card:InvalidateLayout(true) end
        end
        for _, entry in ipairs(buyButtons) do
            if IsValid(entry.button) then entry.setAffordable(cash()) end
        end
        resortCards()
        applyFilters()
        return true
    end

    sortCombo.OnSelect = function(_, _, _, value)
        sortMode = value or "order"
        resortCards()
        applyFilters()
    end

    favouriteToggle.DoClick = function()
        showFavourites = not showFavourites
        favouriteToggle.LifeRPActive = showFavourites
        favouriteToggle:SetText((showFavourites and "✓ " or "") .. "Show favourite")
        applyFilters()
    end

    local function loadCatalog()
        Core.Request("categories.shop", {}, function(result)
            if not IsValid(page) then return end
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not open the shop.", "error")
                return
            end
            catalog = result.data.groups or {}
            if not refreshCatalogPrices(catalog) then
                buildSections()
            end
        end)
    end

    livePage = page
    Shared.refreshShop = loadCatalog
    loadCatalog()

    Shared.bindSearch(search, function() applyFilters() end)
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

    -- A published price change refreshes the still-open shop in place.
    -- livePage and refreshShop are only set together, by buildShop.
    LifeRP.Config.OnChange("menus.shop", function()
        if IsValid(livePage) then Shared.refreshShop() end
    end)
    Shop.OnCleanup(function()
        LifeRP.Config.OnChange("menus.shop", nil)
    end)
end)
