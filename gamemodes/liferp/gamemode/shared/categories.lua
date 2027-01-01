-- =========================================================================================================
-- LifeRP / shared/categories.lua
-- Job categories: access criteria, job membership, visibility and grouping for the F4 Jobs page.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Categories = LifeRP.Core.Extend("categories")
local Shared = Categories.Shared

local KIND_JOB = "job"
local OTHER_CATEGORY_ID = "uncategorized"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function copyList(values)
    local copy = {}
    if type(values) ~= "table" then return copy end
    for index, value in ipairs(values) do copy[index] = value end
    return copy
end

local function listHas(values, needle)
    if type(values) ~= "table" or needle == nil then return false end
    for _, value in ipairs(values) do
        if value == needle then return true end
    end
    return false
end

local function configCategories()
    local list = LifeRP.Config.Get("categories")
    return type(list) == "table" and list or {}
end

local function membersOf(category, kind)
    if kind == KIND_JOB then return copyList(category.member_jobs) end
    return {}
end

local function categoryById(categoryId)
    for _, category in ipairs(configCategories()) do
        if category.id == categoryId then return U.Copy(category) end
    end
    return nil
end

local function jobById(jobId)
    local jobs = LifeRP.Config.Get("jobs")
    for _, job in ipairs(jobs) do
        if job.id == jobId then return job end
    end
    return nil
end

local function isAdminJob(job)
    if type(job) ~= "table" then return false end
    -- Older configurations predate the explicit flag and used the admin id.
    if job.admin ~= nil then return job.admin == true end
    return job.id == "admin"
end

local function isAdminJobId(jobId)
    return isAdminJob(jobById(jobId))
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function listCategories()
    local copy = {}
    for index, category in ipairs(configCategories()) do copy[index] = U.Copy(category) end
    table.sort(copy, function(a, b)
        local left, right = tonumber(a.sort) or 0, tonumber(b.sort) or 0
        if left == right then return tostring(a.id) < tostring(b.id) end
        return left < right
    end)
    return copy
end

local function canAccess(category, context)
    if type(category) ~= "table" or category.enabled == false then return false end
    context = type(context) == "table" and context or {}
    if isAdminJobId(context.jobId) then return true end
    local jobs = category.jobs
    if type(jobs) == "table" and #jobs > 0 and not listHas(jobs, context.jobId) then
        return false
    end
    local ranks = category.ranks
    if type(ranks) == "table" and #ranks > 0 and not listHas(ranks, context.rank) then
        return false
    end
    local minimum = tonumber(category.min_playtime_minutes) or 0
    if minimum > 0 and (tonumber(context.playtimeMinutes) or 0) < minimum then
        return false
    end
    return true
end

local function memberships(kind, memberId)
    local found = {}
    if type(memberId) ~= "string" or memberId == "" then return found end
    for _, category in ipairs(listCategories()) do
        if listHas(membersOf(category, kind), memberId) then
            found[#found + 1] = category
        end
    end
    return found
end

local function isListed(kind, memberId)
    return #memberships(kind, memberId) > 0
end

local function visibleCategories(kind, context)
    local visible = {}
    for _, category in ipairs(listCategories()) do
        if canAccess(category, context) then
            local members = membersOf(category, kind)
            if #members > 0 then
                visible[#visible + 1] = {
                    id = category.id,
                    name = category.name,
                    color = U.Copy(category.color),
                    sort = category.sort,
                    members = members,
                }
            end
        end
    end
    return visible
end

local function isVisible(kind, memberId, context)
    local owned = memberships(kind, memberId)
    if #owned == 0 then return true end
    for _, category in ipairs(owned) do
        if canAccess(category, context) then return true end
    end
    return false
end

Shared.KIND_JOB = KIND_JOB
Shared.OTHER_CATEGORY_ID = OTHER_CATEGORY_ID
Shared.List = listCategories
Shared.Get = categoryById
Shared.CanAccess = canAccess
Shared.Memberships = memberships
Shared.IsListed = isListed
Shared.VisibleCategories = visibleCategories
Shared.IsVisible = isVisible
Shared.MembersOf = membersOf
Shared.IsAdminJob = isAdminJob
Shared.IsAdminJobId = isAdminJobId

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Categories.RawApi("List")
Categories.Api("List", listCategories)
Categories.RawApi("Get")
Categories.Api("Get", categoryById)
Categories.RawApi("CanAccess")
Categories.Api("CanAccess", canAccess)
Categories.RawApi("IsVisible")
Categories.Api("IsVisible", isVisible)

Categories.Init(function(ctx)
    ctx.SetService(Shared)
end)
