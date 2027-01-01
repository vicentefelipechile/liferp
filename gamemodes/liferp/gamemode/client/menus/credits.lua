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

local CARD_MIN_W = 138
local CARD_GAP = 8
local CARD_ICON_H = 84
local CARD_META_H = 20
local CARD_PAD_V = 16
local SCREEN_MARGIN = 32
local NAV_MIN_W = 160
local NAV_MAX_W = 190
local PREVIEW_MIN_W = 190
local PREVIEW_MAX_W = 340
local PREVIEW_MODEL_MIN_H = 110
local PREVIEW_MODEL_MAX_H = 280
local FALLBACK_MODEL = "models/player/Group01/male_07.mdl"

local NAV = {
    { id = "inventory", label = "Inventory" },
    { id = "playermodel", label = "Playermodels" },
    { id = "accessory", label = "Accessories" },
    { id = "weapon_skin", label = "Weapon Skins" },
    { id = "permanent_weapon", label = "Perma SWEP" },
    { id = "special_weapon", label = "Single-use" },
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
    weapon_skin = "Weapon skin", special_weapon = "Single-use SWEP",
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
local invOrder = {}
local invEmpty = nil
local navButtons = {}
local ownedSignature = nil

local currentTab = "inventory"
local selectedId = nil
local selectedRarity = ""
local selectedSort = "order"
local selectedSlot = ""

local balanceLabel, dailyLabel, searchEntry, rarityCombo, sortCombo, slotCombo
local gridScroll, gridPanel, emptyPanel, invScroll, invPanel
local previewCard, previewModel, previewImage, previewTitle, previewName, previewMeta, previewContents
local actionButton, buyButton, soundButton
local previewWidth = PREVIEW_MAX_W
local previewContentWidth = 220
local previewProps = {}
local previewAccessories = {}
local previewTitleEntry = nil
local previewTitleRaw = ""

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function exclusivityGroup(entry)
    if entry.kind ~= "permanent_weapon" then return nil end
    if entry.exclusive_group == nil or entry.exclusive_group == "" then return nil end
    return entry.exclusive_group
end

local function canEquipEntry(entry)
    if EQUIPPABLE_KINDS[entry.kind] then return true end
    return exclusivityGroup(entry) ~= nil
end

local function rarityColor(entry)
    return RARITY_COLORS[string.lower(entry.rarity)] or UI.Theme.panelAlt
end

local function kindLabel(kind)
    return KIND_LABELS[kind]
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
    if job.model and job.model ~= "" then return job.model end
    if job.models and job.models[1] then return job.models[1] end
    if JOB_MODELS[job.id] then return JOB_MODELS[job.id] end
    return LocalPlayer():GetModel()
end

local function entryModel(entry)
    if entry.model and entry.model ~= "" then return entry.model end
    if entry.kind == "weapon_skin" then
        for _, item in ipairs(LifeRP.Catalog.Items()) do
            if LifeRP.Catalog.WeaponClass(item) == entry.weapon_class then return item.model end
        end
        return FALLBACK_MODEL
    end
    if entry.kind == "special_weapon" or entry.kind == "permanent_weapon" then
        local item = itemDef(entry.item_id)
        return item.model
    end
    if entry.kind == "job" then
        local job = jobDef(entry.job_id)
        return job and jobModel(job) or nil
    end
    return nil
end

local function entryCaption(entry)
    if entry.kind == "title" then return entry.text end
    if entry.kind == "bundle" then return string.format("%d items", #entry.contents) end
    if entry.kind == "case" then return string.format("%d drops", #entry.drops) end
    return kindLabel(entry.kind)
end

local function titleColor(entry)
    return Color(entry.color[1], entry.color[2], entry.color[3])
end

local function ownedRow(entryId)
    return ownedById[entryId]
end

local function equippedRow(kind)
    for _, row in ipairs(stateData.owned) do
        if row.kind == kind and row.equipped then return row end
    end
    return nil
end

local function fallbackEntry(row)
    return {
        id = row.entryId,
        name = row.name,
        kind = row.kind,
        rarity = "common",
        price = 0,
        finalPrice = 0,
        promo_percent = 0,
        contentsResolved = {},
        dropsResolved = {},
    }
end

local function selectedEntry()
    if selectedId then
        if catalogById[selectedId] then return catalogById[selectedId] end
        local row = ownedRow(selectedId)
        if row then
            if row.entry then return row.entry end
            return fallbackEntry(row)
        end
    end
    return nil
end

local function priceText(entry)
    if entry.promo_percent > 0 then
        return string.format("%d credits (was %d)", entry.finalPrice, entry.price)
    end
    return string.format("%d credits", entry.finalPrice)
end

local function wrappedTextHeight(text, font, maxWidth)
    if text == nil or text == "" then return 0 end
    surface.SetFont(font)
    local lineHeight = draw.GetFontHeight(font)
    local width = math.max(20, maxWidth)
    local lines = 1
    local current = ""
    for word in string.gmatch(tostring(text), "%S+") do
        local candidate = current == "" and word or (current .. " " .. word)
        if current ~= "" and surface.GetTextSize(candidate) > width then
            lines = lines + 1
            current = word
        else
            current = candidate
        end
    end
    return math.max(lineHeight, lines * lineHeight)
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

local function clearPreviewProps()
    for _, ent in ipairs(previewProps) do
        if IsValid(ent) then ent:Remove() end
    end
    previewProps = {}
    previewAccessories = {}
end

local function updatePreviewProps()
    if not IsValid(previewModel) or not IsValid(previewModel.Entity) then return end
    local cosmetics = Core.Service("cosmetics")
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

local function refreshCard(card, entry)
    if not IsValid(card) then return end
    local owned = ownedRow(entry.id)
    local text = string.format("%s · %d credits", entry.rarity, entry.finalPrice)
    if owned then
        if PERMANENT_KINDS[entry.kind] then
            text = text .. (owned.equipped and " · Equipped" or " · Owned")
        else
            text = text .. string.format(" · Stored x%d", owned.quantity)
        end
    elseif entry.promo_percent > 0 then
        text = text .. string.format(" · -%d%%", entry.promo_percent)
    end
    card._metaRaw = text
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
    if width < 10 then
        local parent = panel:GetParent()
        width = IsValid(parent) and math.max(120, parent:GetWide() - 16) or 420
    end
    local cols = math.max(1, math.floor((width + CARD_GAP) / (CARD_MIN_W + CARD_GAP)))
    local cardW = math.floor((width - (cols - 1) * CARD_GAP) / cols)
    if cardW < 80 then cardW = width end
    local textWidth = math.max(40, cardW - 24)
    local maxNameH, maxDescH, maxMetaH = 20, 0, 20
    for _, card in ipairs(visible) do
        local entry = card._entry
        local nameH = math.max(20, wrappedTextHeight(entry.name, "LifeRP.Subtitle", textWidth) + 2)
        local metaH = math.max(18, wrappedTextHeight(card._metaRaw, "LifeRP.Small", textWidth))
        local descH = wrappedTextHeight(entry.description or "", "LifeRP.Body", textWidth)
        if nameH > maxNameH then maxNameH = nameH end
        if metaH > maxMetaH then maxMetaH = metaH end
        if descH > maxDescH then maxDescH = descH end
    end
    local cardH = CARD_PAD_V + CARD_ICON_H + maxNameH + maxMetaH + maxDescH + 4
    if #visible == 0 then cardH = 0 end
    for index, card in ipairs(visible) do
        local col = (index - 1) % cols
        local row = math.floor((index - 1) / cols)
        card:SetSize(cardW, cardH)
        card._name:SetTall(maxNameH)
        card._meta:SetText(card._metaRaw)
        card._meta:SetTall(maxMetaH)
        if IsValid(card._caption) then
            card._caption:SetText(UI.FitText(card._captionRaw, "LifeRP.Title", math.max(30, cardW - 24)))
        end
        card:SetPos(col * (cardW + CARD_GAP), row * (cardH + CARD_GAP))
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
    panel:SetTall(rows * (cardH + CARD_GAP))
end

local function sortedEntryIds()
    local ids = {}
    for _, entry in ipairs(stateData.entries) do ids[#ids + 1] = entry.id end
    table.sort(ids, function(a, b)
        local first, second = catalogById[a], catalogById[b]
        if selectedSort == "price_asc" then return first.finalPrice < second.finalPrice end
        if selectedSort == "price_desc" then return first.finalPrice > second.finalPrice end
        if selectedSort == "name" then return first.name < second.name end
        if first.sort ~= second.sort then return first.sort < second.sort end
        return first.name < second.name
    end)
    return ids
end

local function entryMatches(entry, query)
    if currentTab ~= "inventory" and entry.kind ~= currentTab then return false end
    if selectedRarity ~= "" and string.lower(entry.rarity) ~= selectedRarity then return false end
    if currentTab == "accessory" and selectedSlot ~= "" and entry.slot ~= selectedSlot then return false end
    if query == "" then return true end
    local hay = string.lower(entry.name .. " " .. (entry.description or "") .. " " .. entry.rarity .. " " .. kindLabel(entry.kind))
    return string.find(hay, query, 1, true) ~= nil
end

local function rebuildRarityChoices()
    rarityCombo:Clear()
    rarityCombo:AddChoice("All rarities", "")
    rarityCombo:SetValue("All rarities")
    selectedRarity = ""
    local seen = {}
    for _, entry in ipairs(stateData.entries) do
        local key = string.lower(entry.rarity)
        if not seen[key] then
            seen[key] = true
            rarityCombo:AddChoice(entry.rarity, key)
        end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function requestPurchase(entry, onDone)
    Core.Request("credits.purchase", { entryId = entry.id, requestId = UI.RequestId() }, function(result)
        if not result.ok then UI.Notify(result.error.message, "error") end
        onDone()
    end)
end

local function requestEquip(entry, equipIt, onDone)
    Core.Request(equipIt and "credits.equip" or "credits.unequip", { entryId = entry.id }, function(result)
        if not result.ok then UI.Notify(result.error.message, "error") end
        onDone()
    end)
end

local function requestClaim(entry, onDone)
    Core.Request("credits.claim", { entryId = entry.id }, function(result)
        if not result.ok then UI.Notify(result.error.message, "error") end
        onDone()
    end)
end

local function requestOpenCase(entry, onDone)
    Core.Request("credits.openCase", { entryId = entry.id, requestId = UI.RequestId() }, function(result)
        if not result.ok then UI.Notify(result.error.message, "error") end
        onDone()
    end)
end

local function updatePreviewActions(entry)
    if not IsValid(actionButton) then return end
    if not entry then
        actionButton:SetText("Nothing selected")
        actionButton:SetEnabled(false)
        actionButton.DoClick = function() end
        buyButton:SetVisible(false)
        return
    end

    local owned = ownedRow(entry.id)
    local price = entry.finalPrice
    local affordable = stateData.balance >= price

    local function beginAction()
        actionButton:SetEnabled(false)
        buyButton:SetEnabled(false)
    end

    local function setPrimary(text, enabled, click)
        actionButton:SetText(text)
        actionButton:SetEnabled(enabled)
        actionButton.DoClick = click or function() end
    end

    local function setSecondary(text, click)
        buyButton:SetVisible(true)
        buyButton:SetText(text)
        buyButton:SetEnabled(true)
        buyButton.DoClick = click
    end

    buyButton:SetVisible(false)
    buyButton:SetTone(nil)

    local function purchaseClick()
        beginAction()
        requestPurchase(entry, function()
            updatePreviewActions(selectedEntry())
        end)
    end

    if entry.kind == "bundle" then
        setPrimary("Buy bundle " .. price, affordable, purchaseClick)
    elseif entry.kind == "case" then
        if owned and owned.quantity > 0 then
            setPrimary(string.format("Open case (x%d)", owned.quantity), true, function()
                beginAction()
                requestOpenCase(entry, function()
                    updatePreviewActions(selectedEntry())
                end)
            end)
            setSecondary("Buy another " .. price, purchaseClick)
        else
            setPrimary("Buy case " .. price, affordable, purchaseClick)
        end
    elseif entry.kind == "special_weapon" then
        if owned and owned.quantity > 0 then
            setPrimary(string.format("Claim (x%d)", owned.quantity), true, function()
                beginAction()
                requestClaim(entry, function()
                    updatePreviewActions(selectedEntry())
                end)
            end)
            setSecondary("Buy another " .. price, purchaseClick)
        else
            setPrimary("Buy " .. price, affordable, purchaseClick)
        end
    elseif entry.kind == "job" then
        if owned then
            setPrimary("Owned - see F4 Specials", false)
        else
            setPrimary("Buy job " .. price, affordable, purchaseClick)
        end
    elseif canEquipEntry(entry) then
        if owned and owned.equipped then
            setPrimary("Unequip", true, function()
                beginAction()
                requestEquip(entry, false, function()
                    updatePreviewActions(selectedEntry())
                end)
            end)
        elseif owned then
            setPrimary("Equip", true, function()
                beginAction()
                requestEquip(entry, true, function()
                    updatePreviewActions(selectedEntry())
                end)
            end)
        else
            setPrimary("Buy " .. price, affordable, purchaseClick)
        end
    elseif owned then
        setPrimary("Owned", false)
    else
        setPrimary("Buy " .. price, affordable, purchaseClick)
    end
end

local function layoutPreviewText()
    if not IsValid(previewName) or not IsValid(previewMeta) then return end
    local textWidth = math.max(80, previewWidth - 24)
    previewContentWidth = math.max(80, textWidth - 14)
    previewName:SetTall(math.max(24, wrappedTextHeight(previewName:GetText(), "LifeRP.Subtitle", textWidth)))
    previewMeta:SetTall(math.max(20, wrappedTextHeight(previewMeta:GetText(), "LifeRP.Small", textWidth)))
    if IsValid(previewTitle) then
        previewTitle:SetText(UI.FitText(previewTitleRaw, "LifeRP.Subtitle", math.max(60, previewWidth - 16)))
    end
    if IsValid(previewContents) then
        for _, child in ipairs(previewContents:GetChildren()) do
            if child.GetText then
                child:SetTall(math.max(18, wrappedTextHeight(child:GetText(), "LifeRP.Body", previewContentWidth)))
            end
        end
    end
    if IsValid(previewCard) then previewCard:InvalidateLayout(true) end
end

local function addContentLine(text, tall)
    local label = UI.Label(previewContents, text, "LifeRP.Body", UI.Theme.muted)
    label:Dock(TOP)
    label:SetTall(tall or 20)
    return label
end

local function updatePreview()
    if not IsValid(previewModel) then return end
    clearPreviewProps()
    local entry = selectedEntry()
    local owned = entry and ownedRow(entry.id) or nil

    if not entry then
        previewName:SetText("Select an item")
        previewMeta:SetText("")
        previewContents:Clear()
        previewTitleEntry = nil
        previewTitleRaw = ""
        previewImage:SetVisible(false)
        previewModel:SetVisible(true)
        soundButton:SetVisible(false)
        layoutPreviewText()
        updatePreviewActions(nil)
        return
    end

    previewName:SetText(entry.name)
    local meta = string.format("%s · %s · %s", kindLabel(entry.kind), entry.rarity, priceText(entry))
    if owned then
        meta = meta .. string.format(" · Stored x%d%s", owned.quantity, owned.equipped and " · Equipped" or "")
    end
    if entry.kind == "accessory" then meta = meta .. " · Slot: " .. entry.slot end
    if entry.kind == "weapon_skin" then meta = meta .. " · Weapon: " .. entry.weapon_class end
    if entry.kind == "job" then meta = meta .. " · Job: " .. entry.job_id end
    previewMeta:SetText(meta)

    previewContents:Clear()
    if entry.description and entry.description ~= "" then addContentLine(entry.description, 36) end
    if entry.kind == "bundle" then
        addContentLine("Includes:", 20)
        for _, content in ipairs(entry.contentsResolved) do
            addContentLine(string.format("- %s x%d%s", content.name, content.quantity, content.owned and " (Owned)" or ""), 20)
        end
    elseif entry.kind == "case" then
        addContentLine("Possible drops:", 20)
        for _, drop in ipairs(entry.dropsResolved) do
            addContentLine(string.format("- %s x%d - %.1f%%%s", drop.name, drop.quantity, drop.percent, drop.owned and " (Owned)" or ""), 20)
        end
    elseif entry.kind == "accessory" then
        addContentLine("Slot: " .. entry.slot, 20)
        addContentLine("Bone: " .. (entry.bone ~= "" and entry.bone or entry.attachment), 20)
    elseif entry.kind == "weapon_skin" then
        addContentLine("Weapon: " .. entry.weapon_class, 20)
        addContentLine("Material: " .. entry.material, 20)
    elseif entry.kind == "finisher" then
        addContentLine("Gesture: " .. entry.gesture, 20)
        if entry.effect and entry.effect ~= "" then addContentLine("Effect: " .. entry.effect, 20) end
    elseif entry.kind == "death_sound" then
        addContentLine("Sound: " .. entry.sound, 20)
    elseif entry.kind == "trail" then
        addContentLine("Material: " .. entry.material, 20)
    elseif entry.kind == "kill_card" then
        addContentLine("Card shown to you on a kill.", 20)
    elseif entry.kind == "special_weapon" then
        addContentLine("Single use: claiming it consumes one charge and lasts for this life.", 20)
    elseif entry.kind == "permanent_weapon" then
        if exclusivityGroup(entry) then
            addContentLine("Exclusive loadout group: only the equipped item is active.", 20)
        else
            addContentLine("Perma SWEP: added to your permanent loadout after buying it.", 20)
        end
    elseif entry.kind == "title" then
        addContentLine("Mode: " .. entry.mode, 20)
    elseif entry.kind == "job" then
        local job = jobDef(entry.job_id)
        if job then addContentLine(string.format("Salary %s · Slots %s", UI.Money(job.salary), job.max == 0 and "unlimited" or tostring(job.max)), 20) end
    end
    layoutPreviewText()

    local isKillCard = entry.kind == "kill_card"
    previewImage:SetVisible(isKillCard)
    previewModel:SetVisible(not isKillCard)
    if isKillCard then
        previewTitleEntry = nil
        previewTitleRaw = ""
        layoutPreviewText()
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
        previewTitleRaw = previewTitleEntry and previewTitleEntry.text or ""

        local cosmetics = Core.Service("cosmetics")
        if entry.kind ~= "weapon_skin" then
            local bySlot = {}
            for _, row in ipairs(stateData.owned) do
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

    local sound = ""
    if entry.kind == "death_sound" then sound = entry.sound end
    if entry.kind == "finisher" then sound = entry.sound end
    soundButton:SetVisible(sound ~= "")
    soundButton.DoClick = function()
        if sound ~= "" then surface.PlaySound(sound) end
    end

    updatePreviewActions(entry)
end

local function selectEntry(entryId)
    selectedId = entryId
    for id, card in pairs(cardsById) do
        refreshCard(card, catalogById[id])
    end
    updatePreview()
end

local function applyFilters()
    if not IsValid(gridPanel) then return end
    local query = string.lower(searchEntry:GetValue())
    orderedCardIds = sortedEntryIds()
    for _, entryId in ipairs(orderedCardIds) do
        local card = cardsById[entryId]
        local entry = catalogById[entryId]
        card:SetVisible(entryMatches(entry, query))
    end
    gridPanel:InvalidateLayout(true)

    local inventory = currentTab == "inventory"
    gridScroll:SetVisible(not inventory)
    invScroll:SetVisible(inventory)
    slotCombo:SetVisible(currentTab == "accessory")
    if inventory then
        for entryId, rowData in pairs(invRows) do
            local visible = ownedRow(entryId) ~= nil and (query == "" or string.find(rowData.searchText, query, 1, true) ~= nil)
            rowData.panel:SetVisible(visible)
        end
    end
end

local function selectTab(tabId)
    currentTab = tabId
    for id, button in pairs(navButtons) do
        if IsValid(button) then button.LifeRPActive = id == tabId end
    end
    local first = nil
    if tabId == "inventory" then
        local row = stateData.owned[1]
        first = row and row.entryId or nil
    else
        for _, entry in ipairs(stateData.entries) do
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

local function createCard(entry)
    local card = UI.Card(gridPanel)
    card:SetSize(CARD_MIN_W, 180)
    card:SetAccent(rarityColor(entry))
    card._entry = entry

    local iconHost = vgui.Create("DPanel", card)
    iconHost:Dock(TOP)
    iconHost:SetTall(CARD_ICON_H)
    iconHost.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(rarityColor(entry))
        surface.DrawRect(0, h - 4, w, 4)
    end

    if entry.kind == "kill_card" then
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
            local caption = entryCaption(entry)
            local color = entry.kind == "title" and titleColor(entry) or UI.Theme.muted
            local label = UI.Label(iconHost, caption, "LifeRP.Title", color)
            label:Dock(FILL)
            label:SetContentAlignment(5)
            label:SetWrap(false)
            card._caption = label
            card._captionRaw = caption
        end
    end

    local name = UI.Label(card, entry.name, "LifeRP.Subtitle")
    name:Dock(TOP)
    name:SetTall(24)
    card._name = name

    local meta = UI.Label(card, "", "LifeRP.Small", UI.Theme.muted)
    meta:Dock(TOP)
    meta:SetTall(CARD_META_H)
    meta:SetWrap(true)
    card._meta = meta

    local detail = UI.Label(card, entry.description or "", "LifeRP.Body", UI.Theme.muted)
    detail:Dock(FILL)
    card._detail = detail

    passClicks(card)
    card.OnMousePressed = function() selectEntry(entry.id) end
    card:SetCursor("hand")
    refreshCard(card, entry)
    return card
end

local function buildCards()
    for _, card in pairs(cardsById) do
        if IsValid(card) then card:Remove() end
    end
    cardsById = {}
    catalogById = {}
    for _, entry in ipairs(stateData.entries) do
        catalogById[entry.id] = entry
        cardsById[entry.id] = createCard(entry)
    end
    applyFilters()
end

local function updateInventoryRow(rowData)
    local panel = rowData.panel
    local owned = ownedRow(rowData.entryId)
    if not IsValid(panel) or not owned then return end
    local entry = rowData.entry
    local title = entry.name
    if not PERMANENT_KINDS[rowData.kind] then
        title = string.format("%s  x%d", title, owned.quantity)
    end
    panel:SetTitle(title)
    panel:SetDetail(kindLabel(rowData.kind) .. (owned.equipped and " · Equipped" or ""))

    local button = rowData.button
    if not IsValid(button) then return end
    button:SetEnabled(true)
    if rowData.action == "equip" then
        if owned.equipped then
            button:SetText("Unequip")
            button:SetTone(nil)
        else
            button:SetText("Equip")
            button:SetTone("primary")
        end
        button.DoClick = function()
            button:SetEnabled(false)
            requestEquip(entry, not owned.equipped, function()
                if IsValid(button) then updateInventoryRow(rowData) end
            end)
        end
    elseif rowData.action == "claim" then
        button:SetText("Claim")
        button:SetTone("primary")
        button.DoClick = function()
            button:SetEnabled(false)
            requestClaim(entry, function()
                if IsValid(button) then updateInventoryRow(rowData) end
            end)
        end
    elseif rowData.action == "open" then
        button:SetText("Open")
        button:SetTone("primary")
        button.DoClick = function()
            button:SetEnabled(false)
            requestOpenCase(entry, function()
                if IsValid(button) then updateInventoryRow(rowData) end
            end)
        end
    end
end

local function createInventoryRow(rowData)
    local itemRow = UI.ItemRow(invPanel)
    itemRow:SetTall(64)
    itemRow:SetLeadWidth(48)
    local model = entryModel(rowData.entry)
    if model then UI.ModelIcon(itemRow:GetLead(), model, 48) end
    passClicks(itemRow:GetLead())
    passClicks(itemRow:GetBody())
    itemRow.OnMousePressed = function() selectEntry(rowData.entryId) end
    itemRow:SetCursor("hand")
    if rowData.action then
        local button = UI.Button(itemRow, "Equip", function() end)
        itemRow:AddAction(button, 104)
        rowData.button = button
    end
    rowData.panel = itemRow
    updateInventoryRow(rowData)
end

local function syncInventory(forceRebuild)
    if not IsValid(invPanel) then return end
    local owned = stateData.owned
    local sameOrder = not forceRebuild and #owned == #invOrder
    if sameOrder then
        for index, row in ipairs(owned) do
            if invOrder[index] ~= row.entryId then sameOrder = false break end
        end
    end

    if not sameOrder then
        local scrollPos = 0
        local bar = invScroll:GetVBar()
        if IsValid(bar) then scrollPos = bar:GetScroll() end
        for _, rowData in pairs(invRows) do
            if IsValid(rowData.panel) then rowData.panel:Remove() end
        end
        invRows = {}
        invOrder = {}
        for _, row in ipairs(owned) do
            local entry = row.entry
            if not entry then entry = fallbackEntry(row) end
            local action = nil
            if canEquipEntry(entry) then
                action = "equip"
            elseif entry.kind == "special_weapon" then
                action = "claim"
            elseif entry.kind == "case" then
                action = "open"
            end
            local rowData = {
                entryId = row.entryId,
                entry = entry,
                kind = row.kind,
                action = action,
                panel = nil,
                button = nil,
                searchText = string.lower(entry.name .. " " .. kindLabel(row.kind)),
            }
            invRows[row.entryId] = rowData
            invOrder[#invOrder + 1] = row.entryId
            createInventoryRow(rowData)
        end
        invEmpty:SetVisible(#owned == 0)
        invPanel:InvalidateLayout(true)
        if IsValid(bar) and scrollPos > 0 then bar:SetScroll(scrollPos) end
    else
        for _, row in ipairs(owned) do
            local rowData = invRows[row.entryId]
            rowData.kind = row.kind
            if row.entry then
                rowData.entry = row.entry
                rowData.searchText = string.lower(row.entry.name .. " " .. kindLabel(row.kind))
            end
            updateInventoryRow(rowData)
        end
        invEmpty:SetVisible(#owned == 0)
    end
end

local function updateNavCounts()
    for _, nav in ipairs(NAV) do
        local button = navButtons[nav.id]
        if IsValid(button) then
            local count = 0
            for _, row in ipairs(stateData.owned) do
                if nav.id == "inventory" or row.kind == nav.id then
                    count = count + (PERMANENT_KINDS[row.kind] and 1 or row.quantity)
                end
            end
            button:SetText(count > 0 and string.format("%s (%d)", nav.label, count) or nav.label)
        end
    end
end

local function ownedStateSignature(owned)
    local parts = {}
    for _, row in ipairs(owned) do
        parts[#parts + 1] = string.format("%s:%d:%s", row.entryId, row.quantity, row.equipped and "1" or "0")
    end
    return table.concat(parts, "|")
end

local function updateState(data)
    if type(data) ~= "table" then return end
    local catalogChanged = data.entries ~= nil and data.revision ~= stateData.revision
    if data.balance ~= nil then stateData.balance = data.balance end
    if data.streak ~= nil then stateData.streak = data.streak end
    if data.lastDaily ~= nil then stateData.lastDaily = data.lastDaily end
    if data.entries ~= nil then stateData.entries = data.entries end
    if data.owned ~= nil then stateData.owned = data.owned end
    if data.revision ~= nil then stateData.revision = data.revision end

    local signature = ownedStateSignature(stateData.owned)
    local ownedChanged = signature ~= ownedSignature
    ownedSignature = signature

    ownedById = {}
    for _, row in ipairs(stateData.owned) do ownedById[row.entryId] = row end

    balanceLabel:SetText(string.format("Credits: %d", stateData.balance))
    dailyLabel:SetText(string.format("Daily streak: %d · F6", stateData.streak))

    if catalogChanged then
        catalogById = {}
        for _, entry in ipairs(stateData.entries) do catalogById[entry.id] = entry end
        rebuildRarityChoices()
        buildCards()
    else
        catalogById = {}
        for _, entry in ipairs(stateData.entries) do catalogById[entry.id] = entry end
        for id, card in pairs(cardsById) do
            refreshCard(card, catalogById[id])
        end
    end

    if ownedChanged then
        updateNavCounts()
        syncInventory(catalogChanged)
    end

    if catalogChanged or ownedChanged then
        applyFilters()
        updatePreview()
    else
        updatePreviewActions(selectedEntry())
    end
end

local function requestState()
    Core.Request("credits.state", {}, function(result)
        if not IsValid(UI.CreditsFrame) then return end
        if not result.ok then
            UI.Notify(result.error.message, "error")
            return
        end
        updateState(result.data)
        if not selectedId then
            if currentTab == "inventory" and stateData.owned[1] then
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

    local frame = UI.Frame("Credit Shop", ScrW() - SCREEN_MARGIN, ScrH() - SCREEN_MARGIN)
    UI.CreditsFrame = frame
    frame.OnRemove = function(self)
        if UI.CreditsFrame == self then
            UI.CreditsFrame = nil
            cardsById = {}
            orderedCardIds = {}
            invRows = {}
            invOrder = {}
            invEmpty = nil
            navButtons = {}
            ownedSignature = nil
            stateData.revision = -1
            clearPreviewProps()
        end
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
    navPanel:SetWide(NAV_MAX_W)
    navPanel:DockMargin(0, 0, UI.Spacing.sm, 0)
    local navScroll = UI.Scroll(navPanel)
    navScroll:Dock(FILL)
    local navList = UI.FillScroll(navScroll)
    for _, nav in ipairs(NAV) do
        local button = UI.Button(navList, nav.label, function() selectTab(nav.id) end)
        button:SetTall(30)
        button:SetTooltip(nav.label)
        button.LifeRPActive = nav.id == currentTab
        navButtons[nav.id] = button
    end

    local preview = UI.Card(body)
    preview:Dock(RIGHT)
    preview:SetWide(PREVIEW_MAX_W)
    preview:DockMargin(UI.Spacing.sm, 0, 0, 0)
    previewCard = preview

    local actions = vgui.Create("DPanel", preview)
    actions:Dock(BOTTOM)
    actions:SetTall(36)
    actions:DockMargin(0, UI.Spacing.sm, 0, 0)
    actions.Paint = function() end
    buyButton = UI.Button(actions, "Buy", function() end)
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
    previewHost:SetTall(PREVIEW_MODEL_MIN_H)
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
                or titleColor(previewTitleEntry)
            self:SetTextColor(color)
        end
    end

    previewName = UI.Label(preview, "Select an item", "LifeRP.Subtitle")
    previewName:Dock(TOP)
    previewName:SetTall(24)
    previewMeta = UI.Label(preview, "", "LifeRP.Small", UI.Theme.muted)
    previewMeta:Dock(TOP)
    previewMeta:SetTall(20)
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
        selectedRarity = value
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
        selectedSort = value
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
        selectedSlot = value
        applyFilters()
    end
    slotCombo:SetVisible(currentTab == "accessory")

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
    invEmpty = UI.Empty(invPanel, "Nothing in your store inventory", "Buy something from the categories and it will be stored here.")

    local function layoutColumns(self)
        local width = self:GetWide()
        local height = self:GetTall()
        local compact = width < 760
        local navW = math.Clamp(math.floor(width * 0.15), compact and 116 or NAV_MIN_W, NAV_MAX_W)
        local previewW = math.Clamp(math.floor(width * 0.27), compact and 140 or PREVIEW_MIN_W, PREVIEW_MAX_W)
        navPanel:SetWide(navW)
        preview:SetWide(previewW)
        previewWidth = previewW
        balanceLabel:SetWide(math.Clamp(math.floor(width * 0.22), 120, 260))
        previewHost:SetTall(math.Clamp(math.floor(height * 0.30), PREVIEW_MODEL_MIN_H, PREVIEW_MODEL_MAX_H))
        rarityCombo:SetWide(math.Clamp(math.floor(width * 0.11), 76, 132))
        sortCombo:SetWide(math.Clamp(math.floor(width * 0.12), 84, 140))
        slotCombo:SetWide(math.Clamp(math.floor(width * 0.10), 76, 120))
        if IsValid(gridPanel) then gridPanel:InvalidateLayout(true) end
        layoutPreviewText()
    end
    layoutColumns(frame)
    local baseSizeChanged = frame.OnSizeChanged
    frame.OnSizeChanged = function(self, width, height)
        if baseSizeChanged then baseSizeChanged(self, width, height) end
        layoutColumns(self)
    end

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
