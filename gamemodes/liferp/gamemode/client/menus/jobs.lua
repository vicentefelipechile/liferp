-- =========================================================================================================
-- LifeRP / client/menus/jobs.lua
-- Jobs tab content (F4 profession cards grouped by visible categories, with a sliding detail overlay).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Jobs = LifeRP.Core.Extend("menus").To("jobs")
local Shared = Jobs.Category().Shared

local CARD_HEIGHT = 68
local CARD_GAP = 8
local ICON_SIZE = 44
local SEARCH_TALL = 32
local DETAIL_WIDTH = 470
local DETAIL_MODEL_H = 280
local VARIANT_LABEL_H = 18
local VARIANT_COMBO_H = 28
local VARIANT_HOST_H = 50
local MODEL_FOV = 28
local FAVOURITES_COOKIE = "liferp.favourites.jobs"
local RECENTS_COOKIE = "liferp.recent.jobs"
local RECENTS_MAX = 6
local JOB_MODELS = {
    citizen = "models/player/Group01/male_07.mdl",
    police = "models/player/police.mdl",
    paramedic = "models/player/Group03m/male_01.mdl",
    trader = "models/player/Group01/male_02.mdl",
    criminal = "models/player/Group03/male_04.mdl",
    radio_host = "models/player/Group01/male_05.mdl",
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function loadIdList(key)
    local raw = cookie.GetString(key, "")
    if raw == "" then return {} end
    local data = util.JSONToTable(raw)
    if type(data) ~= "table" then return {} end
    local list, seen = {}, {}
    for _, value in ipairs(data) do
        if type(value) == "string" and not seen[value] then
            seen[value] = true
            list[#list + 1] = value
        end
    end
    return list
end

local function saveIdList(key, list)
    cookie.Set(key, util.TableToJSON(list))
end

local favouriteIds = loadIdList(FAVOURITES_COOKIE)
local favouriteSet = {}
for _, jobId in ipairs(favouriteIds) do favouriteSet[jobId] = true end

local recentIds = loadIdList(RECENTS_COOKIE)

local function saveFavourites()
    favouriteIds = {}
    for _, jobId in ipairs(loadIdList(FAVOURITES_COOKIE)) do favouriteIds[#favouriteIds + 1] = jobId end
    local ordered = {}
    for _, jobId in ipairs(favouriteIds) do
        if favouriteSet[jobId] then ordered[#ordered + 1] = jobId end
    end
    for jobId in pairs(favouriteSet) do
        local present = false
        for _, existing in ipairs(ordered) do if existing == jobId then present = true end end
        if not present then ordered[#ordered + 1] = jobId end
    end
    favouriteIds = ordered
    saveIdList(FAVOURITES_COOKIE, favouriteIds)
end

local function addRecent(jobId)
    local nextList = { jobId }
    for _, existing in ipairs(recentIds) do
        if existing ~= jobId and #nextList < RECENTS_MAX then nextList[#nextList + 1] = existing end
    end
    recentIds = nextList
    saveIdList(RECENTS_COOKIE, recentIds)
end

local function slotsText(job)
    local maxSlots = tonumber(job.max) or 0
    if maxSlots == 0 then return "∞" end
    return string.format("%d/%d", tonumber(job.occupants) or 0, maxSlots)
end

local function jobModel(job)
    if type(job.model) == "string" and job.model ~= "" then return job.model end
    if type(job.models) == "table" and type(job.models[1]) == "string" then return job.models[1] end
    if JOB_MODELS[job.id] then return JOB_MODELS[job.id] end
    local ply = LocalPlayer()
    if IsValid(ply) then return ply:GetModel() end
    return JOB_MODELS.citizen
end

local function variantName(path)
    return (path:gsub("^models/player/", ""):gsub("%.mdl$", ""):gsub("/", " · "):gsub("_", " "))
end

local function frameModel(panel)
    local ent = panel.Entity
    if not IsValid(ent) then return false end
    local mins, maxs = ent:GetRenderBounds()
    local center = (mins + maxs) * 0.5
    local height = math.max(36, maxs.z - mins.z)
    panel:SetLookAt(center + Vector(0, 0, height * 0.05))
    panel:SetCamPos(center + Vector(height * 1.35, height * 0.28, height * 0.08))
    panel:SetFOV(MODEL_FOV)
    return true
end

local function drawStar(w, h, filled)
    local cx, cy = w / 2, h / 2
    local outerR, innerR = math.min(w, h) / 2 - 2, (math.min(w, h) / 2 - 2) * 0.45
    local points = {}
    for i = 0, 9 do
        local radius = i % 2 == 0 and outerR or innerR
        local angle = math.rad(-90 + i * 36)
        points[#points + 1] = { x = cx + math.cos(angle) * radius, y = cy + math.sin(angle) * radius }
    end
    draw.NoTexture()
    if filled then
        surface.SetDrawColor(UI.Theme.accent)
    else
        surface.SetDrawColor(UI.Theme.muted.r, UI.Theme.muted.g, UI.Theme.muted.b, 120)
    end
    surface.DrawPoly(points)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildJobs(page)
    page:Clear()
    local currentJobId = UI.State.character and UI.State.character.jobId or (UI.State.job and UI.State.job.id)
    local catalog = {}
    local cardEntries = {}
    local sectionPanels = {}
    local sortMode = "order"
    local showRecent = true
    local showFavourites = true
    local selectedJob = nil
    local selectedVariant = nil
    local rebuildSections, applyFilters

    local search = UI.TextEntry(page)
    search:Dock(TOP)
    search:SetTall(SEARCH_TALL)
    search:DockMargin(0, 0, 0, UI.Spacing.sm)
    search:SetPlaceholderText("Search by job name")

    local toolbar = vgui.Create("DPanel", page)
    toolbar:Dock(TOP)
    toolbar:SetTall(32)
    toolbar:DockMargin(0, 0, 0, UI.Spacing.sm)
    toolbar.Paint = function() end

    local sortCombo = UI.ComboBox(toolbar)
    sortCombo:Dock(LEFT)
    sortCombo:SetWide(150)
    sortCombo:AddChoice("Default sort", "order")
    sortCombo:AddChoice("Salary: low to high", "salary_asc")
    sortCombo:AddChoice("Salary: high to low", "salary_desc")
    sortCombo:AddChoice("Name", "name")
    sortCombo:SetValue("Default sort")

    local recentToggle = UI.Button(toolbar, "✓ Recent jobs")
    recentToggle:Dock(RIGHT)
    recentToggle:SetWide(140)
    recentToggle.LifeRPActive = true
    recentToggle.DoClick = function()
        showRecent = not showRecent
        recentToggle.LifeRPActive = showRecent
        recentToggle:SetText((showRecent and "✓ " or "") .. "Recent jobs")
        applyFilters()
    end

    local favouriteToggle = UI.Button(toolbar, "✓ Favourite jobs")
    favouriteToggle:Dock(RIGHT)
    favouriteToggle:SetWide(150)
    favouriteToggle:DockMargin(0, 0, UI.Spacing.sm, 0)
    favouriteToggle.LifeRPActive = true
    favouriteToggle.DoClick = function()
        showFavourites = not showFavourites
        favouriteToggle.LifeRPActive = showFavourites
        favouriteToggle:SetText((showFavourites and "✓ " or "") .. "Favourite jobs")
        applyFilters()
    end

    local scroll = UI.Scroll(page)
    scroll:Dock(FILL)

    local detailHost = vgui.Create("DPanel", page)
    detailHost:Dock(RIGHT)
    detailHost:SetWide(DETAIL_WIDTH)
    detailHost:DockMargin(UI.Spacing.sm, 0, 0, 0)
    detailHost.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panel)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawRect(0, 0, 1, h)
    end
    detailHost:SetVisible(false)

    local detailBack = UI.Button(detailHost, "<  Jobs", function()
        detailHost:SetVisible(false)
        selectedJob = nil
    end)
    detailBack:Dock(TOP)
    detailBack:SetTall(32)
    detailBack:DockMargin(UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm)

    local detailModel = vgui.Create("DModelPanel", detailHost)
    detailModel:Dock(TOP)
    detailModel:SetTall(DETAIL_MODEL_H)
    detailModel:SetFOV(MODEL_FOV)
    detailModel:SetAmbientLight(Color(80, 80, 80))
    detailModel:SetDirectionalLight(BOX_TOP, Color(255, 255, 255))
    detailModel.LayoutEntity = function() end
    detailModel.Think = function(self)
        if self.framed then return end
        if frameModel(self) then self.framed = true end
    end

    local detailName = UI.Label(detailHost, "", "LifeRP.Title")
    detailName:Dock(TOP)
    detailName:SetTall(28)
    detailName:DockMargin(UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm, 0)

    local detailMeta = UI.Label(detailHost, "", "LifeRP.Small", UI.Theme.muted)
    detailMeta:Dock(TOP)
    detailMeta:SetTall(18)
    detailMeta:DockMargin(UI.Spacing.sm, 0, UI.Spacing.sm, UI.Spacing.xs)

    local variantHost = vgui.Create("DPanel", detailHost)
    variantHost:Dock(TOP)
    variantHost:SetTall(VARIANT_HOST_H)
    variantHost:DockMargin(UI.Spacing.sm, 0, UI.Spacing.sm, UI.Spacing.sm)
    variantHost.Paint = function() end
    variantHost:SetVisible(false)
    local variantLabel = UI.Label(variantHost, "Playermodel variant", "LifeRP.Small", UI.Theme.muted)
    variantLabel:Dock(TOP)
    variantLabel:SetTall(VARIANT_LABEL_H)
    local variantCombo = UI.ComboBox(variantHost)
    variantCombo:Dock(TOP)
    variantCombo:SetTall(VARIANT_COMBO_H)
    variantCombo.OnSelect = function(_, _, _, model)
        selectedVariant = model
        detailModel.framed = false
        detailModel:SetModel(model)
        frameModel(detailModel)
        if selectedJob and selectedJob.id == currentJobId then
            Core.Request("jobs.assign", { jobId = selectedJob.id, model = model }, function(result)
                if not result.ok then
                    UI.Notify(result.error and result.error.message or "Could not change your appearance.", "error")
                    Shared.buildJobs(page)
                    return
                end
                selectedJob.variant = model
                UI.Notify("Appearance updated.", "success")
            end)
        end
    end

    local detailBottom = vgui.Create("DPanel", detailHost)
    detailBottom:Dock(BOTTOM)
    detailBottom:SetTall(44)
    detailBottom:DockMargin(UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm)
    detailBottom.Paint = function() end

    local detailSalary = UI.Label(detailBottom, "", "LifeRP.Subtitle", UI.Theme.good)
    detailSalary:Dock(LEFT)
    detailSalary:SetWide(120)

    local takeButton = UI.Button(detailBottom, "Take job", function() end, "primary")
    takeButton:Dock(RIGHT)
    takeButton:SetWide(160)

    local detailDescScroll = UI.Scroll(detailHost)
    detailDescScroll:Dock(FILL)
    local detailDescContent = UI.FillScroll(detailDescScroll)
    local detailDesc = UI.Label(detailDescContent, "", "LifeRP.Body", UI.Theme.muted)
    detailDesc:Dock(TOP)
    detailDesc:SetTall(120)
    detailDesc:SetWrap(true)
    detailDesc:DockMargin(UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm, 0)

    local function showDetail(job)
        selectedJob = job
        detailHost:SetVisible(true)
        detailName:SetText(job.name or "")
        detailMeta:SetText(string.format("Salary %s · Slots %s", UI.Money(job.salary or 0), slotsText(job)))
        detailDesc:SetText(job.description or "")
        detailSalary:SetText(UI.Money(job.salary or 0) .. "/h")

        selectedVariant = nil
        local variants = type(job.models) == "table" and job.models or nil
        if variants and #variants > 0 then
            variantHost:SetVisible(true)
            variantCombo:Clear()
            for _, variantModel in ipairs(variants) do
                variantCombo:AddChoice(variantName(variantModel), variantModel)
            end
            local chosen = nil
            for _, candidate in ipairs({ job.variant, job.model, variants[1] }) do
                if candidate ~= nil then
                    for _, variantModel in ipairs(variants) do
                        if variantModel == candidate then chosen = candidate break end
                    end
                end
                if chosen then break end
            end
            selectedVariant = chosen or variants[1]
            variantCombo:SetValue(variantName(selectedVariant))
        else
            variantHost:SetVisible(false)
        end

        detailModel.framed = false
        detailModel:SetModel(selectedVariant or jobModel(job))
        frameModel(detailModel)

        local current = currentJobId == job.id
        takeButton:SetEnabled(not current)
        takeButton:SetText(current and "Current job" or "BECOME")
        takeButton.DoClick = function()
            if currentJobId == job.id then return end
            local payload = { jobId = job.id }
            if selectedVariant ~= nil then payload.model = selectedVariant end
            Core.Request("jobs.assign", payload, function(result)
                if not result.ok then
                    UI.Notify(result.error and result.error.message or "Could not join that job.", "error")
                    return
                end
                UI.Notify("You joined " .. job.name .. ".", "success")
                currentJobId = job.id
                addRecent(job.id)
                detailHost:SetVisible(false)
                selectedJob = nil
                rebuildSections()
            end)
        end
    end

    local function sortedJobs(jobs)
        local list = {}
        for _, job in ipairs(jobs) do list[#list + 1] = job end
        if sortMode == "salary_asc" then
            table.sort(list, function(a, b) return (a.salary or 0) < (b.salary or 0) end)
        elseif sortMode == "salary_desc" then
            table.sort(list, function(a, b) return (a.salary or 0) > (b.salary or 0) end)
        elseif sortMode == "name" then
            table.sort(list, function(a, b) return (a.name or "") < (b.name or "") end)
        end
        return list
    end

    local function createJobCard(parent, job, accent)
        local card = vgui.Create("DPanel", parent)
        card:SetSize(200, CARD_HEIGHT)
        card.Paint = function(self, w, h)
            surface.SetDrawColor(self:IsHovered() and UI.Theme.panelAlt or UI.Theme.panel)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(accent)
            surface.DrawRect(0, 0, 3, h)
            surface.SetDrawColor(UI.Theme.border)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
        end
        card:SetCursor("hand")
        card.OnMousePressed = function(_, code)
            if code == MOUSE_LEFT then showDetail(job) end
        end

        local iconHost = vgui.Create("DPanel", card)
        iconHost:Dock(LEFT)
        iconHost:SetWide(ICON_SIZE + UI.Spacing.sm)
        iconHost:DockMargin(UI.Spacing.xs, UI.Spacing.xs, UI.Spacing.xs, UI.Spacing.xs)
        iconHost.Paint = function(_, w, h)
            surface.SetDrawColor(UI.Theme.background)
            surface.DrawRect(0, 0, w, h)
        end
        iconHost:SetMouseInputEnabled(false)
        local icon = UI.ModelIcon(iconHost, jobModel(job), ICON_SIZE)
        if icon then
            icon:Dock(FILL)
            icon:SetMouseInputEnabled(false)
        end

        local star = vgui.Create("DPanel", card)
        star:Dock(TOP)
        star:SetSize(28, 28)
        star:DockMargin(0, UI.Spacing.xs, UI.Spacing.xs, 0)
        star:SetCursor("hand")
        star.Paint = function(self, w, h) drawStar(w, h, favouriteSet[job.id] == true) end
        star.OnMousePressed = function(_, code)
            if code ~= MOUSE_LEFT then return end
            if favouriteSet[job.id] then
                favouriteSet[job.id] = nil
            else
                favouriteSet[job.id] = true
            end
            saveFavourites()
            rebuildSections()
        end

        local slots = UI.Label(card, slotsText(job), "LifeRP.Small", UI.Theme.muted)
        slots:Dock(RIGHT)
        slots:SetWide(44)
        slots:SetContentAlignment(6)
        slots:SetMouseInputEnabled(false)

        local name = UI.Label(card, job.name or "", "LifeRP.Subtitle")
        name:Dock(TOP)
        name:SetTall(22)
        name:DockMargin(UI.Spacing.xs, UI.Spacing.xs, 0, 0)
        name:SetMouseInputEnabled(false)

        local salary = UI.Label(card, "Salary: " .. UI.Money(job.salary or 0), "LifeRP.Small", UI.Theme.muted)
        salary:Dock(TOP)
        salary:SetTall(18)
        salary:DockMargin(UI.Spacing.xs, 0, 0, 0)
        salary:SetMouseInputEnabled(false)

        if currentJobId == job.id then
            local current = UI.Label(card, "Current", "LifeRP.Small", UI.Theme.good)
            current:Dock(TOP)
            current:DockMargin(UI.Spacing.xs, 0, 0, 0)
            current:SetMouseInputEnabled(false)
        end

        return card
    end

    rebuildSections = function()
        local scrollPos = 0
        if IsValid(scroll) then
            local bar = scroll:GetVBar()
            if IsValid(bar) then scrollPos = bar:GetScroll() or 0 end
        end
        scroll:Clear()
        cardEntries = {}
        sectionPanels = {}
        local content = Shared.makeScrollContent(scroll)

        local jobsById = {}
        for _, group in ipairs(catalog) do
            for _, job in ipairs(group.jobs or {}) do jobsById[job.id] = job end
        end

        local sections = {}
        if showFavourites then
            local favJobs = {}
            for _, jobId in ipairs(favouriteIds) do
                if favouriteSet[jobId] and jobsById[jobId] then favJobs[#favJobs + 1] = jobsById[jobId] end
            end
            if #favJobs > 0 then
                sections[#sections + 1] = { key = "favourites", title = "Favourite jobs", color = UI.Theme.accent, jobs = favJobs }
            end
        end
        if showRecent then
            local recentJobs = {}
            for _, jobId in ipairs(recentIds) do
                if jobsById[jobId] then recentJobs[#recentJobs + 1] = jobsById[jobId] end
            end
            if #recentJobs > 0 then
                sections[#sections + 1] = { key = "recent", title = "Recent jobs", color = UI.Theme.muted, jobs = recentJobs }
            end
        end
        for _, group in ipairs(catalog) do
            if group.jobs and #group.jobs > 0 then
                sections[#sections + 1] = {
                    key = "group:" .. tostring(group.id), title = group.name or "Jobs",
                    color = Shared.categoryColor(group.color), jobs = group.jobs,
                }
            end
        end

        for _, section in ipairs(sections) do
            local header = vgui.Create("DPanel", content)
            header:Dock(TOP)
            header:SetTall(30)
            header:DockMargin(0, UI.Spacing.sm, 0, UI.Spacing.xs)
            header.Paint = function(_, w, h)
                surface.SetDrawColor(UI.Theme.panelAlt)
                surface.DrawRect(0, 0, w, h)
                surface.SetDrawColor(section.color)
                surface.DrawRect(0, 0, 3, h)
            end
            local title = UI.Label(header, section.title, "LifeRP.Subtitle")
            title:Dock(FILL)
            title:DockMargin(UI.Spacing.sm, 4, 0, 0)
            title:SetMouseInputEnabled(false)

            local grid = vgui.Create("DPanel", content)
            grid:Dock(TOP)
            grid:SetTall(0)
            grid.Paint = function() end
            grid.PerformLayout = function(self)
                local width = self:GetWide()
                if width < 10 then width = 400 end
                local cols = math.max(1, math.floor((width + CARD_GAP) / (260 + CARD_GAP)))
                local cardW = math.floor((width - (cols - 1) * CARD_GAP) / cols)
                local visibleIndex = 0
                for _, entry in ipairs(cardEntries) do
                    if entry.sectionKey == section.key and IsValid(entry.card) and entry.card:IsVisible() then
                        local col = visibleIndex % cols
                        local row = math.floor(visibleIndex / cols)
                        entry.card:SetWide(cardW)
                        entry.card:SetPos(col * (cardW + CARD_GAP), row * (CARD_HEIGHT + CARD_GAP))
                        visibleIndex = visibleIndex + 1
                    end
                end
                local rows = math.ceil(visibleIndex / cols)
                self:SetTall(rows > 0 and (rows * CARD_HEIGHT + (rows - 1) * CARD_GAP) or 0)
            end

            sectionPanels[section.key] = { header = header, grid = grid }
            for _, job in ipairs(sortedJobs(section.jobs)) do
                local card = createJobCard(grid, job, Shared.categoryColor(job.color or section.color))
                cardEntries[#cardEntries + 1] = {
                    jobId = job.id,
                    sectionKey = section.key,
                    card = card,
                    searchText = string.lower((job.name or "") .. " " .. (job.description or "") .. " " .. section.title),
                }
            end
        end

        if #sections == 0 then
            UI.Empty(content, "No professions", "")
        end

        content:InvalidateLayout(true)
        if IsValid(scroll) then
            local bar = scroll:GetVBar()
            if IsValid(bar) and scrollPos > 0 then bar:SetScroll(scrollPos) end
        end
        applyFilters()
    end

    applyFilters = function()
        local query = string.lower(search:GetValue() or "")
        local sectionVisible = {}
        for _, entry in ipairs(cardEntries) do
            local visible = query == "" or string.find(entry.searchText, query, 1, true) ~= nil
            if IsValid(entry.card) then entry.card:SetVisible(visible) end
            if visible then sectionVisible[entry.sectionKey] = true end
        end
        for key, panels in pairs(sectionPanels) do
            local visible = sectionVisible[key] == true
            if IsValid(panels.header) then panels.header:SetVisible(visible) end
            if IsValid(panels.grid) then
                panels.grid:SetVisible(visible)
                panels.grid:InvalidateLayout(true)
            end
        end
    end

    sortCombo.OnSelect = function(_, _, _, value)
        sortMode = value or "order"
        rebuildSections()
    end

    Core.Request("categories.jobs", {}, function(result)
        if not IsValid(page) then return end
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not load jobs.", "error")
            return
        end
        catalog = result.data.groups or {}
        rebuildSections()
    end)

    Shared.bindSearch(search, function() applyFilters() end)
end

Shared.buildJobs = buildJobs
Shared.GetJobFavourites = function()
    local copy = {}
    for _, jobId in ipairs(favouriteIds) do copy[#copy + 1] = jobId end
    return copy
end
Shared.IsFavouriteJob = function(jobId) return favouriteSet[jobId] == true end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Jobs.Start(function(ctx)
end)
