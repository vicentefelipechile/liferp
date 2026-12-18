-- =========================================================================================================
-- LifeRP / client/admin_panel/panel.lua
-- Admin panel shell: data loading steps and open entry point.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Panel = LifeRP.Core.Extend("admin_panel").To("panel")
local Shared = Panel.Category().Shared
local Priv = Enums.Privilege


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function loadPanelData()
    Shared.Admin.invalid = {}
    Shared.Admin.fieldErrorRefreshers = {}
    Shared.Admin.refreshDiff = nil
    local steps = {}

    if Shared.can(Priv.CONFIG_VIEW) then
        table.insert(steps, function(nextStep)
            Core.Request("config.panel", {}, function(result)
                if result.ok then
                    Shared.Admin.revision = tonumber(result.data.revision) or 0
                    Shared.Admin.activePayload = U.Copy(result.data.payload)
                    Shared.Admin.payload = U.Copy(result.data.payload)
                    Shared.Admin.draftId = nil
                    local draft = result.data.draft
                    if draft and type(draft.payload) == "table" then
                        Shared.Admin.payload = U.Copy(draft.payload)
                        if tonumber(draft.baseRevision) == Shared.Admin.revision then
                            Shared.Admin.draftId = draft.id
                            UI.Notify("Loaded the saved configuration draft.", "info")
                        else
                            Shared.Admin.draftId = nil
                            UI.Notify(string.format("A stale draft based on revision %s was loaded for review; active revision is %s. Save a new draft before publishing.",
                                tostring(draft.baseRevision), tostring(Shared.Admin.revision)), "warning")
                        end
                    end
                else
                    UI.Notify(result.error.message or "Could not load configuration.", "error")
                end
                nextStep()
            end)
        end)

        table.insert(steps, function(nextStep)
            Core.Request("config.history", {}, function(result)
                if result.ok then Shared.Admin.history = result.data end
                nextStep()
            end)
        end)
    end

    if Shared.can(Priv.AUDIT_VIEW) then
        table.insert(steps, function(nextStep)
            Core.Request("admin.audit", { limit = 50 }, function(result)
                if result.ok then Shared.Admin.audit = result.data end
                nextStep()
            end)
        end)
    end

    table.insert(steps, function(nextStep)
        Core.Request("admin.health", {}, function(result)
            if result.ok then Shared.Admin.health = result.data end
            nextStep()
        end)
    end)

    local function nextStep()
        local step = table.remove(steps, 1)
        if step then
            step(nextStep)
        else
            Shared.buildPanel()
        end
    end
    nextStep()
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.OpenAdminPanel(force)
    if IsValid(Shared.Admin.frame) and not force then
        Shared.Admin.frame:MakePopup()
        Shared.Admin.frame:Center()
        return
    end

    Core.Request("admin.open", {}, function(result)
        if not result.ok then
            UI.Notify(result.error.message or "You are not allowed to open the administration panel.", "error")
            return
        end
        Shared.Admin.caps = result.data.privileges or {}
        Shared.Admin.cami = result.data.cami == true
        loadPanelData()
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Panel.Start(function(ctx)
end)
