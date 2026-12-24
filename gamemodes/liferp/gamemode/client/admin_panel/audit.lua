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

local LIST_WIDTH = 320
local ROW_HEIGHT = 56

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function actorName(actor)
    local value = tostring(actor or "")
    if value == "" or value == "console" then return "Console" end
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and (ply:SteamID64() == value or ply:SteamID() == value) then
            return ply:Nick()
        end
    end
    return "Staff"
end

local function showEntry(detailTitle, detailBody, entry)
    detailTitle:SetText(UI.AdminAuditTitle(entry))
    detailBody:SetText(U.DateStamp(entry.timestamp) .. "\n" .. actorName(entry.actor) .. "\n\n"
        .. UI.AdminDetailText(entry.details))
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildAudit(sheet)
    local page = vgui.Create("DPanel", sheet)
    page.Paint = function() end
    sheet:AddSheet("Audit", page, "icon16/book.png")
    if not Shared.Admin.audit or #Shared.Admin.audit == 0 then
        UI.Empty(page, "No audit entries", "")
        return
    end

    local listScroll = UI.Scroll(page)
    listScroll:Dock(LEFT)
    listScroll:SetWide(LIST_WIDTH)
    listScroll:DockMargin(0, 0, UI.Spacing.sm, 0)
    local list = UI.FillScroll(listScroll)

    local detail = UI.Card(page)
    detail:Dock(FILL)
    local detailTitle = UI.Label(detail, "", "LifeRP.Subtitle")
    detailTitle:Dock(TOP)
    detailTitle:SetTall(28)
    local detailBody = UI.ReadOnlyText(detail, "")
    detailBody:Dock(FILL)

    for _, entry in ipairs(Shared.Admin.audit) do
        local row = UI.ItemRow(list)
        row:SetTall(ROW_HEIGHT)
        row:SetTitle(UI.AdminAuditTitle(entry))
        row:SetDetail(U.DateStamp(entry.timestamp) .. "  ·  " .. actorName(entry.actor))
        row.OnMousePressed = function()
            showEntry(detailTitle, detailBody, entry)
        end
        row:SetCursor("hand")
    end
    showEntry(detailTitle, detailBody, Shared.Admin.audit[1])
end

Shared.buildAudit = buildAudit

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Audit.Start(function(ctx)
end)
