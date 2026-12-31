-- =========================================================================================================
-- LifeRP / client/admin_panel/locker.lua
-- Locker tab of the administration panel: locker settings and the superadmin package editor.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI
local Enums = LifeRP.Enums
local Schema = LifeRP.ConfigSchema

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Locker = LifeRP.Core.Extend("admin_panel").To("locker")
local Shared = Locker.Category().Shared
local Priv = Enums.Privilege

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildLocker(sheet)
    local scroll = UI.Scroll(sheet)
    sheet:AddSheet("Locker", scroll, "icon16/lock.png")
    local content = Shared.createContent(scroll)

    Shared.addCategory(content, "Weapon lockers")
    local text = UI.Label(content,
        "Configure every weapon locker setting here. Locker packages, weapons, stock, cooldowns and regeneration are edited in the package editor.",
        "LifeRP.Body", UI.Theme.text)
    text:Dock(TOP)
    text:SetWrap(true)
    text:SetAutoStretchVertical(true)
    text:DockMargin(0, 0, 0, UI.Spacing.sm)

    local openButton = UI.Button(content, "Open package editor", function()
        if not (LifeRP.LockerConfig and LifeRP.LockerConfig.Request) then
            UI.Notify("The locker editor is not loaded yet.", "warning")
            return
        end
        LifeRP.LockerConfig.Request(nil)
    end, "primary")
    openButton:Dock(TOP)
    openButton:SetWide(240)
    openButton:DockMargin(0, 0, 0, UI.Spacing.lg)

    for _, definition in ipairs(Schema.entries) do
        if definition.category == "Locker" then
            Shared.addField(content, definition)
        end
    end
end

Shared.buildLocker = buildLocker

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Locker.Start(function(ctx)
end)
