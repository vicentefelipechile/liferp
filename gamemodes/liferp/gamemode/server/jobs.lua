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
    local players = Core.Service("Players")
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

local function canAssignOther(actor)
    return A.Can(actor, Enums.Privilege.JOBS_ASSIGN)
end

local function applyJobTools(ply, job)
    if not IsValid(ply) or not ply:Alive() then return end
    local players = Core.Service("Players")
    local character = players and players.GetCharacter and players.GetCharacter(ply) or nil
    if character and character.arrested then
        for _, class in ipairs({ "gmod_tool", "weapon_physgun", "weapon_physcannon" }) do
            ply:StripWeapon(class)
        end
        return
    end
    local listed = {}
    for _, tool in ipairs(type(job.tools) == "table" and job.tools or {}) do listed[tool] = true end
    local build = false
    for _, capability in ipairs(type(job.capabilities) == "table" and job.capabilities or {}) do
        if capability == "sandbox.build" then build = true end
    end
    if A.Can(ply, Enums.Privilege.SANDBOX_BUILD) then build = true end
    local wantTool, wantPhysgun = false, false
    for tool in pairs(listed) do
        if tool == "physgun" then wantPhysgun = true else wantTool = true end
    end
    if build then wantTool, wantPhysgun = true, true end
    for _, class in ipairs({ "gmod_tool", "weapon_physgun", "weapon_physcannon" }) do
        ply:StripWeapon(class)
    end
    if wantTool and U.HasWeaponClass("gmod_tool") and not ply:HasWeapon("gmod_tool") then ply:Give("gmod_tool") end
    if wantPhysgun and U.HasWeaponClass("weapon_physgun") and not ply:HasWeapon("weapon_physgun") then ply:Give("weapon_physgun") end
    if build and U.HasWeaponClass("weapon_physcannon") and not ply:HasWeapon("weapon_physcannon") then ply:Give("weapon_physcannon") end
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
    if job.enabled == false then return U.Err("job_disabled", "That job is not currently offered.") end
    if character.jobId == job.id then
        return U.Ok({ jobId = job.id, name = job.name, unchanged = true })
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
    if job.enabled == false then return U.Err("job_disabled", "That job is not currently offered.") end
    if character.jobId == job.id then
        return U.Ok({ jobId = job.id, name = job.name, unchanged = true })
    end

    local required = job.requirements
    if type(required) == "table" and #required > 0 then
        local inventory = Core.Service("Inventory")
        local okItems, missing = false, required
        if inventory and inventory.HasItems then
            local okCheck, has, missingItems = pcall(inventory.HasItems, character.id, required)
            if okCheck then okItems, missing = has == true, missingItems or {} end
        end
        if not okItems then
            return U.Err("missing_requirements",
                "Missing required items: " .. table.concat(missing, ", "), { requirements = missing })
        end
    end

    local row = characterRow(character.id)
    if not row then return U.Err("character_not_found", "The character no longer exists.") end

    local failure
    Storage.Transaction(function()
        local maxSlots = tonumber(job.max) or 0
        if maxSlots > 0 and countInJob(job.id) >= maxSlots then
            failure = U.Err("job_full", "That job has no free slots.")
            return
        end
        local current = characterRow(character.id)
        if not current then
            failure = U.Err("character_not_found", "The character no longer exists.")
            return
        end
        Storage.Query("UPDATE liferp_characters SET job_id = " .. Storage.Escape(job.id)
            .. ", revision = revision + 1, last_seen = " .. now()
            .. " WHERE id = " .. Storage.Escape(character.id))
    end)
    if failure then return failure end

    players.RefreshJob(targetPly, job.id)
    if players.RefreshLoadout then players.RefreshLoadout(targetPly) end
    applyJobTools(targetPly, job)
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
    local payArrested = LifeRP.Config.Get("economy.salary_while_arrested") == true

    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:Alive() then
            local character = players.GetCharacter(ply)
            if character then
                -- AFK is informative only; it never changes salary or job slots.
                local skip = character.arrested and not payArrested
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
-- Retired job migration (preview, reassign, draft without Builder)
-- =========================================================================================================

