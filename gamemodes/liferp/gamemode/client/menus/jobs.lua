-- =========================================================================================================
-- LifeRP / client/menus/jobs.lua
-- Jobs tab content (F4 profession list grouped by visible categories).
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

local ROW_HEIGHT = 56
local CHIP_GAP = 6
local SEARCH_TALL = 32
local PREVIEW_FRACTION = 0.25
local TAKE_HEIGHT = 36
local NAME_HEIGHT = 24
local DESC_HEIGHT = 56
local VARIANT_LABEL_H = 18
local VARIANT_COMBO_H = 28
local VARIANT_HOST_H = 50
local MODEL_FOV = 28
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

local function slotsText(job)
    local maxSlots = tonumber(job.max) or 0
    if maxSlots == 0 then return "Open" end
    return tostring(maxSlots) .. " slots"
end

local function addChip(parent, text, color)
    local chip = UI.Chip(parent, text, color)
    chip:Dock(LEFT)
    chip:DockMargin(0, 0, CHIP_GAP, 0)
    return chip
end
local function passRowClicks(panel)
    for _, child in ipairs(panel:GetChildren()) do
        child:SetMouseInputEnabled(false)
        passRowClicks(child)
    end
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

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildJobs(page)
    page:Clear()
    local currentJobId = UI.State.character and UI.State.character.jobId or (UI.State.job and UI.State.job.id)
    local selectedJob = nil
    local selectedVariant = nil
    local catalog = {}
    local rows = {}

    local preview = UI.Card(page)
    preview:Dock(RIGHT)
    preview.PerformLayout = function(self)
        self:SetWide(math.floor(page:GetWide() * PREVIEW_FRACTION))
    end

    local take = UI.Button(preview, "Take job", function() end, "primary")
    take:Dock(BOTTOM)
    take:SetTall(TAKE_HEIGHT)
    take:DockMargin(0, UI.Spacing.sm, 0, 0)

    local desc = UI.Label(preview, "", "LifeRP.Body", UI.Theme.muted)
    desc:Dock(BOTTOM)
    desc:SetTall(DESC_HEIGHT)
    desc:SetWrap(true)
    desc:DockMargin(0, UI.Spacing.sm, 0, 0)

    local variantHost = vgui.Create("DPanel", preview)
    variantHost:Dock(BOTTOM)
    variantHost:SetTall(VARIANT_HOST_H)
    variantHost:DockMargin(0, UI.Spacing.sm, 0, 0)
    variantHost.Paint = function() end
    variantHost:SetVisible(false)
    local variantLabel = UI.Label(variantHost, "Playermodel variant", "LifeRP.Small", UI.Theme.muted)
    variantLabel:Dock(TOP)
    variantLabel:SetTall(VARIANT_LABEL_H)
    local variantCombo = UI.ComboBox(variantHost)
    variantCombo:Dock(TOP)
    variantCombo:SetTall(VARIANT_COMBO_H)

    local name = UI.Label(preview, "", "LifeRP.Subtitle", UI.Theme.text)
    name:Dock(BOTTOM)
    name:SetTall(NAME_HEIGHT)
    name:DockMargin(0, UI.Spacing.sm, 0, 0)

    local modelPanel = vgui.Create("DModelPanel", preview)
    modelPanel:Dock(FILL)
    modelPanel:SetModel(JOB_MODELS.citizen)
    modelPanel:SetFOV(MODEL_FOV)
    modelPanel:SetAmbientLight(Color(80, 80, 80))
    modelPanel:SetDirectionalLight(BOX_TOP, Color(255, 255, 255))
    modelPanel.LayoutEntity = function() end
    modelPanel.Think = function(self)
        if self.framed then return end
        if frameModel(self) then self.framed = true end
    end
    variantCombo.OnSelect = function(_, _, _, model)
        selectedVariant = model
        modelPanel.framed = false
        modelPanel:SetModel(model)
        frameModel(modelPanel)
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

    local left = vgui.Create("DPanel", page)
    left:Dock(FILL)
    left:DockMargin(0, 0, UI.Spacing.sm, 0)
    left.Paint = function() end

    local search = UI.TextEntry(left)
    search:Dock(TOP)
    search:SetTall(SEARCH_TALL)
    search:DockMargin(0, 0, 0, UI.Spacing.sm)
    search:SetPlaceholderText("Search professions")

    local scroll = UI.Scroll(left)
    scroll:Dock(FILL)

    local function paintSelection()
        for id, row in pairs(rows) do
            if IsValid(row) then
                local selected = selectedJob and selectedJob.id == id
                row:SetAccent(selected and (row.jobAccent or UI.Theme.accent) or UI.Theme.border)
            end
        end
    end

    local function showPreview(job)
        selectedJob = job
        if not job then
            name:SetText("")
            desc:SetText("")
            take:SetEnabled(false)
            take:SetText("Take job")
            selectedVariant = nil
            variantHost:SetVisible(false)
            paintSelection()
            return
        end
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
        modelPanel.framed = false
        modelPanel:SetModel(selectedVariant or jobModel(job))
        frameModel(modelPanel)
        name:SetText(job.name or "")
        desc:SetText(job.description or "")
        local current = currentJobId == job.id
        take:SetEnabled(not current)
        take:SetText(current and "Current job" or "Take job")
        take.DoClick = function()
            if currentJobId == job.id then return end
            local payload = { jobId = job.id }
            if selectedVariant ~= nil then payload.model = selectedVariant end
            Core.Request("jobs.assign", payload, function(assign)
                if not assign.ok then
                    UI.Notify(assign.error.message or "Could not join that job.", "error")
                    return
                end
                UI.Notify("You joined " .. job.name .. ".", "success")
                currentJobId = job.id
                Shared.buildJobs(page)
            end)
        end
        paintSelection()
    end

    local function rebuild(query)
        scroll:Clear()
        rows = {}
        local content = Shared.makeScrollContent(scroll)
        local visible = 0
        query = string.lower(query or "")
        local firstMatch = nil
        for _, group in ipairs(catalog) do
            local matches = {}
            for _, job in ipairs(group.jobs or {}) do
                local hay = string.lower((job.name or "") .. " " .. (job.description or "") .. " " .. (group.name or ""))
                if query == "" or string.find(hay, query, 1, true) then
                    matches[#matches + 1] = job
                end
            end
            if #matches > 0 then
                local accent = Shared.categoryColor(group.color)
                local category = UI.Category(content, group.name or "Jobs", accent)
                local body = category:GetBody()
                for _, job in ipairs(matches) do
                    local jobAccent = Shared.categoryColor(job.color or group.color)
                    local row = UI.ItemRow(body)
                    row:SetTall(ROW_HEIGHT)
                    row.jobAccent = jobAccent
                    row:SetTitle(job.name)
                    row:SetDetail("")
                    row:SetLeadWidth(10)
                    local swatch = vgui.Create("DPanel", row:GetLead())
                    swatch:Dock(FILL)
                    swatch.Paint = function(_, w, h)
                        surface.SetDrawColor(jobAccent)
                        surface.DrawRect(0, 0, w, h)
                    end
                    local chips = vgui.Create("DPanel", row:GetBody())
                    chips:Dock(BOTTOM)
                    chips:SetTall(22)
                    chips.Paint = function() end
                    addChip(chips, UI.Money(job.salary or 0), UI.Theme.panelAlt)
                    addChip(chips, slotsText(job), UI.Theme.panelAlt)
                    -- Labels, the color swatch and chips must not steal the row click.
                    passRowClicks(row)
                    row.OnMousePressed = function()
                        showPreview(job)
                    end
                    row:SetCursor("hand")
                    rows[job.id] = row
                    visible = visible + 1
                    if not firstMatch then firstMatch = job end
                end
            end
        end
        if visible == 0 then
            UI.Empty(content, "No professions", "")
            showPreview(nil)
        elseif selectedJob then
            local stillVisible = false
            for _, group in ipairs(catalog) do
                for _, job in ipairs(group.jobs or {}) do
                    if job.id == selectedJob.id and rows[job.id] then
                        stillVisible = true
                        showPreview(job)
                    end
                end
            end
            if not stillVisible then showPreview(firstMatch) end
        else
            showPreview(firstMatch)
        end
        paintSelection()
        content:InvalidateLayout(true)
    end

    Core.Request("categories.jobs", {}, function(result)
        if not IsValid(page) then return end
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not load jobs.", "error")
            return
        end
        catalog = result.data.groups or {}
        rebuild(search:GetValue())
    end)

    Shared.bindSearch(search, rebuild)
end

Shared.buildJobs = buildJobs

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Jobs.Start(function(ctx)
end)
