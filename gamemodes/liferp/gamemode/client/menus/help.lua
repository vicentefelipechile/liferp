-- =========================================================================================================
-- LifeRP / client/menus/help.lua
-- Help tab content (command list).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Help = LifeRP.Core.Extend("menus").To("help")
local Shared = Help.Category().Shared

local RULES_HEIGHT = 72
local ROW_HEIGHT = 64
local KEYS = {
    { "F1", "Help" },
    { "F2", "Door menu while aiming at a door" },
    { "F4", "Menu" },
    { "Pocket", "Left-click stores an aimed item. R opens inventory" },
    { "Keys", "Left-click locks or knocks, right-click unlocks or knocks, R opens the door menu" },
}
local COMMANDS = {
    { "job", "Show your current job" },
    { "gestures", "Open the gestures menu" },
    { "buy", "Buy the door you are looking at" },
    { "door", "Lock or unlock your door" },
    { "inventory", "Open inventory" },
    { "pay", "Open a nearby pay terminal" },
    { "trade", "Open a nearby trade terminal" },
    { "market", "Open a nearby market terminal" },
    { "craft", "Open crafting" },
    { "contracts", "Open a nearby contracts terminal" },
    { "arrest", "Arrest a player" },
    { "release", "Release a player" },
    { "heal", "Heal a nearby player" },
    { "dropmoney", "Drop cash" },
    { "cheque", "Write a cheque" },
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function addRow(content, title, detail)
    local row = UI.ItemRow(content)
    row:SetTall(ROW_HEIGHT)
    row:SetTitle(title)
    row:SetDetail(detail)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildHelp(scroll)
    scroll:Clear()
    local content = Shared.makeScrollContent(scroll)
    local rules = UI.ReadOnlyText(content, LifeRP.Config.Get("general.motd"))
    rules:Dock(TOP)
    rules:SetTall(RULES_HEIGHT)
    rules:DockMargin(0, 0, 0, UI.Spacing.sm)
    for _, entry in ipairs(KEYS) do
        addRow(content, entry[1], entry[2])
    end
    for _, entry in ipairs(COMMANDS) do
        addRow(content, "/" .. entry[1], entry[2])
    end
end

Shared.buildHelp = buildHelp

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Help.Start(function(ctx)
end)
