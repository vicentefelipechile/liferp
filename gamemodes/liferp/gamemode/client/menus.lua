-- =========================================================================================================
-- LifeRP / client/menus.lua
-- F4-style main menu: jobs, shop, properties, character, help and admin access.
-- Inventory is not an F4 tab anymore: /inventory and the pocket weapon open it fullscreen.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.UI = LifeRP.UI or {}

local Core = LifeRP.Core
local UI = LifeRP.UI

local function makeScrollContent(scroll, width, height)
    width = scroll.ContentWidth or width
    local content = vgui.Create("DPanel", scroll)
    content:SetSize(width, height)
    content.Paint = function() end
    scroll:AddItem(content)
    content:SetSize(width, height)
    return content
end

local function itemIndex()
    local index = {}
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do index[item.id] = item end
    return index
end

local function buildJobs(scroll)
    local jobs = LifeRP.Config.Get("jobs") or {}
    local currentJobId = UI.State.character and UI.State.character.jobId or (UI.State.job and UI.State.job.id)
    local content = makeScrollContent(scroll, 740, math.max(164, #jobs * 92 + 60))
    local width = content:GetWide()
    local search = UI.TextEntry(content)
    search:SetPos(4, 4)
    search:SetSize(width - 12, 34)
    search:SetPlaceholderText("Search professions...")
    search:SetUpdateOnType(true)
    local rows = {}
    local y = 48

    for _, job in ipairs(jobs) do
        local color = job.color or {}
        local accent = Color(color[1] or 160, color[2] or 160, color[3] or 160)
        local row = UI.Panel(content, 4, y, width - 12, 84)
        rows[#rows + 1] = { panel = row, text = string.lower(job.name .. " " .. (job.description or "")) }

        local swatch = UI.Panel(row, width - 170, 12, 24, 24)
        swatch.Paint = function(_, w, h)
            surface.SetDrawColor(accent)
            surface.DrawRect(0, 0, w, h)
        end
        local name = UI.Label(row, UI.FitText(job.name, "LifeRP.Subtitle", width - 200), "LifeRP.Subtitle", UI.Theme.text)
        name:SetPos(12, 6)
        name:SetSize(width - 200, 24)

        local details = UI.Label(row, string.format("Salary %s | Slots %s", UI.Money(job.salary or 0),
            tonumber(job.max) == 0 and "unlimited" or tostring(job.max)), "DermaDefault", UI.Theme.muted)
        details:SetPos(12, 30)
        details:SetSize(width - 48, 22)

        local description = UI.Label(row, job.description or "", "DermaDefault", UI.Theme.muted)
        description:SetPos(12, 54)
        description:SetSize(width - 40, 26)

        local join = UI.Button(row, currentJobId == job.id and "Current" or "Join", function()
            if currentJobId == job.id then return end
            Core.Request("jobs.assign", { jobId = job.id }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not join that job.", "error")
                    return
                end
                UI.Notify("You joined " .. job.name .. ".", "success")
                UI.OpenMain("jobs")
            end)
        end, "primary")
        join:SetPos(width - 134, 12)
        join:SetSize(104, 32)
        join:SetEnabled(currentJobId ~= job.id)

        y = y + 92
    end
    local empty = UI.EmptyState(content, "No matching jobs", "Try a different name or description.", width, 48)
    empty:SetVisible(#rows == 0)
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

local function buildShop(scroll)
    local offers = LifeRP.Config.Get("offers") or {}
    local items = itemIndex()
    local content = makeScrollContent(scroll, 740, math.max(164, #offers * 92 + 60))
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

local function buildProperties(scroll)
    local content = makeScrollContent(scroll, 740, 540)
    local width = content:GetWide()
    UI.PageHeading(content, "Properties", "Look at a door to buy it or change its lock. Use /access and /revokeaccess to manage access.", width)

    local actions = vgui.Create("DPanel", content)
    actions:SetPos(4, 90)
    actions:SetSize(width - 12, 42)
    actions.Paint = function() end

    local buy = UI.Button(actions, "Buy looked door", function()
        Core.Request("properties.buy", { requestId = UI.RequestId() }, function(result)
            if not result.ok then
                UI.Notify(result.error.message or "Could not buy the door.", "error")
                return
            end
            UI.Notify("Door purchased.", "success")
            UI.OpenMain("properties")
        end)
    end)
    buy:SetPos(0, 4)
    buy:SetSize(150, 30)

    local lock = UI.Button(actions, "Toggle lock", function()
        Core.Request("properties.toggleLock", { requestId = UI.RequestId() }, function(result)
            if not result.ok then
                UI.Notify(result.error.message or "Could not change the lock.", "error")
                return
            end
            UI.Notify(result.data.locked and "Door locked." or "Door unlocked.", "success")
            UI.OpenMain("properties")
        end)
    end)
    lock:SetPos(160, 4)
    lock:SetSize(120, 30)

    local refresh = UI.Button(actions, "Refresh list", function() UI.OpenMain("properties") end)
    refresh:SetPos(290, 4)
    refresh:SetSize(120, 30)

    local list = UI.CreateScroll(content)
    list:SetPos(4, 148)
    list:SetSize(width - 12, 360)
    local loading = UI.Label(list, "Loading your properties...", "LifeRP.Body", UI.Theme.muted)
    loading:SetPos(8, 12)
    loading:SetSize(width - 40, 28)

    Core.Request("properties.list", {}, function(result)
        if not IsValid(list) then return end
        loading:Remove()
        if not result.ok then
            local label = UI.Label(list, result.error.message or "Could not load properties.", "DermaDefault", UI.Theme.danger)
            label:SetPos(8, 8)
            label:SetSize(width - 40, 48)
            return
        end
        if #result.data == 0 then
            UI.EmptyState(list, "No properties", "This account does not own any doors.", width - 12, 0)
            return
        end
        local y = 0
        for _, property in ipairs(result.data) do
            local row = vgui.Create("DPanel")
            list:AddItem(row)
            row:SetPos(0, y)
            row:SetSize(width - 28, 66)
            row.Paint = function(self, w, h)
                surface.SetDrawColor(UI.Theme.panelAlt)
                surface.DrawRect(0, 0, w, h)
                surface.SetDrawColor(UI.Theme.border)
                surface.DrawOutlinedRect(0, 0, w, h, 1)
            end
            local label = UI.Label(row, string.format("%s | %s | %s | %d access", property.map, property.entityKey,
                property.locked and "locked" or "unlocked", property.accessCount), "DermaDefault", UI.Theme.text)
            label:SetPos(10, 14)
            label:SetSize(width - 56, 44)
            y = y + 74
        end
    end)
end

local function buildHelp(scroll)
    local content = makeScrollContent(scroll, 740, 460)
    local width = content:GetWide()
    UI.PageHeading(content, "Help", "Server rules, controls and commands.", width)
    local motd = LifeRP.Config.Get("general.motd") or ""
    local rules = UI.ReadOnlyText(content, motd)
    rules:SetPos(8, 90)
    rules:SetSize(width - 24, 100)
    local controlsY = 114 + rules:GetTall()

    local controls = UI.ReadOnlyText(content,
        "F1: help   F2: characters   F4: main menu   Console: liferp_admin (permission required)\n"
            .. "Pocket (slot 2): left-click pockets the aimed item and opens the inventory, R toggles it. /inventory also opens it (pocket weapon required)\n"
            .. "HUD style (console): liferp_hud_style neutral / synthwave / tactical / arctic\n"
            .. "Chat: /help, /ooc, /me, /job, /police, /buy, /door, /access, /revokeaccess, /properties, /arrest, /release, /heal")
    controls:SetPos(8, controlsY)
    controls:SetSize(width - 24, 100)
    local commandsY = controlsY + controls:GetTall() + 24

    local commandsLabel = UI.Label(content, "Commands", "LifeRP.Subtitle", UI.Theme.accent)
    commandsLabel:SetPos(8, commandsY)
    commandsLabel:SetSize(300, 24)

    local y = commandsY + 38
    content:SetTall(y + 40)
    Core.Request("chat.commands", {}, function(result)
        if not IsValid(content) then return end
        if not result.ok then
            UI.EmptyState(content, "Commands unavailable", result.error.message or "Try opening help again.", width, y)
            content:SetTall(y + 150)
            return
        end
        for _, command in ipairs(result.data) do
            local row = UI.Panel(content, 8, y, width - 24, 44)
            local label = UI.Label(row, "/" .. command.name .. " - " .. command.help, "DermaDefault", UI.Theme.muted)
            label:SetPos(8, 4)
            label:SetSize(width - 40, 36)
            y = y + 48
        end
        content:SetTall(y + 12)
    end)
end

local function createSheet(sheet, title, icon)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet(title, scroll, icon)
    return scroll
end

function UI.OpenMain(initialTab)
    -- Inventory lives outside F4 now: /inventory and the pocket weapon only.
    if initialTab == "inventory" then
        if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end
        if UI.OpenInventory then UI.OpenInventory() end
        return
    end
    if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end

    local frame = UI.CreateFrame(LifeRP.Config.Get("general.server_name") or "LifeRP", 920, 660)
    UI.MainFrame = frame
    frame.OnRemove = function(self)
        if UI.MainFrame == self then UI.MainFrame = nil end
    end

    local status = UI.Panel(frame, 12, frame:GetTall() - 40, frame:GetWide() - 24, 28)
    local identity = UI.Label(status, "", "LifeRP.Body", UI.Theme.muted)
    identity:SetPos(8, 4)
    identity:SetSize(status:GetWide() - 16, 20)
    identity.Think = function(self)
        local character = UI.State.character
        self:SetText((character and character.name or "No character selected") .. " | "
            .. UI.Money(UI.State.balance or 0) .. " | F1 Help - F2 Characters - F4 Menu")
    end

    local sheet = UI.CreateTabs(frame, frame:GetWide() - 24, frame:GetTall() - 92)
    sheet:SetPos(12, 40)
    local building = true
    sheet.OnTabChanged = function(tab)
        if building then return end
        for _, item in ipairs(sheet.Items) do
            if item.Tab == tab then
                UI.CurrentMainTab = string.lower(item.Name)
            end
        end
    end

    local jobs = createSheet(sheet, "Jobs", "icon16/briefcase.png")
    buildJobs(jobs)

    local shop = createSheet(sheet, "Shop", "icon16/cart.png")
    buildShop(shop)

    local properties = createSheet(sheet, "Properties", "icon16/house.png")
    buildProperties(properties)

    local character = createSheet(sheet, "Character", "icon16/user.png")
    UI.PageHeading(character, "Character", "Select or create a character.", sheet.ContentWidth - 16)
    UI.EmptyState(character, UI.State.character and UI.State.character.name or "No character selected",
        UI.State.character and (UI.State.character.jobName or "Citizen") or "Create a character to play.", sheet.ContentWidth - 16)
    local openCharacter = UI.Button(character, "Open character menu", function() UI.OpenCharacters() end)
    openCharacter:SetPos(12, 196)
    openCharacter:SetSize(180, 32)

    local help = createSheet(sheet, "Help", "icon16/help.png")
    buildHelp(help)

    local admin = createSheet(sheet, "Admin", "icon16/wrench.png")
    UI.PageHeading(admin, "Administration", "Access requires CAMI permissions.", sheet.ContentWidth - 16)
    UI.EmptyState(admin, "Available tools", "Configuration, modules, revision history, audit and maintenance.", sheet.ContentWidth - 16)
    local openAdmin = UI.Button(admin, "Open admin panel", function() UI.OpenAdminPanel() end)
    openAdmin:SetPos(12, 196)
    openAdmin:SetSize(180, 32)

    UI.CurrentMainTab = initialTab or "jobs"
    building = false

    local wanted = UI.CurrentMainTab
    for _, tab in ipairs(sheet.Items or {}) do
        if tab.Name and string.lower(tab.Name) == string.lower(wanted) then
            pcall(sheet.SetActiveTab, sheet, tab.Tab)
            break
        end
    end
end
