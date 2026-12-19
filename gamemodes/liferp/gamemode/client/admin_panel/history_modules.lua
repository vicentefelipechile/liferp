-- =========================================================================================================
-- LifeRP / client/admin_panel/history_modules.lua
-- History and modules tabs of the admin panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local UI = LifeRP.UI
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local HistoryModules = LifeRP.Core.Extend("admin_panel").To("history_modules")
local Shared = HistoryModules.Category().Shared
local Priv = Enums.Privilege


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildHistory(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("History", scroll, "icon16/time.png")
    local content = Shared.createContent(scroll, 900, 100)
    local y = 8

    if not Shared.Admin.history or #Shared.Admin.history == 0 then
        local label = UI.Label(content, "No revisions yet.", "DermaDefault", UI.Theme.muted)
        label:SetPos(12, y)
        label:SetSize(content:GetWide() - 24, 24)
        content:SetTall(50)
        return
    end

    for _, revision in ipairs(Shared.Admin.history) do
        local detailLines = {}
        if revision.note and revision.note ~= "" then
            detailLines[#detailLines + 1] = "Note: " .. tostring(revision.note)
        end
        for _, change in ipairs(revision.changes or {}) do
            detailLines[#detailLines + 1] = string.format("%s (%s): %s -> %s | apply: %s",
                tostring(change.label or change.key), tostring(change.key),
                U.Truncate(tostring(change.from or ""), 80), U.Truncate(tostring(change.to or ""), 80),
                tostring(change.apply or "immediate"))
        end
        local row = UI.Panel(content, 4, y, content:GetWide() - 8, 110,
            revision.status == Enums.ConfigRevisionStatus.ACTIVE and UI.Theme.accent or UI.Theme.border)
        local label = UI.Label(row, string.format("#%d | %s | %s | %s", revision.revision, revision.status,
            revision.author, U.DateStamp(revision.timestamp)), "DermaDefault", UI.Theme.text)
        label:SetPos(10, 7)
        label:SetSize(content:GetWide() - 148, 30)
        local detail = UI.ReadOnlyText(row, #detailLines > 0 and table.concat(detailLines, "\n") or "No descriptor changes.")
        detail:SetPos(10, 40)
        detail:SetSize(content:GetWide() - 148, 64)

        if Shared.can(Priv.CONFIG_PUBLISH) and revision.status ~= Enums.ConfigRevisionStatus.ACTIVE then
            local revert = UI.Button(row, "Revert", function()
                UI.ConfirmRequest(content, "Activate revision #" .. tostring(revision.revision) .. " as a new revision?",
                    "config.revert", {
                        revision = revision.revision,
                        expectedRevision = Shared.Admin.revision,
                    }, function(result)
                        if not result.ok then
                            UI.Notify(result.error.message or "Could not revert.", "error")
                            return
                        end
                        UI.Notify("Reverted in a new revision.", "success")
                        UI.OpenAdminPanel(true)
                    end)
            end)
            revert:SetPos(content:GetWide() - 120, 22)
            revert:SetSize(100, 28)
        end
        y = y + 122
    end
    content:SetTall(y + 20)
end
local function buildModules(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Modules", scroll, "icon16/plugin.png")
    local content = Shared.createContent(scroll, 900, 100)
    local health = Shared.Admin.health
    if health then
        for _, module in ipairs(health.modules or {}) do
            local row = UI.Panel(content, 0, 0, content:GetWide(), 40)
            local label = UI.Label(row, "Version " .. tostring(module.version), "DermaDefault", UI.Theme.muted)
            label:SetPos(8, 10)
            label:SetSize(content:GetWide() - 130, 22)
            label:SetTooltip("Reload count: " .. tostring(module.generation))
            if Shared.can(Priv.MODULE_RELOAD) and module.reloadable and not module.protected then
                local reload = UI.Button(row, "Reload", function()
                    UI.ConfirmRequest(content, "Reload module " .. module.id .. " on the running server?",
                        "admin.reload", { moduleId = module.id }, function(result)
                        if not result.ok then
                            UI.Notify(result.error.message or "Reload failed.", "error")
                            return
                        end
                        -- The server pushes core.module_reloaded to clients on
                        -- success, which already shows the single notification.
                        UI.OpenAdminPanel(true)
                    end)
                end)
                reload:SetPos(content:GetWide() - 108, 6)
                reload:SetSize(90, 28)
            end
            UI.Collapsible(content, module.id .. (module.status == Enums.ModuleStatus.RUNNING and " - Running" or " - Unavailable"),
                "modules." .. module.id, content:GetWide(), row, false)
        end

        if health.diagnostics and #health.diagnostics > 0 then
            local body = UI.Panel(content, 0, 0, content:GetWide(), #health.diagnostics * 42)
            for index, entry in ipairs(health.diagnostics) do
                local label = UI.Label(body, string.format("%s: %s (%d)", entry.module, entry.message, entry.count),
                    "DermaDefault", UI.Theme.warning)
                label:SetPos(8, (index - 1) * 42 + 4)
                label:SetSize(content:GetWide() - 16, 34)
            end
            UI.Collapsible(content, "Problems", "modules.problems", content:GetWide(), body, true)
        end
    else
        local label = UI.Label(content, "Health data unavailable.", "DermaDefault", UI.Theme.muted)
        label:SetPos(12, 8)
        label:SetSize(content:GetWide() - 24, 24)
    end
    content.PerformLayout = function(self) self:SizeToChildren(false, true) end
end

Shared.buildHistory = buildHistory
Shared.buildModules = buildModules

-- =========================================================================================================
-- Registration
-- =========================================================================================================

HistoryModules.Start(function(ctx)
end)
