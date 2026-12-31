-- =========================================================================================================
-- LifeRP / client/menus/credits.lua
-- Credit shop frame (F6): store inventory, catalog categories, composite preview and purchase/equip actions.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local CreditsMenu = LifeRP.Core.Extend("menus").To("credits")
local Shared = CreditsMenu.Category().Shared

UI.Menus = UI.Menus or {}

local CARD_W = 150
local CARD_H = 182
local CARD_GAP = 8
local FRAME_W = 980
local FRAME_H = 680
local NAV_W = 176
local PREVIEW_W = 300
local PREVIEW_MODEL_H = 300
local FALLBACK_MODEL = "models/player/Group01/male_07.mdl"

local NAV = {
    { id = "inventory", label = "My Store Inventory" },
    { id = "playermodel", label = "Playermodels" },
    { id = "accessory", label = "Accessories" },
    { id = "weapon_skin", label = "Weapon Skins" },
    { id = "permanent_weapon", label = "Perma SWEP" },
    { id = "special_weapon", label = "SWEP (un solo uso)" },
    { id = "job", label = "Special Jobs" },
    { id = "bundle", label = "Bundles" },
    { id = "case", label = "Cases" },
    { id = "title", label = "Titles" },
    { id = "trail", label = "Trails" },
    { id = "death_sound", label = "Death Sounds" },
    { id = "kill_card", label = "Kill Cards" },
    { id = "finisher", label = "Finishers" },
}

local KIND_LABELS = {
    playermodel = "Playermodel", accessory = "Accessory", title = "Title", trail = "Trail",
    death_sound = "Death sound", kill_card = "Kill card", finisher = "Finisher",
    weapon_skin = "Weapon skin", special_weapon = "SWEP de un solo uso",
    permanent_weapon = "Perma SWEP", job = "Special job",
    bundle = "Bundle", case = "Case",
}

local EQUIPPABLE_KINDS = {
    playermodel = true, accessory = true, title = true, trail = true,
    death_sound = true, kill_card = true, finisher = true, weapon_skin = true,
}

local PERMANENT_KINDS = {
    playermodel = true, accessory = true, title = true, trail = true,
    death_sound = true, kill_card = true, finisher = true, weapon_skin = true, job = true,
    permanent_weapon = true,
}

local RARITY_COLORS = {
    common = Color(150, 150, 150),
    rare = Color(90, 140, 220),
    epic = Color(170, 100, 220),
    legendary = Color(225, 175, 70),
    mythical = Color(220, 110, 180),
    heavenly = Color(255, 230, 150),
}

local JOB_MODELS = {
    citizen = "models/player/Group01/male_07.mdl",
    police = "models/player/police.mdl",
    paramedic = "models/player/Group03m/male_01.mdl",
    trader = "models/player/Group01/male_02.mdl",
    criminal = "models/player/Group03/male_04.mdl",
    radio_host = "models/player/Group01/male_05.mdl",
}

local stateData = { balance = 0, streak = 0, lastDaily = "", revision = -1, entries = {}, owned = {} }
local catalogById = {}
local ownedById = {}
local cardsById = {}
local orderedCardIds = {}
local invRows = {}
local navButtons = {}

local currentTab = "inventory"
local selectedId = nil
local selectedRarity = ""
local selectedSort = "order"
local selectedSlot = ""

local balanceLabel, dailyLabel, searchEntry, rarityCombo, sortCombo, slotCombo
local gridScroll, gridPanel, emptyPanel, invScroll, invPanel
local previewModel, previewImage, previewTitle, previewName, previewMeta, previewContents
local actionButton, buyButton, soundButton
local previewProps = {}
local previewAccessories = {}
local previewTitleEntry = nil

local buildCards, buildInventory, applyFilters, updatePreview, updateState, selectEntry, selectTab, clearPreviewProps

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function rarityColor(entry)
    return RARITY_COLORS[string.lower(entry.rarity or "common")] or UI.Theme.panelAlt
end

local function kindLabel(kind)
    return KIND_LABELS[kind] or kind or "Item"
end

local function jobDef(jobId)
    for _, job in ipairs(LifeRP.Config.Get("jobs")) do
        if job.id == jobId then return job end
    end
    return nil
end

local function itemDef(itemId)
    for _, item in ipairs(LifeRP.Catalog.Items()) do
        if item.id == itemId then return item end
    end
    return nil
end

local function jobModel(job)
    if type(job.model) == "string" and job.model ~= "" then return job.model end
    if type(job.models) == "table" and type(job.models[1]) == "string" then return job.models[1] end
    if JOB_MODELS[job.id] then return JOB_MODELS[job.id] end
    local ply = LocalPlayer()
    if IsValid(ply) then return ply:GetModel() end
    return FALLBACK_MODEL
end

