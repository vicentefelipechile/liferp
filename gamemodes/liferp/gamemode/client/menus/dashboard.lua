-- =========================================================================================================
-- LifeRP / client/menus/dashboard.lua
-- F4 dashboard: live online/economy/job-distribution donuts, richest player, favourite jobs and online staff.
-- =========================================================================================================
-- =========================================================================================================
-- Imports
-- =========================================================================================================
local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local Dashboard = LifeRP.Core.Extend("menus").To("dashboard")
local Shared = Dashboard.Category().Shared

local DONUT_W = 168
local DONUT_H = 168
local DONUT_ROW_H = 168
local RICHEST_ICON = 88
local RICHEST_LABELS_Y = 90
local FAV_CARD_H = 60
local STAFF_ROW_H = 52
local GRID_GAP = 8

local statsData = nil
local onlineDonut, moneyDonut, jobsDonut, richestPanel, richestIcon
local richestNameLabel, richestAmountLabel, richestPercentLabel
local favouritesHost, staffHost
local built = false

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function compactMoney(amount)
    local value = tonumber(amount) or 0
    if value >= 1000000 then return string.format("$%.2fM", value / 1000000) end
    if value >= 1000 then return string.format("$%.1fK", value / 1000) end
    return UI.Money(value)
end

local function drawRing(cx, cy, outerR, innerR, startFrac, endFrac, color)
    if endFrac <= startFrac then return end
    local steps = math.max(1, math.ceil((endFrac - startFrac) * 48))
    draw.NoTexture()
    surface.SetDrawColor(color)
    for i = 0, steps - 1 do
        local first = -90 + (startFrac + (endFrac - startFrac) * i / steps) * 360
        local second = -90 + (startFrac + (endFrac - startFrac) * (i + 1) / steps) * 360
        surface.DrawPoly({
            { x = cx + math.cos(math.rad(first)) * outerR, y = cy + math.sin(math.rad(first)) * outerR },
            { x = cx + math.cos(math.rad(second)) * outerR, y = cy + math.sin(math.rad(second)) * outerR },
            { x = cx + math.cos(math.rad(second)) * innerR, y = cy + math.sin(math.rad(second)) * innerR },
            { x = cx + math.cos(math.rad(first)) * innerR, y = cy + math.sin(math.rad(first)) * innerR },
        })
    end
end

