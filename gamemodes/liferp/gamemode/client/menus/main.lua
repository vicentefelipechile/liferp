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
        UI.OpenInventory()
        return
    end
    if IsValid(UI.MainFrame) and UI.MainSheet then
        UI.MainFrame:MakePopup()
        local wanted = initialTab or UI.CurrentMainTab or "jobs"
        UI.CurrentMainTab = wanted
        for _, tab in ipairs(UI.MainSheet.Items) do
            if tab.Name and string.lower(tab.Name) == string.lower(wanted) then
                UI.MainSheet:SetActiveTab(tab.Name)
                break
            end
        end
        return
    end
    if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end

    local frame = UI.Frame(LifeRP.Config.Get("general.server_name"), 920, 660)
    UI.MainFrame = frame
    frame.OnRemove = function(self)
        if UI.MainFrame == self then
            UI.MainFrame = nil
            UI.MainSheet = nil
        end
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
            UI.OpenCharacters(true)
            return
        end
    end

    local status = UI.Card(frame)
    status:Dock(BOTTOM)
    status:SetTall(28)
    status:DockMargin(0, UI.Spacing.sm, 0, 0)
    local identity = UI.Label(status, "", "LifeRP.Body", UI.Theme.muted)
    identity:Dock(FILL)
    identity.Think = function(self)
        local character = UI.State.character
        self:SetText((character and character.name or "No character selected") .. " | "
            .. UI.Money(UI.State.balance or 0) .. " | F1 Help - F2 Characters - F4 Menu")
    end

    local sheet = UI.Tabs(frame)
    UI.MainSheet = sheet
    sheet:Dock(FILL)
    local building = true
    sheet.OnTabChanged = function(tab)
        if building then return end
        for _, item in ipairs(sheet.Items) do
            if item.Tab == tab then
                UI.CurrentMainTab = string.lower(item.Name)
            end
        end
    end

    local jobs = Shared.createPage(sheet, "Jobs")
    Shared.buildJobs(jobs)

    local shop = Shared.createPage(sheet, "Shop")
    Shared.buildShop(shop)

    local properties = Shared.createPage(sheet, "Properties")
    Shared.buildProperties(properties)

    sheet:AddAction("Character", function()
        UI.Close(UI.MainFrame)
        UI.OpenCharacters(true)
    end)

    local help = Shared.createSheet(sheet, "Help", "icon16/help.png")
    Shared.buildHelp(help)

    sheet:AddAction("Admin", function()
        UI.Close(UI.MainFrame)
        UI.OpenAdminPanel()
    end)

    UI.CurrentMainTab = initialTab or "jobs"
    building = false

    local wanted = UI.CurrentMainTab
    for _, tab in ipairs(sheet.Items) do
        if tab.Name and string.lower(tab.Name) == string.lower(wanted) then
            sheet:SetActiveTab(tab.Name)
            break
        end
    end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Main.Start(function(ctx)
end)
