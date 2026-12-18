-- =========================================================================================================
-- LifeRP / client/menus/jobs.lua
-- Jobs tab content (F4 profession list).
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


-- =========================================================================================================
-- Helpers
-- =========================================================================================================


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildJobs(scroll)
    local allJobs = LifeRP.Config.Get("jobs") or {}
    local jobs = {}
    for _, job in ipairs(allJobs) do
        if job.enabled ~= false then jobs[#jobs + 1] = job end
    end
    local currentJobId = UI.State.character and UI.State.character.jobId or (UI.State.job and UI.State.job.id)
    local content = Shared.makeScrollContent(scroll, 740, math.max(164, #jobs * 92 + 60))
    local width = content:GetWide()
    local search = UI.TextEntry(content)
    search:SetPos(4, 4)
    search:SetSize(width - 12, 34)
    search:SetPlaceholderText("Search professions...")
    search:SetUpdateOnType(true)
    local rows = {}
    local y = 48

    for _, job in ipairs(jobs) do
        local color = job.color or {}
        local accent = Color(color[1] or 160, color[2] or 160, color[3] or 160)
        local row = UI.Panel(content, 4, y, width - 12, 84)
        rows[#rows + 1] = { panel = row, text = string.lower(job.name .. " " .. (job.description or "")) }

        local swatch = UI.Panel(row, width - 170, 12, 24, 24)
        swatch.Paint = function(_, w, h)
            surface.SetDrawColor(accent)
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
            Core.Request("jobs.assign", { jobId = job.id }, function(result)
                if not result.ok then
                    UI.Notify(result.error.message or "Could not join that job.", "error")
                    return
                end
                UI.Notify("You joined " .. job.name .. ".", "success")
                UI.OpenMain("jobs")
            end)
        end, "primary")
        join:SetPos(width - 134, 12)
        join:SetSize(104, 32)
        join:SetEnabled(currentJobId ~= job.id)

        y = y + 92
    end
    local empty = UI.EmptyState(content, "No matching jobs", "Try a different name or description.", width, 48)
    empty:SetVisible(#rows == 0)
    search.OnValueChange = function(self)
        local query = string.lower(self:GetValue())
        local nextY = 48
        for _, entry in ipairs(rows) do
            local visible = string.find(entry.text, query, 1, true) ~= nil
            entry.panel:SetVisible(visible)
            if visible then
                entry.panel:SetPos(4, nextY)
                nextY = nextY + 92
            end
        end
        empty:SetVisible(nextY == 48)
        content:SetTall(math.max(164, nextY + 12))
    end
end

Shared.buildJobs = buildJobs

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Jobs.Start(function(ctx)
end)
