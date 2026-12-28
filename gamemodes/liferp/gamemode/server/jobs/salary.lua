-- =========================================================================================================
-- LifeRP / server/jobs/salary.lua
-- Periodic salary cycle: pays active characters through the economy ledger once per interval cycle.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Salary = LifeRP.Core.Extend("jobs").To("salary")
local Shared = Salary.Category().Shared

local SALARY_TICK = 15

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function salaryRequestId(characterId, interval, cycle)
    return string.format("salary_%s_%d_%d", characterId, interval, cycle)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function runSalaryCycle()
    if not LifeRP.Config.Get("economy.salary_enabled") then return end

    local economy = Core.Service("Economy")
    local players = Core.Service("Players")

    local interval = LifeRP.Config.Get("economy.salary_interval")
    local cycle = math.floor(Shared.now() / interval)
    local payArrested = LifeRP.Config.Get("economy.salary_while_arrested")

    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:Alive() then
            local character = players.GetCharacter(ply)
            if character then
                -- AFK is informative only; it never changes salary or job slots.
                local skip = character.arrested and not payArrested
                if not skip then
                    local job = Shared.jobById(character.jobId)
                    local override = Shared.GetSalaryOverride and Shared.GetSalaryOverride(job.id)
                    local salary = override ~= nil and override or (job and tonumber(job.salary) or 0)
                    if salary > 0 then
                        local requestId = salaryRequestId(character.id, interval, cycle)
                        local ok, result, captured = Core.Diagnostics.Capture(economy.PaySalary, character.id, salary, requestId, job.id, interval)
                        if not ok then
                            Core.Diagnostics.ReportCaptured("Jobs", "salary_failed", captured, "salary payment for character " .. tostring(character.id) .. " job " .. tostring(job.id) .. " raised: " .. Core.Diagnostics.ErrorText(captured.error), { characterId = character.id, jobId = job.id, salary = salary, requestId = requestId, expected = "economy.PaySalary commits the salary payment", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error })
                        elseif type(result) == "table" and result.ok and not result.data.duplicate then
                            Core.Service("credits").EarnActivity(ply, "salary")
                            Core.Notify(ply, string.format("Salary received: %s%d.", LifeRP.Config.Get("economy.currency"), salary), "success")
                        end
                    end
                end
            end
        end
    end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Salary.Start(function()
    Salary.Timer(SALARY_TICK, 0, runSalaryCycle)
end)
