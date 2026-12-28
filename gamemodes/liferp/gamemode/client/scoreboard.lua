-- =========================================================================================================
-- LifeRP / client/scoreboard.lua
-- Scoreboard (TAB): players grouped by job category, live server statistics and staff right-click actions.
-- =========================================================================================================
-- =========================================================================================================
-- Imports
-- =========================================================================================================
local Core = LifeRP.Core
LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local Scoreboard = LifeRP.Core.Extend("scoreboard")
local Shared = Scoreboard.Shared

local FRAME_W = 1120
local FRAME_H = 640
local SIDEBAR_W = 196
local STATS_W = 208
local ROW_H = 38
local HEADER_H = 22
local GROUP_H = 26
local AVATAR_W = 38
local RANK_W = 96
local JOB_W = 118
local KILLS_W = 40
local DEATHS_W = 52
local PING_W = 48
local REFRESH_INTERVAL = 0.5
local STATE_INTERVAL = 5

local frame = nil
local content = nil
local scrollPanel = nil
local searchEntry = nil
local adminButton = nil
local rows = {}
local groupHeaders = {}
local groupsData = {}
local jobsById = {}
local canManage = false
local canLicense = false
local serverUptime = 0
local serverAveragePing = 0
local selectedSteam = nil
local structureKey = nil
local nextRefreshAt = 0
local nextStateAt = 0
local statsLabels = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function displayName(ply)
    local character = ply:GetNWString("LifeRP.Character", "")
    if character ~= "" then return character end
    return ply:Nick()
end

local function jobIdOf(ply)
    return ply:GetNWString("LifeRP.Job", "")
end

local function jobOf(jobId)
    return jobsById[jobId]
end

local function colorOf(raw)
    if type(raw) ~= "table" then return UI.Theme.muted end
    return Color(raw[1] or 160, raw[2] or 160, raw[3] or 160)
end

local function groupOf(jobId)
    for _, group in ipairs(groupsData) do
        for _, memberJobId in ipairs(group.jobs or {}) do
            if memberJobId == jobId then
                return "group:" .. group.id, group.name, colorOf(group.color)
            end
        end
    end
    if jobId ~= "" then
        local job = jobOf(jobId)
        return "job:" .. jobId, job and job.name or jobId, job and colorOf(job.color) or UI.Theme.muted
    end
    return "none", "No character", UI.Theme.muted
end

local function rankLabelOf(ply)
    local group = ply:GetUserGroup()
    return (group:gsub("^%l", string.upper))
end

local function formatUptime(seconds)
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    if hours > 0 then return string.format("%dh %dm", hours, minutes) end
    return string.format("%dm", minutes)
end

local function adminRequest(action, data, successMessage)
    Core.Request(action, data, function(result)
        if not result.ok then
            UI.Notify(result.error and result.error.message or "The staff action failed.", "error")
            return
        end
        UI.Notify(successMessage, "success")
    end)
end

local function steamOf(ply)
    return tostring(ply:SteamID64())
end

