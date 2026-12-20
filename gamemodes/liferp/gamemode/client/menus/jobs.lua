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

local ROW_HEIGHT = 84
local ROW_GAP = 92
local HEADER_HEIGHT = 28

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function categoryColor(color)
    color = type(color) == "table" and color or {}
    return Color(color[1] or 160, color[2] or 160, color[3] or 160)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildJobs(scroll)
    local currentJobId = UI.State.character and UI.State.character.jobId or (UI.State.job and UI.State.job.id)
    local content = Shared.makeScrollContent(scroll, 740, 164)
    local width = content:GetWide()
    local search = UI.TextEntry(content)
    search:SetPos(4, 4)
    search:SetSize(width - 12, 34)
    search:SetPlaceholderText("Search professions...")
    search:SetUpdateOnType(true)
    local status = UI.Label(content, "Loading jobs...", "DermaDefault", UI.Theme.muted)
    status:SetPos(8, 48)
    status:SetSize(width - 16, 22)
    local rows = {}
    local headers = {}

    local function applySearch()
        local query = string.lower(search:GetValue() or "")
        local nextY = 48
        local visibleRows = 0
        for _, header in ipairs(headers) do
            local groupVisible = false
            for _, entry in ipairs(rows) do
                if entry.groupId == header.id then
                    local visible = query == "" or string.find(entry.text, query, 1, true) ~= nil
                    entry.panel:SetVisible(visible)
                    if visible then
                        if not groupVisible then
                            header.panel:SetVisible(true)
                            header.panel:SetPos(4, nextY)
                            nextY = nextY + HEADER_HEIGHT
                            groupVisible = true
                        end
                        entry.panel:SetPos(4, nextY)
                        nextY = nextY + ROW_GAP
                        visibleRows = visibleRows + 1
                    end
                end
            end
            if not groupVisible then header.panel:SetVisible(false) end
        end
        Shared.jobsEmpty:SetVisible(visibleRows == 0)
        content:SetTall(math.max(164, nextY + 12))
    end

    Core.Request("categories.jobs", {}, function(result)
        if not IsValid(content) then return end
        if IsValid(status) then status:Remove() end
        if not result.ok then
            UI.Notify(result.error and result.error.message or "Could not load jobs.", "error")
            Shared.jobsEmpty = UI.EmptyState(content, "No matching jobs", "The job list could not be loaded.", width, 48)
            return
        end
        local y = 48
        for _, group in ipairs(result.data.groups or {}) do
            local header = UI.Panel(content, 4, y, width - 12, 24)
            local swatch = UI.Panel(header, 8, 4, 16, 16)
            local accent = categoryColor(group.color)
            swatch.Paint = function(_, w, h)
                surface.SetDrawColor(accent)
                surface.DrawRect(0, 0, w, h)
            end
            local title = UI.Label(header, group.name or group.id, "LifeRP.Subtitle", UI.Theme.text)
            title:SetPos(32, 0)
            title:SetSize(width - 52, 24)
            headers[#headers + 1] = { id = group.id, panel = header }
            y = y + HEADER_HEIGHT
            for _, job in ipairs(group.jobs or {}) do
                local color = job.color or {}
                local jobAccent = Color(color[1] or 160, color[2] or 160, color[3] or 160)
                local row = UI.Panel(content, 4, y, width - 12, ROW_HEIGHT)
                rows[#rows + 1] = {
                    panel = row,
                    groupId = group.id,
                    text = string.lower((job.name or "") .. " " .. (job.description or "") .. " " .. (group.name or "")),
                }
                local jobSwatch = UI.Panel(row, width - 170, 12, 24, 24)
                jobSwatch.Paint = function(_, w, h)
                    surface.SetDrawColor(jobAccent)
                    surface.DrawRect(0, 0, w, h)
                end
                local name = UI.Label(row, UI.FitText(job.name, "LifeRP.Subtitle", width - 200), "LifeRP.Subtitle", UI.Theme.text)
                name:SetPos(12, 6)
                name:SetSize(width - 200, 24)
                local details = UI.Label(row, string.format("Salary %s | Slots %s", UI.Money(job.salary or 0),
                    tonumber(job.max) == 0 and "unlimited" or tostring(job.max)), "DermaDefault", UI.Theme.muted)
                details:SetPos(12, 30)
                details:SetSize(width - 48, 22)
                local description = UI.Label(row, job.description or "", "DermaDefault", UI.Theme.muted)
                description:SetPos(12, 54)
                description:SetSize(width - 40, 26)
                local join = UI.Button(row, currentJobId == job.id and "Current" or "Join", function()
                    if currentJobId == job.id then return end
                    Core.Request("jobs.assign", { jobId = job.id }, function(assign)
                        if not assign.ok then
                            UI.Notify(assign.error.message or "Could not join that job.", "error")
                            return
                        end
                        UI.Notify("You joined " .. job.name .. ".", "success")
                        UI.OpenMain("jobs")
                    end)
                end, "primary")
                join:SetPos(width - 134, 12)
                join:SetSize(104, 32)
                join:SetEnabled(currentJobId ~= job.id)
                y = y + ROW_GAP
            end
        end
        Shared.jobsEmpty = UI.EmptyState(content, "No matching jobs", "Try a different name or description.", width, 48)
        Shared.jobsEmpty:SetVisible(#rows == 0)
        content:SetTall(math.max(164, y + 12))
        applySearch()
    end)

    search.OnValueChange = function()
        if Shared.jobsEmpty then applySearch() end
    end
end

Shared.buildJobs = buildJobs

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Jobs.Start(function(ctx)
end)
