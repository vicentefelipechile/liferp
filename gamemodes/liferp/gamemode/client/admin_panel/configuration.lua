-- =========================================================================================================
-- LifeRP / client/admin_panel/configuration.lua
-- Settings and catalog tabs of the admin panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI
local U = LifeRP.Internal.Util
local Schema = LifeRP.ConfigSchema

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Configuration = LifeRP.Core.Extend("admin_panel").To("configuration")
local Shared = Configuration.Category().Shared
local Priv = Enums.Privilege


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildSettings(sheet)
    local scroll = UI.CreateScroll(sheet)
    sheet:AddSheet("Settings", scroll, "icon16/cog.png")

    local content = Shared.createContent(scroll, 900, 1000)
    local diff = UI.Panel(content, 0, 0, content:GetWide(), 118)
    diff:Dock(TOP)
    diff:DockMargin(0, 0, 0, 4)
    diff.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panel)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end
    local diffTitle = UI.Label(diff, "Draft vs active revision", "LifeRP.Subtitle", UI.Theme.text)
    diffTitle:SetPos(10, 4)
    diffTitle:SetSize(content:GetWide() - 20, 22)
    local diffText = UI.ReadOnlyText(diff, "")
    diffText:SetPos(10, 28)
    diffText:SetSize(content:GetWide() - 20, 84)
    Shared.Admin.refreshDiff = function()
        local active = Shared.Admin.activePayload or {}
        local current = Shared.Admin.payload or {}
        local lines = {}
        local function formatValue(value)
            if type(value) == "table" then
                local ok, encoded = pcall(util.TableToJSON, value)
                return ok and tostring(encoded) or "table"
            end
            return tostring(value)
        end
        for _, definition in ipairs(Schema.entries) do
            local before = U.GetPath(active, definition.key)
            local after = U.GetPath(current, definition.key)
            if not U.DeepEqual(before, after) then
                lines[#lines + 1] = string.format("%s (%s): %s -> %s | apply: %s",
                    tostring(definition.label or definition.key), tostring(definition.key),
                    U.Truncate(formatValue(before), 60), U.Truncate(formatValue(after), 60),
                    tostring(definition.apply or "immediate"))
            end
        end
        if #lines == 0 then
            diffText:SetText("No differences from active revision " .. tostring(Shared.Admin.revision) .. ".")
        else
            diffText:SetText(table.concat(lines, "\n"))
        end
    end
    Shared.Admin.refreshDiff()
    local categories, order = {}, {}
    for _, definition in ipairs(Schema.entries) do
        if definition.type ~= "jobs" and definition.type ~= "items" and definition.type ~= "offers"
            and definition.type ~= "doors" and definition.type ~= "positions"
            and definition.type ~= "categories"
            and definition.key ~= "inventory.pocketable_entities" then
            if not categories[definition.category] then
                categories[definition.category] = {}
                order[#order + 1] = definition.category
            end
            local fields = categories[definition.category]
            fields[#fields + 1] = definition
        end
    end
    for _, category in ipairs(order) do
        local body = UI.Panel(content, 0, 0, content:GetWide(), 100)
        local y = 4
        for _, definition in ipairs(categories[category]) do y = Shared.addField(body, definition, y) end
        body:SetTall(y + 2)
        UI.Collapsible(content, category, "settings." .. category, content:GetWide(), body, category == "General")
    end
    content.PerformLayout = function(self) self:SizeToChildren(false, true) end
end
local function buildCatalog(sheet)
    UI.BuildAdminCatalog(sheet, Shared.Admin.payload, Shared.can(Priv.CONFIG_EDIT), function()
        Shared.Admin.draftId = nil
        if Shared.Admin.refreshDiff then Shared.Admin.refreshDiff() end
    end)
end
local function saveDraft()
    if not Shared.Admin.payload then
        UI.Notify("There is no configuration loaded.", "error")
        return
    end
    if next(Shared.Admin.invalid) then
        local first = next(Shared.Admin.invalid)
        UI.Notify("Cannot save: " .. tostring(Shared.Admin.invalid[first]), "error")
        return
    end
    Core.Request("config.saveDraft", {
        payload = Shared.Admin.payload,
        baseRevision = Shared.Admin.revision,
    }, function(result)
        if not result.ok then
            local message = result.error.message or "Could not save the draft."
            local fields = result.error.fields
            if type(fields) == "table" then
                for _, field in ipairs(fields) do
                    if type(field.key) == "string" and field.key ~= "" then
                        Shared.Admin.invalid[field.key] = tostring(field.message or result.error.message or "Invalid value.")
                    end
                end
                if fields[1] then
                    message = message .. " " .. tostring(fields[1].message or "")
                end
            end
            if Shared.Admin.refreshFieldErrors then Shared.Admin.refreshFieldErrors() end
            if Shared.Admin.refreshDiff then Shared.Admin.refreshDiff() end
            UI.Notify(message, "error")
            return
        end
        Shared.Admin.invalid = {}
        if Shared.Admin.refreshFieldErrors then Shared.Admin.refreshFieldErrors() end
        if Shared.Admin.refreshDiff then Shared.Admin.refreshDiff() end
        Shared.Admin.draftId = result.data.draftId
        Shared.Admin.revision = result.data.revision or Shared.Admin.revision
        UI.Notify(string.format("Draft saved with %d change(s).", #(result.data.changes or {})), "success")
    end)
end
local function publishDraft()
    if not Shared.Admin.draftId then
        UI.Notify("Save a draft before publishing.", "warning")
        return
    end
    UI.ConfirmRequest(Shared.Admin.frame, "Publish this saved draft to the running server?", "config.publish", {
        draftId = Shared.Admin.draftId,
        expectedRevision = Shared.Admin.revision,
    }, function(result)
        if not result.ok then
            UI.Notify(result.error.message or "Could not publish the configuration.", "error")
            return
        end
        UI.Notify("Published configuration revision " .. tostring(result.data.revision) .. ".", "success")
        UI.OpenAdminPanel(true)
    end)
end
local function discardDraft()
    UI.ConfirmRequest(Shared.Admin.frame, "Discard your saved draft and unsaved edits?", "config.discardDraft", {}, function(result)
        if not result.ok then
            UI.Notify(result.error.message or "Could not discard the draft.", "error")
            return
        end
        Shared.Admin.draftId = nil
        UI.Notify("Draft discarded.", "success")
        UI.OpenAdminPanel(true)
    end)
end
local function exportConfig()
    if not Shared.Admin.payload then
        UI.Notify("There is no configuration to export.", "error")
        return
    end
    file.CreateDir("liferp")
    local path = string.format("liferp/config_export_%d.json", Shared.Admin.revision)
    local export = { schemaVersion = Schema.version, payload = Shared.Admin.payload }
    local ok = file.Write(path, util.TableToJSON(export, true))
    if ok then
        UI.Notify("Exported to data/" .. path, "success")
    else
        UI.Notify("Could not write the export file.", "error")
    end
end
local function openImport()
    if IsValid(Shared.Admin.importFrame) then Shared.Admin.importFrame:Remove() end
    local frame = UI.CreateFrame("Import saved configuration", 620, 240)
    Shared.Admin.importFrame = frame

    local label = UI.Label(frame, "Choose a saved export. Import creates a draft; it does not activate it.",
        "DermaDefault", UI.Theme.muted)
    label:SetPos(18, 42)
    label:SetSize(584, 36)

    local files = file.Find("liferp/*.json", "DATA") or {}
    local selected
    local picker = UI.ComboBox(frame)
    picker:SetPos(18, 84)
    picker:SetSize(frame:GetWide() - 36, 32)
    for index, name in ipairs(files) do
        picker:AddChoice(name, index)
    end
    picker:SetValue(#files > 0 and "Select an export" or "No saved exports")
    picker.OnSelect = function(_, _, _, index) selected = files[index] end

    local load = UI.Button(frame, "Validate and save draft", function()
        if not selected then UI.Notify("Select a saved export first.", "warning"); return end
        local parsed = util.JSONToTable(file.Read("liferp/" .. selected, "DATA") or "")
        if type(parsed) ~= "table" then
            UI.Notify("That saved export could not be read.", "error")
            return
        end
        if parsed.schemaVersion ~= nil or parsed.payload ~= nil then
            if parsed.schemaVersion ~= Schema.version then
                UI.Notify(string.format("Unsupported configuration export version %s (expected %s).",
                    tostring(parsed.schemaVersion), tostring(Schema.version)), "error")
                return
            end
            if type(parsed.payload) ~= "table" then
                UI.Notify("That saved export has no configuration payload.", "error")
                return
            end
            parsed = parsed.payload
        end
        UI.ConfirmRequest(frame, "Replace your saved draft with this imported configuration?", "config.importDraft", {
            payload = parsed,
            baseRevision = Shared.Admin.revision,
        }, function(result)
            if not result.ok then
                local message = result.error.message or "The imported configuration was rejected."
                local fields = result.error.fields
                if type(fields) == "table" and fields[1] then message = message .. " " .. tostring(fields[1].message or "") end
                UI.Notify(message, "error")
                return
            end
            UI.Notify("Imported configuration saved as a draft.", "success")
            if IsValid(Shared.Admin.importFrame) then Shared.Admin.importFrame:Remove() end
            Shared.Admin.importFrame = nil
            UI.OpenAdminPanel(true)
        end)
    end)
    load:SetPos(18, 164)
    load:SetSize(220, 32)
end

Shared.buildSettings = buildSettings
Shared.buildCatalog = buildCatalog
Shared.saveDraft = saveDraft
Shared.publishDraft = publishDraft
Shared.discardDraft = discardDraft
Shared.exportConfig = exportConfig
Shared.openImport = openImport

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Configuration.Start(function(ctx)
end)
