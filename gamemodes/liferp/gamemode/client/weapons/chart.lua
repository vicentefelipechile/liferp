-- =========================================================================================================
-- LifeRP / client/weapons/chart.lua
-- Line chart panel for weapon usage over time: primary series with area fill, comparison series on top.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local ChartNode = LifeRP.Core.Extend("weapons").To("chart")

local MARGIN_LEFT = 46
local MARGIN_RIGHT = 10
local MARGIN_TOP = 10
local MARGIN_BOTTOM = 22
local GRID_LINES = 4
local MAX_X_LABELS = 8
local POINT_RADIUS = 3
local FONT = "LifeRP.Small"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function drawCircle(x, y, radius, color)
    local points = {}
    local segments = 12
    for segment = 0, segments - 1 do
        local angle = (segment / segments) * math.pi * 2
        points[#points + 1] = { x = x + math.cos(angle) * radius, y = y + math.sin(angle) * radius }
    end
    surface.SetDrawColor(color)
    surface.DrawPoly(points)
end

local function brighten(color, amount)
    return Color(math.min(255, color.r + amount), math.min(255, color.g + amount), math.min(255, color.b + amount), color.a)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local CHART = {}

function CHART:Init()
    self.series = {}
    self.labels = {}
    self.valueFormatter = nil
    self.hoverIndex = nil
end

function CHART:SetValueFormatter(fn)
    self.valueFormatter = fn
end

function CHART:SetChartData(labels, series)
    self.labels = labels or {}
    self.series = series or {}
    self.hoverIndex = nil
    self:SetTooltip("")
    self:InvalidateLayout()
end

function CHART:formatValue(value)
    if self.valueFormatter then return self.valueFormatter(value) end
    return tostring(math.floor(value))
end

function CHART:plotArea(w, h)
    local left = MARGIN_LEFT
    local top = MARGIN_TOP
    local plotW = math.max(1, w - MARGIN_LEFT - MARGIN_RIGHT)
    local plotH = math.max(1, h - MARGIN_TOP - MARGIN_BOTTOM)
    return left, top, plotW, plotH
end

function CHART:pointAt(index, count, w, h, maxValue)
    local left, top, plotW, plotH = self:plotArea(w, h)
    local fraction = count > 1 and (index - 1) / (count - 1) or 0
    return left + fraction * plotW, top + plotH
end

function CHART:indexForMouse(w)
    local count = #self.labels
    if count == 0 then return nil end
    local left, _, plotW = self:plotArea(w, 0)
    local fraction = (self.MouseX(self) - left) / plotW
    if fraction < 0 or fraction > 1 then return nil end
    if count == 1 then return 1 end
    return math.max(1, math.min(count, math.floor(fraction * (count - 1) + 1.5)))
end

function CHART:Think()
    local index = self:indexForMouse(self:GetWide())
    if index == self.hoverIndex then return end
    self.hoverIndex = index
    if not index then
        self:SetTooltip("")
        return
    end
    local lines = { tostring(self.labels[index] or "") }
    for _, serie in ipairs(self.series) do
        local value = serie.points[index] or 0
        lines[#lines + 1] = serie.label .. ": " .. self:formatValue(value)
    end
    self:SetTooltip(table.concat(lines, "\n"))
end

function CHART:Paint(w, h)
    local theme = UI.Theme
    local left, top, plotW, plotH = self:plotArea(w, h)
    local bottom = top + plotH

    surface.SetDrawColor(theme.panel)
    surface.DrawRect(0, 0, w, h)

    local maxValue = 0
    for _, serie in ipairs(self.series) do
        for _, value in ipairs(serie.points) do
            if value > maxValue then maxValue = value end
        end
    end

    for line = 0, GRID_LINES do
        local fraction = line / GRID_LINES
        local y = bottom - fraction * plotH
        surface.SetDrawColor(theme.border)
        surface.DrawLine(left, y, left + plotW, y)
        draw.SimpleText(self:formatValue(maxValue * fraction), FONT, left - 6, y, theme.muted, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
    end

    local count = #self.labels
    if count > 0 then
        local step = math.max(1, math.ceil(count / MAX_X_LABELS))
        for index = 1, count, step do
            local x = self:pointAt(index, count, w, h, maxValue)
            draw.SimpleText(tostring(self.labels[index]), FONT, x, bottom + 6, theme.muted, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
        end
    end
    -- The last label always shows so the axis end stays readable at any range length.
    if count > 1 and (count - 1) % math.max(1, math.ceil(count / MAX_X_LABELS)) ~= 0 then
        local x = self:pointAt(count, count, w, h, maxValue)
        draw.SimpleText(tostring(self.labels[count]), FONT, x, bottom + 6, theme.muted, TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP)
    end

    if #self.series == 0 or maxValue <= 0 then
        draw.SimpleText("No data yet", "LifeRP.Body", w / 2, h / 2, theme.muted, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        return
    end

    local function yFor(value)
        return bottom - (value / maxValue) * plotH
    end

    -- Comparison series first, primary series last so it stays on top.
    local ordered = {}
    for _, serie in ipairs(self.series) do
        if not serie.primary then ordered[#ordered + 1] = serie end
    end
    for _, serie in ipairs(self.series) do
        if serie.primary then ordered[#ordered + 1] = serie end
    end

    for _, serie in ipairs(ordered) do
        local points = serie.points
        if serie.primary then
            local polygon = {}
            for index = 1, #points do
                local x = self:pointAt(index, count, w, h, maxValue)
                polygon[#polygon + 1] = { x = x, y = yFor(points[index] or 0) }
            end
            local firstX = self:pointAt(1, count, w, h, maxValue)
            local lastX = self:pointAt(#points, count, w, h, maxValue)
            polygon[#polygon + 1] = { x = lastX, y = bottom }
            polygon[#polygon + 1] = { x = firstX, y = bottom }
            local fill = Color(serie.color.r, serie.color.g, serie.color.b, 50)
            surface.SetDrawColor(fill)
            surface.DrawPoly(polygon)
        end

        local color = serie.color
        if self.hoverIndex and serie.primary then color = brighten(color, 40) end
        surface.SetDrawColor(color)
        for index = 1, #points - 1 do
            local x1 = self:pointAt(index, count, w, h, maxValue)
            local x2 = self:pointAt(index + 1, count, w, h, maxValue)
            local y1 = yFor(points[index] or 0)
            local y2 = yFor(points[index + 1] or 0)
            surface.DrawLine(x1, y1, x2, y2)
            if serie.primary then
                surface.DrawLine(x1, y1 - 1, x2, y2 - 1)
                surface.DrawLine(x1, y1 + 1, x2, y2 + 1)
            end
        end
        if serie.primary then
            for index = 1, #points do
                local x = self:pointAt(index, count, w, h, maxValue)
                drawCircle(x, yFor(points[index] or 0), POINT_RADIUS, color)
            end
        end
    end

    if self.hoverIndex and count > 0 then
        local x = self:pointAt(self.hoverIndex, count, w, h, maxValue)
        surface.SetDrawColor(theme.text)
        surface.DrawLine(x, top, x, bottom)
    end
    return true
end
vgui.Register("LifeRP.WeaponChart", CHART, "DPanel")

-- =========================================================================================================
-- Registration
-- =========================================================================================================

ChartNode.Start(function(ctx)
end)