local function entryModel(entry)
    if type(entry.model) == "string" and entry.model ~= "" then return entry.model end
    if entry.kind == "weapon_skin" then
        for _, item in ipairs(LifeRP.Catalog.Items()) do
            if LifeRP.Catalog.WeaponClass(item) == entry.weapon_class then return item.model end
        end
        return FALLBACK_MODEL
    end
    if entry.kind == "special_weapon" or entry.kind == "permanent_weapon" then
        local item = itemDef(entry.item_id)
        return item and item.model or FALLBACK_MODEL
    end
    if entry.kind == "job" then
        local job = jobDef(entry.job_id)
        return job and jobModel(job) or FALLBACK_MODEL
    end
    return nil
end

local function ownedRow(entryId)
    return ownedById[entryId]
end

local function equippedRow(kind)
    for _, row in ipairs(stateData.owned or {}) do
        if row.kind == kind and row.equipped then return row end
    end
    return nil
end

local function selectedEntry()
    if selectedId then
        if catalogById[selectedId] then return catalogById[selectedId] end
        local row = ownedRow(selectedId)
        if row and row.entry then return row.entry end
        if row then return { id = row.entryId, name = row.name, kind = row.kind, finalPrice = 0, price = 0 } end
    end
    return nil
end

local function priceText(entry)
    local final = entry.finalPrice or 0
    if entry.promo_percent and entry.promo_percent > 0 and entry.price then
        return string.format("%d credits (was %d)", final, entry.price)
    end
    return string.format("%d credits", final)
end

local function passClicks(panel)
    if not IsValid(panel) then return end
    for _, child in ipairs(panel:GetChildren()) do
        child:SetMouseInputEnabled(false)
        passClicks(child)
    end
end

local function frameModel(panel)
    local ent = panel.Entity
    if not IsValid(ent) then return false end
    local mins, maxs = ent:GetRenderBounds()
    local center = (mins + maxs) * 0.5
    local height = math.max(36, maxs.z - mins.z)
    panel:SetLookAt(center + Vector(0, 0, height * 0.05))
    panel:SetCamPos(center + Vector(height * 1.35, height * 0.28, height * 0.08))
    panel:SetFOV(28)
    return true
end

clearPreviewProps = function()
    for _, ent in ipairs(previewProps) do
        if IsValid(ent) then ent:Remove() end
    end
    previewProps = {}
    previewAccessories = {}
end

local function updatePreviewProps()
    if not IsValid(previewModel) or not IsValid(previewModel.Entity) then return end
    local cosmetics = Core.Service("cosmetics")
    if not cosmetics then return end
    previewModel.Entity:SetupBones()
    for index, entry in ipairs(previewAccessories) do
        local ent = previewProps[index]
        if IsValid(ent) then
            if entry.slot == "pet" then
                ent:SetPos(previewModel.Entity:GetPos() + Vector(38, 34, 12))
                ent:SetAngles(Angle(0, 25, 0))
            else
                cosmetics.PositionProp(ent, previewModel.Entity, entry)
            end
        end
    end
end

local function errorMessage(result, fallback)
    if result and result.error and result.error.message then return result.error.message end
    return fallback
end

local function refreshCard(card, entry)
    if not IsValid(card) or not card._meta then return end
    local owned = ownedRow(entry.id)
    local text = string.format("%s · %d credits", entry.rarity or "common", entry.finalPrice or 0)
    if owned then
        if PERMANENT_KINDS[entry.kind] then
            text = text .. (owned.equipped and " · Equipped" or " · Owned")
        else
            text = text .. string.format(" · Stored x%d", owned.quantity or 0)
        end
    elseif entry.promo_percent and entry.promo_percent > 0 then
        text = text .. string.format(" · -%d%%", entry.promo_percent)
    end
    card._meta:SetText(text)
    card:SetAccent(selectedId == entry.id and UI.Theme.accent or rarityColor(entry))
end

