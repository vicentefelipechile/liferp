-- =========================================================================================================
-- LifeRP / server/credits/bodygroups.lua
-- Saved bodygroup choices per account and playermodel, plus the admin-managed blocked list.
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
local Bodygroups = LifeRP.Core.Extend("credits").To("bodygroups")
local Shared = Bodygroups.Category().Shared

Bodygroups.Requires("Storage", "Players")

local SAVED_KEY = "credit_bodygroups"
local BLOCKED_KEY = "credit_bodygroups_blocked"
local MAX_MODEL_LENGTH = 260
local MAX_GROUP_LENGTH = 64
local MAX_ID = 64

local blockedCache = {}
local blockedLoaded = false

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function loadMeta(key)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(key))
    local data = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(data) ~= "table" then data = {} end
    return data
end

local function saveMeta(key, data)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(key) .. ", "
        .. Shared.Storage.Escape(Shared.Storage.JsonEncode(data)) .. ")")
end

local function loadBlocked()
    local data = loadMeta(BLOCKED_KEY)
    local list = {}
    if type(data) == "table" then
        for _, entry in ipairs(data) do
            if type(entry) == "table" and type(entry.model) == "string" then
                list[#list + 1] = entry
            end
        end
    end
    blockedCache = list
    blockedLoaded = true
    return list
end

local function ensureBlocked()
    if not blockedLoaded then loadBlocked() end
end

local function savedMapFor(steamid, model)
    local all = loadMeta(SAVED_KEY)
    local byModel = type(all[steamid]) == "table" and all[steamid][model] or nil
    local map = {}
    if type(byModel) == "table" then
        for _, pair in ipairs(byModel) do
            if type(pair) == "table" then
                map[tonumber(pair.group)] = tonumber(pair.sub)
            end
        end
    end
    return map
end

local function saveSavedFor(steamid, model, map)
    local all = loadMeta(SAVED_KEY)
    if type(all[steamid]) ~= "table" then all[steamid] = {} end
    local pairsList = {}
    local groupIds = {}
    for groupId in pairs(map) do groupIds[#groupIds + 1] = groupId end
    table.sort(groupIds)
    for _, groupId in ipairs(groupIds) do
        pairsList[#pairsList + 1] = { group = groupId, sub = map[groupId] }
    end
    all[steamid][model] = pairsList
    saveMeta(SAVED_KEY, all)
end

local function groupDataOf(groups, groupId)
    for _, group in ipairs(groups) do
        if group.id == groupId then return group end
    end
    return nil
end

local function resolveGroupId(value, groups)
    if type(value) == "number" then
        if groupDataOf(groups, value) then return value end
        return nil
    end
    if type(value) == "string" then
        for _, group in ipairs(groups) do
            if group.name == value then return group.id end
        end
    end
    return nil
end

local function resolveSubId(value, group)
    if type(value) == "number" then
        if value >= 0 and value < group.num then return value end
        return nil
    end
    if type(value) == "string" then
        for index, name in ipairs(group.submodels) do
            if name == value then return index - 1 end
        end
    end
    return nil
end

local function resolveBlocked(model, groups)
    ensureBlocked()
    local blocked = {}
    local loweredModel = string.lower(model)
    for _, entry in ipairs(blockedCache) do
        if string.lower(tostring(entry.model)) == loweredModel then
            local groupId = resolveGroupId(entry.group, groups)
            if groupId ~= nil then
                if entry.sub == nil then
                    blocked[groupId] = { all = true, subs = {} }
                else
                    local group = groupDataOf(groups, groupId)
                    local subId = group and resolveSubId(entry.sub, group) or nil
                    if subId ~= nil then
                        if not blocked[groupId] then blocked[groupId] = { all = false, subs = {} } end
                        blocked[groupId].subs[subId] = true
                    end
                end
            end
        end
    end
    return blocked
end

local function isBlocked(blocked, groupId, subId)
    local entry = blocked[groupId]
    if not entry then return false end
    if entry.all then return true end
    return entry.subs[subId] == true
end

local function firstAllowedSub(group, blocked)
    for subId = 0, group.num - 1 do
        if not isBlocked(blocked, group.id, subId) then return subId end
    end
    return 0
end

local function applySaved(ply)
    if not IsValid(ply) then return false end
    local model = ply:GetModel()
    local groups = ply:GetBodyGroups()
    local saved = savedMapFor(tostring(ply:SteamID64()), model)
    local blocked = resolveBlocked(model, groups)
    for _, group in ipairs(groups) do
        local desired = saved[group.id]
        if desired == nil then desired = 0 end
        if desired < 0 or desired >= group.num then desired = 0 end
        if isBlocked(blocked, group.id, desired) then
            desired = firstAllowedSub(group, blocked)
        end
        ply:SetBodygroup(group.id, desired)
    end
    return true
end

local function buildState(ply)
    local model = ply:GetModel()
    local groups = ply:GetBodyGroups()
    local blocked = resolveBlocked(model, groups)
    local entries = {}
    for _, group in ipairs(groups) do
        if group.num > 1 then
            local options = {}
            for index, name in ipairs(group.submodels) do
                local subId = index - 1
                if not isBlocked(blocked, group.id, subId) then
                    options[#options + 1] = { id = subId, name = name }
                end
            end
            if #options > 0 then
                entries[#entries + 1] = {
                    id = group.id,
                    name = group.name,
                    current = ply:GetBodygroup(group.id),
                    options = options,
                }
            end
        end
    end
    return { model = model, groups = entries }
end

local function sendState(ply)
    if not IsValid(ply) then return false end
    Core.Push(ply, "credits.bodygroups", buildState(ply))
    return true
end

local function refreshOnline()
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            applySaved(ply)
            sendState(ply)
        end
    end
end

local function auditBodygroup(actor, action, details)
    LifeRP.Admin.Audit(actor, action, "bodygroups", details)
end

local function validBlockValue(value, allowEmpty)
    if value == nil or value == "" then
        if allowEmpty then return true, nil end
        return false, nil
    end
    if type(value) == "number" then
        local id = U.ToInt(value, 0, MAX_ID)
        if id == nil then return false, nil end
        return true, id
    end
    if type(value) == "string" and #value <= MAX_GROUP_LENGTH then
        local trimmed = U.Trim(value)
        if trimmed == "" then return false, nil end
        local numeric = tonumber(trimmed)
        if numeric ~= nil and U.ToInt(numeric, 0, MAX_ID) ~= nil then return true, numeric end
        return true, trimmed
    end
    return false, nil
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
local function setBodygroup(actor, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end

        local groupId = U.ToInt(data and data.group, 0, MAX_ID)
        local subId = U.ToInt(data and data.sub, 0, MAX_ID)
        if groupId == nil or subId == nil then
            Shared.throw("invalid_bodygroup", "Invalid bodygroup selection.")
        end

        local groups = actor:GetBodyGroups()
        local group = groupDataOf(groups, groupId)
        if not group or subId >= group.num then
            Shared.throw("invalid_bodygroup", "That bodygroup does not exist on your model.")
        end

        local blocked = resolveBlocked(actor:GetModel(), groups)
        if isBlocked(blocked, groupId, subId) then
            Shared.throw("bodygroup_blocked", "That bodygroup option is blocked by the server.")
        end

        local steamid = tostring(actor:SteamID64())
        local model = actor:GetModel()
        Shared.Storage.Transaction(function()
            local saved = savedMapFor(steamid, model)
            saved[groupId] = subId
            saveSavedFor(steamid, model, saved)
        end)

        actor:SetBodygroup(groupId, subId)
        return U.Ok(buildState(actor))
    end)
end

local function adminBlock(actor, data)
    return U.Try(function()
        ensureBlocked()
        local model = U.Trim(data and data.model or "")
        if model == "" or #model > MAX_MODEL_LENGTH or model:sub(-4) ~= ".mdl" then
            Shared.throw("invalid_model", "Enter a playermodel path ending in .mdl.")
        end
        local groupOk, groupValue = validBlockValue(data and data.group, false)
        if not groupOk then Shared.throw("invalid_group", "Enter a bodygroup name or id.") end
        local subOk, subValue = validBlockValue(data and data.sub, true)
        if not subOk then Shared.throw("invalid_submodel", "Enter a submodel name, id, or leave it empty.") end

        for _, entry in ipairs(blockedCache) do
            if string.lower(tostring(entry.model)) == string.lower(model)
                and tostring(entry.group) == tostring(groupValue)
                and tostring(entry.sub) == tostring(subValue) then
                Shared.throw("already_blocked", "That bodygroup is already blocked.")
            end
        end

        local record = { model = model, group = groupValue }
        if subValue ~= nil then record.sub = subValue end
        blockedCache[#blockedCache + 1] = record
        Shared.Storage.Transaction(function()
            saveMeta(BLOCKED_KEY, blockedCache)
        end)
        auditBodygroup(actor, "credits.bodygroupBlock", record)
        refreshOnline()
        return U.Ok({ blocked = U.Copy(blockedCache) })
    end)
end

local function adminUnblock(actor, data)
    return U.Try(function()
        ensureBlocked()
        local index = U.ToInt(data and data.index, 1, #blockedCache)
        if not index then Shared.throw("invalid_entry", "That blocked entry does not exist.") end
        local removed = blockedCache[index]
        table.remove(blockedCache, index)
        Shared.Storage.Transaction(function()
            saveMeta(BLOCKED_KEY, blockedCache)
        end)
        auditBodygroup(actor, "credits.bodygroupUnblock", removed)
        refreshOnline()
        return U.Ok({ blocked = U.Copy(blockedCache) })
    end)
end

local function adminList()
    ensureBlocked()
    return U.Ok({ blocked = U.Copy(blockedCache) })
end

Shared.ApplySavedBodygroups = applySaved
Shared.BlockedBodygroups = function() return U.Copy(blockedCache) end
Shared.BodygroupState = buildState
Shared.SendBodygroupState = sendState

-- =========================================================================================================
-- Registration
-- =========================================================================================================
local function adminAction(handler)
    return function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.ECONOMY_ADJUST, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "You are not allowed to manage bodygroups."))
                    return
                end
                local ok, result, captured = Core.Diagnostics.Capture(handler, ply, data)
                if not ok then
                    if U.IsThrown(captured.error) then
                        done(U.FromThrown(captured.error))
                    else
                        Core.Diagnostics.ReportCaptured("Credits", "admin_action_failed", captured,
                            "bodygroup admin action raised: " .. Core.Diagnostics.ErrorText(captured.error), {
                                actor = tostring(ply:SteamID64() or ply:EntIndex()),
                                expected = "admin handler returns a result table",
                                found = Core.Diagnostics.ErrorText(captured.error),
                                error = captured.error,
                            })
                        done(U.Err("internal_error", "The bodygroup admin action failed on the server."))
                    end
                    return
                end
                done(result)
            end)
        end
    end
end

Bodygroups.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Bodygroups.Health(function()
    return { blocked = #blockedCache }
end)

Bodygroups.Start(function()
    loadBlocked()

    Bodygroups.Action("credits.bodygroups", function(ply)
        return U.Ok(buildState(ply))
    end, { rate = { max = 8, window = 10 } })

    Bodygroups.Action("credits.bodygroupSet", function(ply, data)
        return setBodygroup(ply, data)
    end, { rate = { max = 8, window = 10 } })

    Bodygroups.Action("credits.adminBodygroups", adminAction(function()
        return adminList()
    end), { rate = { max = 4, window = 10 } })

    Bodygroups.Action("credits.adminBodygroupBlock", adminAction(function(ply, data)
        return adminBlock(ply, data)
    end), { rate = { max = 4, window = 10 } })

    Bodygroups.Action("credits.adminBodygroupUnblock", adminAction(function(ply, data)
        return adminUnblock(ply, data)
    end), { rate = { max = 4, window = 10 } })
end)
