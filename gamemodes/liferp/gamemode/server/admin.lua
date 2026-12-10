-- LifeRP / server/admin.lua
-- Thin server-side wrapper around CAMI checks, audit logging and admin actions.
-- There is no LifeRP-owned permission database or grant UI.

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin

local Admin = {}
local Storage

local function actorId(actor)
    if actor == Core.Console then return "console" end
    if IsValid(actor) then return tostring(actor:SteamID64()) end
    return "system"
end

local function trimTarget(value)
    if value == nil then return nil end
    return U.Truncate(tostring(value), 128)
end

function Admin.Can(actor, privilege)
    return A.Can(actor, privilege)
end

function Admin.Check(actor, privilege, callback)
    return A.Check(actor, privilege, callback)
end

function Admin.CheckSet(actor, callback)
    return A.CheckSet(actor, callback)
end

function Admin.Audit(actor, action, target, details)
    if not Storage then return U.Err("storage_unavailable", "Storage is unavailable.") end
    if type(action) ~= "string" or action == "" or #action > 80 then
        return U.Err("invalid_audit", "Invalid audit action.")
    end

    local ok = pcall(function()
        Storage.Transaction(function()
            Storage.Query(string.format(
                "INSERT INTO liferp_audit(ts, actor, action, target, details) VALUES(%d, %s, %s, %s, %s)",
                os.time(),
                Storage.Escape(actorId(actor)),
                Storage.Escape(U.Truncate(action, 80)),
                Storage.Escape(trimTarget(target)),
                Storage.Escape(Storage.JsonEncode(details or {}))
            ))
        end)
    end)
    if not ok then
        Core.Diagnostics.Report("Admin", "audit_write_failed", "Could not write audit entry for " .. action)
        return U.Err("audit_write_failed", "Could not write the audit entry.")
    end
    return U.Ok(true)
end

local function loadAudit(limit)
    if not Storage then return U.Err("storage_unavailable", "Storage is unavailable.") end
    limit = U.ToInt(limit, 1, 200) or 50
    local rows = Storage.Query("SELECT id, ts, actor, action, target, details FROM liferp_audit ORDER BY id DESC LIMIT " .. limit)
    local entries = {}
    for _, row in ipairs(rows) do
        entries[#entries + 1] = {
            id = tonumber(row.id),
            timestamp = tonumber(row.ts),
            actor = row.actor,
            action = row.action,
            target = row.target,
            details = Storage.JsonDecode(row.details, {}),
        }
    end
    return U.Ok(entries)
end

function Admin.RecentAudit(actor, limit)
    if not A.Can(actor, Enums.Privilege.AUDIT_VIEW) then
        return U.Err("not_authorized", "You are not allowed to read the audit log.")
    end
    return loadAudit(limit)
end

LifeRP.Core.Module("Admin", {
    version = "0.1.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Storage" },
    api = { "Can", "Check", "CheckSet", "Audit", "RecentAudit" },
    rawApi = { "Can", "Check", "CheckSet" },
    reload = "server/admin.lua",
    description = "CAMI permission checks, audit and admin actions.",

    init = function(ctx)
        Storage = ctx.Service("Storage")
        for _, name in ipairs({ "Can", "Check", "CheckSet", "Audit", "RecentAudit" }) do
            ctx.Api[name] = Admin[name]
        end
        ctx.SetService(Admin)
    end,

    start = function(ctx)
        ctx.Action("admin.open", function(ply, data)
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

        ctx.Action("admin.entityClasses", function(ply)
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
                    if #classes > 1000 then
                        for i = #classes, 1001, -1 do classes[i] = nil end
                    end
                    done(U.Ok({ classes = classes }))
                end)
            end
        end, { rate = { max = 4, window = 10 } })

        ctx.Action("admin.health", function(ply)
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

        ctx.Action("admin.reload", function(ply, data)
            return function(done)
                A.Check(ply, Enums.Privilege.MODULE_RELOAD, function(allowed)
                    if not allowed then
                        done(U.Err("not_authorized", "You are not allowed to reload modules."))
                        return
                    end
                    local moduleId = type(data.moduleId) == "string" and data.moduleId or ""
                    local result = Core.ReloadModuleInternal(moduleId)
                    Admin.Audit(ply, "module.reload", moduleId, { ok = result.ok, error = result.error })
                    done(result)
                end)
            end
        end, { rate = { max = 3, window = 30 } })

        ctx.Action("admin.audit", function(ply, data)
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
    end,
})
