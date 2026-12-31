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

local CARD_HEIGHT = 80
local CARD_GAP = 8
local CARD_MIN_W = 252
local CARD_PAD = 8
local ICON_H = 56
local ICON_SIZE = 48
local STAR_SIZE = 28
local SLOTS_W = 52
local SEARCH_TALL = 32
local DETAIL_WIDTH = 340
local DETAIL_MODEL_H = 232
local VARIANT_LABEL_H = 18
local VARIANT_COMBO_H = 28
local VARIANT_HOST_H = 50
local MODEL_FOV = 28
local MODEL_DISTANCE = 2.3
local FAVOURITES_COOKIE = "liferp.favourites.jobs"
local RECENTS_COOKIE = "liferp.recent.jobs"
local COLLAPSED_COOKIE = "liferp.collapsed.jobs"
local RECENTS_MAX = 6
local SECTION_GAP = 8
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

local collapsedIds = loadIdList(COLLAPSED_COOKIE)
local collapsedSet = {}
for _, sectionKey in ipairs(collapsedIds) do collapsedSet[sectionKey] = true end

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

local function saveCollapsed()
    local ordered = {}
    for _, sectionKey in ipairs(collapsedIds) do
        if collapsedSet[sectionKey] then ordered[#ordered + 1] = sectionKey end
    end
    for sectionKey in pairs(collapsedSet) do
        local present = false
        for _, existing in ipairs(ordered) do if existing == sectionKey then present = true end end
        if not present then ordered[#ordered + 1] = sectionKey end
    end
    collapsedIds = ordered
    saveIdList(COLLAPSED_COOKIE, collapsedIds)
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
    panel:SetLookAt(center + Vector(0, 0, height * 0.02))
    panel:SetCamPos(center + Vector(height * MODEL_DISTANCE, height * 0.3, height * 0.1))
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
    local jobsById = {}
    local cardEntries = {}
    local sectionPanels = {}
    local sectionOrder = {}
    local contentPanel = nil
    local emptyPanel = nil
    local sortMode = "order"
    local showRecent = true
    local showFavourites = true
    local selectedJob = nil
    local selectedVariant = nil
    local detailOpen = false
    local buildSections, applyFilters, toggleFavourite, syncRecentCard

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

    -- Body layout is manual: opening the detail narrows the scroll in the same frame and
    -- closing it (or hiding the detail panel) hands the full width back to the scroll.
    local body = vgui.Create("DPanel", page)
    body:Dock(FILL)
    body.Paint = function() end

    local scroll = UI.Scroll(body)

    local detailHost = vgui.Create("DPanel", body)
    detailHost.Paint = function(_, w, h)
        surface.SetDrawColor(UI.Theme.panel)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(UI.Theme.border)
        surface.DrawRect(0, 0, 1, h)
    end
    detailHost:SetVisible(false)

    local detailModel
    body.PerformLayout = function(self, w, h)
        if detailOpen then
            detailHost:SetSize(DETAIL_WIDTH, h)
            detailHost:SetPos(w - DETAIL_WIDTH, 0)
            scroll:SetPos(0, 0)
            scroll:SetSize(math.max(0, w - DETAIL_WIDTH - UI.Spacing.sm), h)
            if IsValid(detailModel) then
                detailModel:SetTall(math.max(120, math.min(DETAIL_MODEL_H, math.floor(h * 0.36))))
                detailHost:InvalidateLayout(true)
            end
        else
            scroll:SetPos(0, 0)
            scroll:SetSize(w, h)
        end
    end

    local function closeDetail()
        detailOpen = false
        detailHost:SetVisible(false)
        selectedJob = nil
        body:InvalidateLayout(true)
    end

    local detailBack = UI.Button(detailHost, "<  Jobs", closeDetail)
    detailBack:Dock(TOP)
    detailBack:SetTall(32)
    detailBack:DockMargin(UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm)

    detailModel = vgui.Create("DModelPanel", detailHost)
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
    detailName:SetTall(32)
    detailName:SetWrap(false)
    detailName:DockMargin(UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm, 0)

    local detailMeta = UI.Label(detailHost, "", "LifeRP.Small", UI.Theme.muted)
    detailMeta:Dock(TOP)
    detailMeta:SetTall(20)
    detailMeta:SetWrap(false)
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
    detailDesc:SetWrap(true)
    detailDesc:SetAutoStretchVertical(true)
    detailDesc:DockMargin(UI.Spacing.sm, UI.Spacing.sm, UI.Spacing.sm, 0)

    local function jobAccent(job, fallback)
        if type(job.color) == "table" then return Shared.categoryColor(job.color) end
        return fallback
    end

    local function refreshCardJobState()
        for _, entry in ipairs(cardEntries) do
            if IsValid(entry.slots) then entry.slots:SetText(slotsText(entry.job)) end
            if IsValid(entry.currentLabel) then entry.currentLabel:SetVisible(entry.jobId == currentJobId) end
        end
    end

    local function removeSectionEntry(sectionKey, jobId)
        for index, entry in ipairs(cardEntries) do
            if entry.sectionKey == sectionKey and entry.jobId == jobId then
                if IsValid(entry.card) then entry.card:Remove() end
                table.remove(cardEntries, index)
                return
            end
        end
    end

    local function showDetail(job)
        selectedJob = job
        detailOpen = true
        detailHost:SetVisible(true)
        body:InvalidateLayout(true)
        detailName:SetText(UI.FitText(job.name or "", "LifeRP.Title", DETAIL_WIDTH - 16))
        detailMeta:SetText(UI.FitText(string.format("Salary %s · Slots %s", UI.Money(job.salary or 0), slotsText(job)),
            "LifeRP.Small", DETAIL_WIDTH - 16))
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
            if job.variant ~= nil then
                for _, variantModel in ipairs(variants) do
                    if variantModel == job.variant then chosen = job.variant break end
                end
            end
            if not chosen then
                if #variants > 1 then
                    chosen = variants[math.random(#variants)]
                else
                    chosen = variants[1]
                end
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
                local previousJobId = currentJobId
                currentJobId = job.id
                if selectedVariant ~= nil then job.variant = selectedVariant end
                if previousJobId and previousJobId ~= job.id and jobsById[previousJobId] then
                    local previous = jobsById[previousJobId]
                    previous.occupants = math.max(0, (tonumber(previous.occupants) or 0) - 1)
                end
                job.occupants = (tonumber(job.occupants) or 0) + 1
                addRecent(job.id)
                refreshCardJobState()
                syncRecentCard(job)
                applyFilters()
                closeDetail()
            end)
        end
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
        star:SetCursor("hand")
        star.Paint = function(self, w, h) drawStar(w, h, favouriteSet[job.id] == true) end
        star.OnMousePressed = function(_, code)
            if code ~= MOUSE_LEFT then return end
            toggleFavourite(job)
        end

        local nameLabel = UI.Label(card, job.name or "", "LifeRP.Subtitle")
        nameLabel:SetMouseInputEnabled(false)
        nameLabel:SetWrap(false)

        local salary = UI.Label(card, "Salary: " .. UI.Money(job.salary or 0), "LifeRP.Small", UI.Theme.muted)
        salary:SetMouseInputEnabled(false)
        salary:SetWrap(false)

        local current = UI.Label(card, "Current job", "LifeRP.Small", UI.Theme.good)
        current:SetMouseInputEnabled(false)
        current:SetWrap(false)
        current:SetVisible(currentJobId == job.id)

        local slots = UI.Label(card, slotsText(job), "LifeRP.Small", UI.Theme.muted)
        slots:SetContentAlignment(6)
        slots:SetMouseInputEnabled(false)
        slots:SetWrap(false)

        card.starPanel = star
        card.slotsLabel = slots
        card.currentLabel = current
        card.PerformLayout = function(self, w, h)
            local textX = CARD_PAD + ICON_H + UI.Spacing.sm
            local nameW = math.max(40, w - textX - STAR_SIZE - CARD_PAD * 2)
            local lineW = math.max(40, w - textX - SLOTS_W - CARD_PAD * 2)
            iconHost:SetPos(CARD_PAD, math.floor((h - ICON_H) / 2))
            iconHost:SetSize(ICON_H, ICON_H)
            star:SetPos(w - STAR_SIZE - CARD_PAD, CARD_PAD)
            star:SetSize(STAR_SIZE, STAR_SIZE)
            nameLabel:SetPos(textX, CARD_PAD)
            nameLabel:SetSize(nameW, 22)
            nameLabel:SetText(UI.FitText(job.name or "", "LifeRP.Subtitle", nameW))
            salary:SetPos(textX, CARD_PAD + 22)
            salary:SetSize(lineW, 20)
            salary:SetText(UI.FitText("Salary: " .. UI.Money(job.salary or 0), "LifeRP.Small", lineW))
            current:SetPos(textX, CARD_PAD + 42)
            current:SetSize(lineW, 20)
            slots:SetPos(w - SLOTS_W - CARD_PAD, CARD_PAD + STAR_SIZE + 2)
            slots:SetSize(SLOTS_W, 20)
        end

        return card
    end

    local function addJobCard(sectionKey, job, accent)
        local panels = sectionPanels[sectionKey]
        local card = createJobCard(panels.grid, job, accent)
        local entry = {
            jobId = job.id,
            job = job,
            sectionKey = sectionKey,
            card = card,
            star = card.starPanel,
            slots = card.slotsLabel,
            currentLabel = card.currentLabel,
            order = #cardEntries + 1,
            searchText = string.lower((job.name or "") .. " " .. (job.description or "") .. " " .. panels.baseTitle),
        }
        cardEntries[#cardEntries + 1] = entry
        return entry
    end

    local function resortCards()
        local grouped = {}
        for _, entry in ipairs(cardEntries) do
            grouped[entry.sectionKey] = grouped[entry.sectionKey] or {}
            local rows = grouped[entry.sectionKey]
            rows[#rows + 1] = entry
        end
        local function comesBefore(left, right)
            if sortMode == "salary_asc" then return (left.job.salary or 0) < (right.job.salary or 0) end
            if sortMode == "salary_desc" then return (left.job.salary or 0) > (right.job.salary or 0) end
            if sortMode == "name" then return (left.job.name or "") < (right.job.name or "") end
            return left.order < right.order
        end
        local reordered = {}
        for _, sectionKey in ipairs(sectionOrder) do
            local rows = grouped[sectionKey]
            if rows then
                table.sort(rows, comesBefore)
                for _, entry in ipairs(rows) do reordered[#reordered + 1] = entry end
            end
        end
        cardEntries = reordered
    end

    local function createSection(sectionKey, title, color)
        local header = vgui.Create("DPanel", contentPanel)
        header:Dock(TOP)
        header:SetTall(30)
        header:DockMargin(0, SECTION_GAP, 0, UI.Spacing.xs)
        header:SetCursor("hand")
        header.Paint = function(_, w, h)
            surface.SetDrawColor(UI.Theme.panelAlt)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(color)
            surface.DrawRect(0, 0, 3, h)
        end
        local titleLabel = UI.Label(header, title, "LifeRP.Subtitle")
        titleLabel:Dock(FILL)
        titleLabel:SetWrap(false)
        titleLabel:DockMargin(UI.Spacing.sm, 3, UI.Spacing.sm, 0)
        titleLabel:SetMouseInputEnabled(false)
        header.OnMousePressed = function(_, code)
            if code ~= MOUSE_LEFT then return end
            if collapsedSet[sectionKey] then
                collapsedSet[sectionKey] = nil
                for index, existing in ipairs(collapsedIds) do
                    if existing == sectionKey then table.remove(collapsedIds, index) break end
                end
            else
                collapsedSet[sectionKey] = true
                collapsedIds[#collapsedIds + 1] = sectionKey
            end
            saveCollapsed()
            applyFilters()
        end

        local grid = vgui.Create("DPanel", contentPanel)
        grid:Dock(TOP)
        grid:SetTall(0)
        grid.Paint = function() end
        grid.PerformLayout = function(self)
            local width = self:GetWide()
            if width < 10 then width = 400 end
            local cols = math.max(1, math.floor((width + CARD_GAP) / (CARD_MIN_W + CARD_GAP)))
            local cardW = math.floor((width - (cols - 1) * CARD_GAP) / cols)
            local visibleIndex = 0
            for _, entry in ipairs(cardEntries) do
                if entry.sectionKey == sectionKey and IsValid(entry.card) and entry.card:IsVisible() then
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

        sectionPanels[sectionKey] = { header = header, grid = grid, title = titleLabel, baseTitle = title }
        sectionOrder[#sectionOrder + 1] = sectionKey
        return sectionPanels[sectionKey]
    end

    -- The recent section is prebuilt like every other section, so joining a job only
    -- adds or moves one card there instead of recreating the whole list.
    syncRecentCard = function(job)
        local recentEntry = nil
        local minRecentOrder = nil
        for _, entry in ipairs(cardEntries) do
            if entry.sectionKey == "recent" then
                if minRecentOrder == nil or entry.order < minRecentOrder then minRecentOrder = entry.order end
                if entry.jobId == job.id then recentEntry = entry end
            end
        end
        if not recentEntry then
            recentEntry = addJobCard("recent", job, UI.Theme.muted)
        end
        if minRecentOrder ~= nil then
            recentEntry.order = minRecentOrder - 1
        end
        resortCards()
    end

    toggleFavourite = function(job)
        if favouriteSet[job.id] then
            favouriteSet[job.id] = nil
        else
            favouriteSet[job.id] = true
        end
        saveFavourites()
        if favouriteSet[job.id] then
            addJobCard("favourites", job, jobAccent(job, UI.Theme.accent))
            resortCards()
        else
            removeSectionEntry("favourites", job.id)
        end
        applyFilters()
    end

    applyFilters = function()
        local query = string.lower(search:GetValue() or "")
        local sectionHasCards = {}
        for _, entry in ipairs(cardEntries) do
            local visible = query == "" or string.find(entry.searchText, query, 1, true) ~= nil
            if IsValid(entry.card) then entry.card:SetVisible(visible) end
            if visible then sectionHasCards[entry.sectionKey] = true end
        end
        local anySection = false
        for _, sectionKey in ipairs(sectionOrder) do
            local panels = sectionPanels[sectionKey]
            local sectionOn = sectionHasCards[sectionKey] == true
            if sectionKey == "favourites" and not showFavourites then sectionOn = false end
            if sectionKey == "recent" and not showRecent then sectionOn = false end
            local collapsed = sectionOn and collapsedSet[sectionKey] == true and query == ""
            if IsValid(panels.header) then panels.header:SetVisible(sectionOn) end
            if IsValid(panels.grid) then
                panels.grid:SetVisible(sectionOn and not collapsed)
                if sectionOn and not collapsed then panels.grid:InvalidateLayout(true) end
            end
            if IsValid(panels.title) then
                panels.title:SetText((collapsed and "▸  " or "▾  ") .. panels.baseTitle)
            end
            if sectionOn then anySection = true end
        end
        if IsValid(emptyPanel) then emptyPanel:SetVisible(not anySection) end
        if IsValid(contentPanel) then contentPanel:InvalidateLayout(true) end
    end

    buildSections = function()
        scroll:Clear()
        sectionPanels = {}
        cardEntries = {}
        sectionOrder = {}
        jobsById = {}
        contentPanel = Shared.makeScrollContent(scroll)
        emptyPanel = UI.Empty(contentPanel, "No professions", "")
        emptyPanel:SetVisible(false)

        for _, group in ipairs(catalog) do
            for _, job in ipairs(group.jobs or {}) do jobsById[job.id] = job end
        end

        createSection("favourites", "Favourite jobs", UI.Theme.accent)
        createSection("recent", "Recent jobs", UI.Theme.muted)
        for _, group in ipairs(catalog) do
            if group.jobs and #group.jobs > 0 then
                createSection("group:" .. tostring(group.id), group.name or "Jobs", Shared.categoryColor(group.color))
            end
        end

        for _, jobId in ipairs(favouriteIds) do
            if favouriteSet[jobId] and jobsById[jobId] then
                addJobCard("favourites", jobsById[jobId], jobAccent(jobsById[jobId], UI.Theme.accent))
            end
        end
        for _, jobId in ipairs(recentIds) do
            if jobsById[jobId] then
                addJobCard("recent", jobsById[jobId], UI.Theme.muted)
            end
        end
        for _, group in ipairs(catalog) do
            local sectionKey = "group:" .. tostring(group.id)
            if sectionPanels[sectionKey] then
                for _, job in ipairs(group.jobs or {}) do
                    addJobCard(sectionKey, job, jobAccent(job, Shared.categoryColor(group.color)))
                end
            end
        end

        resortCards()
        applyFilters()
    end

    sortCombo.OnSelect = function(_, _, _, value)
        sortMode = value or "order"
        resortCards()
        applyFilters()
    end

    Core.Request("categories.jobs", {}, function(result)
        if not IsValid(page) then return end
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not load jobs.", "error")
            return
        end
        catalog = result.data.groups or {}
        buildSections()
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
