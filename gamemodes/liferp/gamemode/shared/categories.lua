-- =========================================================================================================
-- LifeRP / shared/categories.lua
-- Category catalog evaluation: access criteria, membership, visibility and inherited prices.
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

local KIND_WEAPON = "weapon"
local KIND_JOB = "job"
local KIND_ENTITY = "entity"
local KIND_SHOP = "shop"
local DEFAULT_PRICE_PERCENT = 100
local MIN_PRICE_PERCENT = 1
local MAX_PRICE_PERCENT = 1000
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
    local list = LifeRP.Config and LifeRP.Config.Get and LifeRP.Config.Get("categories")
    return type(list) == "table" and list or {}
end

local function shopMembers(category)
    local members, seen = {}, {}
    for _, weaponId in ipairs(copyList(category.weapons)) do
        if not seen[weaponId] then
            seen[weaponId] = true
            members[#members + 1] = weaponId
        end
    end
    for _, entityId in ipairs(copyList(category.entities)) do
        if not seen[entityId] then
            seen[entityId] = true
            members[#members + 1] = entityId
        end
    end
    return members
end

local function membersOf(category, kind)
    if kind == KIND_WEAPON then return copyList(category.weapons) end
    if kind == KIND_JOB then return copyList(category.member_jobs) end
    if kind == KIND_ENTITY then return copyList(category.entities) end
    if kind == KIND_SHOP then return shopMembers(category) end
    return {}
end

local function categoryById(categoryId)
    for _, category in ipairs(configCategories()) do
        if category.id == categoryId then return U.Copy(category) end
    end
    return nil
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
                    price_percent = category.price_percent,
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

local function resolvePrice(basePrice, category)
    local price = tonumber(basePrice)
    if not price or price < 0 then return nil end
    local percent = tonumber(category and category.price_percent) or DEFAULT_PRICE_PERCENT
    if percent < MIN_PRICE_PERCENT then percent = MIN_PRICE_PERCENT end
    if percent > MAX_PRICE_PERCENT then percent = MAX_PRICE_PERCENT end
    return math.floor(price * percent / 100)
end

local function resolveOffer(itemId, categoryId, offerPrice, context)
    if type(itemId) ~= "string" or itemId == "" then
        return nil, "item_unavailable", "That item is not available."
    end
    local owned = memberships(KIND_SHOP, itemId)
    if #owned == 0 then
        if categoryId ~= nil and categoryId ~= "" and categoryId ~= OTHER_CATEGORY_ID then
            return nil, "category_mismatch", "That weapon or entity is not sold in this category."
        end
        return { price = math.floor(tonumber(offerPrice) or 0), categoryId = OTHER_CATEGORY_ID }
    end
    if type(categoryId) ~= "string" or categoryId == "" then
        return nil, "category_required", "Choose the category you are buying from."
    end
    local category = categoryById(categoryId)
    if not category or not listHas(membersOf(category, KIND_SHOP), itemId) then
        return nil, "category_mismatch", "That weapon or entity is not sold in this category."
    end
    if not canAccess(category, context) then
        return nil, "category_hidden", "That category is not available."
    end
    local price = resolvePrice(offerPrice, category)
    if not price then return nil, "invalid_price", "The offer has an invalid price." end
    return { price = price, categoryId = category.id, categoryName = category.name }
end

Shared.KIND_WEAPON = KIND_WEAPON
Shared.KIND_JOB = KIND_JOB
Shared.KIND_ENTITY = KIND_ENTITY
Shared.KIND_SHOP = KIND_SHOP
Shared.ShopMembers = shopMembers
Shared.OTHER_CATEGORY_ID = OTHER_CATEGORY_ID
Shared.List = listCategories
Shared.Get = categoryById
Shared.CanAccess = canAccess
Shared.Memberships = memberships
Shared.IsListed = isListed
Shared.VisibleCategories = visibleCategories
Shared.IsVisible = isVisible
Shared.ResolvePrice = resolvePrice
Shared.ResolveOffer = resolveOffer
Shared.MembersOf = membersOf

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
Categories.RawApi("ResolvePrice")
Categories.Api("ResolvePrice", resolvePrice)

Categories.Init(function(ctx)
    ctx.SetService(Shared)
end)
