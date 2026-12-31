-- =========================================================================================================
-- LifeRP / client/menus/main.lua
-- F4 main menu frame: player sidebar with Dashboard, Jobs, Shop, Character, Help and Admin.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Main = LifeRP.Core.Extend("menus").To("main")
local Shared = Main.Category().Shared

local TAB_COOKIE = "liferp.f4.tab"
local DEFAULT_PAGE = "dashboard"
local FRAME_WIDTH = 1180
local FRAME_HEIGHT = 700
local SIDEBAR_W = 232
local PLAYER_CARD_H = 88
local NAV_ITEM_H = 54
local SETTINGS_BUTTON_H = 34

local pages = {}
local navButtons = {}
local currentPageId = nil
local settingsMode = false
local navHost = nil
local navScrollHost = nil
local settingsHost = nil
local licenseButton = nil
local playerNameLabel, playerJobLabel, playerMoneyLabel, playerAvatar

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function jobColorOf(jobId)
    for _, job in ipairs(LifeRP.Config.Get("jobs") or {}) do
        if job.id == jobId and type(job.color) == "table" then
            return Color(job.color[1] or 160, job.color[2] or 160, job.color[3] or 160)
        end
    end
    return UI.Theme.muted
end

local function lastPageId()
    return UI.CurrentMainTab or cookie.GetString(TAB_COOKIE, DEFAULT_PAGE)
end

local function selectPage(pageId)
    if not IsValid(UI.MainFrame) then return end
    local page = nil
    for _, entry in ipairs(pages) do
        if entry.id == pageId then
            page = entry
            break
        end
    end
    if not page then
        for _, entry in ipairs(pages) do
            if entry.id == DEFAULT_PAGE then
                page = entry
                pageId = DEFAULT_PAGE
                break
            end
        end
    end
    if not page then return end
    currentPageId = pageId
    UI.CurrentMainTab = pageId
    cookie.Set(TAB_COOKIE, pageId)
    settingsMode = false
    if IsValid(navHost) then navHost:SetVisible(true) end
    if IsValid(settingsHost) then settingsHost:SetVisible(false) end
    for id, entry in ipairs(pages) do
        local active = entry.id == pageId
        if IsValid(entry.panel) then entry.panel:SetVisible(active) end
        if IsValid(entry.button) then entry.button.LifeRPActive = active end
    end
    if not page.built then
        page.built = true
        local ok, err = pcall(page.build, page.panel)
        if not ok then
            print("[LifeRP][F4] Page failed to load: " .. tostring(err))
            UI.Notify("Page failed to load: " .. tostring(err), "error")
        end
    elseif page.onShow then
        page.onShow()
    end
end

local function toggleSettings()
    settingsMode = not settingsMode
    if IsValid(navScrollHost) then navScrollHost:SetVisible(not settingsMode) end
    if IsValid(navHost) then navHost:SetVisible(not settingsMode) end
    if IsValid(settingsHost) then settingsHost:SetVisible(settingsMode) end
end

local function closeAnd(action)
    if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end
    if action then action() end
end

