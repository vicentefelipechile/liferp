-- =========================================================================================================
-- LifeRP / server/admin.lua
-- Thin server-side wrapper around CAMI checks, audit logging and admin actions.
-- There is no LifeRP-owned permission database or grant UI.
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

local Admin = LifeRP.Core.Extend("admin")
local Shared = Admin.Shared

Admin.Requires("Storage")

local AUDIT_LIMIT_MAX = 200
local AUDIT_LIMIT_DEFAULT = 50
local ENTITY_CLASS_LIMIT = 1000
local OPERATION_ERROR_LIMIT = 50

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function actorId(actor)
    if actor == Core.Console then return "console" end
    if IsValid(actor) then return tostring(actor:SteamID64()) end
    return "system"
end

local function trimTarget(value)
    if value == nil then return nil end
    return U.Truncate(tostring(value), 128)
end

local function sanitizeReportText(value)
    local text = U.Truncate(tostring(value or ""), 240)
    text = text:gsub("[\r\n]+", " ")
    text = text:gsub("[%w_%-%.]+%.lua:%d+", "[script]")
    text = text:gsub("%d[%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d]+", "[id]")
    return text
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function can(actor, privilege)
    return A.Can(actor, privilege)
end

local function check(actor, privilege, callback)
    return A.Check(actor, privilege, callback)
end

local function checkSet(actor, callback)
    return A.CheckSet(actor, callback)
end

