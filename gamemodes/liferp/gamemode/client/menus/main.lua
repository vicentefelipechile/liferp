-- =========================================================================================================
-- LifeRP / client/menus/main.lua
-- F4 main menu frame: Jobs, Shop, Properties, Character, Help and Admin.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Main = LifeRP.Core.Extend("menus").To("main")
local Shared = Main.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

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
    frame.OnKeyCodePressed = function(self, key)
        if key == KEY_F1 then
            if UI.CurrentMainTab == "help" then UI.Close(self) else UI.OpenMain("help") end
            return
        elseif key == KEY_F4 then
            UI.Close(self)
            return
        elseif key == KEY_F2 then
            UI.Close(self)
            if UI.OpenCharacters then UI.OpenCharacters() end
            return
        end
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

    local jobs = Shared.createSheet(sheet, "Jobs", "icon16/briefcase.png")
    Shared.buildJobs(jobs)

    local shop = Shared.createSheet(sheet, "Shop", "icon16/cart.png")
    Shared.buildShop(shop)

    local properties = Shared.createSheet(sheet, "Properties", "icon16/house.png")
    Shared.buildProperties(properties)

    local character = Shared.createSheet(sheet, "Character", "icon16/user.png")
    UI.PageHeading(character, "Character", "Select or create a character.", sheet.ContentWidth - 16)
    UI.EmptyState(character, UI.State.character and UI.State.character.name or "No character selected",
        UI.State.character and (UI.State.character.jobName or "Citizen") or "Create a character to play.", sheet.ContentWidth - 16)
    local openCharacter = UI.Button(character, "Open character menu", function() UI.OpenCharacters() end)
    openCharacter:SetPos(12, 196)
    openCharacter:SetSize(180, 32)

    local help = Shared.createSheet(sheet, "Help", "icon16/help.png")
    Shared.buildHelp(help)

    local admin = Shared.createSheet(sheet, "Admin", "icon16/wrench.png")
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

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Main.Start(function(ctx)
end)