local function openPrompt(ply, kind)
    local steamid = steamOf(ply)
    local name = displayName(ply)
    local titles = {
        warn = { title = "Warn player", confirm = "Warn", tone = "primary" },
        kick = { title = "Kick player", confirm = "Kick", tone = "danger" },
        ban = { title = "Ban player", confirm = "Ban", tone = "danger" },
    }
    local spec = titles[kind]
    local prompt = UI.Frame(spec.title, 440, kind == "ban" and 224 or 184)

    local actions = vgui.Create("DPanel", prompt)
    actions:Dock(BOTTOM)
    actions:SetTall(32)
    actions:DockMargin(0, UI.Spacing.md, 0, 0)
    actions.Paint = function() end

    local reasonEntry = nil
    local minutesEntry = nil

    local function confirmPrompt()
        local data = { steamid = steamid, reason = reasonEntry:GetValue() }
        if kind == "ban" then
            local minutes = tonumber(minutesEntry:GetValue())
            if not minutes or minutes < 0 or minutes ~= math.floor(minutes) then
                UI.Notify("Enter ban length in minutes (0 = permanent).", "error")
                return
            end
            data.minutes = minutes
        end
        local messages = {
            warn = string.format("Warned %s.", name),
            kick = string.format("Kicked %s.", name),
            ban = string.format("Banned %s.", name),
        }
        prompt:Remove()
        adminRequest("scoreboard." .. kind, data, messages[kind])
    end

    local confirm = UI.Button(actions, spec.confirm, confirmPrompt, spec.tone)
    confirm:Dock(RIGHT)
    confirm:SetWide(130)
    local cancel = UI.Button(actions, "Cancel", function() prompt:Remove() end)
    cancel:Dock(RIGHT)
    cancel:SetWide(110)
    cancel:DockMargin(0, 0, UI.Spacing.sm, 0)

    local target = UI.Label(prompt, string.format("%s (%s)", name, steamid), "LifeRP.Subtitle")
    target:Dock(TOP)
    target:SetTall(24)
    target:DockMargin(0, UI.Spacing.md, 0, UI.Spacing.sm)

    if kind == "ban" then
        local minutesLabel = UI.Label(prompt, "Ban length in minutes (0 = permanent)", "LifeRP.Small", UI.Theme.muted)
        minutesLabel:Dock(TOP)
        minutesLabel:SetTall(18)
        minutesEntry = UI.TextEntry(prompt)
        minutesEntry:Dock(TOP)
        minutesEntry:SetTall(32)
        minutesEntry:SetText("60")
        minutesEntry:DockMargin(0, 0, 0, UI.Spacing.sm)
        minutesEntry.OnEnter = confirmPrompt
    end

    local reasonLabel = UI.Label(prompt, "Reason", "LifeRP.Small", UI.Theme.muted)
    reasonLabel:Dock(TOP)
    reasonLabel:SetTall(18)
    reasonEntry = UI.TextEntry(prompt)
    reasonEntry:Dock(TOP)
    reasonEntry:SetTall(32)
    reasonEntry:SetPlaceholderText(kind == "warn" and "What did they do?" or "Optional")
    reasonEntry.OnEnter = confirmPrompt

    local think = prompt.Think
    prompt.Think = function(self)
        if think then think(self) end
        if not IsValid(frame) then self:Remove() end
    end
    reasonEntry:RequestFocus()
end

local function openPlayerMenu(ply)
    local steamid = steamOf(ply)
    local name = displayName(ply)
    local menu = vgui.Create("DMenu")
    menu:AddOption(name)
    if canManage and ply ~= LocalPlayer() then
        menu:AddSpacer()
        menu:AddOption("Warn...", function() openPrompt(ply, "warn") end)
        menu:AddOption("Kick...", function() openPrompt(ply, "kick") end)
        menu:AddOption("Ban...", function() openPrompt(ply, "ban") end)
        menu:AddSpacer()
        menu:AddOption("Bring to me", function()
            adminRequest("scoreboard.bring", { steamid = steamid }, string.format("Brought %s to you.", name))
        end)
        menu:AddOption("Go to player", function()
            adminRequest("scoreboard.goto", { steamid = steamid }, string.format("Went to %s.", name))
        end)
        menu:AddOption(ply:IsFrozen() and "Unfreeze" or "Freeze", function()
            adminRequest("scoreboard.freeze", { steamid = steamid, frozen = not ply:IsFrozen() },
                string.format("%s is now %s.", name, ply:IsFrozen() and "unfrozen" or "frozen"))
        end)
        menu:AddSpacer()
    end
    if canLicense and ply ~= LocalPlayer() then
        menu:AddOption("Grant gun license", function()
            adminRequest("scoreboard.grantLicense", { steamid = steamid }, string.format("Gun license granted to %s.", name))
        end)
        menu:AddSpacer()
    end
    menu:AddOption("Open Steam profile", function() ply:ShowProfile() end)
    menu:AddOption("Copy SteamID64", function()
        SetClipboardText(steamid)
        UI.Notify("SteamID64 copied.", "success")
    end)
    menu:AddOption("Copy name", function()
        SetClipboardText(name)
        UI.Notify("Player name copied.", "success")
    end)
    menu:Open()
