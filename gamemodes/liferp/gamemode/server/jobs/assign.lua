-- =========================================================================================================
-- LifeRP / server/jobs/assign.lua
-- Job assignment: slot limits, requirements and the /job command.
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

local Assign = LifeRP.Core.Extend("jobs").To("assign")
local Shared = Assign.Category().Shared

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function canAssignOther(actor)
    return A.Can(actor, Enums.Privilege.JOBS_ASSIGN)
end

local function characterRow(characterId)
    return Shared.Storage.Row("SELECT id, steamid, name FROM liferp_characters WHERE id = "
        .. Shared.Storage.Escape(characterId))
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function assign(actor, targetPly, jobId, model)
    if not IsValid(actor) or not IsValid(targetPly) then
        return U.Err("invalid_actor", "Invalid player.")
    end
    if actor ~= targetPly and not canAssignOther(actor) then
        return U.Err("not_authorized", "You are not allowed to assign jobs to others.")
    end

    local players = Core.Service("Players")
    local character = players.GetCharacter(targetPly)
    if not character then return U.Err("no_character", "The target has no active character.") end
    if character.arrested and actor == targetPly then
        return U.Err("arrested", "You cannot change jobs while arrested.")
    end
    if not targetPly:Alive() and actor == targetPly then
        return U.Err("dead", "Wait until you respawn to change jobs.")
    end

    local job = Shared.jobById(jobId)
    if not job then return U.Err("job_not_found", "That job does not exist.") end
    if job.enabled == false then return U.Err("job_disabled", "That job is not currently offered.") end
    local banRow = Shared.Storage.Row("SELECT until FROM liferp_job_bans WHERE character_id = "
        .. Shared.Storage.Escape(character.id) .. " AND job_id = " .. Shared.Storage.Escape(job.id))
    if banRow and tonumber(banRow["until"]) > Shared.now() then
        return U.Err("job_banned", string.format("You are banned from %s for %d more seconds.", job.name, tonumber(banRow["until"]) - Shared.now()))
    end
    if model ~= nil and not Shared.IsVariantOf(job, model) then
        return U.Err("invalid_variant", "That playermodel is not a variant of this job.")
    end
    if actor == targetPly then
        local categories = Core.Service("categories")
        if not categories.CanTakeJob(targetPly, job.id) then
            return U.Err("job_hidden", "That job is not available.")
        end
    end
    if character.jobId == job.id then
        if model ~= nil then
            local variantResult = Shared.SetVariant(character.id, job.id, model)
            if not variantResult.ok then return variantResult end
            players.RefreshJob(targetPly, job.id)
            return U.Ok({ jobId = job.id, name = job.name, unchanged = true, model = model })
        end
        return U.Ok({ jobId = job.id, name = job.name, unchanged = true })
    end

    if job.id == "mayor" and Shared.MayorTryElectionCandidate then
        local electionResult = Shared.MayorTryElectionCandidate(targetPly, character)
        if electionResult then return electionResult end
    end

    local required = job.requirements
    if type(required) == "table" and #required > 0 then
        local inventory = Core.Service("Inventory")
        local okItems, missing = false, required
        local okCheck, has, missingItems = pcall(inventory.HasItems, character.id, required)
        if okCheck then
            okItems, missing = has == true, missingItems or {}
        else
            Core.Diagnostics.Report("Jobs", "requirements_check_failed", tostring(has))
        end
        if not okItems then
            return U.Err("missing_requirements",
                "Missing required items: " .. table.concat(missing, ", "), { requirements = missing })
        end
    end

    local row = characterRow(character.id)
    if not row then return U.Err("character_not_found", "The character no longer exists.") end

    -- The job lives only in the session (set by RefreshJob below); occupation is
    -- counted from connected characters, checked here without yielding.
    local maxSlots = tonumber(job.max) or 0
    if maxSlots > 0 and Shared.countInJob(job.id) >= maxSlots then
        return U.Err("job_full", "That job has no free slots.")
    end
    Shared.Storage.Query("UPDATE liferp_characters SET revision = revision + 1, last_seen = " .. Shared.now()
        .. " WHERE id = " .. Shared.Storage.Escape(character.id))

    local effectiveModel = model
    if effectiveModel == nil then
        local savedVariant = Shared.GetVariant(character.id, job.id)
        if savedVariant then
            effectiveModel = savedVariant
        elseif type(job.models) == "table" and #job.models > 0 then
            effectiveModel = job.models[math.random(#job.models)]
        elseif type(job.model) == "string" and job.model ~= "" then
            effectiveModel = job.model
        end
    end
    if effectiveModel ~= nil and util.IsValidModel(effectiveModel) then
        Shared.SetVariant(character.id, job.id, effectiveModel)
    end

    players.RefreshJob(targetPly, job.id)
    players.RefreshLoadout(targetPly)
    if IsValid(targetPly) and targetPly:Alive()
        and (players.GetMapPosition("spawn_" .. job.id) or players.GetMapPosition("spawn")) then
        targetPly:Spawn()
        if not players.TeleportTo(targetPly, "spawn_" .. job.id) then
            players.TeleportTo(targetPly, "spawn")
        end
    end
    Shared.sendState(targetPly)
    if actor ~= targetPly then
        Core.Notify(actor, "Assigned " .. targetPly:Nick() .. " to " .. job.name .. ".", "success")
    end
    Core.Notify(targetPly, "Your job is now " .. job.name .. ".", "success")

    return U.Ok({
        jobId = job.id,
        name = job.name,
        salary = job.salary,
        max = job.max,
        model = effectiveModel,
    })
end

local function assignJob(actor, targetPly, jobId, model)
    return U.Try(function() return assign(actor, targetPly, jobId, model) end)
end

Shared.Assign = assignJob

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Assign.Api("Assign", assignJob)

Assign.Start(function()
    Assign.Action("jobs.assign", function(ply, data)
        return assignJob(ply, ply, data and data.jobId, data and data.model)
    end, { rate = { max = 4, window = 10 } })

    Assign.Command("job", "Show your current job.", function(ply)
        local players = Core.Service("Players")
        local character = players.GetCharacter(ply)
        local job = character and Shared.jobById(character.jobId)
        if job then
            Core.Notify(ply, string.format("Job: %s | Salary: %s%d", job.name,
                LifeRP.Config.Get("economy.currency"), tonumber(job.salary) or 0), "info")
        else
            Core.Notify(ply, "You have no active job.", "warning")
        end
    end)
end)
