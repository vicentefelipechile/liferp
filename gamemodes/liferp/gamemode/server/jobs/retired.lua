-- =========================================================================================================
-- LifeRP / server/jobs/retired.lua
-- Retired job migration: preview affected characters, reassign them and draft removal of the legacy builder job.
-- =========================================================================================================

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

local Retired = LifeRP.Core.Extend("jobs").To("retired")
local Shared = Retired.Category().Shared

local DEFAULT_RETIRED_JOB = "builder"
local DEFAULT_TARGET_JOB = "citizen"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function normalizeJobIdSet(jobIds)
    local set, list = {}, {}
    if type(jobIds) ~= "table" then jobIds = { DEFAULT_RETIRED_JOB } end
    for _, id in ipairs(jobIds) do
        if type(id) == "string" and id ~= "" and not set[id] then
            set[id] = true
            list[#list + 1] = id
        end
    end
    return set, list
end

local function affectedCharacters(jobSet)
    local rows = Shared.Storage.Query("SELECT id, name, steamid, job_id FROM liferp_characters ORDER BY id")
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
    local rows = Shared.Storage.Query("SELECT revision, payload FROM liferp_config_revisions ORDER BY revision DESC")
    local revisions = {}
    for _, row in ipairs(rows) do
        local payload = Shared.Storage.JsonDecode(row.payload, {})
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

-- Audit writes must never mask the migration result, but failures are still reported.
local function auditRetired(actor, action, target, details)
    if not (LifeRP.Admin and LifeRP.Admin.Audit) then return end
    local ok, err = pcall(LifeRP.Admin.Audit, actor, action, target, details)
    if not ok then Core.Diagnostics.Report("Jobs", "audit_failed", action .. ": " .. tostring(err)) end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function previewRetired(actor, jobIds)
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
        targetJobId = DEFAULT_TARGET_JOB,
        affected = affected,
        affectedCount = #affected,
        connectedCount = connected,
        offlineCount = offline,
        revisionCount = #revisions,
        revisions = revisions,
    })
end

local function reassignRetired(actor, jobIds, targetJobId)
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to reassign retired jobs.")
    end
    local jobSet, jobList = normalizeJobIdSet(jobIds)
    if #jobList == 0 then return U.Err("invalid_request", "No retired jobs were specified.") end
    targetJobId = type(targetJobId) == "string" and targetJobId or DEFAULT_TARGET_JOB
    if jobSet[targetJobId] then
        return U.Err("invalid_target", "The replacement job cannot be one of the retired jobs.")
    end
    local target = Shared.jobById(targetJobId)
    if not target or target.enabled == false then
        return U.Err("job_not_found", "The replacement job does not exist or is disabled.")
    end
    local rows = Shared.Storage.Query("SELECT id, name, job_id FROM liferp_characters ORDER BY id")
    local selected = {}
    for _, row in ipairs(rows) do
        if jobSet[row.job_id] then selected[#selected + 1] = row end
    end
    if #selected == 0 then
        return U.Ok({ reassigned = 0, targetJobId = targetJobId, characters = {} })
    end
    Shared.Storage.Transaction(function()
        for _, row in ipairs(selected) do
            Shared.Storage.Query("UPDATE liferp_characters SET job_id = " .. Shared.Storage.Escape(targetJobId)
                .. ", revision = revision + 1, last_seen = " .. Shared.now()
                .. " WHERE id = " .. Shared.Storage.Escape(row.id))
        end
    end)
    local players = Core.Service("Players")
    local affected = {}
    for _, row in ipairs(selected) do
        local ply = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(row.id) or nil
        if IsValid(ply) then
            if players.RefreshJob then players.RefreshJob(ply, targetJobId) end
            if players.RefreshLoadout then players.RefreshLoadout(ply) end
            Shared.sendState(ply)
        end
        affected[#affected + 1] = {
            characterId = row.id, name = row.name, previousJobId = row.job_id,
            jobId = targetJobId, connected = IsValid(ply),
        }
    end
    auditRetired(actor, "jobs.reassign", targetJobId, {
        fromJobs = jobList, count = #affected, characters = affected,
    })
    return U.Ok({ reassigned = #affected, targetJobId = targetJobId, characters = affected })
end

local function retireBuilderDraft(actor)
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
        if job.id ~= DEFAULT_RETIRED_JOB then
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
    if saved.ok then
        auditRetired(actor, "jobs.builderDraft", saved.data and saved.data.draftId or "draft", {
            baseRevision = LifeRP.Config.GetRevision(),
        })
    end
    return saved
end

Shared.PreviewRetired = previewRetired
Shared.ReassignRetired = reassignRetired
Shared.RetireBuilderDraft = retireBuilderDraft

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Retired.Start(function()
    Retired.Action("jobs.retirePreview", function(ply, data)
        return previewRetired(ply, data and data.jobIds)
    end, { rate = { max = 6, window = 10 } })

    Retired.Action("jobs.reassignRetired", function(ply, data)
        return reassignRetired(ply, data and data.jobIds, data and data.targetJobId)
    end, { rate = { max = 3, window = 10 } })

    Retired.Action("jobs.retireBuilderDraft", function(ply)
        return retireBuilderDraft(ply)
    end, { rate = { max = 2, window = 10 } })
end)
