-- =========================================================================================================
-- LifeRP / lua/liferp_addons/admin_job/server/setup.lua
-- Ensures the staff-only "admin" job exists. Access is driven by the job admin flag in the job editor.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local Config = LifeRP.Config
local Jobs = LifeRP.Jobs
local Extensions = LifeRP.Extensions

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local ADMIN_JOB_ID = "admin"
local ADMIN_MODEL = "models/combine_elite.mdl"
local ADMIN_COLOR = { 85, 105, 165 }

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function report(code, message)
    Core.Diagnostics.Report("AdminJob", code, message)
end

local function ensureAdminJob()
    if Jobs.GetJob(ADMIN_JOB_ID) then return true end
    local definition = {
        id = ADMIN_JOB_ID,
        name = "Admin",
        description = "Staff moderation job with absolute access.",
        salary = 0,
        max = 0,
        color = ADMIN_COLOR,
        capabilities = {},
        tools = {},
        weapons = {},
        model = ADMIN_MODEL,
        sort = 5,
        enabled = true,
        admin = true,
    }
    local result = Jobs.RegisterJob(Core.Console, definition)
    if not result or not result.ok then
        local err = result and result.error and result.error.message or "unknown error"
        report("register_job_failed", "Could not register the admin job: " .. tostring(err))
        return false
    end
    Core.Log("AdminJob", "Registered the admin job (revision %s).", tostring(result.data and result.data.revision))
    return true
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Extensions.Ready(function()
    if Config.GetRevision() > 0 then
        ensureAdminJob()
    end
end)
