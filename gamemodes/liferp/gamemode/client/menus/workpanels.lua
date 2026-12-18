-- =========================================================================================================
-- LifeRP / client/menus/workpanels.lua
-- Work panel dispatcher over the UI.RegisterWorkPanel registry.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Workpanels = LifeRP.Core.Extend("menus").To("workpanels")
local Shared = Workpanels.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.OpenWorkPanel(kind, data)
    local spec = UI.WorkPanels and UI.WorkPanels[kind]
    if not spec then return false end
    local title = spec.title or "Work Panel"
    if type(data) == "table" and data.label then title = title .. " - " .. tostring(data.label) end
    if IsValid(UI.WorkFrame) then UI.WorkFrame:Remove() end
    if IsValid(UI.MainFrame) then UI.MainFrame:Remove() end
    local frame = UI.CreateFrame(title, 820, 590)
    UI.WorkFrame = frame
    UI.WorkKind = kind
    UI.WorkData = type(data) == "table" and data or {}
    frame.OnRemove = function(self)
        if UI.WorkFrame == self then UI.WorkFrame = nil end
    end
    local scroll = UI.CreateScroll(frame)
    scroll:SetPos(12, 38)
    scroll:SetSize(796, 530)
    local ok, err = pcall(spec.build, scroll, UI.WorkData)
    if not ok then
        ErrorNoHalt("[LifeRP] Work panel " .. tostring(kind) .. " failed: " .. tostring(err) .. "\n")
    end
    frame:MakePopup()
    return true
end
function UI.RefreshWorkPanel(kind)
    if IsValid(UI.WorkFrame) and UI.WorkKind == kind then
        UI.OpenWorkPanel(kind, UI.WorkData)
    end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Workpanels.Start(function(ctx)
end)
