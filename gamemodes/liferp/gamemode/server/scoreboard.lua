-- =========================================================================================================
-- LifeRP / server/scoreboard.lua
-- Scoreboard state (job-category groups, server statistics) and audited player moderation actions.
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
local Scoreboard = LifeRP.Core.Extend("scoreboard")
local Shared = Scoreboard.Shared

local BAN_MAX_MINUTES = 525600
local TELEPORT_DISTANCE = 90

local startedAt = 0

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function colorCopy(color)
    return { color[1], color[2], color[3] }
end

local function groupList()
    local groups = {}
    for _, category in ipairs(LifeRP.Config.Get("categories")) do
        if category.enabled ~= false and #category.member_jobs > 0 then
            groups[#groups + 1] = {
                id = category.id,
                name = category.name,
                color = colorCopy(category.color),
                jobs = U.Copy(category.member_jobs),
                sort = category.sort,
            }
        end
    end
    table.sort(groups, function(left, right)
        if left.sort ~= right.sort then return (tonumber(left.sort) or 0) < (tonumber(right.sort) or 0) end
        return left.name < right.name
    end)
    return groups
end

local function jobList()
    local jobs = {}
    for _, job in ipairs(LifeRP.Config.Get("jobs")) do
        jobs[#jobs + 1] = { id = job.id, name = job.name, color = colorCopy(job.color), sort = job.sort }
    end
    return jobs
end

local function targetBySteamid(steamid)
    if type(steamid) ~= "string" or not steamid:match("^%d+$") then return nil end
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and tostring(ply:SteamID64()) == steamid then return ply end
    end
    return nil
end

local function moderationTarget(actor, data)
    local target = targetBySteamid(data and data.steamid)
    if not target then return nil, U.Err("target_not_found", "That player is not online.") end
    if target == actor then return nil, U.Err("invalid_target", "You cannot do that to yourself.") end
    return target, nil
end

local function moderationReason(data, fallback)
    local reason = U.SanitizeChat(data and data.reason or "", 120)
    if not reason or reason == "" then return fallback end
    return reason
end

local function auditModeration(actor, action, target, details)
    LifeRP.Admin.Audit(actor, action, tostring(target:SteamID64()), details)
end

local function teleportNear(mover, anchor)
    local angles = anchor:EyeAngles()
    angles.p = 0
    angles.r = 0
    local anchorPos = anchor:GetPos()
    local destination = anchorPos + angles:Forward() * TELEPORT_DISTANCE
    destination.z = anchorPos.z + 2
    mover:SetPos(destination)
    local look = Angle(0, (anchorPos - destination):Angle().y, 0)
    mover:SetEyeAngles(look)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
local function scoreboardState(ply)
    local staffOnline = 0
    local pingTotal = 0
    for _, other in ipairs(player.GetAll()) do
        if IsValid(other) then
            pingTotal = pingTotal + other:Ping()
            if A.Can(other, Enums.Privilege.PANEL_VIEW) then staffOnline = staffOnline + 1 end
        end
    end
    local count = #player.GetAll()
    return U.Ok({
        groups = groupList(),
        jobs = jobList(),
        playerCount = count,
        staffOnline = staffOnline,
        averagePing = count > 0 and math.floor(pingTotal / count + 0.5) or 0,
        uptimeSeconds = math.max(0, os.time() - startedAt),
        canManage = A.Can(ply, Enums.Privilege.PLAYERS_MANAGE),
        canLicense = A.Can(ply, Enums.Privilege.POLICE_MANAGE) or A.Can(ply, Enums.Privilege.PLAYERS_MANAGE),
    })
end

local function warnPlayer(actor, data)
    local target, err = moderationTarget(actor, data)
    if err then return err end
    local reason = moderationReason(data, "Follow the server rules.")
    auditModeration(actor, "scoreboard.warn", target, { reason = reason })
    Core.Notify(target, string.format("[Staff] %s warned you: %s", actor:Nick(), reason), "warning")
    return U.Ok({ steamid = tostring(target:SteamID64()), reason = reason })
end

local function kickPlayer(actor, data)
    local target, err = moderationTarget(actor, data)
    if err then return err end
    local reason = moderationReason(data, "Kicked by staff.")
    auditModeration(actor, "scoreboard.kick", target, { reason = reason })
    target:Kick(reason)
    return U.Ok({ steamid = tostring(target:SteamID64()), reason = reason })
end

local function banPlayer(actor, data)
    local target, err = moderationTarget(actor, data)
    if err then return err end
    local minutes = U.ToInt(data and data.minutes, 0, BAN_MAX_MINUTES)
    if minutes == nil then return U.Err("invalid_duration", "Enter a ban length in minutes (0 = permanent).") end
    local reason = moderationReason(data, "Banned by staff.")
    auditModeration(actor, "scoreboard.ban", target, { minutes = minutes, reason = reason })
    target:Ban(minutes, true)
    return U.Ok({ steamid = tostring(target:SteamID64()), minutes = minutes, reason = reason })
end

local function bringPlayer(actor, data)
    local target, err = moderationTarget(actor, data)
    if err then return err end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not target:Alive() then return U.Err("target_dead", "That player is dead.") end
    auditModeration(actor, "scoreboard.bring", target, {})
    teleportNear(target, actor)
    return U.Ok({ steamid = tostring(target:SteamID64()) })
end

local function gotoPlayer(actor, data)
    local target, err = moderationTarget(actor, data)
    if err then return err end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not target:Alive() then return U.Err("target_dead", "That player is dead.") end
    auditModeration(actor, "scoreboard.goto", target, {})
    teleportNear(actor, target)
    return U.Ok({ steamid = tostring(target:SteamID64()) })
end

local function freezePlayer(actor, data)
    local target, err = moderationTarget(actor, data)
    if err then return err end
    if not target:Alive() then return U.Err("target_dead", "That player is dead.") end
    local frozen = data.frozen == true
    auditModeration(actor, "scoreboard.freeze", target, { frozen = frozen })
    target:Freeze(frozen)
    return U.Ok({ steamid = tostring(target:SteamID64()), frozen = frozen })
end

local function grantLicense(actor, data)
    local target, err = moderationTarget(actor, data)
    if err then return err end
    local players = Core.Service("Players")
    local character = players.GetCharacter(target)
    if not character then return U.Err("target_no_character", "That player has no active character.") end
    auditModeration(actor, "scoreboard.grantLicense", target, {})
    players.SetGunLicense(character.id, "active", actor)
    return U.Ok({ steamid = tostring(target:SteamID64()) })
end

Shared.State = scoreboardState

-- =========================================================================================================
-- Registration
-- =========================================================================================================
local function manageAction(handler)
    return function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.PLAYERS_MANAGE, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "You are not allowed to manage players."))
                    return
                end
                local ok, result, captured = Core.Diagnostics.Capture(handler, ply, data)
                if not ok then
                    if U.IsThrown(captured.error) then
                        done(U.FromThrown(captured.error))
                    else
                        Core.Diagnostics.ReportCaptured("Scoreboard", "admin_action_failed", captured,
                            "scoreboard moderation action raised: " .. Core.Diagnostics.ErrorText(captured.error), {
                                actor = tostring(ply:SteamID64() or ply:EntIndex()),
                                expected = "admin handler returns a result table",
                                found = Core.Diagnostics.ErrorText(captured.error),
                                error = captured.error,
                            })
                        done(U.Err("internal_error", "The scoreboard moderation action failed on the server."))
                    end
                    return
                end
                done(result)
            end)
        end
    end