end

local function applySearch()
    if not IsValid(content) then return end
    local query = ""
    if IsValid(searchEntry) then query = string.lower(searchEntry:GetValue() or "") end
    for steamid, row in pairs(rows) do
        local visible = query == "" or string.find(row.searchText, query, 1, true) ~= nil
        if IsValid(row.panel) then row.panel:SetVisible(visible) end
        row.visible = visible
    end
    for key, header in pairs(groupHeaders) do
        local anyVisible = false
        for steamid, row in pairs(rows) do
            if row.groupKey == key and row.visible then anyVisible = true break end
        end
        if IsValid(header) then header:SetVisible(anyVisible) end
    end
    content:InvalidateLayout(true)
end

local function updateRowText(row, ply)
    if not IsValid(row.panel) then return end
    local name = displayName(ply)
    if not ply:Alive() then name = name .. " (dead)" end
    row.name:SetText(name)
    row.rank:SetText(rankLabelOf(ply))
    local job = jobOf(jobIdOf(ply))
    row.job:SetText(jobIdOf(ply) == "" and "-" or (job and job.name or jobIdOf(ply)))
    row.kills:SetText(tostring(ply:Frags()))
    row.deaths:SetText(tostring(ply:Deaths()))
    row.ping:SetText(ply:IsBot() and "-" or (tostring(ply:Ping()) .. " ms"))
    row.searchText = string.lower(displayName(ply) .. " " .. ply:Nick() .. " " .. steamOf(ply)
        .. " " .. (row.job:GetText() or "") .. " " .. ply:GetUserGroup())
    row.panel.accent = (selectedSteam == steamOf(ply) or ply == LocalPlayer())
        and UI.Theme.accent or UI.Theme.border
end

local function createRow(parent, ply, groupKey, groupColor)
    local row = vgui.Create("DPanel", parent)
    row:Dock(TOP)
    row:SetTall(ROW_H)
    row:DockMargin(0, 0, 0, 2)
    row.Paint = function(self, w, h)
        surface.SetDrawColor(UI.Theme.panelAlt)
        surface.DrawRect(0, 0, w, h)
        local accent = row.accent or UI.Theme.border
        surface.SetDrawColor(accent)
        surface.DrawOutlinedRect(0, 0, w, h, selectedSteam == steamOf(ply) and 2 or 1)
    end

    local function column(text, width, right, color, font)
        local label = UI.Label(row, text, font or "LifeRP.Body", color)
        label:SetMouseInputEnabled(false)
        if right then
            label:Dock(RIGHT)
            label:SetWide(width)
            label:SetContentAlignment(6)
        end
        return label
    end

    local ping = column("", PING_W, true)
    local deaths = column("", DEATHS_W, true)
    local kills = column("", KILLS_W, true)
    local job = column("", JOB_W, true)
    local rank = column("", RANK_W, true)

    local avatar = vgui.Create("AvatarImage", row)
    avatar:Dock(LEFT)
    avatar:SetSize(30, 30)
    avatar:DockMargin(4, 4, 4, 4)
    avatar:SetMouseInputEnabled(false)
    avatar:SetPlayer(ply)

    local name = UI.Label(row, "", "LifeRP.Subtitle", groupColor)
    name:Dock(FILL)
    name:SetMouseInputEnabled(false)
    name:DockMargin(0, 0, UI.Spacing.sm, 0)

    local widgets = {
        panel = row, name = name, rank = rank, job = job,
        kills = kills, deaths = deaths, ping = ping,
        groupKey = groupKey, searchText = "", visible = true,
    }
    rows[steamOf(ply)] = widgets

    row.OnMousePressed = function(_, code)
        if code == MOUSE_RIGHT then
            openPlayerMenu(ply)
            return
        end
        selectedSteam = steamOf(ply)
        for steamid, other in pairs(rows) do
            if IsValid(other.panel) then
                other.panel.accent = steamid == selectedSteam and UI.Theme.accent or UI.Theme.border
            end
        end
    end
    row:SetCursor("hand")
    updateRowText(widgets, ply)
    return widgets
