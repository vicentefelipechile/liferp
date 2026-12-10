-- =========================================================================================================
-- LifeRP / server/jobs.lua
-- Job records, slot limits, assignments and salary cycles.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local JOBS = {}
local SERVICE = {}
local Storage
local salaryTick = 15

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function now()
    return os.time()
end

local function configJobs()
    local jobs = LifeRP.Config.Get("jobs")
    return type(jobs) == "table" and jobs or {}
end

local function jobById(jobId)
    for _, job in ipairs(configJobs()) do
        if job.id == jobId then return job end
    end
    return nil
end

local function characterRow(characterId)
    return Storage.Row("SELECT id, steamid, name, job_id FROM liferp_characters WHERE id = "
        .. Storage.Escape(characterId))
end

local function countInJob(jobId)
    return tonumber(Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_characters WHERE job_id = "
        .. Storage.Escape(jobId))) or 0
end

local function sendState(ply)
    if not IsValid(ply) then return false end
    local players = Core.Service("Players")
    if not players or not players.GetCharacter then
        Core.Push(ply, "jobs.state", { job = nil })
        return false
    end
    local character = players.GetCharacter(ply)
    if not character then
        Core.Push(ply, "jobs.state", { job = nil })
        return true
    end
    local job = jobById(character.jobId)
    Core.Push(ply, "jobs.state", {
        job = job and {
            id = job.id,
            name = job.name,
            description = job.description,
            salary = job.salary,
            max = job.max,
            color = job.color,
            capabilities = job.capabilities,
        } or nil,
        occupants = job and job.max and job.max > 0 and countInJob(job.id) or nil,
    })
    return true
end

local function canAssignOther(actor)
    return A.Can(actor, Enums.Privilege.JOBS_ASSIGN)
end

local function assign(actor, targetPly, jobId)
    if not IsValid(actor) or not IsValid(targetPly) then
        return U.Err("invalid_actor", "Invalid player.")
    end
    if actor ~= targetPly and not canAssignOther(actor) then
        return U.Err("not_authorized", "You are not allowed to assign jobs to others.")
    end

    local players = Core.Service("Players")
    if not players then return U.Err("module_unavailable", "Player state is unavailable.") end
    local character = players.GetCharacter(targetPly)
    if not character then return U.Err("no_character", "The target has no active character.") end
    if character.arrested and actor == targetPly then
        return U.Err("arrested", "You cannot change jobs while arrested.")
    end
    if not targetPly:Alive() and actor == targetPly then
        return U.Err("dead", "Wait until you respawn to change jobs.")
    end

    local job = jobById(jobId)
    if not job then return U.Err("job_not_found", "That job does not exist.") end
    if character.jobId == job.id then
        return U.Ok({ jobId = job.id, name = job.name, unchanged = true })
    end

    local maxSlots = tonumber(job.max) or 0
    if maxSlots > 0 and countInJob(job.id) >= maxSlots then
        return U.Err("job_full", "That job has no free slots.")
    end

    local row = characterRow(character.id)
    if not row then return U.Err("character_not_found", "The character no longer exists.") end

    Storage.Transaction(function()
        Storage.Query("UPDATE liferp_characters SET job_id = " .. Storage.Escape(job.id)
            .. ", revision = revision + 1, last_seen = " .. now()
            .. " WHERE id = " .. Storage.Escape(character.id))
    end)

    players.RefreshJob(targetPly, job.id)
    if players.RefreshLoadout then players.RefreshLoadout(targetPly) end
    sendState(targetPly)
    if actor ~= targetPly then
        Core.Notify(actor, "Assigned " .. targetPly:Nick() .. " to " .. job.name .. ".", "success")
    end
    Core.Notify(targetPly, "Your job is now " .. job.name .. ".", "success")

    return U.Ok({
        jobId = job.id,
        name = job.name,
        salary = job.salary,
        max = job.max,
    })
end

local function salaryRequestId(characterId, interval, cycle)
    return string.format("salary_%s_%d_%d", characterId, interval, cycle)
end

