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
local ROW_HEIGHT = 52
local KEYS = {
    { "F1", "Help" },
    { "F2", "Characters" },
    { "F4", "Menu" },
    { "Pocket", "Left-click stores an aimed item. R opens inventory" },
}
local COMMANDS = {
    { "job", "Show your current job" },
    { "buy", "Buy the door you are looking at" },
    { "door", "Lock or unlock your door" },
    { "access", "Give door keys to a player" },
    { "revokeaccess", "Take door keys from a player" },
    { "inventory", "Open inventory" },
    { "bank", "Open a nearby bank terminal" },
    { "sell", "Open a nearby buyer" },
    { "pay", "Open a nearby pay terminal" },
    { "trade", "Open a nearby trade terminal" },
    { "market", "Open a nearby market terminal" },
    { "craft", "Open crafting" },
    { "collect", "Open a nearby collection node" },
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