local function addNavButton(parent, pageId, title, subtitle, icon)
    local button = vgui.Create("LifeRP.Button", parent)
    button:Dock(TOP)
    button:SetTall(NAV_ITEM_H)
    button:DockMargin(0, 0, 0, UI.Spacing.xs)
    button.LifeRPActive = false
    local material = Material(icon)
    button.Paint = function(self, w, h)
        local active = self.LifeRPActive == true
        local fill = active and UI.Theme.accentDark or (self:IsHovered() and UI.Theme.panelAlt or nil)
        if fill then
            surface.SetDrawColor(fill)
            surface.DrawRect(0, 0, w, h)
        end
        if active then
            surface.SetDrawColor(UI.Theme.accent)
            surface.DrawRect(0, 0, 3, h)
        end
        surface.SetDrawColor(UI.Theme.text)
        surface.SetMaterial(material)
        surface.DrawTexturedRect(10, math.floor((h - 20) / 2), 20, 20)
        local textWidth = math.max(24, w - 44)
        draw.SimpleText(UI.FitText(title or "", "LifeRP.Subtitle", textWidth), "LifeRP.Subtitle",
            40, math.floor(h / 2) - 10, UI.Theme.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        if subtitle and subtitle ~= "" then
            draw.SimpleText(UI.FitText(subtitle, "LifeRP.Small", textWidth), "LifeRP.Small",
                40, math.floor(h / 2) + 12, UI.Theme.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
        return true
    end
    if pageId then
        button.DoClick = function() selectPage(pageId) end
        navButtons[pageId] = button
    end
    return button
end

local function addSettingsButton(parent, text, callback, tone)
    local button = UI.Button(parent, text, callback, tone)
    button:Dock(TOP)
    button:SetTall(SETTINGS_BUTTON_H)
    button:DockMargin(0, 0, 0, UI.Spacing.xs)
    return button
end

local function registerPage(id, buildFn, onShow)
    local host = UI.MainFrame:GetContent()
    local panel = vgui.Create("DPanel", host)
    panel:Dock(FILL)
    panel.Paint = function() end
    panel:SetVisible(false)
    local entry = { id = id, panel = panel, build = buildFn, onShow = onShow, built = false }
    pages[#pages + 1] = entry
    return entry
end

local function pageEntry(pageId)
    for _, entry in ipairs(pages) do
        if entry.id == pageId then return entry end
    end
    return nil
end

local function refreshPlayerCard()
    local character = UI.State.character
    if IsValid(playerNameLabel) then
        local width = playerNameLabel:GetWide()
        if width <= 0 then width = 110 end
        playerNameLabel:SetText(UI.FitText(character and character.name or "No character", "LifeRP.Subtitle", width))
    end
    if IsValid(playerJobLabel) then
        local jobId = character and character.jobId or nil
        local text = character and (character.jobName or jobId or "") or "Select a character"
        if character and character.title and character.title ~= "" then
            text = text .. " - " .. character.title
        end
        local width = playerJobLabel:GetWide()
        if width <= 0 then width = 110 end
        playerJobLabel:SetText(UI.FitText(text, "LifeRP.Small", width))
        playerJobLabel:SetTextColor(jobId and jobColorOf(jobId) or UI.Theme.muted)
    end
    if IsValid(playerMoneyLabel) then
        local cash = tonumber(UI.State.cash or UI.State.balance) or 0
        local bank = tonumber(UI.State.bank) or 0
        local width = playerMoneyLabel:GetWide()
        if width <= 0 then width = 110 end
        playerMoneyLabel:SetText(UI.FitText(UI.Money(cash) .. "  ·  Bank " .. UI.Money(bank), "LifeRP.Small", width))
    end
    if IsValid(licenseButton) then
        local license = character and character.license or nil
        licenseButton:SetText("Gun License: " .. (license == "active" and "Active" or license == "requested" and "Requested" or "None"))
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.OpenMain(initialTab)
    if initialTab == "inventory" then
        if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end
        UI.OpenInventory()
        return
    end
    if initialTab == "characters" then initialTab = "character" end
    if initialTab == "" then initialTab = nil end

    if IsValid(UI.MainFrame) then
        UI.MainFrame:MakePopup()
        selectPage(initialTab or lastPageId())
        return
    end

    pages = {}
    navButtons = {}
    currentPageId = nil
    settingsMode = false

    local frame = UI.Frame(LifeRP.Config.Get("general.server_name"), FRAME_WIDTH, FRAME_HEIGHT)
    UI.MainFrame = frame
    frame.OnRemove = function(self)
        if UI.MainFrame == self then
            UI.MainFrame = nil
            pages = {}
            navButtons = {}
            currentPageId = nil
            navHost = nil
            navScrollHost = nil
            settingsHost = nil
            licenseButton = nil
            playerNameLabel, playerJobLabel, playerMoneyLabel, playerAvatar = nil, nil, nil, nil
        end
    end
    frame.OnKeyCodePressed = function(self, key)
        if key == KEY_F1 then
            if currentPageId == "help" then UI.Close(self) else selectPage("help") end
            return
        elseif key == KEY_F4 then
            UI.Close(self)
            return
        elseif key == KEY_F2 then
            selectPage("character")
            return
        end
    end

    local sidebar = UI.Card(frame)
    sidebar:Dock(LEFT)
    sidebar:SetWide(SIDEBAR_W)
    sidebar:DockMargin(0, 0, UI.Spacing.sm, 0)

    local playerCard = vgui.Create("DPanel", sidebar)
    playerCard:Dock(TOP)
    playerCard:SetTall(PLAYER_CARD_H)
    playerCard:DockMargin(0, 0, 0, UI.Spacing.sm)
    playerCard.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end

    playerAvatar = vgui.Create("AvatarImage", playerCard)
    playerAvatar:Dock(LEFT)
    playerAvatar:SetSize(48, 48)
    playerAvatar:DockMargin(UI.Spacing.sm, 20, UI.Spacing.sm, 20)
    playerAvatar:SetMouseInputEnabled(false)
    if IsValid(LocalPlayer()) then playerAvatar:SetPlayer(LocalPlayer()) end

    local gear = vgui.Create("DImageButton", playerCard)
    gear:Dock(RIGHT)
    gear:SetWide(22)
    gear:DockMargin(UI.Spacing.xs, 33, UI.Spacing.xs, 33)
    gear:SetImage("icon16/cog.png")
    gear:SetTooltip("Settings")
    gear.DoClick = toggleSettings

    local labels = vgui.Create("DPanel", playerCard)
    labels:Dock(FILL)
    labels.Paint = function() end
    playerNameLabel = UI.Label(labels, "No character", "LifeRP.Subtitle")
    playerNameLabel:Dock(TOP)
    playerNameLabel:SetTall(24)
    playerNameLabel:SetWrap(false)
    playerNameLabel:DockMargin(0, 4, 0, 0)
    playerNameLabel:SetMouseInputEnabled(false)
    playerJobLabel = UI.Label(labels, "", "LifeRP.Small", UI.Theme.muted)
    playerJobLabel:Dock(TOP)
    playerJobLabel:SetTall(20)
    playerJobLabel:SetWrap(false)
    playerJobLabel:SetMouseInputEnabled(false)
    playerMoneyLabel = UI.Label(labels, "", "LifeRP.Small", UI.Theme.good)
    playerMoneyLabel:Dock(TOP)
    playerMoneyLabel:SetTall(20)
    playerMoneyLabel:SetWrap(false)
    playerMoneyLabel:SetMouseInputEnabled(false)
    playerCard.Think = refreshPlayerCard

    local navScroll = UI.Scroll(sidebar)
    navScroll:Dock(FILL)
    navScroll:DockMargin(0, UI.Spacing.xs, 0, 0)
    navScrollHost = navScroll
    navHost = UI.FillScroll(navScroll)

    settingsHost = vgui.Create("DPanel", sidebar)
    settingsHost:Dock(FILL)
    settingsHost.Paint = function() end
    settingsHost:DockMargin(0, UI.Spacing.xs, 0, 0)
    settingsHost:SetVisible(false)

    local settingsTitle = UI.Label(settingsHost, "General", "LifeRP.Subtitle")
    settingsTitle:Dock(TOP)
    settingsTitle:SetTall(24)
    settingsTitle:DockMargin(0, 0, 0, UI.Spacing.sm)

    addSettingsButton(settingsHost, "Drop Money", function() Shared.OpenDropMoneyDialog() end)
    addSettingsButton(settingsHost, "Give Money", function()
        closeAnd(function() UI.OpenWorkPanel("pay", {}) end)
    end)
    addSettingsButton(settingsHost, "Change Name", function() Shared.OpenRenameDialog() end)
    addSettingsButton(settingsHost, "Change Job Title", function() Shared.OpenJobTitleDialog() end)
    licenseButton = addSettingsButton(settingsHost, "Gun License: None", function()
        local license = UI.State.character and UI.State.character.license or nil
        if license == "active" then
            UI.Notify("You already have an active gun license.", "success")
            return
        end
        Core.Request("players.requestLicense", {}, function(result)
            if result.ok then
                UI.Notify("Gun license requested. Police were notified.", "success")
                refreshPlayerCard()
            else
                UI.Notify(result.error and result.error.message or "Could not request a gun license.", "error")
            end
        end)
    end)
    addSettingsButton(settingsHost, "Drop Weapon", function()
        Core.Request("inventory.dropActive", { requestId = UI.RequestId() }, function(result)
            if result.ok then
                UI.Notify("Weapon dropped.", "success")
            else
                UI.Notify(result.error and result.error.message or "Could not drop that weapon.", "error")
            end
        end)
    end, "danger")
    addSettingsButton(settingsHost, "Credit Shop", function()
        closeAnd(function() UI.Open("credits") end)
    end)
    addSettingsButton(settingsHost, "Inventory", function()
        closeAnd(function() UI.ToggleInventory() end)
    end)

    local dashboardEntry = registerPage("dashboard", Shared.buildDashboard, Shared.RefreshDashboard)
    dashboardEntry.button = addNavButton(navHost, "dashboard", "Dashboard", "Server stats & more", "icon16/application_view_tile.png")

    local jobsEntry = registerPage("jobs", Shared.buildJobs)
    jobsEntry.button = addNavButton(navHost, "jobs", "Jobs", "Get a career!", "icon16/user_suit.png")

    for _, category in ipairs(LifeRP.Catalog.Categories()) do
        if LifeRP.Catalog.CategoryEnabled(category.id) then
            local pageId = category.id
            local entry = registerPage(pageId, function(page) Shared.buildShop(page, category.id) end)
            entry.button = addNavButton(navHost, pageId, category.title, category.subtitle, category.icon)
        end
    end

    local characterEntry = registerPage("character", Shared.buildCharacters)
    characterEntry.button = addNavButton(navHost, "character", "Character", "Your characters", "icon16/book.png")

    local helpEntry = registerPage("help", function(page)
        local scroll = UI.Scroll(page)
        scroll:Dock(FILL)
        Shared.buildHelp(scroll)
    end)
    helpEntry.button = addNavButton(navHost, "help", "Help", "Commands & guide", "icon16/help.png")

    local adminButton = addNavButton(navHost, nil, "Admin", "Server administration", "icon16/cog.png")
    adminButton.DoClick = function()
        closeAnd(function() UI.OpenAdminPanel() end)
    end

    selectPage(initialTab or lastPageId())
    refreshPlayerCard()
end

UI.SelectMainPage = function(pageId)
    if IsValid(UI.MainFrame) then
        selectPage(pageId)
    else
        UI.OpenMain(pageId)
    end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Main.Start(function(ctx)
end)
