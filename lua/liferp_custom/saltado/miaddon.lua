-- =========================================================================================================
-- LifeRP / lua/liferp_custom/saltado/miaddon.lua
-- Example third-party addon: registers the "saltado" job through the public Config API and
-- raises the jump power of players who currently hold that job. Loads via the bridge at
-- lua/liferp_addons/saltado/server.lua, which the LifeRP addon loader discovers.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local JOB_ID = "saltado"
local DEFAULT_JUMP_POWER = 200
local HIGH_JUMP_POWER = 650
local SYNC_INTERVAL = 1

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function jobExists()
    for _, job in ipairs(LifeRP.Config.Get("jobs") or {}) do
        if job.id == JOB_ID then return true end
    end
    return false
end

local function report(code, message)
    Core.Diagnostics.Report("Saltado", code, message)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

-- Jobs are configuration data, so the addon publishes a new revision through the same
-- draft/publish flow an administrator uses. Console actor passes the Config privilege gates.
local function registerJob()
    if jobExists() then return end

    local payload = LifeRP.Config.GetAll()
    payload.jobs[#payload.jobs + 1] = {
        id = JOB_ID,
        name = "Saltado",
        description = "Jumps higher than everyone else.",
        salary = 40,
        max = 0,
        color = { 230, 180, 60 },
        capabilities = {},
        sort = 60,
    }

    local draft = LifeRP.Config.SaveDraft(Core.Console, payload, LifeRP.Config.GetRevision())
    if not draft.ok then
        report("job_register_failed", "SaveDraft: " .. (draft.error and draft.error.message or "unknown error"))
        return
    end

    local published = LifeRP.Config.Publish(Core.Console, draft.data.draftId, draft.data.baseRevision)
    if not published.ok then
        report("job_register_failed", "Publish: " .. (published.error and published.error.message or "unknown error"))
        return
    end

    if LifeRP.Admin and LifeRP.Admin.Audit then
        LifeRP.Admin.Audit(Core.Console, "saltado.job_registered", "job:" .. JOB_ID, { revision = published.data.revision })
    end
    Core.Log("Saltado", "Registered job %s at configuration revision %s.", JOB_ID, tostring(published.data.revision))
end

local function desiredJumpPower(ply)
    local players = Core.Service("Players")
    local character = players and players.GetCharacter(ply)
    if character and character.jobId == JOB_ID then return HIGH_JUMP_POWER end
    return DEFAULT_JUMP_POWER
end

local function syncJumpPower(ply)
    if not IsValid(ply) then return end
    local wanted = desiredJumpPower(ply)
    if ply:GetJumpPower() ~= wanted then ply:SetJumpPower(wanted) end
end

local function syncAllPlayers()
    for _, ply in ipairs(player.GetAll()) do
        syncJumpPower(ply)
    end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

LifeRP.Extensions.Module("Saltado", {
    version = "1.0.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Config", "Players", "Jobs", "Inventory", "Economy" },
    description = "Example addon: saltado job with high jump power.",
    api = {},
    rawApi = {},

    start = function(ctx)
        registerJob()

        ctx.Hook("PlayerSpawn", function(ply)
            syncJumpPower(ply)
        end)

        ctx.Hook("PlayerDisconnected", function(ply)
            -- Nothing to clean up: jump power lives on the player entity itself.
        end)

        syncAllPlayers()
        ctx.Timer(SYNC_INTERVAL, 0, syncAllPlayers)
    end,

    health = function()
        return {
            jobRegistered = jobExists(),
            highJumpPower = HIGH_JUMP_POWER,
        }
    end,
})
