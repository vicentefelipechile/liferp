-- =========================================================================================================
-- LifeRP / server/jobs.lua
-- Jobs category root: job records and queries shared by assignment, salary and retired-job children.
-- Children (jobs.assign, jobs.salary, jobs.retired) implement those flows via their own handles.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Jobs = LifeRP.Core.Extend("jobs")
local Shared = Jobs.Shared

Jobs.Requires("Storage", "Config", "Players", "Economy")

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

local function countInJob(jobId)
    return tonumber(Shared.Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_characters WHERE job_id = "
        .. Shared.Storage.Escape(jobId))) or 0
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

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
            tools = job.tools,
            accesses = job.accesses,
        } or nil,
        occupants = job and job.max and job.max > 0 and countInJob(job.id) or nil,
        idle = players and players.IsIdle and players.IsIdle(ply) or false,
    })
    return true
end

local function getJob(jobId)
    return jobById(jobId)
end

local function getJobs()
    local copy = {}
    for index, job in ipairs(configJobs()) do copy[index] = U.Copy(job) end
    return copy
end

local function validateConfig(payload)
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

Shared.now = now
Shared.configJobs = configJobs
Shared.jobById = jobById
Shared.countInJob = countInJob
Shared.sendState = sendState
Shared.SendState = sendState
Shared.GetJob = getJob
Shared.GetJobs = getJobs
Shared.ValidateConfig = validateConfig

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Jobs.Api("ValidateConfig", validateConfig)
Jobs.RawApi("GetJob")
Jobs.Api("GetJob", getJob)
Jobs.RawApi("GetJobs")
Jobs.Api("GetJobs", getJobs)
Jobs.RawApi("SendState")
Jobs.Api("SendState", sendState)

Jobs.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Jobs.Health(function()
    return {
        jobs = #configJobs(),
        salaryEnabled = LifeRP.Config.Get("economy.salary_enabled") == true,
        salaryInterval = LifeRP.Config.Get("economy.salary_interval"),
    }
end)

Jobs.Start(function()
    local configService = Core.Service("Config")
    if configService and configService.OnChange then
        configService.OnChange("Jobs", function()
            for _, ply in ipairs(player.GetAll()) do
                if IsValid(ply) then sendState(ply) end
            end
        end)
        Jobs.OnCleanup(function()
            local live = Core.Service("Config")
            if live and live.OnChange then live.OnChange("Jobs", nil) end
        end)
    end
end)
