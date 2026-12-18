-- =========================================================================================================
-- LifeRP / client/admin_panel/builder_removal.lua
-- Retire-builder maintenance tab of the admin panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local BuilderRemoval = LifeRP.Core.Extend("admin_panel").To("builder_removal")
local Shared = BuilderRemoval.Category().Shared


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildBuilderRemoval(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Retire Builder", scroll, "icon16/user_delete.png")
    local content = Shared.createContent(scroll, 900, 520)
    local title = UI.Label(content, "Retire Builder and migrate affected characters", "LifeRP.Subtitle", UI.Theme.text)
    title:SetPos(12, 8)
    title:SetSize(860, 24)
    local hint = UI.Label(content, "Basic construction is now a common rule for all non-arrested characters. Preview affected characters (connected and offline), reassign them to Citizen, then create and publish a draft without the Builder job. Existing revision history is never rewritten.", "DermaDefault", UI.Theme.muted)
    hint:SetPos(12, 32)
    hint:SetSize(860, 44)

    local status = UI.Label(content, "Preview the migration to see affected characters.", "DermaDefault", UI.Theme.muted)
    status:SetPos(12, 82)
    status:SetSize(860, 22)

    local list = UI.Panel(content, 12, 150, 860, 260)
    local empty = UI.Label(list, "No preview loaded.", "DermaDefault", UI.Theme.muted)
    empty:SetPos(8, 8)
    empty:SetSize(840, 22)

    local function renderImpact(data)
        for _, child in ipairs(list:GetChildren()) do child:Remove() end
        local summary = UI.Label(list, string.format("Affected: %d (connected %d, offline %d) | Historical revisions containing Builder: %d",
            data.affectedCount or 0, data.connectedCount or 0, data.offlineCount or 0, data.revisionCount or 0), "LifeRP.Body", UI.Theme.text)
        summary:SetPos(8, 6)
        summary:SetSize(840, 22)
        local affected = data.affected or {}
        if #affected == 0 then
            local none = UI.Label(list, "No characters are currently assigned to the retired job(s).", "DermaDefault", UI.Theme.muted)
            none:SetPos(8, 34)
            none:SetSize(840, 22)
        else
            for index, entry in ipairs(affected) do
                local row = UI.Panel(list, 6, 34 + (index - 1) * 42, 846, 36)
                local label = UI.Label(row, string.format("%s | %s | %s", tostring(entry.name or "?"), tostring(entry.characterId),
                    entry.connected and "connected" or "offline"), "DermaDefault", UI.Theme.text)
                label:SetPos(8, 6)
                label:SetSize(820, 20)
            end
        end
        list:SetTall(math.max(70, 44 + #affected * 42))
        status:SetText(string.format("Preview updated: %d affected, %d historical revisions (history preserved).", data.affectedCount or 0, data.revisionCount or 0))
    end

    local preview = UI.Button(content, "Preview affected", function()
        Core.Request("jobs.retirePreview", { jobIds = { "builder" } }, function(result)
            if not result.ok then
                status:SetText(result.error and result.error.message or "Preview failed.")
                return
            end
            renderImpact(result.data)
        end)
    end, "primary")
    preview:SetPos(12, 112)
    preview:SetSize(160, 30)

    local reassign = UI.Button(content, "Reassign affected to Citizen", function()
        Core.Request("jobs.reassignRetired", { jobIds = { "builder" }, targetJobId = "citizen" }, function(result)
            if not result.ok then
                status:SetText(result.error and result.error.message or "Reassign failed.")
                UI.Notify(status:GetText(), "error")
                return
            end
            local msg = string.format("Reassigned %d character(s) to Citizen.", tonumber(result.data.reassigned) or 0)
            status:SetText(msg)
            UI.Notify(msg, "success")
            Core.Request("jobs.retirePreview", { jobIds = { "builder" } }, function(nextResult)
                if nextResult.ok then renderImpact(nextResult.data) end
            end)
        end)
    end)
    reassign:SetPos(182, 112)
    reassign:SetSize(220, 30)

    local createDraft = UI.Button(content, "Create draft without Builder", function()
        Core.Request("jobs.retireBuilderDraft", {}, function(result)
            if not result.ok then
                status:SetText(result.error and result.error.message or "Could not create draft.")
                UI.Notify(status:GetText(), "error")
                return
            end
            UI.Notify("Draft created without Builder. Review and Publish.", "success")
            UI.OpenAdminPanel(true)
        end)
    end)
    createDraft:SetPos(412, 112)
    createDraft:SetSize(220, 30)

    local refresh = UI.Button(content, "Refresh panel", function() UI.OpenAdminPanel(true) end)
    refresh:SetPos(642, 112)
    refresh:SetSize(120, 30)

    local previewResult = LifeRP.Config and LifeRP.Config.Get and LifeRP.Config.Get("jobs") or {}
    local hasBuilder = false
    for _, job in ipairs(previewResult) do if job.id == "builder" then hasBuilder = true end end
    local info = UI.Label(content, hasBuilder and "Active configuration still offers the Builder job. Preview, reassign, create the draft and publish." or "Active configuration no longer offers the Builder job.", "DermaDefault", UI.Theme.muted)
    info:SetPos(12, 424)
    info:SetSize(860, 22)

    Core.Request("jobs.retirePreview", { jobIds = { "builder" } }, function(result)
        if IsValid(list) and result.ok then renderImpact(result.data) end
    end)
    content:SetTall(460)
    content.PerformLayout = function(self) self:SizeToChildren(false, true) end
end

Shared.buildBuilderRemoval = buildBuilderRemoval

-- =========================================================================================================
-- Registration
-- =========================================================================================================

BuilderRemoval.Start(function(ctx)
end)
