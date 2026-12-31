-- =========================================================================================================
-- LifeRP / server/categories/runtime.lua
-- Server authority for category catalogs, playtime, purchases and orphaned-item cleanup.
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

local Runtime = LifeRP.Core.Extend("categories").To("runtime")
local Shared = Runtime.Category().Shared

Runtime.Requires("Storage", "Config", "Players", "Inventory", "Jobs")

local PLAYTIME_TICK_SECONDS = 60
local PLAYTIME_META_PREFIX = "playtime:"
local POCKET_DEFINITION = "pocket"
local DEFAULT_RANK = "user"

Shared.playtimeSessions = Shared.playtimeSessions or {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function steamOf(ply)
    if not IsValid(ply) then return nil end
    local steam = ply:SteamID64()
    if type(steam) ~= "string" or steam == "" then return nil end
    return steam
end

local function playtimeKey(steam)
    return PLAYTIME_META_PREFIX .. steam
end

local function storedPlaytime(steam)
    if not steam then return 0 end
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(playtimeKey(steam)))
    return math.max(0, tonumber(row and row.value) or 0)
end

local function savePlaytime(steam, seconds)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(playtimeKey(steam)) .. ", " .. Shared.Storage.Escape(tostring(math.max(0, math.floor(seconds)))) .. ")")
end

local function flushPlaytime(ply)
    local steam = steamOf(ply)
    local session = steam and Shared.playtimeSessions[steam]
    if not steam or not session then return storedPlaytime(steam) end
    local elapsed = math.max(0, os.time() - (session.startedAt or os.time()))
    local total = storedPlaytime(steam) + elapsed
    savePlaytime(steam, total)
    session.startedAt = os.time()
    return total
end

local function startPlaytime(ply)
    local steam = steamOf(ply)
    if not steam then return end
    Shared.playtimeSessions[steam] = { startedAt = os.time() }
end

local function playtimeSeconds(ply)
    local steam = steamOf(ply)
    if not steam then return 0 end
    local session = Shared.playtimeSessions[steam]
    local stored = storedPlaytime(steam)
    if not session then return stored end
    return stored + math.max(0, os.time() - (session.startedAt or os.time()))
end

local function playerContext(ply)
    local context = { jobId = nil, rank = DEFAULT_RANK, playtimeMinutes = 0 }
    if not IsValid(ply) then return context end
    local players = Core.Service("Players")
    local character = players.GetCharacter(ply)
    context.jobId = character and character.jobId or nil
    context.rank = ply:GetUserGroup() or DEFAULT_RANK
    context.playtimeMinutes = math.floor(playtimeSeconds(ply) / 60)
    return context
end

local function itemIndex()
    return Core.Service("catalog").ItemIndex()
end

local function jobIndex()
    local index = {}
    for _, job in ipairs(LifeRP.Config.Get("jobs")) do index[job.id] = job end
    return index
end

local function creditJobIds()
    local jobIds = {}
    for _, entry in ipairs(LifeRP.Config.Get("credit_shop.entries")) do
        if entry.kind == "job" then jobIds[entry.job_id] = true end
    end
    return jobIds
end

local function ownedCreditJobIds(ply)
    local credits = Core.Service("credits")
    return credits.OwnedJobIds(tostring(ply:SteamID64()))
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================



local function jobRow(job, character)
    local row = U.Copy(job)
    local players = Core.Service("Players")
    local occupants = 0
    for _, ply in ipairs(player.GetAll()) do
        local online = players.GetCharacter(ply)
        if online and online.jobId == job.id then occupants = occupants + 1 end
    end
    row.occupants = occupants
    if character and type(job.models) == "table" then
        local jobs = Core.Service("Jobs")
        row.variant = jobs.VariantModel(character.id, job.id)
    end
    return row
end