end

Scoreboard.Init(function(ctx)
    ctx.SetService(Shared)
end)

Scoreboard.Health(function()
    return { players = #player.GetAll() }
end)

Scoreboard.Start(function()
    startedAt = os.time()

    Scoreboard.Action("scoreboard.state", function(ply)
        return scoreboardState(ply)
    end, { rate = { max = 12, window = 10 } })

    Scoreboard.Action("scoreboard.warn", manageAction(warnPlayer), { rate = { max = 4, window = 10 } })
    Scoreboard.Action("scoreboard.kick", manageAction(kickPlayer), { rate = { max = 3, window = 10 } })
    Scoreboard.Action("scoreboard.ban", manageAction(banPlayer), { rate = { max = 3, window = 10 } })
    Scoreboard.Action("scoreboard.bring", manageAction(bringPlayer), { rate = { max = 6, window = 10 } })
    Scoreboard.Action("scoreboard.goto", manageAction(gotoPlayer), { rate = { max = 6, window = 10 } })
    Scoreboard.Action("scoreboard.freeze", manageAction(freezePlayer), { rate = { max = 6, window = 10 } })

    local function licenseAction(ply, data)
        return function(done)
            local function run()
                local ok, result = pcall(grantLicense, ply, data)
                if not ok then
                    Core.Diagnostics.Report("Scoreboard", "license_failed", tostring(result))
                    done(U.Err("internal_error", "The action failed."))
                    return
                end
                done(result)
            end
            A.Check(ply, Enums.Privilege.POLICE_MANAGE, function(policeAllowed)
                if policeAllowed then
                    run()
                    return
                end
                A.Check(ply, Enums.Privilege.PLAYERS_MANAGE, function(manageAllowed)
                    if not manageAllowed then
                        done(U.Err("not_authorized", "You cannot grant gun licenses."))
                        return
                    end
                    run()
                end)
            end)
        end
    end
    Scoreboard.Action("scoreboard.grantLicense", licenseAction, { rate = { max = 4, window = 10 } })
end)
