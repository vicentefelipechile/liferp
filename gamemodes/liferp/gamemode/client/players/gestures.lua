-- =========================================================================================================
-- LifeRP / client/players/gestures.lua
-- Gestures menu, opened with /gestures (server push) or the liferp_gestures bind.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Gestures = LifeRP.Core.Extend("players").To("gestures")

local GESTURE_LIST = {
    { "dance", "Dance" },
    { "agree", "Agree" },
    { "disagree", "Disagree" },
    { "bow", "Bow" },
    { "wave", "Wave" },
    { "point", "Point" },
    { "becon", "Beckon" },
}

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local menuFrame = nil

local function openMenu()
    if IsValid(menuFrame) then menuFrame:Remove() end

    local frame = vgui.Create("DFrame")
    frame:SetSize(220, 320)
    frame:Center()
    frame:SetTitle("Gestures")
    frame:MakePopup()
    menuFrame = frame

    for index, entry in ipairs(GESTURE_LIST) do
        local button = vgui.Create("DButton", frame)
        button:SetText(entry[2])
        button:Dock(TOP)
        button:DockMargin(8, index == 1 and 28 or 4, 8, 0)
        button:SetTall(28)
        button.DoClick = function()
            Core.Request("gestures.play", { name = entry[1] }, function() end)
            frame:Close()
        end
    end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Gestures.Start(function()
    Gestures.OnPush("gestures.open", openMenu)
    concommand.Add("liferp_gestures", openMenu)
end)
