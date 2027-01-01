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
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Panel = LifeRP.Core.Extend("admin_panel").To("panel")
local Shared = Panel.Category().Shared
local Priv = Enums.Privilege

local FOOTER_BUTTON_WIDTH = 120
local STATUS_WIDTH = 320
local PANEL_MIN_WIDTH = 720
local PANEL_MIN_HEIGHT = 480


-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function loadPanelData()
    Shared.Admin.invalid = {}
    Shared.Admin.fieldErrorRefreshers = {}
    Shared.Admin.refreshCounts = nil
    Shared.Admin.refreshStatus = nil
    local steps = {}

    if Shared.can(Priv.CONFIG_VIEW) then
        table.insert(steps, function(nextStep)
            Core.Request("config.panel", {}, function(result)
                if result.ok then
                    Shared.Admin.revision = tonumber(result.data.revision) or 0
                    Shared.Admin.activePayload = U.Copy(result.data.payload)
                    Shared.Admin.payload = U.Copy(result.data.payload)
                    Shared.Admin.draftId = nil
                    Shared.Admin.dirty = false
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

local function buildPanel()
    if IsValid(Shared.Admin.frame) then Shared.Admin.frame:Remove() end
    Shared.Admin.fieldErrorRefreshers = {}
    Shared.Admin.refreshCounts = nil
    Shared.Admin.refreshStatus = nil
    Shared.Admin.onFieldChanged = nil

    local frame = UI.Frame("LifeRP Administration", ScrW() - UI.Spacing.xl - UI.Spacing.sm, ScrH() - UI.Spacing.xl - UI.Spacing.sm)
    frame:SetSizable(true)
    frame:SetMinWidth(PANEL_MIN_WIDTH)
    frame:SetMinHeight(PANEL_MIN_HEIGHT)
    Shared.Admin.frame = frame
    frame.OnRemove = function(self)
        if Shared.Admin.frame == self then Shared.Admin.frame = nil end
    end

    local footer = UI.Toolbar(frame)
    footer:Dock(BOTTOM)
    footer:DockMargin(0, UI.Spacing.sm, 0, 0)
    local function footerButton(text, callback, enabled)
        local button = UI.Button(footer, text, callback,
            text == "Publish" and "primary" or (text == "Discard" and "danger" or nil))
        button:SetWide(FOOTER_BUTTON_WIDTH)
        if text == "Publish" then
            button.Think = function(self)
                self:SetEnabled(Shared.Admin.payload ~= nil and next(Shared.Admin.invalid) == nil
                    and (Shared.Admin.draftId ~= nil or Shared.Admin.dirty))
            end
        end
        if enabled == false then button:SetEnabled(false) end
        return button
    end

    if Shared.can(Priv.CONFIG_EDIT) then
        footerButton("Save draft", function() Shared.saveDraft() end)
    end
    if Shared.can(Priv.CONFIG_PUBLISH) then
        footerButton("Publish", Shared.publishDraft)
    end
    if Shared.can(Priv.CONFIG_EDIT) then
        footerButton("Discard", Shared.discardDraft)
    end
    if Shared.can(Priv.CONFIG_VIEW) then
        footerButton("Export", Shared.exportConfig)
    end
    if Shared.can(Priv.CONFIG_IMPORT) then
        footerButton("Import", Shared.openImport)
    end
    footerButton("Reload", function() UI.OpenAdminPanel(true) end)
    footerButton("Close", function() frame:Remove() end)

    local status = UI.Label(footer, "", "LifeRP.Small", UI.Theme.muted)
    status:Dock(RIGHT)
    status:SetWide(STATUS_WIDTH)
    status:SetContentAlignment(6)
    Shared.Admin.refreshStatus = function()
        if not IsValid(status) then return end
        local errors = U.Count(Shared.Admin.invalid)
        status:SetText(string.format("Revision %d | %s%s", Shared.Admin.revision,
            Shared.Admin.draftId and "Draft saved" or "Draft not saved", errors > 0 and (" | " .. errors .. " invalid fields") or ""))
    end
    Shared.Admin.refreshStatus()

    local sheet = UI.Tabs(frame)
    sheet:Dock(FILL)
    sheet.OnTabChanged = function(tab)
        for _, item in ipairs(sheet.Items) do
            if item.Tab == tab then Shared.Admin.tab = item.Name end
        end
    end
    local previousTab = Shared.Admin.tab

    if Shared.can(Priv.CONFIG_VIEW) and Shared.Admin.payload then
        Shared.buildSettings(sheet)
        Shared.buildCatalogTabs(sheet)
    end
    if Shared.can(Priv.AUDIT_VIEW) then Shared.buildAudit(sheet) end
    if Shared.can(Priv.CONFIG_VIEW) and Shared.Admin.payload then Shared.buildLocker(sheet) end
    for _, item in ipairs(sheet.Items) do
        if item.Name == previousTab and not item.Hidden then sheet:SetActiveTab(item.Tab) end
    end
end

Shared.buildPanel = buildPanel

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Panel.Start(function(ctx)
end)