local function layoutGrid(panel)
    local visible = {}
    for _, entryId in ipairs(orderedCardIds) do
        local card = cardsById[entryId]
        if IsValid(card) and card:IsVisible() then visible[#visible + 1] = card end
    end
    local width = panel:GetWide()
    if width < 10 then width = CARD_W end
    local cols = math.max(1, math.floor((width + CARD_GAP) / (CARD_W + CARD_GAP)))
    for index, card in ipairs(visible) do
        local col = (index - 1) % cols
        local row = math.floor((index - 1) / cols)
        card:SetPos(col * (CARD_W + CARD_GAP), row * (CARD_H + CARD_GAP))
    end
    if IsValid(emptyPanel) then
        emptyPanel:SetVisible(#visible == 0)
        if #visible == 0 then
            emptyPanel:SetPos(0, 0)
            emptyPanel:SetWide(width)
            panel:SetTall(96)
            return
        end
    end
    local rows = math.ceil(#visible / cols)
    panel:SetTall(rows * (CARD_H + CARD_GAP))
end

local function sortedEntryIds()
    local ids = {}
    for _, entry in ipairs(stateData.entries or {}) do ids[#ids + 1] = entry.id end
    table.sort(ids, function(a, b)
        local first, second = catalogById[a], catalogById[b]
        if selectedSort == "price_asc" then return (first.finalPrice or 0) < (second.finalPrice or 0) end
        if selectedSort == "price_desc" then return (first.finalPrice or 0) > (second.finalPrice or 0) end
        if selectedSort == "name" then return first.name < second.name end
        if first.sort ~= second.sort then return (first.sort or 0) < (second.sort or 0) end
        return first.name < second.name
    end)
    return ids
end

local function entryMatches(entry, query)
    if currentTab ~= "inventory" and entry.kind ~= currentTab then return false end
    if selectedRarity ~= "" and string.lower(entry.rarity or "") ~= selectedRarity then return false end
    if currentTab == "accessory" and selectedSlot ~= "" and entry.slot ~= selectedSlot then return false end
    if query == "" then return true end
    local hay = string.lower((entry.name or "") .. " " .. (entry.description or "") .. " " .. (entry.rarity or "") .. " " .. kindLabel(entry.kind))
    return string.find(hay, query, 1, true) ~= nil
end

applyFilters = function()
    if not IsValid(gridPanel) then return end
    local query = searchEntry and string.lower(searchEntry:GetValue() or "") or ""
    orderedCardIds = sortedEntryIds()
    for _, entryId in ipairs(orderedCardIds) do
        local card = cardsById[entryId]
        local entry = catalogById[entryId]
        if IsValid(card) and entry then card:SetVisible(entryMatches(entry, query)) end
    end
    gridPanel:InvalidateLayout(true)

    local inventory = currentTab == "inventory"
    if IsValid(gridScroll) then gridScroll:SetVisible(not inventory) end
    if IsValid(invScroll) then invScroll:SetVisible(inventory) end
    if IsValid(slotCombo) then slotCombo:SetEnabled(currentTab == "accessory") end
    if inventory then
        for entryId, row in pairs(invRows) do
            local owned = ownedRow(entryId)
            if IsValid(row.panel) then
                row.panel:SetVisible(owned ~= nil and (query == "" or string.find(row.searchText, query, 1, true) ~= nil))
            end
        end
    end
end

local function createCard(entry)
    local card = UI.Card(gridPanel)
    card:SetSize(CARD_W, CARD_H)
    card:SetAccent(rarityColor(entry))

    local iconHost = vgui.Create("DPanel", card)
    iconHost:Dock(TOP)
    iconHost:SetTall(84)
    iconHost.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(rarityColor(entry))
        surface.DrawRect(0, h - 4, w, 4)
    end

    if entry.kind == "kill_card" and entry.material then
        local image = vgui.Create("DImage", iconHost)
        image:Dock(FILL)
        image:SetMaterial(Material(entry.material))
        image:SetMouseInputEnabled(false)
    else
        local model = entryModel(entry)
        if model then
            local icon = UI.ModelIcon(iconHost, model, 76)
            if icon then icon:Dock(FILL) end
        else
            local label = UI.Label(iconHost, kindLabel(entry.kind), "LifeRP.Title", UI.Theme.muted)
            label:Dock(FILL)
            label:SetContentAlignment(5)
            label:SetWrap(false)
        end
    end

    local name = UI.Label(card, entry.name or entry.id, "LifeRP.Subtitle")
    name:Dock(TOP)
    name:SetTall(36)

    local meta = UI.Label(card, "", "LifeRP.Small", UI.Theme.muted)
    meta:Dock(TOP)
    meta:SetTall(20)
    card._meta = meta

    local detail = UI.Label(card, entry.description or "", "LifeRP.Body", UI.Theme.muted)
    detail:Dock(FILL)

    passClicks(card)
    card.OnMousePressed = function() selectEntry(entry.id) end
    card:SetCursor("hand")
    refreshCard(card, entry)
    return card
end

buildCards = function()
    for _, card in pairs(cardsById) do
        if IsValid(card) then card:Remove() end
    end
    cardsById = {}
    catalogById = {}
    for _, entry in ipairs(stateData.entries or {}) do
        catalogById[entry.id] = entry
        cardsById[entry.id] = createCard(entry)
    end
    orderedCardIds = sortedEntryIds()
    applyFilters()
end

local function rebuildRarityChoices()
    if not IsValid(rarityCombo) then return end
    rarityCombo:Clear()
    rarityCombo:AddChoice("All rarities", "")
    rarityCombo:SetValue("All rarities")
    local seen = {}
    for _, entry in ipairs(stateData.entries or {}) do
        local rarity = entry.rarity or "common"
        local key = string.lower(rarity)
        if not seen[key] then
            seen[key] = true
            rarityCombo:AddChoice(rarity, key)
        end
    end
end

local function doPurchase(entry)
    if not entry then return end
    local price = entry.finalPrice or 0
    if (stateData.balance or 0) < price then
        UI.Notify("You do not have enough credits.", "error")
        return
    end
    if IsValid(actionButton) then actionButton:SetEnabled(false) end
    if IsValid(buyButton) then buyButton:SetEnabled(false) end
    Core.Request("credits.purchase", { entryId = entry.id, requestId = UI.RequestId() }, function(result)
        if IsValid(buyButton) then buyButton:SetEnabled(true) end
        if not result.ok then UI.Notify(errorMessage(result, "Could not buy that item."), "error") end
        updatePreview()
    end)
end

local function doEquip(entry, equipIt)
    Core.Request(equipIt and "credits.equip" or "credits.unequip", { entryId = entry.id }, function(result)
        if not result.ok then UI.Notify(errorMessage(result, "Could not change that item."), "error") end
        updatePreview()
    end)
end

local function doClaim(entry)
    Core.Request("credits.claim", { entryId = entry.id }, function(result)
        if not result.ok then UI.Notify(errorMessage(result, "Could not claim that weapon."), "error") end
        updatePreview()
    end)
end

local function doOpenCase(entry)
    Core.Request("credits.openCase", { entryId = entry.id, requestId = UI.RequestId() }, function(result)
        if not result.ok then UI.Notify(errorMessage(result, "Could not open that case."), "error") end
        updatePreview()
    end)
end

local function addContentLine(text, tall)
    local label = UI.Label(previewContents, text, "LifeRP.Body", UI.Theme.muted)
    label:Dock(TOP)
    label:SetTall(tall or 20)
    return label
end

updatePreview = function()
    if not IsValid(previewModel) then return end
    clearPreviewProps()
    local entry = selectedEntry()
    local owned = entry and ownedRow(entry.id) or nil

    if not entry then
        previewName:SetText("Select an item")
        previewMeta:SetText("")
        if IsValid(previewContents) then previewContents:Clear() end
        actionButton:SetText("Nothing selected")
        actionButton:SetEnabled(false)
        if IsValid(buyButton) then buyButton:SetVisible(false) end
        if IsValid(soundButton) then soundButton:SetVisible(false) end
        return
    end

    previewName:SetText(entry.name or entry.id)
    local meta = string.format("%s · %s · %s", kindLabel(entry.kind), entry.rarity or "common", priceText(entry))
    if owned then
        meta = meta .. string.format(" · Stored x%d%s", owned.quantity or 0, owned.equipped and " · Equipped" or "")
    end
    if entry.kind == "accessory" then meta = meta .. " · Slot: " .. (entry.slot or "") end
    if entry.kind == "weapon_skin" then meta = meta .. " · Weapon: " .. (entry.weapon_class or "") end
    if entry.kind == "job" then meta = meta .. " · Job: " .. (entry.job_id or "") end
    previewMeta:SetText(meta)

    previewContents:Clear()
    if entry.description and entry.description ~= "" then addContentLine(entry.description, 36) end
    if entry.kind == "bundle" then
        addContentLine("Includes:", 20)
        for _, content in ipairs(entry.contentsResolved or {}) do
            addContentLine(string.format("- %s x%d%s", content.name, content.quantity, content.owned and " (Owned)" or ""), 20)
        end
    elseif entry.kind == "case" then
        addContentLine("Possible drops:", 20)
        for _, drop in ipairs(entry.dropsResolved or {}) do
            addContentLine(string.format("- %s x%d - %.1f%%%s", drop.name, drop.quantity, drop.percent, drop.owned and " (Owned)" or ""), 20)
        end
    elseif entry.kind == "accessory" then
        addContentLine("Slot: " .. (entry.slot or ""), 20)
        addContentLine("Bone: " .. (entry.bone ~= "" and entry.bone or entry.attachment or ""), 20)
    elseif entry.kind == "weapon_skin" then
        addContentLine("Weapon: " .. (entry.weapon_class or ""), 20)
        addContentLine("Material: " .. (entry.material or ""), 20)
    elseif entry.kind == "finisher" then
        addContentLine("Gesture: " .. (entry.gesture or ""), 20)
        if entry.effect and entry.effect ~= "" then addContentLine("Effect: " .. entry.effect, 20) end
    elseif entry.kind == "death_sound" then
        addContentLine("Sound: " .. (entry.sound or ""), 20)
    elseif entry.kind == "trail" then
        addContentLine("Material: " .. (entry.material or ""), 20)
    elseif entry.kind == "kill_card" then
        addContentLine("Card shown to you on a kill.", 20)
    elseif entry.kind == "special_weapon" then
        addContentLine("Un solo uso: al equiparlo desde el inventario se consume y dura esta vida.", 20)
    elseif entry.kind == "permanent_weapon" then
        addContentLine("Perma SWEP: se añade a tu loadout permanentemente al comprarlo.", 20)
    elseif entry.kind == "title" then
        addContentLine("Mode: " .. (entry.mode or "solid"), 20)
    elseif entry.kind == "job" then
        local job = jobDef(entry.job_id)
        if job then addContentLine(string.format("Salary %s · Slots %s", UI.Money(job.salary or 0), (job.max or 0) == 0 and "unlimited" or tostring(job.max)), 20) end
    end

    local isKillCard = entry.kind == "kill_card" and entry.material ~= nil and entry.material ~= ""
    previewImage:SetVisible(isKillCard)
    previewModel:SetVisible(not isKillCard)
    if isKillCard then
        previewTitleEntry = nil
        previewTitle:SetText("")
        previewImage:SetMaterial(Material(entry.material))
    else
        local baseModel = nil
        if entry.kind == "weapon_skin" or entry.kind == "playermodel" or entry.kind == "job"
            or entry.kind == "special_weapon" or entry.kind == "permanent_weapon" then
            baseModel = entryModel(entry)
        else
            local pmEntry = equippedRow("playermodel")
            baseModel = pmEntry and pmEntry.entry and pmEntry.entry.model or LocalPlayer():GetModel()
        end
        previewModel:SetModel(baseModel or FALLBACK_MODEL)
        previewModel.framed = false
        frameModel(previewModel)
        if IsValid(previewModel.Entity) then
            previewModel.Entity:SetMaterial(entry.kind == "weapon_skin" and entry.material or "")
        end

        previewTitleEntry = nil
        if entry.kind == "title" then
            previewTitleEntry = entry
        else
            local titleRow = equippedRow("title")
            previewTitleEntry = titleRow and titleRow.entry or nil
        end
        previewTitle:SetText(previewTitleEntry and previewTitleEntry.text or "")

        local cosmetics = Core.Service("cosmetics")
        if cosmetics and entry.kind ~= "weapon_skin" then
            local bySlot = {}
            for _, row in ipairs(stateData.owned or {}) do
                if row.equipped and row.kind == "accessory" and row.entry then bySlot[row.entry.slot] = row.entry end
            end
            if entry.kind == "accessory" then bySlot[entry.slot] = entry end
            for _, accessory in pairs(bySlot) do
                local prop = cosmetics.CreateProp(accessory, false)
                if prop then
                    previewAccessories[#previewAccessories + 1] = accessory
                    previewProps[#previewProps + 1] = prop
                end
            end
            updatePreviewProps()
        end
    end

    local isPermanent = PERMANENT_KINDS[entry.kind] == true
    local canBuy = not (isPermanent and owned)
    if IsValid(buyButton) then
        buyButton:SetVisible(canBuy and entry.kind ~= "bundle")
        buyButton:SetText("Buy " .. tostring(entry.finalPrice or 0))
        buyButton:SetEnabled((stateData.balance or 0) >= (entry.finalPrice or 0))
        buyButton.DoClick = function() doPurchase(entry) end
    end

    if IsValid(soundButton) then
        local sound = entry.kind == "death_sound" and entry.sound or entry.kind == "finisher" and entry.sound or ""
        soundButton:SetVisible(sound ~= nil and sound ~= "")
        soundButton.DoClick = function()
            if sound and sound ~= "" then surface.PlaySound(sound) end
        end
    end

    actionButton:SetEnabled(true)
    if entry.kind == "bundle" then
        actionButton:SetText("Buy bundle")
        actionButton:SetEnabled((stateData.balance or 0) >= (entry.finalPrice or 0))
        actionButton.DoClick = function() doPurchase(entry) end
    elseif entry.kind == "case" then
        if owned and (owned.quantity or 0) > 0 then
            actionButton:SetText(string.format("Open case (x%d)", owned.quantity))
            actionButton.DoClick = function() doOpenCase(entry) end
        else
            actionButton:SetText("Buy case")
            actionButton:SetEnabled((stateData.balance or 0) >= (entry.finalPrice or 0))
            actionButton.DoClick = function() doPurchase(entry) end
        end
    elseif entry.kind == "special_weapon" then
        if owned and (owned.quantity or 0) > 0 then
            actionButton:SetText(string.format("Claim (x%d)", owned.quantity))
            actionButton.DoClick = function() doClaim(entry) end
        else
            actionButton:SetText("Not in stock")
            actionButton:SetEnabled(false)
        end
    elseif entry.kind == "job" then
        if owned then
            actionButton:SetText("Owned - see F4 Specials")
            actionButton:SetEnabled(false)
        else
            actionButton:SetText("Buy job")
            actionButton:SetEnabled((stateData.balance or 0) >= (entry.finalPrice or 0))
            actionButton.DoClick = function() doPurchase(entry) end
        end
    elseif EQUIPPABLE_KINDS[entry.kind] then
        if owned and owned.equipped then
            actionButton:SetText("Unequip")
            actionButton.DoClick = function() doEquip(entry, false) end
        elseif owned then
            actionButton:SetText("Equip")
            actionButton.DoClick = function() doEquip(entry, true) end
        else
            actionButton:SetText("Buy")
            actionButton:SetEnabled((stateData.balance or 0) >= (entry.finalPrice or 0))
            actionButton.DoClick = function() doPurchase(entry) end
        end
    elseif owned then
        actionButton:SetText("Owned")
        actionButton:SetEnabled(false)
    else
        actionButton:SetText("Buy")
        actionButton:SetEnabled((stateData.balance or 0) >= (entry.finalPrice or 0))
        actionButton.DoClick = function() doPurchase(entry) end
    end
end

selectEntry = function(entryId)
    selectedId = entryId
    for id, card in pairs(cardsById) do
        local entry = catalogById[id]
        if IsValid(card) and entry then refreshCard(card, entry) end
    end
    updatePreview()
end

selectTab = function(tabId)
    currentTab = tabId
    for id, button in pairs(navButtons) do
        if IsValid(button) then button.LifeRPActive = id == tabId end
    end
    local first = nil
    if tabId == "inventory" then
        local row = stateData.owned and stateData.owned[1] or nil
        first = row and row.entryId or nil
    else
        for _, entry in ipairs(stateData.entries or {}) do
            if entry.kind == tabId then first = entry.id break end
        end
    end
    applyFilters()
    if first then
        selectEntry(first)
    else
        selectedId = nil
        updatePreview()
    end
end

buildInventory = function()
    if not IsValid(invPanel) then return end
    local scrollPos = 0
    if IsValid(invScroll) then
        local bar = invScroll:GetVBar()
        if IsValid(bar) then scrollPos = bar:GetScroll() or 0 end
    end
    invPanel:Clear()
    invRows = {}
    local owned = stateData.owned or {}
    if #owned == 0 then
        UI.Empty(invPanel, "Nothing in your store inventory", "Buy something from the categories and it will be stored here.")
    end
    for _, row in ipairs(owned) do
        local entry = row.entry or { id = row.entryId, name = row.name, kind = row.kind, finalPrice = 0 }
        local itemRow = UI.ItemRow(invPanel)
        itemRow:SetTall(64)
        itemRow:SetLeadWidth(48)
        local model = entryModel(entry)
        if model then UI.ModelIcon(itemRow:GetLead(), model, 48) end
        local title = entry.name or row.name
        if not PERMANENT_KINDS[row.kind] then title = string.format("%s  x%d", title, row.quantity or 0) end
        itemRow:SetTitle(title)
        itemRow:SetDetail(kindLabel(row.kind) .. (row.equipped and " · Equipped" or ""))
        passClicks(itemRow:GetLead())
        passClicks(itemRow:GetBody())
        itemRow.OnMousePressed = function() selectEntry(row.entryId) end

        if EQUIPPABLE_KINDS[row.kind] then
            local button = UI.Button(itemRow, row.equipped and "Unequip" or "Equip", function()
                doEquip(entry, not row.equipped)
            end, row.equipped and nil or "primary")
            itemRow:AddAction(button, 104)
        elseif row.kind == "special_weapon" then
            local button = UI.Button(itemRow, "Claim", function() doClaim(entry) end, "primary")
            itemRow:AddAction(button, 104)
        elseif row.kind == "case" then
            local button = UI.Button(itemRow, "Open", function() doOpenCase(entry) end, "primary")
            itemRow:AddAction(button, 104)
        end

        invRows[row.entryId] = {
            panel = itemRow,
            searchText = string.lower((entry.name or row.name or "") .. " " .. kindLabel(row.kind)),
        }
    end
    invPanel:InvalidateLayout(true)
    if IsValid(invScroll) then
        local bar = invScroll:GetVBar()
        if IsValid(bar) and scrollPos > 0 then bar:SetScroll(scrollPos) end
    end
end

updateState = function(data)
    if type(data) ~= "table" then return end
    local catalogChanged = data.entries ~= nil and data.revision ~= stateData.revision
    stateData.balance = data.balance or 0
    stateData.streak = data.streak or 0
    stateData.lastDaily = data.lastDaily or ""
    if data.entries ~= nil then stateData.entries = data.entries end
    if data.owned ~= nil then stateData.owned = data.owned end
    if data.revision ~= nil then stateData.revision = data.revision end

    ownedById = {}
    for _, row in ipairs(stateData.owned or {}) do ownedById[row.entryId] = row end

    if IsValid(balanceLabel) then balanceLabel:SetText(string.format("Credits: %d", stateData.balance or 0)) end
    if IsValid(dailyLabel) then
        dailyLabel:SetText(string.format("Daily streak: %d · F6", stateData.streak or 0))
    end

    for _, nav in ipairs(NAV) do
        local button = navButtons[nav.id]
        if IsValid(button) then
            local count = 0
            if nav.id == "inventory" then
                count = #stateData.owned
            else
                for _, row in ipairs(stateData.owned or {}) do
                    if row.kind == nav.id then count = count + 1 end
                end
            end
            button:SetText(count > 0 and string.format("%s (%d)", nav.label, count) or nav.label)
        end
    end

    if catalogChanged then
        catalogById = {}
        for _, entry in ipairs(stateData.entries or {}) do catalogById[entry.id] = entry end
        rebuildRarityChoices()
        buildCards()
    else
        catalogById = {}
        for _, entry in ipairs(stateData.entries or {}) do catalogById[entry.id] = entry end
        for id, card in pairs(cardsById) do
            local entry = catalogById[id]
            if IsValid(card) and entry then refreshCard(card, entry) end
        end
    end

    buildInventory()
    applyFilters()
    updatePreview()
end

local function requestState()
    Core.Request("credits.state", {}, function(result)
        if not IsValid(UI.CreditsFrame) then return end
        if not result.ok then
            UI.Notify(errorMessage(result, "Could not load the credit shop."), "error")
            return
        end
        updateState(result.data)
        if not selectedId then
            if currentTab == "inventory" and stateData.owned and stateData.owned[1] then
                selectEntry(stateData.owned[1].entryId)
            else
                selectTab(currentTab)
            end
        end
    end)
end

local function openCredits()
    if IsValid(UI.CreditsFrame) then
        UI.CreditsFrame:MakePopup()
        requestState()
        return
    end
    if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end
    if IsValid(UI.InventoryFrame) then UI.InventoryFrame:Remove() end
    if IsValid(UI.WorkFrame) then UI.WorkFrame:Remove() end

    local frame = UI.Frame("Credit Shop", FRAME_W, FRAME_H)
    UI.CreditsFrame = frame
    frame.OnRemove = function(self)
        if UI.CreditsFrame == self then
            UI.CreditsFrame = nil
            cardsById = {}
            stateData.revision = -1
            clearPreviewProps()
        end
    end
    frame.OnKeyCodePressed = function(self, key)
        if key == KEY_F6 then self:Remove() end
    end

    local header = UI.Card(frame)
    header:Dock(TOP)
    header:SetTall(44)
    header:DockMargin(0, 0, 0, UI.Spacing.sm)
    balanceLabel = UI.Label(header, "Credits: 0", "LifeRP.Subtitle")
    balanceLabel:Dock(LEFT)
    balanceLabel:SetWide(240)
    dailyLabel = UI.Label(header, "Daily streak: 0 · F6", "LifeRP.Body", UI.Theme.muted)
    dailyLabel:Dock(FILL)

    local body = vgui.Create("DPanel", frame)
    body:Dock(FILL)
    body.Paint = function() end

    local navPanel = UI.Card(body)
    navPanel:Dock(LEFT)
    navPanel:SetWide(NAV_W)
    navPanel:DockMargin(0, 0, UI.Spacing.sm, 0)
    for _, nav in ipairs(NAV) do
        local button = UI.Button(navPanel, nav.label, function() selectTab(nav.id) end)
        button:Dock(TOP)
        button:SetTall(30)
        button:DockMargin(0, 0, 0, UI.Spacing.xs)
        button.LifeRPActive = nav.id == currentTab
        navButtons[nav.id] = button
    end

    local preview = UI.Card(body)
    preview:Dock(RIGHT)
    preview:SetWide(PREVIEW_W)
    preview:DockMargin(UI.Spacing.sm, 0, 0, 0)

    local actions = vgui.Create("DPanel", preview)
    actions:Dock(BOTTOM)
    actions:SetTall(36)
    actions:DockMargin(0, UI.Spacing.sm, 0, 0)
    actions.Paint = function() end
    buyButton = UI.Button(actions, "Buy", function() end, "primary")
    buyButton:Dock(RIGHT)
    buyButton:SetWide(110)
    actionButton = UI.Button(actions, "Select an item", function() end, "primary")
    actionButton:Dock(FILL)
    actionButton:DockMargin(0, 0, UI.Spacing.sm, 0)

    soundButton = UI.Button(preview, "Preview sound", function() end)
    soundButton:Dock(BOTTOM)
    soundButton:SetTall(28)
    soundButton:DockMargin(0, UI.Spacing.sm, 0, 0)
    soundButton:SetVisible(false)

    local previewHost = vgui.Create("DPanel", preview)
    previewHost:Dock(TOP)
    previewHost:SetTall(PREVIEW_MODEL_H)
    previewHost:DockMargin(0, 0, 0, UI.Spacing.sm)
    previewHost.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end

    previewImage = vgui.Create("DImage", previewHost)
    previewImage:Dock(FILL)
    previewImage:SetMouseInputEnabled(false)
    previewImage:SetVisible(false)

    previewModel = vgui.Create("DModelPanel", previewHost)
    previewModel:Dock(FILL)
    previewModel:SetMouseInputEnabled(false)
    previewModel:SetFOV(28)
    previewModel:SetAmbientLight(Color(80, 80, 80))
    previewModel:SetDirectionalLight(BOX_TOP, Color(255, 255, 255))
    previewModel.LayoutEntity = function() end
    previewModel.Think = function(self)
        if not self.framed and frameModel(self) then self.framed = true end
        updatePreviewProps()
    end

    previewTitle = UI.Label(previewHost, "", "LifeRP.Subtitle", UI.Theme.text)
    previewTitle:Dock(TOP)
    previewTitle:SetTall(24)
    previewTitle:SetContentAlignment(5)
    previewTitle.Think = function(self)
        if previewTitleEntry then
            local color = previewTitleEntry.mode == "rainbow"
                and HSVToColor((CurTime() * 0.12) % 1, 1, 1)
                or Color(previewTitleEntry.color[1] or 255, previewTitleEntry.color[2] or 255, previewTitleEntry.color[3] or 255)
            self:SetTextColor(color)
        end
    end

    previewName = UI.Label(preview, "Select an item", "LifeRP.Subtitle")
    previewName:Dock(TOP)
    previewName:SetTall(24)
    previewMeta = UI.Label(preview, "", "LifeRP.Small", UI.Theme.muted)
    previewMeta:Dock(TOP)
    previewMeta:SetTall(40)
    previewMeta:SetWrap(true)

    local contentsScroll = UI.Scroll(preview)
    contentsScroll:Dock(FILL)
    previewContents = UI.FillScroll(contentsScroll)

    local center = vgui.Create("DPanel", body)
    center:Dock(FILL)
    center.Paint = function() end

    searchEntry = UI.TextEntry(center)
    searchEntry:Dock(TOP)
    searchEntry:SetTall(32)
    searchEntry:DockMargin(0, 0, 0, UI.Spacing.sm)
    searchEntry:SetPlaceholderText("Search the credit shop")
    Shared.bindSearch(searchEntry, function() applyFilters() end)

    local filters = UI.Toolbar(center)
    filters:SetTall(36)
    rarityCombo = UI.ComboBox(filters)
    rarityCombo:SetWide(132)
    rarityCombo:AddChoice("All rarities", "")
    rarityCombo:SetValue("All rarities")
    rarityCombo.OnSelect = function(_, _, _, value)
        selectedRarity = value or ""
        applyFilters()
    end

    sortCombo = UI.ComboBox(filters)
    sortCombo:SetWide(140)
    sortCombo:AddChoice("Catalog order", "order")
    sortCombo:AddChoice("Price: low to high", "price_asc")
    sortCombo:AddChoice("Price: high to low", "price_desc")
    sortCombo:AddChoice("Name", "name")
    sortCombo:SetValue("Catalog order")
    sortCombo.OnSelect = function(_, _, _, value)
        selectedSort = value or "order"
        applyFilters()
    end

    slotCombo = UI.ComboBox(filters)
    slotCombo:SetWide(120)
    slotCombo:AddChoice("All slots", "")
    slotCombo:SetValue("All slots")
    for _, slot in ipairs({ "hat", "face", "neck", "back", "pet" }) do
        slotCombo:AddChoice(slot, slot)
    end
    slotCombo.OnSelect = function(_, _, _, value)
        selectedSlot = value or ""
        applyFilters()
    end

    local centerBody = vgui.Create("DPanel", center)
    centerBody:Dock(FILL)
    centerBody.Paint = function() end

    gridScroll = UI.Scroll(centerBody)
    gridScroll:Dock(FILL)
    gridPanel = vgui.Create("DPanel", gridScroll)
    gridScroll:AddItem(gridPanel)
    gridPanel:Dock(TOP)
    gridPanel.Paint = function() end
    gridPanel.PerformLayout = function(self) layoutGrid(self) end

    emptyPanel = vgui.Create("LifeRP.Empty", gridPanel)
    emptyPanel:SetEmpty("Nothing here", "Try another category, rarity or search.")
    emptyPanel:SetVisible(false)

    invScroll = UI.Scroll(centerBody)
    invScroll:Dock(FILL)
    invPanel = UI.FillScroll(invScroll)

    if type(UI.State.credits) == "table" then updateState(UI.State.credits) end
    requestState()
end

UI.OpenCredits = openCredits
UI.Menus.credits = function() openCredits() end

local function toggleCredits()
    if IsValid(UI.CreditsFrame) then
        UI.CreditsFrame:Remove()
    else
        openCredits()
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

-- =========================================================================================================
-- Registration
-- =========================================================================================================

CreditsMenu.Start(function()
    local f6Held = false
    CreditsMenu.Hook("Think", function()
        local held = input.IsKeyDown(KEY_F6)
        if held and not f6Held then toggleCredits() end
        f6Held = held
    end)

    concommand.Add("liferp_credits", toggleCredits)

    CreditsMenu.OnPush("credits.state", function(data)
        if type(data) ~= "table" then return end
        UI.State.credits = data
        if IsValid(UI.CreditsFrame) then updateState(data) end
    end)

    CreditsMenu.OnCleanup(function()
        if IsValid(UI.CreditsFrame) then UI.CreditsFrame:Remove() end
    end)
end)
