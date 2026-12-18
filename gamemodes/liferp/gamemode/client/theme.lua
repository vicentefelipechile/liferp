-- =========================================================================================================
-- LifeRP / client/theme.lua
-- Shared Derma styling and small UI helpers.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Theme = LifeRP.Core.Extend("theme")
local Shared = Theme.Shared

UI.Theme = {
    background = Color(24, 24, 24, 255),
    panel = Color(34, 34, 34, 255),
    panelAlt = Color(43, 43, 43, 255),
    accent = Color(190, 190, 190, 255),
    accentDark = Color(67, 67, 67, 255),
    text = Color(230, 230, 230, 255),
    muted = Color(163, 163, 163, 255),
    good = Color(140, 185, 125, 255),
    warning = Color(211, 176, 108, 255),
    danger = Color(206, 114, 104, 255),
    border = Color(83, 83, 83, 255),
}

local requestCounter = 0
local FONT_ALIASES = {
    DermaDefault = "LifeRP.Body",
    DermaDefaultBold = "LifeRP.Subtitle",
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.RequestId()
    requestCounter = requestCounter + 1
    return string.format("ui_%d_%d_%d", os.time(), requestCounter, math.random(1000, 9999))
end

function UI.Currency()
    return LifeRP.Config.Get("economy.currency") or "$"
end

function UI.Money(value)
    return U.FormatMoney(value or 0, UI.Currency())
end

function UI.FitText(text, font, width)
    surface.SetFont(font)
    if surface.GetTextSize(text) <= width then return text end
    local result = ""
    for character in string.gmatch(text, "[%z\1-\127\194-\244][\128-\191]*") do
        if surface.GetTextSize(result .. character .. "...") > width then break end
        result = result .. character
    end
    return result .. "..."
end

function UI.CreateFrame(title, width, height)
    local frame = vgui.Create("DFrame")
    frame:SetSize(math.min(width, ScrW() - 32), math.min(height, ScrH() - 32))
    frame:Center()
    frame:SetTitle("")
    frame:SetDraggable(false)
    frame:SetSizable(false)
    frame:SetPaintShadow(false)
    frame:SetScreenLock(true)
    frame:ShowCloseButton(false)
    frame:MakePopup()
    frame:SetBackgroundBlur(false)
    frame:SetAlpha(255)

    local theme = UI.Theme
    frame.Paint = function(self, w, h)
        surface.SetDrawColor(theme.background)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(theme.panelAlt)
        surface.DrawRect(0, 0, w, 32)
        draw.SimpleText(UI.FitText(title, "LifeRP.Subtitle", w - 64), "LifeRP.Subtitle", 12, 8, theme.text)
        surface.SetDrawColor(theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        surface.DrawLine(0, 32, w, 32)
    end
    local close = vgui.Create("DButton", frame)
    close:SetText("")
    close:SetTooltip("Close")
    close:SetPos(frame:GetWide() - 42, 2)
    close:SetSize(36, 28)
    close.Paint = function(self, w, h)
        surface.SetDrawColor(self:IsHovered() and theme.accentDark or theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        draw.SimpleText("x", "LifeRP.Subtitle", w / 2, h / 2, theme.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    close.DoClick = function() frame:Close() end
    return frame
end

function UI.Button(parent, text, callback, tone)
    local button = vgui.Create("DButton", parent)
    button:SetText(text)
    button:SetFont("LifeRP.Body")
    button:SetTextColor(UI.Theme.text)
    button.Paint = function(self, w, h)
        local enabled = self:IsEnabled()
        local active = self.LifeRPActive or tone == "primary"
        local color = active and UI.Theme.accentDark or UI.Theme.panelAlt
        if enabled and self:IsHovered() then color = UI.Theme.border end
        surface.SetDrawColor(color)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        self:SetTextColor(not enabled and UI.Theme.muted or (tone == "danger" and UI.Theme.danger or UI.Theme.text))
    end
    if callback then button.DoClick = callback end
    return button
end

function UI.CreateScroll(parent)
    local scroll = vgui.Create("DScrollPanel", parent)
    local performLayout = scroll.PerformLayoutInternal
    -- Derma may run a queued layout after the frame's children have been removed.
    scroll.PerformLayoutInternal = function(self)
        if not IsValid(self:GetCanvas()) or not IsValid(self:GetVBar()) then return end
        return performLayout(self)
    end
    local bar = scroll:GetVBar()
    bar:SetWide(12)
    bar.Paint = function() end
    if IsValid(bar.btnUp) then bar.btnUp.Paint = function() end end
    if IsValid(bar.btnDown) then bar.btnDown.Paint = function() end end
    if IsValid(bar.btnGrip) then
        bar.btnGrip.Paint = function(_, w, h)
            surface.SetDrawColor(UI.Theme.border)
            surface.DrawRect(0, 0, w, h)
        end
    end
    return scroll
end

function UI.ConfirmAction(parent, message, callback)
    local sent = false
    local dialog = UI.CreateFrame("Confirm action", 540, 300)
    local messageBox = UI.ReadOnlyText(dialog, message)
    messageBox:SetPos(16, 48)
    messageBox:SetSize(dialog:GetWide() - 32, dialog:GetTall() - 120)
    local confirm = UI.Button(dialog, "Confirm", function()
        if sent or not IsValid(parent) or not IsValid(dialog) then return end
        sent = true
        dialog:Remove()
        callback()
    end, "primary")
    confirm:SetPos(20, dialog:GetTall() - 56)
    confirm:SetSize(140, 36)
    local cancel = UI.Button(dialog, "Cancel", function() dialog:Remove() end)
    cancel:SetPos(172, dialog:GetTall() - 56)
    cancel:SetSize(140, 36)
    dialog.OnRemove = function() sent = true end
    local think = dialog.Think
    dialog.Think = function(self)
        if think then think(self) end
        if not IsValid(parent) then dialog:Remove() end
    end
    return dialog
end

function UI.ConfirmRequest(parent, message, action, data, callback)
    local payload = U.Copy(data)
    return UI.ConfirmAction(parent, message, function()
        LifeRP.Core.Request(action, payload, callback)
    end)
end
function UI.Label(parent, text, font, color)
    local label = vgui.Create("DLabel", parent)
    local setText = label.SetText
    label.SetText = function(self, value)
        setText(self, value)
        self:SetTooltip(value)
    end
    label:SetText(text or "")
    label:SetFont(FONT_ALIASES[font or "DermaDefault"] or font)
    label:SetTextColor(color or UI.Theme.text)
    label:SetWrap(true)
    -- Fixed label bounds keep long server/configuration text out of adjacent controls.
    label:SetAutoStretchVertical(false)
    return label
end

function UI.TextEntry(parent, class)
    local entry = vgui.Create(class or "DTextEntry", parent)
    entry:SetFont("LifeRP.Body")
    entry:SetTextColor(UI.Theme.text)
    entry:SetCursorColor(UI.Theme.accent)
    entry:SetHighlightColor(UI.Theme.accentDark)
    entry.Paint = function(self, w, h)
        surface.SetDrawColor(UI.Theme.panel)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(self:HasFocus() and UI.Theme.accent or UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        if self:HasFocus() then
            surface.SetDrawColor(UI.Theme.accent)
            surface.DrawRect(0, h - 2, w, 2)
        end
        if self:GetValue() == "" and not self:HasFocus() then
            draw.SimpleText(UI.FitText(self:GetPlaceholderText() or "", "LifeRP.Body", w - 10),
                "LifeRP.Body", 5, 6, UI.Theme.muted)
        end
        self:DrawTextEntryText(self:GetTextColor(), UI.Theme.accentDark, UI.Theme.accent)
    end
    return entry
end

function UI.Collapsible(parent, title, key, width, contents, expanded)
    local category = vgui.Create("DCollapsibleCategory", parent)
    category:SetWide(width)
    category:SetHeaderHeight(28)
    category:SetAnimTime(0)
    category:Dock(TOP)
    category:DockMargin(0, 0, 0, 4)
    category:SetContents(contents)
    category:SetCookieName("liferp.admin." .. key)
    category:SetExpanded(category:GetCookieNumber("Open", expanded and 1 or 0) == 1)
    local function updateLabel()
        category:SetLabel((category:GetExpanded() and "-  " or "+  ") .. title)
    end
    category.OnToggle = updateLabel
    category.Header:SetFont("LifeRP.Body")
    category.Header:SetTextColor(UI.Theme.text)
    category.Header.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
    end
    category.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end
    updateLabel()
    return category
end

function UI.ReadOnlyText(parent, text)
    local entry = UI.TextEntry(parent)
    entry:SetMultiline(true)
    entry:SetEditable(false)
    entry:SetText(text or "")
    return entry
end

function UI.ComboBox(parent)
    local combo = vgui.Create("DComboBox", parent)
    combo:SetFont("LifeRP.Body")
    combo:SetTextColor(UI.Theme.text)
    combo.Paint = function(self, w, h)
        surface.SetDrawColor(self:IsHovered() and UI.Theme.border or UI.Theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end
    return combo
end

function UI.Panel(parent, x, y, width, height, accent)
    local panel = vgui.Create("DPanel", parent)
    panel:SetPos(x, y)
    panel:SetSize(width, height)
    panel.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panel)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(accent or UI.Theme.border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end
    return panel
end

function UI.ModelIcon(parent, model, x, y, size)
    if type(model) ~= "string" or model == "" then return end
    local icon = vgui.Create("SpawnIcon", parent)
    icon:SetPos(x, y)
    icon:SetSize(size, size)
    icon:SetModel(model)
    icon:SetMouseInputEnabled(false)
    return icon
end

function UI.PageHeading(parent, title, subtitle, width)
    local panel = UI.Panel(parent, 4, 0, width - 12, 72)
    local heading = UI.Label(panel, title, "LifeRP.Subtitle")
    heading:SetPos(10, 8)
    heading:SetSize(width - 32, 22)
    local detail = UI.Label(panel, subtitle, "LifeRP.Body", UI.Theme.muted)
    detail:SetPos(10, 34)
    detail:SetSize(width - 32, 30)
end

function UI.EmptyState(parent, title, message, width, y)
    local panel = UI.Panel(parent, 4, y or 80, width - 12, 100)
    local heading = UI.Label(panel, title, "LifeRP.Subtitle")
    heading:SetPos(10, 8)
    heading:SetSize(width - 32, 24)
    local detail = UI.Label(panel, message, "LifeRP.Body", UI.Theme.muted)
    detail:SetPos(10, 38)
    detail:SetSize(width - 32, 52)
    return panel
end

function UI.CreateTabs(parent, width, height)
    local sheet = vgui.Create("DPropertySheet", parent)
    sheet:SetSize(width, height)
    sheet:SetFadeTime(0)
    sheet.ContentWidth = width - 16
    sheet.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panel)
        surface.DrawRect(0, 28, w, h - 28)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawOutlinedRect(0, 28, w, h - 28, 1)
    end
    sheet.OnActiveTabChanged = function(self, _, tab)
        if self.OnTabChanged then self.OnTabChanged(tab) end
    end
    local addSheet = sheet.AddSheet
    function sheet:AddSheet(name, panel, icon)
        panel:SetSize(self.ContentWidth, height - 48)
        panel.ContentWidth = self.ContentWidth - 16
        local item = addSheet(self, name, panel, icon)
        local tab = item.Tab
        tab:SetFont("LifeRP.Body")
        tab:SetTextColor(UI.Theme.text)
        tab.GetTabHeight = function() return 28 end
        tab.Paint = function(button, w, h)
            surface.SetDrawColor(self:GetActiveTab() == button and UI.Theme.accentDark or UI.Theme.panelAlt)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(UI.Theme.border)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
        end
        return item
    end
    return sheet
end

function UI.Close(frame)
    if IsValid(frame) then frame:Remove() end
end

function UI.ItemColor(category)
    local colors = {
        Food = Color(120, 170, 90),
        Medical = Color(210, 95, 95),
        Weapons = Color(190, 145, 75),
        Tools = Color(150, 150, 150),
    }
    return colors[category] or Color(110, 120, 140)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Theme.Init(function(ctx)
    surface.CreateFont("LifeRP.HUD", { font = "Roboto", size = 22, weight = 600 })
    surface.CreateFont("LifeRP.HUDSmall", { font = "Roboto", size = 18, weight = 500 })
    local hudScale = math.Clamp(ScrH() / 1080, 1.0, 1.25)
    surface.CreateFont("LifeRP.HUDName", { font = "Roboto", size = math.floor(21 * hudScale), weight = 700 })
    surface.CreateFont("LifeRP.HUDTiny", { font = "Roboto", size = math.floor(16 * hudScale), weight = 600 })
    surface.CreateFont("LifeRP.HUDBar", { font = "Roboto", size = math.floor(18 * hudScale), weight = 700 })
    surface.CreateFont("LifeRP.HUDAmmo", { font = "Roboto", size = math.floor(36 * hudScale), weight = 700 })
    surface.CreateFont("LifeRP.Title", { font = "Roboto", size = 22, weight = 700 })
    surface.CreateFont("LifeRP.Subtitle", { font = "Roboto", size = 16, weight = 600 })
    surface.CreateFont("LifeRP.Body", { font = "Roboto", size = 14, weight = 400 })
    surface.CreateFont("LifeRP.Small", { font = "Roboto", size = 13, weight = 500 })
end)