local function runSalaryCycle()
    if not LifeRP.Config.Get("economy.salary_enabled") then return end

    local economy = Core.Service("Economy")
    local players = Core.Service("Players")
    if not economy or not economy.PaySalary or not players then return end

    local interval = LifeRP.Config.Get("economy.salary_interval") or 600
    local cycle = math.floor(now() / interval)
    local ignoreIdle = LifeRP.Config.Get("economy.salary_ignore_afk") ~= false
    local payArrested = LifeRP.Config.Get("economy.salary_while_arrested") == true

    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:Alive() then
            local character = players.GetCharacter(ply)
            if character then
                local skip = false
                if character.arrested and not payArrested then skip = true end
                if ignoreIdle and players.IsIdle and players.IsIdle(ply) then skip = true end

                if not skip then
                    local job = jobById(character.jobId)
                    local salary = job and tonumber(job.salary) or 0
                    if salary > 0 then
                        local requestId = salaryRequestId(character.id, interval, cycle)
                        local ok, result = pcall(economy.PaySalary, character.id, salary, requestId, job.id, interval)
                        if not ok then
                            Core.Diagnostics.Report("Jobs", "salary_failed", tostring(result))
                        elseif type(result) == "table" and result.ok and not result.data.duplicate then
                            Core.Notify(ply, string.format("Salary received: %s%d.", LifeRP.Config.Get("economy.currency") or "$", salary), "success")
                        end
                    end
                end
            end
        end
    end
end

-- =========================================================================================================
-- Public API
-- =========================================================================================================

function JOBS.Assign(actor, playerId, jobId)
    return U.Try(function() return assign(actor, playerId, jobId) end)
end

function JOBS.ValidateConfig(payload)
    local jobs = type(payload) == "table" and payload.jobs or {}
    local currentIds, newIds = {}, {}
    for _, job in ipairs(configJobs()) do currentIds[job.id] = true end
    for _, job in ipairs(jobs) do newIds[job.id] = true end

    local errors = {}
    for jobId in pairs(currentIds) do
        if not newIds[jobId] then
            local count = countInJob(jobId)
            if count > 0 then
                errors[#errors + 1] = {
                    key = "jobs",
                    message = string.format("Job %s still has %d occupied character(s). Reassign them first.", jobId, count),
                }
            end
        end
    end

    if #errors > 0 then
        return U.Err("invalid_config", "Job configuration cannot remove occupied jobs.", errors)
    end
    return U.Ok(true)
end

function JOBS.GetJob(jobId)
    return jobById(jobId)
end

function JOBS.GetJobs()
    local copy = {}
    for index, job in ipairs(configJobs()) do copy[index] = U.Copy(job) end
    return copy
end

function JOBS.SendState(ply)
    return sendState(ply)
end

-- =========================================================================================================
-- Module
-- =========================================================================================================

LifeRP.Core.Module("Jobs", {
    version = "0.1.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Storage", "Config", "Players", "Economy" },
    api = { "Assign", "ValidateConfig", "GetJob", "GetJobs", "SendState" },
    rawApi = { "GetJob", "GetJobs", "SendState" },
    reload = "server/jobs.lua",
    description = "Job records, slot limits, assignment and salary cycles.",

    init = function(ctx)
        Storage = ctx.Service("Storage")
        for _, name in ipairs({ "Assign", "ValidateConfig", "GetJob", "GetJobs", "SendState" }) do
            ctx.Api[name] = JOBS[name]
            SERVICE[name] = JOBS[name]
        end
        ctx.SetService(SERVICE)
    end,

    start = function(ctx)
        ctx.Action("jobs.assign", function(ply, data)
            return JOBS.Assign(ply, ply, data.jobId)
        end, { rate = { max = 4, window = 10 } })

        ctx.Command("job", "Show your current job.", function(ply)
            local players = Core.Service("Players")
            local character = players and players.GetCharacter(ply)
            local job = character and jobById(character.jobId)
            if job then
                Core.Notify(ply, string.format("Job: %s | Salary: %s%d", job.name,
                    LifeRP.Config.Get("economy.currency") or "$", tonumber(job.salary) or 0), "info")
            else
                Core.Notify(ply, "You have no active job.", "warning")
            end
        end)

        ctx.Timer(salaryTick, 0, runSalaryCycle)
    end,

    health = function()
        return {
            jobs = #configJobs(),
            salaryEnabled = LifeRP.Config.Get("economy.salary_enabled") == true,
            salaryInterval = LifeRP.Config.Get("economy.salary_interval"),
        }
    end,
})
