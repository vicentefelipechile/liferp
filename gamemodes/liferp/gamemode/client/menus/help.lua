-- =========================================================================================================
-- LifeRP / client/menus/help.lua
-- Help tab content (command list).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Help = LifeRP.Core.Extend("menus").To("help")
local Shared = Help.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildHelp(scroll)
    local content = Shared.makeScrollContent(scroll, 740, 460)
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
            .. "Chat: /help, /ooc, /me, /ano, /job, /police, /buy, /door, /access, /revokeaccess, /properties, /arrest, /release, /heal")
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

Shared.buildHelp = buildHelp

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Help.Start(function(ctx)
end)