local function jobsCatalog(ply)
    if not IsValid(ply) then return U.Err("invalid_actor", "Invalid player.") end
    local context = playerContext(ply)
    local players = Core.Service("Players")
    local character = players.GetCharacter(ply)
    local jobs = jobIndex()
    local groups = {}
    local listed = {}
    local creditJobs = creditJobIds()
    for _, category in ipairs(Shared.VisibleCategories(Shared.KIND_JOB, context)) do
        local rows = {}
        for _, jobId in ipairs(category.members) do
            local job = jobs[jobId]
            if job and job.enabled ~= false and not creditJobs[jobId] then
                listed[jobId] = true
                rows[#rows + 1] = jobRow(job, character)
            end
        end
        if #rows > 0 then
            groups[#groups + 1] = { id = category.id, name = category.name, color = category.color, jobs = rows }
        end
    end
    local other = {}
    for _, job in ipairs(LifeRP.Config.Get("jobs")) do
        if job.enabled ~= false and not creditJobs[job.id] and not Shared.IsListed(Shared.KIND_JOB, job.id) then
            other[#other + 1] = jobRow(job, character)
            listed[job.id] = true
        end
    end
    if #other > 0 then
        groups[#groups + 1] = { id = Shared.OTHER_CATEGORY_ID, name = "Other", color = { 160, 160, 160 }, jobs = other }
    end

    local owned = ownedCreditJobIds(ply)
    local specials = {}
    for _, job in ipairs(LifeRP.Config.Get("jobs")) do
        if creditJobs[job.id] and owned[job.id] and job.enabled ~= false then
            specials[#specials + 1] = jobRow(job, character)
        end
    end
    if #specials > 0 then
        groups[#groups + 1] = {
            id = "credit_specials",
            name = "Specials",
            color = specials[1].color or { 180, 120, 255 },
            jobs = specials,
        }
    end
    return U.Ok({ groups = groups })
end

local function canTakeJob(ply, jobId)
    if creditJobIds()[jobId] then
        return ownedCreditJobIds(ply)[jobId] == true
    end
    return Shared.IsVisible(Shared.KIND_JOB, jobId, playerContext(ply))
end

local function orphanedItems()
    local names = itemIndex()
    local rows = Shared.Storage.Query("SELECT definition_id, COUNT(*) AS count FROM liferp_items GROUP BY definition_id")
    local orphans = {}
    for _, row in ipairs(rows or {}) do
        local definitionId = row.definition_id
        if type(definitionId) == "string" and definitionId ~= "" and not names[definitionId] then
            orphans[#orphans + 1] = {
                id = definitionId,
                name = definitionId,
                count = tonumber(row.count) or 0,
            }
        end
    end
    table.sort(orphans, function(a, b) return a.id < b.id end)
    return orphans
end

local function purgeOrphan(actor, definitionId)
    if not A.Can(actor, Enums.Privilege.INVENTORY_REPAIR) then
        return U.Err("not_authorized", "You are not allowed to repair inventory state.")
    end
    if type(definitionId) ~= "string" or definitionId == "" then
        return U.Err("invalid_item", "Choose an item to remove.")
    end
    if definitionId == POCKET_DEFINITION then
        return U.Err("protected_item", "That item cannot be removed from inventories through catalog cleanup.")
    end
    if itemIndex()[definitionId] then
        return U.Err("still_categorized", "That item still belongs to a catalog.")
    end
    local inventory = Core.Service("Inventory")
    local result = inventory.PurgeDefinition(actor, definitionId)
    if result and result.ok then
        LifeRP.Admin.Audit(actor, "categories.purge", definitionId, result.data or {})
    end
    return result
end

Shared.PlayerContext = playerContext
Shared.JobsCatalog = jobsCatalog
Shared.CanTakeJob = canTakeJob
Shared.PlaytimeSeconds = playtimeSeconds
Shared.OrphanedItems = orphanedItems
Shared.PurgeOrphan = purgeOrphan

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Runtime.Api("JobsCatalog", jobsCatalog)
Runtime.RawApi("CanTakeJob")
Runtime.Api("CanTakeJob", canTakeJob)
Runtime.RawApi("PlaytimeSeconds")
Runtime.Api("PlaytimeSeconds", playtimeSeconds)

Runtime.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
end)

Runtime.Start(function()
    Runtime.Action("categories.jobs", function(ply)
        return jobsCatalog(ply)
    end, { rate = { max = 8, window = 10 } })

    Runtime.Action("admin.categoryOrphans", function(ply)
        return function(done)
            A.Check(ply, Enums.Privilege.INVENTORY_INSPECT, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to inspect items.")) return end
                done(U.Ok({ items = orphanedItems() }))
            end)
        end
    end, { rate = { max = 6, window = 10 } })

    Runtime.Action("admin.categoryPurge", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.INVENTORY_REPAIR, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to repair items.")) return end
                done(purgeOrphan(ply, data and data.itemId))
            end)
        end
    end, { rate = { max = 4, window = 10 } })

    Runtime.Hook("PlayerInitialSpawn", function(ply)
        startPlaytime(ply)
    end)
    Runtime.Hook("PlayerDisconnected", function(ply)
        flushPlaytime(ply)
        local steam = steamOf(ply)
        if steam then Shared.playtimeSessions[steam] = nil end
    end)
    Runtime.Timer(PLAYTIME_TICK_SECONDS, 0, function()
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) then flushPlaytime(ply) end
        end
    end)
    Runtime.Hook("ShutDown", function()
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) then flushPlaytime(ply) end
        end
    end)

    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then startPlaytime(ply) end
    end
end)
