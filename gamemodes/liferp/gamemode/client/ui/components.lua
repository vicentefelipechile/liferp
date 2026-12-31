-- =========================================================================================================
-- LifeRP / client/ui/components.lua
-- Dock-first VGUI panels and factories used by every LifeRP menu.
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

local Components = LifeRP.Core.Extend("ui").To("components")

local HEADER_HEIGHT = 32
local CLOSE_SIZE = 28
local TAB_HEIGHT = 28
local ROW_HEIGHT = 72
local HEADING_HEIGHT = 64
local EMPTY_HEIGHT = 64
local BUTTON_DANGER_FILL = Color(110, 52, 46)
local BUTTON_DANGER_HOVER = Color(134, 64, 56)
local BUTTON_DANGER_TEXT = Color(238, 214, 208)
local TOOLBAR_HEIGHT = 36
local BUTTON_HEIGHT = 32
local ENTRY_HEIGHT = 32
local SCREEN_MARGIN = 32
local CONFIRM_WIDTH = 440
local CONFIRM_WIDTH_WIDE = 620
local CONFIRM_HEIGHT = 132
local CONFIRM_LINE_HEIGHT = 18
local CONFIRM_BUTTON_MIN = 96
local CONFIRM_BUTTON_PAD = 24
local CHIP_HEIGHT = 22
local CHIP_PAD = 8
local CATEGORY_HEIGHT = 32
local SWATCH_WIDTH = 8
local FONT_ALIASES = {
    DermaDefault = "LifeRP.Body",
    DermaDefaultBold = "LifeRP.Subtitle",
    DermaLarge = "LifeRP.Title",
}

