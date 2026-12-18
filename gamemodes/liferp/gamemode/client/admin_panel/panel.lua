-- =========================================================================================================
-- LifeRP / client/admin_panel/panel.lua
-- Admin panel shell: data loading steps and open entry point.
-- =========================================================================================================

function loadPanelData()
    Admin.invalid = {}
    Admin.fieldErrorRefreshers = {}
    Admin.refreshDiff = nil
    local steps = {}

    if can(Priv.CONFIG_VIEW) then
        table.insert(steps, function(nextStep)
            Core.Request("config.panel", {}, function(result)
                if result.ok then
                    Admin.revision = tonumber(result.data.revision) or 0
                    Admin.activePayload = U.Copy(result.data.payload)
                    Admin.payload = U.Copy(result.data.payload)
                    Admin.draftId = nil
                    local draft = result.data.draft
                    if draft and type(draft.payload) == "table" then
                        Admin.payload = U.Copy(draft.payload)
                        if tonumber(draft.baseRevision) == Admin.revision then
                            Admin.draftId = draft.id
                            UI.Notify("Loaded the saved configuration draft.", "info")
                        else
                            Admin.draftId = nil
                            UI.Notify(string.format("A stale draft based on revision %s was loaded for review; active revision is %s. Save a new draft before publishing.",
                                tostring(draft.baseRevision), tostring(Admin.revision)), "warning")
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
                if result.ok then Admin.history = result.data end
                nextStep()
            end)
        end)
    end

    if can(Priv.AUDIT_VIEW) then
        table.insert(steps, function(nextStep)
            Core.Request("admin.audit", { limit = 50 }, function(result)
                if result.ok then Admin.audit = result.data end
                nextStep()
            end)
        end)
    end

    table.insert(steps, function(nextStep)
        Core.Request("admin.health", {}, function(result)
            if result.ok then Admin.health = result.data end
            nextStep()
        end)
    end)

    local function nextStep()
        local step = table.remove(steps, 1)
        if step then
            step(nextStep)
        else
            buildPanel()
        end
    end
    nextStep()
end

function UI.OpenAdminPanel(force)
    if IsValid(Admin.frame) and not force then
        Admin.frame:MakePopup()
        Admin.frame:Center()
        return
    end

    Core.Request("admin.open", {}, function(result)
        if not result.ok then
            UI.Notify(result.error.message or "You are not allowed to open the administration panel.", "error")
            return
        end
        Admin.caps = result.data.privileges or {}
        Admin.cami = result.data.cami == true
        loadPanelData()
    end)
end
