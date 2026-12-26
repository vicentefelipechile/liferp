-- =========================================================================================================
-- LifeRP / server/jobs/models.lua
-- Chosen playermodel variant per character and job, persisted in liferp_meta.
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

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function variantKey(characterId)
    return VARIANT_KEY_PREFIX .. tostring(characterId)
end

local function loadVariants(characterId)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = "
        .. Shared.Storage.Escape(variantKey(characterId)))
    local data = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(data) ~= "table" then data = {} end
    return data
end

local function saveVariants(characterId, variants)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(variantKey(characterId)) .. ", "
        .. Shared.Storage.Escape(Shared.Storage.JsonEncode(variants)) .. ")")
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
    Shared.Storage.Transaction(function()
        local variants = loadVariants(characterId)
        variants[jobId] = model
        saveVariants(characterId, variants)
    end)
    return U.Ok({ jobId = jobId, model = model })
end

Shared.GetVariant = getVariant
Shared.SetVariant = setVariant
Shared.VariantModel = getVariant
Shared.IsVariantOf = isVariantOf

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