UI.Spacing = {
    xs = 4,
    sm = 8,
    md = 12,
    lg = 16,
    xl = 24,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function theme()
    return UI.Theme
end

local function spacing(amount)
    if type(amount) == "number" then return amount end
    return UI.Spacing[amount or "md"]
end

local function paintPanel(_, w, h, fill, border)
    surface.SetDrawColor(fill)
    surface.DrawRect(0, 0, w, h)
    surface.SetDrawColor(border)
    surface.DrawOutlinedRect(0, 0, w, h, 1)
end

local function resolveFont(font)
    return FONT_ALIASES[font or "DermaDefault"] or font or "LifeRP.Body"
end

local function tabWidth(name)
    surface.SetFont("LifeRP.Body")
    local textW = surface.GetTextSize(tostring(name or ""))
    return math.max(72, math.ceil(textW + 24))
end

local function styleScrollBar(scroll)
    local performLayout = scroll.PerformLayoutInternal
    -- Derma may run a queued layout after the frame's children have been removed.
    scroll.PerformLayoutInternal = function(self)
        if not IsValid(self:GetCanvas()) or not IsValid(self:GetVBar()) then return end
        return performLayout(self)
    end
    local bar = scroll:GetVBar()
    bar:SetWide(UI.Spacing.md)
    bar.Paint = function() end
    if IsValid(bar.btnUp) then bar.btnUp.Paint = function() end end
    if IsValid(bar.btnDown) then bar.btnDown.Paint = function() end end
    if IsValid(bar.btnGrip) then
        bar.btnGrip.Paint = function(_, w, h)
            surface.SetDrawColor(theme().border)
            surface.DrawRect(0, 0, w, h)
        end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local FRAME = {}
function FRAME:Init()
    self.lblTitle:SetVisible(false)
    self.btnClose:SetVisible(false)
    self.btnMaxim:SetVisible(false)
    self.btnMinim:SetVisible(false)
    self:SetTitle("")
    self:SetDraggable(false)
    self:SetSizable(true)
    self:SetPaintShadow(false)
    self:SetScreenLock(true)
    self:ShowCloseButton(false)
    self:SetBackgroundBlur(false)
    self:DockPadding(0, 0, 0, 0)

    self.header = vgui.Create("DPanel", self)
    self.header:Dock(TOP)
    self.header:SetTall(HEADER_HEIGHT)
    self.header.Paint = function(_, w, h)
        surface.SetDrawColor(theme().panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(theme().accentDark)
        surface.DrawRect(0, h - 2, w, 2)
        draw.SimpleText(UI.FitText(self.frameTitle or "", "LifeRP.Subtitle", w - 64),
            "LifeRP.Subtitle", UI.Spacing.md, h / 2, theme().text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end

    self.closeButton = vgui.Create("DButton", self.header)
    self.closeButton:Dock(RIGHT)
    self.closeButton:SetWide(CLOSE_SIZE + UI.Spacing.sm)
    self.closeButton:DockMargin(0, UI.Spacing.xs, UI.Spacing.xs, UI.Spacing.xs)
    self.closeButton:SetText("")
    self.closeButton:SetTooltip("Close")
    self.closeButton.Paint = function(button, w, h)
        surface.SetDrawColor(button:IsHovered() and theme().accentDark or theme().panelAlt)
        surface.DrawRect(0, 0, w, h)
        draw.SimpleText("x", "LifeRP.Subtitle", w / 2, h / 2, theme().text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    self.closeButton.DoClick = function() self:Close() end

    self.body = vgui.Create("DPanel", self)
    self.body:Dock(FILL)
    self.body:DockPadding(UI.Spacing.md, UI.Spacing.md, UI.Spacing.md, UI.Spacing.md)
    self.body.Paint = function() end
    self.frameTitle = ""
end
function FRAME:OnChildAdded(child)
    if child == self.header or child == self.body then return end
    if child == self.lblTitle or child == self.btnClose or child == self.btnMaxim or child == self.btnMinim then return end
    if IsValid(self.body) and child:GetParent() == self then
        child:SetParent(self.body)
    end
end
function FRAME:SetFrameTitle(title)
    self.frameTitle = title or ""
end
function FRAME:GetContent()
    return self.body
end
function FRAME:Paint(w, h)
    surface.SetDrawColor(theme().background)
    surface.DrawRect(0, 0, w, h)
    surface.SetDrawColor(theme().border)
    surface.DrawOutlinedRect(0, 0, w, h, 1)
    surface.SetDrawColor(theme().muted)
    surface.DrawLine(w - 14, h - 2, w - 2, h - 14)
    surface.DrawLine(w - 20, h - 2, w - 2, h - 20)
    return true
end
function FRAME:PerformLayout(w, h)
    self.header:SetTall(HEADER_HEIGHT)
end
vgui.Register("LifeRP.Frame", FRAME, "DFrame")

local CONTAINER = {}
function CONTAINER:Init()
    self:DockPadding(UI.Spacing.md, UI.Spacing.md, UI.Spacing.md, UI.Spacing.md)
    self.Paint = function() end
end
function CONTAINER:SetPad(amount)
    local pad = spacing(amount)
    self:DockPadding(pad, pad, pad, pad)
end
vgui.Register("LifeRP.Container", CONTAINER, "DPanel")

local CARD = {}
function CARD:Init()
    self:DockPadding(UI.Spacing.md, UI.Spacing.sm, UI.Spacing.md, UI.Spacing.sm)
    self.accent = theme().border
    self.Paint = function(panel, w, h)
        paintPanel(panel, w, h, theme().panel, panel.accent or theme().border)
    end
end
function CARD:SetAccent(color)
    self.accent = color or theme().border
end
vgui.Register("LifeRP.Card", CARD, "DPanel")

local SCROLL = {}
function SCROLL:Init()
    styleScrollBar(self)
    self:GetCanvas():DockPadding(0, 0, UI.Spacing.xs, 0)
end
vgui.Register("LifeRP.Scroll", SCROLL, "DScrollPanel")

local LIST = {}
function LIST:Init()
    self.Paint = function() end
end
function LIST:OnChildAdded(child)
    child:Dock(TOP)
    child:DockMargin(0, 0, 0, UI.Spacing.sm)
end
function LIST:PerformLayout()
    self:SizeToChildren(false, true)
end
vgui.Register("LifeRP.List", LIST, "DPanel")

local TOOLBAR = {}
function TOOLBAR:Init()
    self:SetTall(TOOLBAR_HEIGHT)
    self.Paint = function() end
end
function TOOLBAR:OnChildAdded(child)
    child:Dock(LEFT)
    child:DockMargin(0, 0, UI.Spacing.sm, 0)
end
vgui.Register("LifeRP.Toolbar", TOOLBAR, "DPanel")

local HEADING = {}
function HEADING:Init()
    self:SetTall(HEADING_HEIGHT)
    self:DockPadding(UI.Spacing.md, UI.Spacing.sm, UI.Spacing.md, UI.Spacing.sm)
    self.Paint = function(_, w, h)
        paintPanel(_, w, h, theme().panel, theme().border)
    end
    self.title = vgui.Create("LifeRP.Label", self)
    self.title:Dock(TOP)
    self.title:SetTall(22)
    self.title:SetFont("LifeRP.Label")
    self.subtitle = vgui.Create("LifeRP.Label", self)
    self.subtitle:Dock(FILL)
    self.subtitle:SetFont("LifeRP.Body")
    self.subtitle:SetTextColor(theme().muted)
end
function HEADING:SetHeading(title, subtitle)
    self.title:SetText(string.upper(title or ""))
    self.subtitle:SetText(subtitle or "")
end
vgui.Register("LifeRP.Heading", HEADING, "DPanel")

local EMPTY = {}
function EMPTY:Init()
    self:SetTall(EMPTY_HEIGHT)
    self:DockPadding(UI.Spacing.md, UI.Spacing.sm, UI.Spacing.md, UI.Spacing.sm)
    self.Paint = function(_, w, h)
        paintPanel(_, w, h, theme().panel, theme().border)
    end
    self.title = vgui.Create("LifeRP.Label", self)
    self.title:Dock(TOP)
    self.title:SetTall(24)
    self.title:SetFont("LifeRP.Subtitle")
    self.message = vgui.Create("LifeRP.Label", self)
    self.message:Dock(FILL)
    self.message:SetFont("LifeRP.Body")
    self.message:SetTextColor(theme().muted)
end
function EMPTY:SetEmpty(title, message)
    self.title:SetText(title or "")
    self.message:SetText(message or "")
end
vgui.Register("LifeRP.Empty", EMPTY, "DPanel")

local BUTTON = {}
function BUTTON:Init()
    self:SetText("")
    self:SetTall(BUTTON_HEIGHT)
    self.tone = nil
    self.LifeRPActive = false
end
function BUTTON:SetTone(tone)
    self.tone = tone
end
function BUTTON:Paint(w, h)
    local enabled = self:IsEnabled()
    local hovered = enabled and self:IsHovered()
    local active = self.LifeRPActive or self.tone == "primary"
    local fill = theme().panelAlt
    local textColor = theme().text
    if self.tone == "danger" then
        fill = hovered and BUTTON_DANGER_HOVER or BUTTON_DANGER_FILL
        textColor = BUTTON_DANGER_TEXT
    elseif active then
        fill = hovered and theme().accent or theme().accentDark
    elseif hovered then
        fill = theme().border
    end
    if not enabled then
        fill = theme().panelAlt
        textColor = theme().muted
    end
    surface.SetDrawColor(fill)
    surface.DrawRect(0, 0, w, h)
    surface.SetDrawColor(theme().border)
    surface.DrawOutlinedRect(0, 0, w, h, 1)
    draw.SimpleText(UI.FitText(self:GetText() or "", "LifeRP.Body", math.max(8, w - 12)),
        "LifeRP.Body", w / 2, h / 2, textColor, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    return true
end
vgui.Register("LifeRP.Button", BUTTON, "DButton")

local LABEL = {}
function LABEL:Init()
    self:SetFont("LifeRP.Body")
    self:SetTextColor(theme().text)
    self:SetWrap(true)
    -- Fixed label bounds keep long server/configuration text out of adjacent controls.
    self:SetAutoStretchVertical(false)
end
function LABEL:SetText(value)
    local base = vgui.GetControlTable("DLabel")
    base.SetText(self, value)
    self:SetTooltip(value)
end
vgui.Register("LifeRP.Label", LABEL, "DLabel")

local ENTRY = {}
function ENTRY:Init()
    self:SetFont("LifeRP.Body")
    self:SetTextColor(theme().text)
    self:SetCursorColor(theme().accent)
    self:SetHighlightColor(theme().accentDark)
    self:SetTall(ENTRY_HEIGHT)
end
function ENTRY:Paint(w, h)
    surface.SetDrawColor(theme().panel)
    surface.DrawRect(0, 0, w, h)
    surface.SetDrawColor(self:HasFocus() and theme().accent or theme().border)
    surface.DrawOutlinedRect(0, 0, w, h, 1)
    if self:HasFocus() then
        surface.SetDrawColor(theme().accent)
        surface.DrawRect(0, h - 2, w, 2)
    end
    if self:GetValue() == "" and not self:HasFocus() then
        draw.SimpleText(UI.FitText(self:GetPlaceholderText() or "", "LifeRP.Body", w - 10),
            "LifeRP.Body", 5, 6, theme().muted)
    end
    self:DrawTextEntryText(self:GetTextColor(), theme().accentDark, theme().accent)
    return true
end
vgui.Register("LifeRP.Entry", ENTRY, "DTextEntry")

local TABS = {}
function TABS:Init()
    self.Items = {}
    self.activeName = nil
    self.Paint = function() end
    self.bar = vgui.Create("DPanel", self)
    self.bar:Dock(TOP)
    self.bar:SetTall(TAB_HEIGHT)
    self.bar.Paint = function() end
    self.content = vgui.Create("DPanel", self)
    self.content:Dock(FILL)
    self.content:DockMargin(0, UI.Spacing.sm, 0, 0)
    self.content.Paint = function(_, w, h)
        paintPanel(_, w, h, theme().panel, theme().border)
    end
    self.content:DockPadding(UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm)
end
function TABS:AddSheet(name, panel, icon)
    panel:SetParent(self.content)
    panel:Dock(FILL)
    panel:SetVisible(false)
    panel.ContentWidth = self.content:GetWide() - UI.Spacing.lg
    local tab = vgui.Create("LifeRP.Button", self.bar)
    tab:Dock(LEFT)
    tab:DockMargin(0, 0, UI.Spacing.xs, 0)
    tab:SetText(name)
    tab:SetWide(tabWidth(name))
    tab.LifeRPBaseWide = tab:GetWide()
    tab.DoClick = function() self:SetActiveTab(name) end
    tab.Paint = function(button, w, h)
        local selected = self.activeName == name
        surface.SetDrawColor(selected and theme().accentDark or theme().panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(theme().border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        if selected then
            surface.SetDrawColor(theme().accent)
            surface.DrawRect(0, h - 3, w, 3)
        end
        draw.SimpleText(name, "LifeRP.Body", w / 2, h / 2, theme().text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        return true
    end
    local item = { Name = name, Tab = tab, Panel = panel, Icon = icon }
    self.Items[#self.Items + 1] = item
    if not self.activeName then self:SetActiveTab(name) end
    return item
end
function TABS:AddAction(name, callback)
    local tab = vgui.Create("LifeRP.Button", self.bar)
    tab:Dock(LEFT)
    tab:DockMargin(0, 0, UI.Spacing.xs, 0)
    tab:SetText(name)
    tab:SetWide(tabWidth(name))
    tab.DoClick = callback
    tab.Paint = function(button, w, h)
        surface.SetDrawColor(theme().panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(theme().border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        draw.SimpleText(name, "LifeRP.Body", w / 2, h / 2, theme().text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        return true
    end
    return tab
end
function TABS:SetSheetVisible(name, visible)
    for _, item in ipairs(self.Items) do
        if item.Name == name then
            visible = visible == true
            item.Hidden = not visible
            item.Tab:SetVisible(visible)
            if not visible and self.activeName == name then
                for _, candidate in ipairs(self.Items) do
                    if not candidate.Hidden then
                        self:SetActiveTab(candidate.Name)
                        break
                    end
                end
            end
            self:InvalidateLayout(true)
            return
        end
    end
end
function TABS:SetActiveTab(target)
    local name = target
    if type(target) ~= "string" then
        for _, item in ipairs(self.Items) do
            if item.Tab == target then name = item.Name end
        end
    end
    for _, item in ipairs(self.Items) do
        if item.Name == name and item.Hidden then return end
    end
    local previous = self.activeName
    self.activeName = name
    for _, item in ipairs(self.Items) do
        local active = item.Name == name
        item.Panel:SetVisible(active)
        item.Panel.ContentWidth = self.content:GetWide() - UI.Spacing.lg
        if active then item.Panel:InvalidateLayout(true) end
    end
    if previous ~= name and self.OnTabChanged then
        for _, item in ipairs(self.Items) do
            if item.Name == name then self.OnTabChanged(item.Tab) end
        end
    end
end
function TABS:GetActiveTab()
    for _, item in ipairs(self.Items) do
        if item.Name == self.activeName and not item.Hidden then return item.Tab end
    end
end
function TABS:PerformLayout(w, h)
    self.ContentWidth = w - UI.Spacing.lg
    for _, item in ipairs(self.Items) do
        item.Panel.ContentWidth = self.ContentWidth
    end
    local total = 0
    for _, item in ipairs(self.Items) do
        if not item.Hidden then
            total = total + (item.Tab.LifeRPBaseWide or item.Tab:GetWide()) + UI.Spacing.xs
        end
    end
    if total > w then
        local scale = w / total
        for _, item in ipairs(self.Items) do
            if not item.Hidden then
                item.Tab:SetWide(math.max(52, math.floor((item.Tab.LifeRPBaseWide or item.Tab:GetWide()) * scale)))
            end
        end
    else
        for _, item in ipairs(self.Items) do
            if not item.Hidden and item.Tab.LifeRPBaseWide then item.Tab:SetWide(item.Tab.LifeRPBaseWide) end
        end
    end
end
vgui.Register("LifeRP.TabSheet", TABS, "DPanel")

local ITEMROW = {}
function ITEMROW:Init()
    self:SetTall(ROW_HEIGHT)
    self:DockPadding(UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm)
    self.accent = theme().border
    self.Paint = function(panel, w, h)
        paintPanel(panel, w, h, panel:IsHovered() and theme().panelAlt or theme().panel,
            panel.accent or theme().border)
    end
    self.lead = vgui.Create("DPanel", self)
    self.lead:Dock(LEFT)
    self.lead:SetWide(0)
    self.lead:DockMargin(0, 0, UI.Spacing.sm, 0)
    self.lead.Paint = function() end
    self.actions = vgui.Create("LifeRP.Toolbar", self)
    self.actions:Dock(RIGHT)
    self.actions:SetWide(0)
    self.body = vgui.Create("DPanel", self)
    self.body:Dock(FILL)
    self.body.Paint = function() end
    self.title = vgui.Create("LifeRP.Label", self.body)
    self.title:Dock(TOP)
    self.title:SetTall(24)
    self.title:SetFont("LifeRP.Subtitle")
    self.detail = vgui.Create("LifeRP.Label", self.body)
    self.detail:Dock(FILL)
    self.detail:SetFont("LifeRP.Body")
    self.detail:SetTextColor(theme().muted)
end
function ITEMROW:SetAccent(color)
    self.accent = color or theme().border
end
function ITEMROW:SetTitle(text)
    self.title:SetText(text or "")
end
function ITEMROW:SetDetail(text)
    self.detail:SetText(text or "")
end
function ITEMROW:SetLeadWidth(width)
    self.lead:SetWide(width or 0)
end
function ITEMROW:GetLead()
    return self.lead
end
function ITEMROW:AddAction(button, width)
    button:SetParent(self.actions)
    button:Dock(RIGHT)
    button:DockMargin(UI.Spacing.sm, 0, 0, 0)
    button:SetWide(width or 104)
    self.actions:SetWide(self.actions:GetWide() + (width or 104) + UI.Spacing.sm)
    return button
end
function ITEMROW:GetBody()
    return self.body
end
vgui.Register("LifeRP.ItemRow", ITEMROW, "DPanel")

local CATEGORY = {}
function CATEGORY:Init()
    self:Dock(TOP)
    self:DockMargin(0, 0, 0, UI.Spacing.sm)
    self.expanded = true
    self.accent = theme().border
    self.title = ""
    self.Paint = function() end
    self.header = vgui.Create("DButton", self)
    self.header:Dock(TOP)
    self.header:SetTall(CATEGORY_HEIGHT)
    self.header:SetText("")
    self.header.Paint = function(_, w, h)
        surface.SetDrawColor(theme().panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(self.accent)
        surface.DrawRect(0, 0, SWATCH_WIDTH, h)
        draw.SimpleText(self.expanded and "-" or "+", "LifeRP.Subtitle", SWATCH_WIDTH + UI.Spacing.sm, h / 2,
            theme().muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        draw.SimpleText(self.title, "LifeRP.Subtitle", SWATCH_WIDTH + UI.Spacing.lg, h / 2,
            theme().text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end
    self.header.DoClick = function()
        self:SetExpanded(not self.expanded)
    end
    self.body = vgui.Create("DPanel", self)
    self.body:Dock(TOP)
    self.body:DockMargin(0, UI.Spacing.xs, 0, 0)
    self.body.Paint = function() end
    self.body.OnChildAdded = function(_, child)
        child:Dock(TOP)
        child:DockMargin(0, 0, 0, UI.Spacing.sm)
    end
end
function CATEGORY:SetCategory(title, color)
    self.title = title or ""
    self.accent = color or theme().border
end
function CATEGORY:GetBody()
    return self.body
end
function CATEGORY:SetExpanded(expanded)
    self.expanded = expanded
    self.body:SetVisible(expanded)
    self:InvalidateLayout(true)
    local parent = self:GetParent()
    if IsValid(parent) then parent:InvalidateLayout(true) end
end
function CATEGORY:PerformLayout()
    if self.expanded then
        self.body:SizeToChildren(false, true)
        self:SetTall(CATEGORY_HEIGHT + UI.Spacing.xs + self.body:GetTall())
        return
    end
    self:SetTall(CATEGORY_HEIGHT)
end
vgui.Register("LifeRP.Category", CATEGORY, "DPanel")

function UI.Pad(panel, amount)
    local pad = spacing(amount)
    panel:DockPadding(pad, pad, pad, pad)
end

function UI.Frame(title, width, height)
    local frame = vgui.Create("LifeRP.Frame")
    local wide = math.min(width, ScrW() - SCREEN_MARGIN)
    local tall = math.min(height, ScrH() - SCREEN_MARGIN)
    frame:SetSize(wide, tall)
    frame:SetMinWidth(math.max(320, math.floor(wide * 0.55)))
    frame:SetMinHeight(math.max(240, math.floor(tall * 0.55)))
    frame:Center()
    frame:SetFrameTitle(title)
    frame:MakePopup()
    return frame
end

function UI.Button(parent, text, callback, tone)
    local button = vgui.Create("LifeRP.Button", parent)
    button:SetText(text)
    button:SetTone(tone)
    if callback then button.DoClick = callback end
    return button
end

function UI.Label(parent, text, font, color)
    local label = vgui.Create("LifeRP.Label", parent)
    label:SetFont(resolveFont(font))
    label:SetTextColor(color or theme().text)
    label:SetText(text or "")
    return label
end

function UI.TextEntry(parent, class)
    local entry
    if class and class ~= "DTextEntry" then
        entry = vgui.Create(class, parent)
        entry:SetFont("LifeRP.Body")
        entry:SetTextColor(theme().text)
        entry:SetCursorColor(theme().accent)
        entry:SetHighlightColor(theme().accentDark)
        entry.Paint = function(self, w, h)
            surface.SetDrawColor(theme().panel)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(self:HasFocus() and theme().accent or theme().border)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
            if self:HasFocus() then
                surface.SetDrawColor(theme().accent)
                surface.DrawRect(0, h - 2, w, 2)
            end
            self:DrawTextEntryText(self:GetTextColor(), theme().accentDark, theme().accent)
        end
    else
        entry = vgui.Create("LifeRP.Entry", parent)
    end
    return entry
end

function UI.Scroll(parent)
    return vgui.Create("LifeRP.Scroll", parent)
end

function UI.Tabs(parent)
    return vgui.Create("LifeRP.TabSheet", parent)
end

function UI.Card(parent, accent)
    local card = vgui.Create("LifeRP.Card", parent)
    if accent then card:SetAccent(accent) end
    return card
end

function UI.List(parent)
    local list = vgui.Create("LifeRP.List", parent)
    if parent.AddItem then parent:AddItem(list) end
    list:Dock(TOP)
    return list
end

function UI.Toolbar(parent)
    local bar = vgui.Create("LifeRP.Toolbar", parent)
    bar:Dock(TOP)
    bar:DockMargin(0, 0, 0, UI.Spacing.sm)
    return bar
end

function UI.Heading(parent, title, subtitle)
    local heading = vgui.Create("LifeRP.Heading", parent)
    heading:Dock(TOP)
    heading:DockMargin(0, 0, 0, UI.Spacing.sm)
    heading:SetHeading(title, subtitle)
    return heading
end

function UI.Empty(parent, title, message)
    local empty = vgui.Create("LifeRP.Empty", parent)
    empty:Dock(TOP)
    empty:DockMargin(0, 0, 0, UI.Spacing.sm)
    empty:SetEmpty(title, message)
    return empty
end

function UI.ItemRow(parent)
    local row = vgui.Create("LifeRP.ItemRow", parent)
    row:Dock(TOP)
    row:DockMargin(0, 0, 0, UI.Spacing.sm)
    return row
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
    combo:SetTextColor(theme().text)
    combo:SetTall(ENTRY_HEIGHT)
    combo.Paint = function(self, w, h)
        surface.SetDrawColor(self:IsHovered() and theme().border or theme().panelAlt)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(theme().border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end
    return combo
end

function UI.Collapsible(parent, title, key, contents, expanded)
    local category = vgui.Create("DCollapsibleCategory", parent)
    category:SetHeaderHeight(28)
    category:SetAnimTime(0)
    category:Dock(TOP)
    category:DockMargin(0, 0, 0, UI.Spacing.xs)
    category:SetContents(contents)
    category:SetCookieName("liferp.admin." .. key)
    category:SetExpanded(category:GetCookieNumber("Open", expanded and 1 or 0) == 1)
    local function updateLabel()
        category:SetLabel((category:GetExpanded() and "-  " or "+  ") .. title)
    end
    category.OnToggle = updateLabel
    category.Header:SetFont("LifeRP.Body")
    category.Header:SetTextColor(theme().text)
    category.Header.Paint = function(_, w, h)
        surface.SetDrawColor(theme().panelAlt)
        surface.DrawRect(0, 0, w, h)
    end
    category.Paint = function(_, w, h)
        surface.SetDrawColor(theme().border)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end
    updateLabel()
    return category
end

function UI.ModelIcon(parent, model, size)
    if type(model) ~= "string" or model == "" then return end
    local icon = vgui.Create("SpawnIcon", parent)
    icon:SetSize(size, size)
    icon:SetModel(model)
    icon:SetMouseInputEnabled(false)
    return icon
end

function UI.ConfirmAction(parent, message, callback, extra)
    extra = extra or {}
    local sent = false
    local lines = 1
    for _ in string.gmatch(message, "\n") do
        lines = lines + 1
    end
    local wide = extra.third and CONFIRM_WIDTH_WIDE or CONFIRM_WIDTH
    local tall = CONFIRM_HEIGHT + (lines - 1) * CONFIRM_LINE_HEIGHT
    local dialog = UI.Frame(extra.title or "Confirm", wide, tall)
    local actions = vgui.Create("DPanel", dialog)
    actions:Dock(BOTTOM)
    actions:SetTall(BUTTON_HEIGHT)
    actions:DockMargin(0, UI.Spacing.md, 0, 0)
    actions.Paint = function() end

    local function fitButton(button)
        surface.SetFont("LifeRP.Body")
        local textW = surface.GetTextSize(button:GetText())
        button:SetWide(math.max(CONFIRM_BUTTON_MIN, textW + CONFIRM_BUTTON_PAD))
        button:Dock(RIGHT)
        button:DockMargin(UI.Spacing.sm, 0, 0, 0)
    end

    local confirm = UI.Button(actions, extra.confirm or "Confirm", function()
        if sent or not IsValid(parent) or not IsValid(dialog) then return end
        sent = true
        dialog:Remove()
        callback()
    end, extra.danger and "danger" or "primary")
    fitButton(confirm)
    local cancel = UI.Button(actions, extra.cancel or "Cancel", function() dialog:Remove() end)
    fitButton(cancel)
    if extra.third then
        local third = UI.Button(actions, extra.third, function()
            if sent or not IsValid(dialog) then return end
            sent = true
            dialog:Remove()
            extra.onThird()
        end)
        fitButton(third)
    end

    -- A confirm is a short question, not an editable admin text box.
    local label = UI.Label(dialog, message, "LifeRP.Body")
    label:Dock(FILL)
    label:SetWrap(true)
    label:SetContentAlignment(7)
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

function UI.Close(frame)
    if IsValid(frame) then frame:Remove() end
end

function UI.FillScroll(scroll)
    local list = vgui.Create("LifeRP.List", scroll)
    scroll:AddItem(list)
    list:Dock(TOP)
    return list
end

function UI.Chip(parent, text, color)
    local chip = vgui.Create("DPanel", parent)
    chip:SetTall(CHIP_HEIGHT)
    surface.SetFont("LifeRP.Small")
    chip:SetWide(surface.GetTextSize(text or "") + CHIP_PAD * 2)
    chip.Paint = function(_, w, h)
        local fill = color or theme().panelAlt
        surface.SetDrawColor(fill.r, fill.g, fill.b, 200)
        surface.DrawRect(0, 0, w, h)
        draw.SimpleText(text or "", "LifeRP.Small", w / 2, h / 2, theme().text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    return chip
end

function UI.Category(parent, title, color)
    local category = vgui.Create("LifeRP.Category", parent)
    category:SetCategory(title, color)
    return category
end

function UI.SetRowVisible(panel, visible, tall)
    panel:SetVisible(visible)
    panel:SetTall(visible and tall or 0)
    panel:DockMargin(0, 0, 0, visible and UI.Spacing.sm or 0)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Components.Start(function(ctx)
end)