local function audit(actor, action, target, details)
    if type(action) ~= "string" or action == "" or #action > 80 then
        Core.Diagnostics.Report("Admin", "invalid_audit_action",
            "audit rejected: action must be a non-empty string of at most 80 chars", {
                expected = "string action with length 1..80",
                found = type(action) .. " len=" .. (type(action) == "string" and #action or -1),
                actor = actorId(actor),
            })
        return U.Err("invalid_audit", "Invalid audit action.")
    end

    local ok, _, captured = Core.Diagnostics.Capture(function()
        Shared.Storage.Transaction(function()
            Shared.Storage.Query(string.format(
                "INSERT INTO liferp_audit(ts, actor, action, target, details) VALUES(%d, %s, %s, %s, %s)",
                os.time(),
                Shared.Storage.Escape(actorId(actor)),
                Shared.Storage.Escape(U.Truncate(action, 80)),
                Shared.Storage.Escape(trimTarget(target)),
                Shared.Storage.Escape(Shared.Storage.JsonEncode(details or {}))
            ))
        end)
    end)
    if not ok then
        Core.Diagnostics.ReportCaptured("Admin", "audit_write_failed", captured,
            "could not write audit entry for action " .. action .. ": " .. Core.Diagnostics.ErrorText(captured.error), {
                action = action,
                target = trimTarget(target),
                actor = actorId(actor),
                expected = "Storage transaction INSERT INTO liferp_audit succeeds",
                found = Core.Diagnostics.ErrorText(captured.error),
                error = captured.error,
            })
        return U.Err("audit_write_failed", "Could not write the audit entry.")
    end
    return U.Ok(true)
end

local function loadAudit(limit)
    limit = U.ToInt(limit, 1, AUDIT_LIMIT_MAX) or AUDIT_LIMIT_DEFAULT
    local rows = Shared.Storage.Query("SELECT id, ts, actor, action, target, details FROM liferp_audit ORDER BY id DESC LIMIT " .. limit)
    local entries = {}
    for _, row in ipairs(rows) do
        entries[#entries + 1] = {
            id = tonumber(row.id),
            timestamp = tonumber(row.ts),
            actor = row.actor,
            action = row.action,
            target = row.target,
            details = Shared.Storage.JsonDecode(row.details, {}),
        }
    end
    return U.Ok(entries)
end

local function recentAudit(actor, limit)
    if not A.Can(actor, Enums.Privilege.AUDIT_VIEW) then
        return U.Err("not_authorized", "You are not allowed to read the audit log.")
    end
    return loadAudit(limit)
end

local function buildReport()
    local health = Core.GetHealthInternal()
    local data = (health and health.data) or {}
    local report = {
        reportVersion = 1,
        generatedAt = os.time(),
        server = {
            version = data.version,
            apiVersion = data.apiVersion,
            protocol = data.protocol,
            realm = data.realm,
            gameplayReady = data.gameplayReady,
            configRevision = data.configRevision,
            cami = data.cami,
        },
        modules = {},
        revisionStatuses = {},
        operations = { groups = {}, errors = {} },
        errors = {},
        updatePaths = {
            immediate = "Published configuration revisions apply immediately to running modules after validation.",
            nextCycle = "Salary, idle/AFK checks and periodic reconciliation run on their next scheduled cycle.",
            supportedReload = "Only modules flagged reloadable=true and protected=false may be reloaded without a server restart; pending work may block a reload.",
            reconnect = "Client UI/schema changes need a client reconnect; reconnect resynchronizes public configuration and character state.",
            restart = "Protected modules, Core/API/protocol/schema changes and database migrations require a server restart.",
        },
        limits = { protectedModules = {}, reloadableModules = {} },
    }
    for _, module in ipairs(data.modules or {}) do
        report.modules[#report.modules + 1] = {
            id = module.id,
            version = module.version,
            generation = module.generation,
            status = module.status,
            reloadable = module.reloadable == true,
            protected = module.protected == true,
            downReason = module.downReason and sanitizeReportText(module.downReason) or nil,
        }
        if module.protected then report.limits.protectedModules[#report.limits.protectedModules + 1] = module.id end
        if module.reloadable then report.limits.reloadableModules[#report.limits.reloadableModules + 1] = module.id end
    end
    table.sort(report.limits.protectedModules)
    table.sort(report.limits.reloadableModules)
    for _, entry in ipairs(data.diagnostics or {}) do
        report.errors[#report.errors + 1] = {
            module = entry.module,
            code = entry.code,
            count = entry.count,
            first = entry.first,
            last = entry.last,
            message = sanitizeReportText(entry.message),
        }
    end
    do
        for _, row in ipairs(Shared.Storage.Query("SELECT status, COUNT(*) AS n FROM liferp_config_revisions GROUP BY status ORDER BY status")) do
            report.revisionStatuses[#report.revisionStatuses + 1] = { status = row.status, count = tonumber(row.n) or 0 }
        end
        for _, row in ipairs(Shared.Storage.Query("SELECT kind, status, COUNT(*) AS n FROM liferp_operations GROUP BY kind, status ORDER BY kind, status")) do
            report.operations.groups[#report.operations.groups + 1] = {
                kind = row.kind, status = row.status, count = tonumber(row.n) or 0,
            }
        end
        for _, row in ipairs(Shared.Storage.Query("SELECT kind, status, error, COUNT(*) AS n FROM liferp_operations WHERE error IS NOT NULL AND error <> 'NULL' "
            .. "GROUP BY kind, status, error ORDER BY kind, status LIMIT " .. OPERATION_ERROR_LIMIT)) do
            report.operations.errors[#report.operations.errors + 1] = {
                kind = row.kind, status = row.status, count = tonumber(row.n) or 0,
                error = sanitizeReportText(row.error),
            }
        end
        report.operations.counts = {
            pending = tonumber(Shared.Storage.Scalar("SELECT COUNT(*) FROM liferp_operations WHERE status = '"
                .. Enums.OperationStatus.PENDING .. "'")) or 0,
            transit = tonumber(Shared.Storage.Scalar("SELECT COUNT(*) FROM liferp_items WHERE location = 'transit'")) or 0,
            world = tonumber(Shared.Storage.Scalar("SELECT COUNT(*) FROM liferp_items WHERE location = 'world'")) or 0,
        }
    end
    return U.Ok(report)
end

Shared.Can = can
Shared.Check = check
Shared.CheckSet = checkSet
Shared.Audit = audit
Shared.RecentAudit = recentAudit

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Admin.RawApi("Can")
Admin.Api("Can", can)
Admin.RawApi("Check")
Admin.Api("Check", check)
Admin.RawApi("CheckSet")
Admin.Api("CheckSet", checkSet)
Admin.Api("Audit", audit)
Admin.Api("RecentAudit", recentAudit)

Admin.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Admin.Health(function()
    return {
        storage = Shared.Storage ~= nil,
    }
end)

Admin.Start(function()
    Admin.Action("admin.open", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.PANEL_VIEW, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "You are not allowed to open the admin panel."))
                    return
                end
                A.CheckSet(ply, function(privileges)
                    done(U.Ok({
                        privileges = privileges,
                        cami = A.Available(),
                    }))
                end)
            end)
        end
    end, { rate = { max = 4, window = 10 } })

    Admin.Action("admin.entityClasses", function(ply)
        return function(done)
            A.Check(ply, Enums.Privilege.CONFIG_VIEW, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "You are not allowed to view configuration."))
                    return
                end
                local classes = {}
                for class, definition in pairs(scripted_ents.GetList() or {}) do
                    if class ~= "liferp_item" and tostring(class):sub(1, 5) ~= "base_"
                        and definition.Type == "anim" and (definition.WorldModel or "") ~= "" then
                        classes[#classes + 1] = {
                            class = class,
                            name = definition.PrintName or class,
                            category = definition.Category or "",
                            worldModel = definition.WorldModel or "",
                        }
                    end
                end
                table.sort(classes, function(a, b) return a.class < b.class end)
                if #classes > ENTITY_CLASS_LIMIT then
                    for i = #classes, ENTITY_CLASS_LIMIT + 1, -1 do classes[i] = nil end
                end
                done(U.Ok({ classes = classes }))
            end)
        end
    end, { rate = { max = 4, window = 10 } })

    Admin.Action("admin.health", function(ply)
        return function(done)
            A.Check(ply, Enums.Privilege.PANEL_VIEW, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "You are not allowed to read health."))
                    return
                end
                done(Core.GetHealthInternal())
            end)
        end
    end, { rate = { max = 6, window = 10 } })

    Admin.Action("admin.report", function(ply)
        return function(done)
            A.Check(ply, Enums.Privilege.PANEL_VIEW, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "You are not allowed to export diagnostics."))
                    return
                end
                done(buildReport())
            end)
        end
    end, { rate = { max = 4, window = 10 } })

    Admin.Action("admin.reload", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.MODULE_RELOAD, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "You are not allowed to reload modules."))
                    return
                end
                local moduleId = type(data.moduleId) == "string" and data.moduleId or ""
                local result = Core.ReloadModuleInternal(moduleId)
                audit(ply, "module.reload", moduleId, { ok = result.ok, error = result.error })
                done(result)
            end)
        end
    end, { rate = { max = 3, window = 30 } })

    Admin.Action("admin.audit", function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.AUDIT_VIEW, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "You are not allowed to read the audit log."))
                    return
                end
                done(loadAudit(data.limit))
            end)
        end
    end, { rate = { max = 6, window = 10 } })
end)
