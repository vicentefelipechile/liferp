-- =========================================================================================================
-- LifeRP / client/admin_panel/audit.lua
-- Audit log tab of the admin panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local UI = LifeRP.UI
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Audit = LifeRP.Core.Extend("admin_panel").To("audit")
local Shared = Audit.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildAudit(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Audit", scroll, "icon16/book.png")
    local content = Shared.createContent(scroll, 900, 100)
    if not Shared.Admin.audit or #Shared.Admin.audit == 0 then
        local label = UI.Label(content, "No audit entries.", "DermaDefault", UI.Theme.muted)
        label:SetPos(12, 8)
        label:SetSize(content:GetWide() - 24, 24)
        content:SetTall(50)
        return
    end
    for index, entry in ipairs(Shared.Admin.audit) do
        local row = UI.Panel(content, 0, 0, content:GetWide(), 112)
        local label = UI.Label(row, U.DateStamp(entry.timestamp) .. " | " .. tostring(entry.actor), "LifeRP.Small", UI.Theme.muted)
        label:SetPos(8, 4)
        label:SetSize(row:GetWide() - 16, 22)
        label:SetTooltip(U.DateStamp(entry.timestamp) .. " | " .. tostring(entry.actor))
        local details = UI.ReadOnlyText(row, UI.AdminDetailText(entry.details))
        details:SetPos(8, 30)
        details:SetSize(row:GetWide() - 16, 74)
        UI.Collapsible(content, UI.AdminAuditTitle(entry), "audit." .. tostring(entry.id or index),
            content:GetWide(), row, false)
    end
    content.PerformLayout = function(self) self:SizeToChildren(false, true) end
end

Shared.buildAudit = buildAudit

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Audit.Start(function(ctx)
end)
