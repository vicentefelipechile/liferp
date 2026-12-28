-- =========================================================================================================
-- LifeRP / server/jobs/models.lua
-- Chosen playermodel variant per character and job, session-only (AGENTS.md §6.2).
-- =========================================================================================================
-- =========================================================================================================
-- Imports
-- =========================================================================================================
local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local Models = LifeRP.Core.Extend("jobs").To("models")
local Shared = Models.Category().Shared

Models.Requires("Storage")

local VARIANT_KEY_PREFIX = "job_variant:"
local sessionVariants = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function loadVariants(characterId)
    return sessionVariants[characterId] or {}
end

local function saveVariants(characterId, variants)
    sessionVariants[characterId] = variants
end

local function isVariantOf(job, model)
    if type(model) ~= "string" or type(job.models) ~= "table" then return false end
    for _, variant in ipairs(job.models) do
        if variant == model then return true end
    end
    return false
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
local function getVariant(characterId, jobId)
    if not characterId or not jobId then return nil end
    local job = Shared.jobById(jobId)
    if not job or type(job.models) ~= "table" then return nil end
    local saved = loadVariants(characterId)[jobId]
    if isVariantOf(job, saved) and util.IsValidModel(saved) then return saved end
    return nil
end

local function setVariant(characterId, jobId, model)
    local job = Shared.jobById(jobId)
    if not job or not isVariantOf(job, model) or not util.IsValidModel(model) then
        return U.Err("invalid_variant", "That playermodel is not a variant of this job.")
    end
    local variants = loadVariants(characterId)
    variants[jobId] = model
    saveVariants(characterId, variants)
    return U.Ok({ jobId = jobId, model = model })
end

local function clearSessionVariants(characterId)
    sessionVariants[characterId] = nil
end

Shared.GetVariant = getVariant
Shared.SetVariant = setVariant
Shared.VariantModel = getVariant
Shared.IsVariantOf = isVariantOf
Shared.ClearSessionVariants = clearSessionVariants

-- =========================================================================================================
-- Registration
-- =========================================================================================================
Models.RawApi("VariantModel")
Models.Api("VariantModel", getVariant)
Models.RawApi("GetVariant")
Models.Api("GetVariant", getVariant)

Models.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Models.Health(function()
    return { prefix = VARIANT_KEY_PREFIX }
end)