local function normalizeJobIdSet(jobIds)
    local set, list = {}, {}
    if type(jobIds) ~= "table" then jobIds = { "builder" } end
    for _, id in ipairs(jobIds) do
        if type(id) == "string" and id ~= "" and not set[id] then
            set[id] = true
            list[#list + 1] = id
        end
    end
    return set, list
end

local function affectedCharacters(jobSet)
    local rows = Storage.Query("SELECT id, name, steamid, job_id FROM liferp_characters ORDER BY id")
    local players = Core.Service("Players")
    local affected = {}
    for _, row in ipairs(rows) do
        if jobSet[row.job_id] then
            local ply = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(row.id) or nil
            affected[#affected + 1] = {
                characterId = row.id,
                name = row.name,
                jobId = row.job_id,
                connected = IsValid(ply),
            }
        end
    end
    return affected
end

local function countRevisionsWithJobs(jobSet)
    local rows = Storage.Query("SELECT revision, payload FROM liferp_config_revisions ORDER BY revision DESC")
    local revisions = {}
    for _, row in ipairs(rows) do
        local payload = Storage.JsonDecode(row.payload, {})
        if type(payload.jobs) == "table" then
            for _, job in ipairs(payload.jobs) do
                if type(job) == "table" and jobSet[job.id] then
                    revisions[#revisions + 1] = tonumber(row.revision)
                    break
                end
            end
        end
    end
    return revisions
end

SERVICE.PreviewRetired = function(actor, jobIds)
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to preview job migrations.")
    end
    local jobSet, jobList = normalizeJobIdSet(jobIds)
    if #jobList == 0 then return U.Err("invalid_request", "No retired jobs were specified.") end
    local affected = affectedCharacters(jobSet)
    local connected, offline = 0, 0
    for _, entry in ipairs(affected) do
        if entry.connected then connected = connected + 1 else offline = offline + 1 end
    end
    local revisions = countRevisionsWithJobs(jobSet)
    return U.Ok({
        jobIds = jobList,
        targetJobId = "citizen",
        affected = affected,
        affectedCount = #affected,
        connectedCount = connected,
        offlineCount = offline,
        revisionCount = #revisions,
        revisions = revisions,
    })
end

SERVICE.ReassignRetired = function(actor, jobIds, targetJobId)
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to reassign retired jobs.")
    end
    local jobSet, jobList = normalizeJobIdSet(jobIds)
    if #jobList == 0 then return U.Err("invalid_request", "No retired jobs were specified.") end
    targetJobId = type(targetJobId) == "string" and targetJobId or "citizen"
    if jobSet[targetJobId] then
        return U.Err("invalid_target", "The replacement job cannot be one of the retired jobs.")
    end
    local target = jobById(targetJobId)
    if not target or target.enabled == false then
        return U.Err("job_not_found", "The replacement job does not exist or is disabled.")
    end
    local rows = Storage.Query("SELECT id, name, job_id FROM liferp_characters ORDER BY id")
    local selected = {}
    for _, row in ipairs(rows) do
        if jobSet[row.job_id] then selected[#selected + 1] = row end
    end
    if #selected == 0 then
        return U.Ok({ reassigned = 0, targetJobId = targetJobId, characters = {} })
    end
    Storage.Transaction(function()
        for _, row in ipairs(selected) do
            Storage.Query("UPDATE liferp_characters SET job_id = " .. Storage.Escape(targetJobId)
                .. ", revision = revision + 1, last_seen = " .. now()
                .. " WHERE id = " .. Storage.Escape(row.id))
        end
    end)
    local players = Core.Service("Players")
    local affected = {}
    for _, row in ipairs(selected) do
        local ply = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(row.id) or nil
        if IsValid(ply) then
            if players.RefreshJob then players.RefreshJob(ply, targetJobId) end
            if players.RefreshLoadout then players.RefreshLoadout(ply) end
            if SERVICE.SendState then SERVICE.SendState(ply) end
        end
        affected[#affected + 1] = {
            characterId = row.id, name = row.name, previousJobId = row.job_id,
            jobId = targetJobId, connected = IsValid(ply),
        }
    end
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "jobs.reassign", targetJobId, {
            fromJobs = jobList, count = #affected, characters = affected,
        })
    end
    return U.Ok({ reassigned = #affected, targetJobId = targetJobId, characters = affected })
end

SERVICE.RetireBuilderDraft = function(actor)
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to edit configuration.")
    end
    local draftResult = LifeRP.Config.GetDraft(actor)
    if not draftResult.ok then return draftResult end
    if draftResult.data and draftResult.data.id then
        return U.Err("draft_exists", "Publish or discard the current draft before creating a Builder-removal draft.")
    end
    local payload = U.Copy(LifeRP.Config.GetAll())
    local newJobs = {}
    for _, job in ipairs(payload.jobs or {}) do
        if job.id ~= "builder" then
            local copy = U.Copy(job)
            if type(copy.capabilities) == "table" then
                local capabilities = {}
                for _, capability in ipairs(copy.capabilities) do
                    if capability ~= "sandbox.build" then capabilities[#capabilities + 1] = capability end
                end
                copy.capabilities = capabilities
            end
            newJobs[#newJobs + 1] = copy
        end
    end
    payload.jobs = newJobs
    local saved = LifeRP.Config.SaveDraft(actor, payload, LifeRP.Config.GetRevision())
    if saved.ok and LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "jobs.builderDraft", saved.data and saved.data.draftId or "draft", {
            baseRevision = LifeRP.Config.GetRevision(),
        })
    end
    return saved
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

        ctx.Action("jobs.retirePreview", function(ply, data)
            return SERVICE.PreviewRetired(ply, data and data.jobIds)
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("jobs.reassignRetired", function(ply, data)
            return SERVICE.ReassignRetired(ply, data and data.jobIds, data and data.targetJobId)
        end, { rate = { max = 3, window = 10 } })

        ctx.Action("jobs.retireBuilderDraft", function(ply)
            return SERVICE.RetireBuilderDraft(ply)
        end, { rate = { max = 2, window = 10 } })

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

        local configService = Core.Service("Config")
        if configService and configService.OnChange then
            configService.OnChange("Jobs", function()
                for _, ply in ipairs(player.GetAll()) do
                    if IsValid(ply) then sendState(ply) end
                end
            end)
            ctx.OnCleanup(function()
                local live = Core.Service("Config")
                if live and live.OnChange then live.OnChange("Jobs", nil) end
            end)
        end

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
