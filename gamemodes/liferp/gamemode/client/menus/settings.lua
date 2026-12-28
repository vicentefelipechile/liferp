-- =========================================================================================================
-- LifeRP / client/menus/settings.lua
-- F4 settings dialogs: drop money, rename character and change job title.
-- =========================================================================================================
-- =========================================================================================================
-- Imports
-- =========================================================================================================
local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local Settings = LifeRP.Core.Extend("menus").To("settings")
local Shared = Settings.Category().Shared

local DIALOG_W = 380
local TEXT_DIALOG_H = 176
local MONEY_DIALOG_H = 176
local AMOUNT_MAX = 1000000000

local activeDialog = nil

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function closeDialog()
    if IsValid(activeDialog) then activeDialog:Remove() end
    activeDialog = nil
end

local function dialogFrame(title, height)
    closeDialog()
    local dialog = UI.Frame(title, DIALOG_W, height)
    activeDialog = dialog
    dialog.OnRemove = function(self)
        if activeDialog == self then activeDialog = nil end
    end
    local actions = vgui.Create("DPanel", dialog)
    actions:Dock(BOTTOM)
    actions:SetTall(32)
    actions:DockMargin(0, UI.Spacing.md, 0, 0)
    actions.Paint = function() end
    return dialog, actions
end

local function addDialogButtons(actions, confirmText, onConfirm, danger)
    local confirm = UI.Button(actions, confirmText, function()
        onConfirm()
    end, danger and "danger" or "primary")
    confirm:Dock(RIGHT)
    confirm:SetWide(130)
    local cancel = UI.Button(actions, "Decline", closeDialog)
    cancel:Dock(RIGHT)
    cancel:SetWide(110)
    cancel:DockMargin(0, 0, UI.Spacing.sm, 0)
    return confirm
end

local function dialogLabel(dialog, text)
    local label = UI.Label(dialog, text, "LifeRP.Body", UI.Theme.muted)
    label:Dock(TOP)
    label:SetTall(20)
    label:DockMargin(0, UI.Spacing.md, 0, UI.Spacing.sm)
    return label
end

local function resultNotify(result, fallback)
    if not result.ok then
        UI.Notify(result.error and result.error.message or fallback, "error")
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
local function openDropMoneyDialog()
    local dialog, actions = dialogFrame("Drop Money", MONEY_DIALOG_H)
    dialogLabel(dialog, "Drop a certain amount of money")
    local amount = vgui.Create("DNumberWang", dialog)
    amount:Dock(TOP)
    amount:SetTall(32)
    amount:SetMinMax(1, AMOUNT_MAX)
    amount:SetInterval(100)
    amount:SetValue(100)
    amount:SetFont("LifeRP.Body")
    amount:SetTextColor(UI.Theme.text)
    amount.Paint = function(self, w, h)
        surface.SetDrawColor(UI.Theme.panel)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(self:HasFocus() and UI.Theme.accent or UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        self:DrawTextEntryText(self:GetTextColor(), UI.Theme.accentDark, UI.Theme.accent)
    end
    addDialogButtons(actions, "Accept", function()
        local value = math.floor(tonumber(amount:GetValue()) or 0)
        if value < 1 then
            UI.Notify("Enter an amount of at least 1.", "error")
            return
        end
        closeDialog()
        Core.Request("economy.moneyDrop", { amount = value, requestId = UI.RequestId() }, function(result)
            if result.ok then
                UI.Notify(string.format("You dropped %s.", UI.Money(value)), "success")
            else
                resultNotify(result, "Could not drop that money.")
            end
        end)
    end)
    amount:RequestFocus()
end

local function openTextDialog(title, labelText, placeholder, initial, confirmText, onSave)
    local dialog, actions = dialogFrame(title, TEXT_DIALOG_H)
    dialogLabel(dialog, labelText)
    local entry = UI.TextEntry(dialog)
    entry:Dock(TOP)
    entry:SetTall(32)
    entry:SetPlaceholderText(placeholder)
    entry:SetText(initial or "")
    local confirm = addDialogButtons(actions, confirmText, function()
        local value = entry:GetValue()
        closeDialog()
        onSave(value)
    end, true)
    entry.OnEnter = function() confirm.DoClick() end
    entry:RequestFocus()
    entry:SelectAllText()
end

local function openRenameDialog()
    local character = UI.State.character
    openTextDialog("Change Name", "New character name", "Character name (3-32 characters)",
        character and character.name or "", "Change Name", function(name)
            Core.Request("players.rename", { name = name }, function(result)
                if result.ok then
                    UI.Notify("Character renamed to " .. tostring(result.data.name) .. ".", "success")
                else
                    resultNotify(result, "Could not change that name.")
                end
            end)
        end)
end

local function openJobTitleDialog()
    local character = UI.State.character
    openTextDialog("Change Job Title", "Custom title shown under your job (empty clears it)", "Job title",
        character and character.title or "", "Change Title", function(title)
            Core.Request("players.setJobTitle", { title = title }, function(result)
                if result.ok then
                    UI.Notify("Job title updated.", "success")
                else
                    resultNotify(result, "Could not change that title.")
                end
            end)
        end)
end

Shared.OpenDropMoneyDialog = openDropMoneyDialog
Shared.OpenRenameDialog = openRenameDialog
Shared.OpenJobTitleDialog = openJobTitleDialog

-- =========================================================================================================
-- Registration
-- =========================================================================================================
Settings.Start(function(ctx)
    Settings.OnCleanup(closeDialog)
end)