end

local function collectGroups()
    local byKey = {}
    local ordered = {}
    for _, group in ipairs(groupsData) do
        byKey["group:" .. group.id] = { key = "group:" .. group.id, label = group.name,
            color = colorOf(group.color), players = {} }
    end
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            local key, label, color = groupOf(jobIdOf(ply))
            if not byKey[key] then
                byKey[key] = { key = key, label = label, color = color, players = {} }
                ordered[#ordered + 1] = byKey[key]
            end
            byKey[key].players[#byKey[key].players + 1] = ply
        end
    end
    local result = {}
    for _, group in ipairs(groupsData) do
        local bucket = byKey["group:" .. group.id]
        if bucket and #bucket.players > 0 then result[#result + 1] = bucket end
    end
    table.sort(ordered, function(left, right) return left.label < right.label end)
    for _, bucket in ipairs(ordered) do
        if bucket.key ~= "none" and #bucket.players > 0 then result[#result + 1] = bucket end
    end
    local noneBucket = byKey["none"]
    if noneBucket and #noneBucket.players > 0 then result[#result + 1] = noneBucket end
    for _, bucket in ipairs(result) do
        table.sort(bucket.players, function(left, right)
            return displayName(left):lower() < displayName(right):lower()
        end)
    end
    return result
end

local function rebuildRows()
    if not IsValid(content) then return end
    content:Clear()
    rows = {}
    groupHeaders = {}
    for _, bucket in ipairs(collectGroups()) do
        local header = UI.Label(content, bucket.label, "LifeRP.Subtitle", bucket.color)
        header:Dock(TOP)
        header:SetTall(GROUP_H)
        header:DockMargin(0, UI.Spacing.sm, 0, UI.Spacing.xs)
        groupHeaders[bucket.key] = header
        for _, ply in ipairs(bucket.players) do
            createRow(content, ply, bucket.key, bucket.color)
        end
    end
    if selectedSteam and not rows[selectedSteam] then selectedSteam = nil end
    applySearch()
end

local function currentStructureKey()
    local parts = {}
    for _, group in ipairs(groupsData) do
        parts[#parts + 1] = group.id .. ":" .. table.concat(group.jobs or {}, ",")
    end
    local signature = table.concat(parts, "|")
    local players = {}
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then players[#players + 1] = steamOf(ply) .. ":" .. jobIdOf(ply) end
    end
    table.sort(players)
    return signature .. "#" .. table.concat(players, ",")
end

local function refreshTick()
    if not IsValid(frame) then return end
    local key = currentStructureKey()
    if key ~= structureKey then
        structureKey = key
        rebuildRows()
    else
        local bySteam = {}
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) then bySteam[steamOf(ply)] = ply end
        end
        for steamid, row in pairs(rows) do
            local ply = bySteam[steamid]
            if ply then updateRowText(row, ply) end
        end
    end
    local staffOnline = 0
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:IsAdmin() then staffOnline = staffOnline + 1 end
    end
    if IsValid(statsLabels.players) then
        statsLabels.players:SetText(string.format("%d / %d", #player.GetAll(), game.MaxPlayers()))
    end
    if IsValid(statsLabels.staff) then statsLabels.staff:SetText(tostring(staffOnline)) end
    if IsValid(statsLabels.uptime) then statsLabels.uptime:SetText(formatUptime(serverUptime)) end
    if IsValid(statsLabels.ping) then statsLabels.ping:SetText(tostring(serverAveragePing) .. " ms") end
end

local function requestState()
    Core.Request("scoreboard.state", {}, function(result)
        if not IsValid(frame) then return end
        if not result.ok or type(result.data) ~= "table" then return end
        groupsData = result.data.groups or {}
        jobsById = {}
        for _, job in ipairs(result.data.jobs or {}) do jobsById[job.id] = job end
        canManage = result.data.canManage == true
        canLicense = result.data.canLicense == true
        serverUptime = tonumber(result.data.uptimeSeconds) or 0
        serverAveragePing = tonumber(result.data.averagePing) or 0
        if IsValid(adminButton) then adminButton:SetVisible(canManage) end
        structureKey = nil
        refreshTick()
    end)
end

local function statLine(parent, labelText)
    local host = vgui.Create("DPanel", parent)
    host:Dock(TOP)
    host:SetTall(22)
    host:DockMargin(0, 0, 0, UI.Spacing.xs)
    host.Paint = function() end
    local name = UI.Label(host, labelText, "LifeRP.Small", UI.Theme.muted)
    name:Dock(LEFT)
    name:SetMouseInputEnabled(false)
    local value = UI.Label(host, "-", "LifeRP.Subtitle", UI.Theme.accent)
    value:Dock(RIGHT)
    value:SetContentAlignment(6)
    value:SetMouseInputEnabled(false)
    return value
end

local function openScoreboard()
    if IsValid(frame) then
        frame:MakePopup()
        -- Movement and voice stay available while TAB is held, like the inventory.
        frame:SetKeyboardInputEnabled(false)
        requestState()
        nextRefreshAt = 0
        return
    end

    frame = UI.Frame("Scoreboard", FRAME_W, FRAME_H)
    frame:SetKeyboardInputEnabled(false)
    UI.ScoreboardFrame = frame
    frame.OnRemove = function(self)
        if UI.ScoreboardFrame == self then UI.ScoreboardFrame = nil end
        if frame == self then
            frame = nil
            content = nil
            scrollPanel = nil
            searchEntry = nil
            adminButton = nil
            rows = {}
            groupHeaders = {}
            statsLabels = {}
            structureKey = nil
        end
    end

    local function closeAnd(action)
        if IsValid(frame) then frame:Remove() end
        if action then action() end
    end

    local sidebar = UI.Card(frame)
    sidebar:Dock(LEFT)
    sidebar:SetWide(SIDEBAR_W)
    sidebar:DockMargin(0, 0, UI.Spacing.sm, 0)

    searchEntry = UI.TextEntry(sidebar)
    searchEntry:Dock(TOP)
    searchEntry:SetTall(32)
    searchEntry:DockMargin(0, 0, 0, UI.Spacing.sm)
    searchEntry:SetPlaceholderText("Search players")
    searchEntry:SetUpdateOnType(true)
    searchEntry.OnValueChange = function() applySearch() end

    local function navButton(text, action)
        local button = UI.Button(sidebar, text, action)
        button:Dock(TOP)
        button:SetTall(34)
        button:DockMargin(0, 0, 0, UI.Spacing.xs)
        return button
    end

    navButton("Players", function()
        if IsValid(searchEntry) then searchEntry:SetText("") end
        if IsValid(scrollPanel) then
            local bar = scrollPanel:GetVBar()
            if IsValid(bar) then bar:SetScroll(0) end
        end
        applySearch()
    end)
    navButton("Credit Shop", function() closeAnd(function() UI.Open("credits") end) end)
    navButton("Inventory", function() closeAnd(function() UI.ToggleInventory() end) end)
    navButton("Characters", function() closeAnd(function() UI.OpenCharacters() end) end)
    navButton("Help", function() closeAnd(function() UI.OpenMain("help") end) end)
    adminButton = navButton("Admin Panel", function() closeAnd(function() UI.OpenAdminPanel() end) end)
    adminButton:SetVisible(false)

    local hint = UI.Label(sidebar, "Hold TAB to view. Right-click a player for staff options.", "LifeRP.Small", UI.Theme.muted)
    hint:Dock(BOTTOM)
    hint:SetTall(36)
    hint:SetWrap(true)

    local stats = UI.Card(frame)
    stats:Dock(RIGHT)
    stats:SetWide(STATS_W)
    stats:DockMargin(UI.Spacing.sm, 0, 0, 0)
    local statsTitle = UI.Label(stats, "Server Statistics", "LifeRP.Subtitle")
    statsTitle:Dock(TOP)
    statsTitle:SetTall(24)
    statsTitle:DockMargin(0, 0, 0, UI.Spacing.sm)
    statsLabels.players = statLine(stats, "Players")
    statsLabels.staff = statLine(stats, "Staff online")
    statsLabels.uptime = statLine(stats, "Uptime")
    statsLabels.ping = statLine(stats, "Average ping")

    local center = vgui.Create("DPanel", frame)
    center:Dock(FILL)
    center.Paint = function() end

    local columns = vgui.Create("DPanel", center)
    columns:Dock(TOP)
    columns:SetTall(HEADER_H)
    columns:DockMargin(0, 0, 0, UI.Spacing.xs)
    columns.Paint = function() end
    local function columnHeader(text, width, right)
        local label = UI.Label(columns, text, "LifeRP.Small", UI.Theme.muted)
        label:SetMouseInputEnabled(false)
        if right then
            label:Dock(RIGHT)
            label:SetWide(width)
            label:SetContentAlignment(6)
        end
        return label
    end
    columnHeader("Ping", PING_W, true)
    columnHeader("Deaths", DEATHS_W, true)
    columnHeader("Kills", KILLS_W, true)
    columnHeader("Job", JOB_W, true)
    columnHeader("Rank", RANK_W, true)
    local nameHeader = UI.Label(columns, "Name", "LifeRP.Small", UI.Theme.muted)
    nameHeader:Dock(FILL)
    nameHeader:SetMouseInputEnabled(false)
    nameHeader:DockMargin(AVATAR_W, 0, 0, 0)

    scrollPanel = UI.Scroll(center)
    scrollPanel:Dock(FILL)
    content = UI.FillScroll(scrollPanel)

    local frameThink = frame.Think
    frame.Think = function(self)
        if frameThink then frameThink(self) end
        -- Keyboard goes to the player for movement unless the search entry
        -- is being typed in; focus decides, checked here without overrides.
        local searchFocused = IsValid(searchEntry) and searchEntry:HasFocus() or false
        if self:IsKeyboardInputEnabled() ~= searchFocused then
            self:SetKeyboardInputEnabled(searchFocused)
        end
        local now = CurTime()
        if now >= nextStateAt then
            nextStateAt = now + STATE_INTERVAL
            requestState()
        end
        if now >= nextRefreshAt then
            nextRefreshAt = now + REFRESH_INTERVAL
            refreshTick()
        end
    end

    requestState()
    nextStateAt = CurTime() + STATE_INTERVAL
    nextRefreshAt = 0
    refreshTick()
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
UI.OpenScoreboard = openScoreboard

-- ScoreboardShow/Hide are registered as hooks in Start below; assigning to
-- the GAMEMODE global here fails because loader-executed chunks do not run
-- with the engine gamemode environment, so GAMEMODE is nil in this file.

-- =========================================================================================================
-- Registration
-- =========================================================================================================
Scoreboard.Init(function(ctx)
    ctx.SetService(Shared)
end)

Scoreboard.Start(function()
    Scoreboard.Hook("ScoreboardShow", function()
        openScoreboard()
        return true
    end)

    Scoreboard.Hook("ScoreboardHide", function()
        if IsValid(frame) then frame:Remove() end
    end)

    concommand.Add("liferp_scoreboard", function()
        if IsValid(frame) then
            frame:Remove()
        else
            openScoreboard()
        end
    end)

    Scoreboard.OnCleanup(function()
        if IsValid(frame) then frame:Remove() end
    end)
end)