local function drawDonut(panel, w, h)
    local cx, cy = w / 2, h / 2
    local outerR = math.min(w, h) / 2 - 4
    local innerR = outerR - 15
    drawRing(cx, cy, outerR, innerR, 0, 1, UI.Theme.border)
    local cursor = 0
    for _, segment in ipairs(panel._segments or {}) do
        drawRing(cx, cy, outerR, innerR, cursor, cursor + segment.frac, segment.color)
        cursor = cursor + segment.frac
    end
    if panel._centerTop and panel._centerTop ~= "" then
        draw.SimpleText(UI.FitText(panel._centerTop, "LifeRP.Small", outerR * 1.6), "LifeRP.Small", cx, cy - 11,
            UI.Theme.muted, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    if panel._centerBottom and panel._centerBottom ~= "" then
        draw.SimpleText(UI.FitText(panel._centerBottom, "LifeRP.Subtitle", outerR * 1.6), "LifeRP.Subtitle", cx, cy + 11,
            UI.Theme.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
end

local function donutPanel(parent)
    local panel = vgui.Create("DPanel", parent)
    panel:SetSize(DONUT_W, DONUT_H)
    panel._segments = {}
    panel.Paint = function(self, w, h) drawDonut(self, w, h) end
    return panel
end

local function jobColorOf(jobId)
    for _, job in ipairs(LifeRP.Config.Get("jobs") or {}) do
        if job.id == jobId and type(job.color) == "table" then
            return Color(job.color[1] or 160, job.color[2] or 160, job.color[3] or 160)
        end
    end
    return UI.Theme.muted
end

local function groupLabelOf(ply)
    local group = ply:GetUserGroup()
    return (group:gsub("^%l", string.upper))
end

local function groupColorOf(ply)
    if ply:IsSuperAdmin() then return UI.Theme.accent end
    if ply:IsAdmin() then return UI.Theme.good end
    return UI.Theme.muted
end

local function openProfile(ply)
    if IsValid(ply) then ply:ShowProfile() end
end

local function buildFavouriteCards()
    if not IsValid(favouritesHost) then return end
    favouritesHost:Clear()
    local favourites = Shared.GetJobFavourites()
    local jobsById = {}
    for _, job in ipairs(LifeRP.Config.Get("jobs") or {}) do jobsById[job.id] = job end
    if #favourites == 0 then
        local empty = UI.Label(favouritesHost, "No favourite jobs yet. Star a job in the Jobs tab.", "LifeRP.Small", UI.Theme.muted)
        empty:Dock(TOP)
        empty:SetTall(24)
        return
    end
    for _, jobId in ipairs(favourites) do
        local job = jobsById[jobId]
        if job then
            local card = vgui.Create("DPanel", favouritesHost)
            card:Dock(TOP)
            card:SetTall(FAV_CARD_H)
            card:DockMargin(0, 0, 0, GRID_GAP)
            card.Paint = function(self, w, h)
                surface.SetDrawColor(UI.Theme.panelAlt)
                surface.DrawRect(0, 0, w, h)
                surface.SetDrawColor(jobColorOf(job.id))
                surface.DrawRect(0, 0, 3, h)
                if self:IsHovered() then
                    surface.SetDrawColor(UI.Theme.border)
                    surface.DrawOutlinedRect(0, 0, w, h, 1)
                end
            end
            card:SetCursor("hand")
            card.OnMousePressed = function(_, code)
                if code == MOUSE_LEFT then UI.SelectMainPage("jobs") end
            end
            local icon = UI.ModelIcon(card, job.model or (job.models and job.models[1]) or "models/player/Group01/male_07.mdl", 40)
            if icon then
                icon:Dock(LEFT)
                icon:DockMargin(UI.Spacing.xs, 4, UI.Spacing.sm, 4)
                icon:SetMouseInputEnabled(false)
            end
            local name = UI.Label(card, job.name or job.id, "LifeRP.Subtitle")
            name:Dock(TOP)
            name:SetTall(22)
            name:SetWrap(false)
            name:DockMargin(0, UI.Spacing.xs, 0, 0)
            name:SetMouseInputEnabled(false)
            local salary = UI.Label(card, "Salary: " .. UI.Money(job.salary or 0), "LifeRP.Small", UI.Theme.muted)
            salary:Dock(TOP)
            salary:SetTall(20)
            salary:SetWrap(false)
            salary:SetMouseInputEnabled(false)
        end
    end
end

local function buildStaffRows()
    if not IsValid(staffHost) then return end
    staffHost:Clear()
    local staff = {}
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:IsAdmin() then staff[#staff + 1] = ply end
    end
    if #staff == 0 then
        local empty = UI.Label(staffHost, "No staff online.", "LifeRP.Small", UI.Theme.muted)
        empty:Dock(TOP)
        empty:SetTall(24)
        return
    end
    table.sort(staff, function(left, right) return left:Nick() < right:Nick() end)
    for _, ply in ipairs(staff) do
        local row = vgui.Create("DPanel", staffHost)
        row:Dock(TOP)
        row:SetTall(STAFF_ROW_H)
        row:DockMargin(0, 0, 0, GRID_GAP)
        row.Paint = function(_, w, h)
            surface.SetDrawColor(UI.Theme.panelAlt)
            surface.DrawRect(0, 0, w, h)
        end
        row:SetCursor("hand")
        row.OnMousePressed = function(_, code)
            if code == MOUSE_LEFT then openProfile(ply) end
        end
        local avatar = vgui.Create("AvatarImage", row)
        avatar:Dock(LEFT)
        avatar:SetSize(36, 36)
        avatar:DockMargin(6, 8, UI.Spacing.sm, 8)
        avatar:SetMouseInputEnabled(false)
        avatar:SetPlayer(ply)
        local name = UI.Label(row, ply:GetNWString("LifeRP.Character", ply:Nick()), "LifeRP.Subtitle")
        name:Dock(TOP)
        name:SetTall(22)
        name:SetWrap(false)
        name:DockMargin(0, UI.Spacing.xs, 0, 0)
        name:SetMouseInputEnabled(false)
        local group = UI.Label(row, groupLabelOf(ply), "LifeRP.Small", groupColorOf(ply))
        group:Dock(TOP)
        group:SetTall(20)
        group:SetWrap(false)
        group:SetMouseInputEnabled(false)
    end
end

local function refreshDashboard()
    -- The F4 page can be removed while a stats request is in flight.
    if not built or not IsValid(onlineDonut) then return end
    local players = player.GetAll()
    local online = #players
    local maxPlayers = game.MaxPlayers()
    onlineDonut._segments = { { frac = maxPlayers > 0 and online / maxPlayers or 0, color = UI.Theme.accent } }
    onlineDonut._centerTop = "Online"
    onlineDonut._centerBottom = string.format("%d/%d", online, maxPlayers)

    local total = statsData and tonumber(statsData.totalMoney) or 0
    moneyDonut._segments = { { frac = 1, color = UI.Theme.good } }
    moneyDonut._centerTop = "Total money"
    moneyDonut._centerBottom = compactMoney(total)

    local counts, order = {}, {}
    for _, ply in ipairs(players) do
        if IsValid(ply) then
            local jobId = ply:GetNWString("LifeRP.Job", "")
            if not counts[jobId] then
                counts[jobId] = 0
                order[#order + 1] = jobId
            end
            counts[jobId] = counts[jobId] + 1
        end
    end
    table.sort(order, function(left, right) return counts[left] > counts[right] end)
    local segments = {}
    for _, jobId in ipairs(order) do
        segments[#segments + 1] = { frac = online > 0 and counts[jobId] / online or 0, color = jobColorOf(jobId) }
    end
    jobsDonut._segments = segments
    jobsDonut._centerTop = "Job distribution"
    jobsDonut._centerBottom = tostring(online)

    if IsValid(richestIcon) and statsData and statsData.richestModel then
        richestIcon:SetModel(statsData.richestModel)
    end
    if IsValid(richestNameLabel) then
        richestNameLabel:SetText(UI.FitText(statsData and statsData.richestName or "No economy yet", "LifeRP.Subtitle", 156))
    end
    if IsValid(richestAmountLabel) then
        richestAmountLabel:SetText(statsData and compactMoney(statsData.richestAmount) or "")
    end
    if IsValid(richestPercentLabel) then
        local amount = statsData and tonumber(statsData.richestAmount) or 0
        richestPercentLabel:SetText(total > 0 and string.format("%.1f%% of economy", amount / total * 100) or "")
    end

    buildFavouriteCards()
    buildStaffRows()
end

local function requestStats()
    Core.Request("economy.dashboard", {}, function(result)
        if result.ok and type(result.data) == "table" then statsData = result.data end
        refreshDashboard()
    end)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
local function buildDashboard(page)
    page:Clear()
    built = true

    local title = UI.Label(page, "General", "LifeRP.Title")
    title:Dock(TOP)
    title:SetTall(30)
    title:DockMargin(0, 0, 0, UI.Spacing.sm)

    local donuts = vgui.Create("DPanel", page)
    donuts:Dock(TOP)
    donuts:SetTall(DONUT_ROW_H)
    donuts:DockMargin(0, 0, 0, UI.Spacing.lg)
    donuts.Paint = function() end

    onlineDonut = donutPanel(donuts)
    moneyDonut = donutPanel(donuts)
    jobsDonut = donutPanel(donuts)

    richestPanel = vgui.Create("DPanel", donuts)
    richestPanel:SetSize(DONUT_W, DONUT_ROW_H)
    richestPanel.Paint = function() end
    richestIcon = UI.ModelIcon(richestPanel, "models/player/Group01/male_07.mdl", RICHEST_ICON)
    if richestIcon then richestIcon:SetMouseInputEnabled(false) end
    richestNameLabel = UI.Label(richestPanel, "Richest player", "LifeRP.Subtitle")
    richestNameLabel:SetContentAlignment(5)
    richestAmountLabel = UI.Label(richestPanel, "", "LifeRP.Subtitle", UI.Theme.good)
    richestAmountLabel:SetContentAlignment(5)
    richestPercentLabel = UI.Label(richestPanel, "", "LifeRP.Small", UI.Theme.muted)
    richestPercentLabel:SetContentAlignment(5)
    richestNameLabel:SetWrap(false)
    richestAmountLabel:SetWrap(false)
    richestPercentLabel:SetWrap(false)
    richestPanel.PerformLayout = function(self, w, h)
        if IsValid(richestIcon) then
            richestIcon:SetPos(math.floor((w - RICHEST_ICON) / 2), 0)
        end
        richestNameLabel:SetPos(0, RICHEST_LABELS_Y)
        richestNameLabel:SetSize(w, 24)
        richestAmountLabel:SetPos(0, RICHEST_LABELS_Y + 24)
        richestAmountLabel:SetSize(w, 24)
        richestPercentLabel:SetPos(0, RICHEST_LABELS_Y + 48)
        richestPercentLabel:SetSize(w, 20)
    end
    donuts.PerformLayout = function(self, w, h)
        local cells = { onlineDonut, moneyDonut, jobsDonut, richestPanel }
        local cellW = math.floor(w / 4)
        for index, cell in ipairs(cells) do
            if IsValid(cell) then
                cell:SetPos((index - 1) * cellW + math.floor((cellW - DONUT_W) / 2), 0)
            end
        end
    end

    local columns = vgui.Create("DPanel", page)
    columns:Dock(FILL)
    columns.Paint = function() end

    local staffColumn = vgui.Create("DPanel", columns)
    staffColumn:Dock(RIGHT)
    staffColumn:SetWide(300)
    staffColumn:DockMargin(UI.Spacing.lg, 0, 0, 0)
    staffColumn.Paint = function() end
    local staffTitle = UI.Label(staffColumn, "Online Staff", "LifeRP.Subtitle")
    staffTitle:Dock(TOP)
    staffTitle:SetTall(24)
    staffTitle:DockMargin(0, 0, 0, UI.Spacing.sm)
    local staffScroll = UI.Scroll(staffColumn)
    staffScroll:Dock(FILL)
    staffHost = UI.FillScroll(staffScroll)

    local favColumn = vgui.Create("DPanel", columns)
    favColumn:Dock(FILL)
    favColumn.Paint = function() end
    local favTitle = UI.Label(favColumn, "Favourite jobs", "LifeRP.Subtitle")
    favTitle:Dock(TOP)
    favTitle:SetTall(24)
    favTitle:DockMargin(0, 0, 0, UI.Spacing.sm)
    local favScroll = UI.Scroll(favColumn)
    favScroll:Dock(FILL)
    favouritesHost = UI.FillScroll(favScroll)

    requestStats()
end

Shared.buildDashboard = buildDashboard
Shared.RefreshDashboard = function()
    if built then requestStats() end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================
Dashboard.Start(function(ctx)
    Dashboard.OnCleanup(function()
        built = false
        statsData = nil
    end)
end)
