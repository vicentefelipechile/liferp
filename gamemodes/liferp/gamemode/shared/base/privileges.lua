-- =========================================================================================================
-- LifeRP / shared/base/privileges.lua
-- Permission metadata and a thin CAMI adapter. CAMI is a separate third-party dependency;
-- this file does not implement a permission backend.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local PrivilegesNode = LifeRP.Core.Extend("base").To("privileges")

LifeRP.Internal = LifeRP.Internal or {}

local Privilege = Enums.Privilege

LifeRP.Privileges = {
    [Privilege.PANEL_VIEW] = {
        MinAccess = "admin",
        Description = "Open the LifeRP administration panel.",
    },
    [Privilege.CONFIG_VIEW] = {
        MinAccess = "admin",
        Description = "View operational configuration and revision history.",
    },
    [Privilege.CONFIG_EDIT] = {
        MinAccess = "admin",
        Description = "Create and save configuration drafts.",
    },
    [Privilege.CONFIG_PUBLISH] = {
        MinAccess = "superadmin",
        Description = "Publish, revert and activate configuration revisions.",
    },
    [Privilege.CONFIG_IMPORT] = {
        MinAccess = "superadmin",
        Description = "Import configuration data from JSON.",
    },
    [Privilege.MODULE_RELOAD] = {
        MinAccess = "superadmin",
        Description = "Reload a declared reloadable LifeRP module.",
    },
    [Privilege.INVENTORY_INSPECT] = {
        MinAccess = "admin",
        Description = "Inspect another character's item instances.",
    },
    [Privilege.INVENTORY_REPAIR] = {
        MinAccess = "superadmin",
        Description = "Return, recover or reconcile inventory state.",
    },
    [Privilege.ECONOMY_ADJUST] = {
        MinAccess = "superadmin",
        Description = "Apply audited economy adjustments.",
    },
    [Privilege.AUDIT_VIEW] = {
        MinAccess = "admin",
        Description = "Read the administrative audit log.",
    },
    [Privilege.PROPERTIES_MANAGE] = {
        MinAccess = "admin",
        Description = "Release or repair property records.",
    },
    [Privilege.PROTECTION_BYPASS] = {
        MinAccess = "admin",
        Description = "Bypass prop protection and sandbox limits.",
    },
    [Privilege.SANDBOX_BUILD] = {
        MinAccess = "admin",
        Description = "Use construction tools without a job that grants building.",
    },
    [Privilege.JOBS_ASSIGN] = {
        MinAccess = "admin",
        Description = "Assign a job to another character.",
    },
    [Privilege.POLICE_MANAGE] = {
        MinAccess = "admin",
        Description = "Arrest, release or manage police records without a police job.",
    },
    [Privilege.WEAPONS_MANAGE] = {
        MinAccess = "admin",
        Description = "Tune weapon stats live and view per-weapon usage.",
    },
    [Privilege.PLAYERS_MANAGE] = {
        MinAccess = "admin",
        Description = "Warn, kick, ban, bring, goto or freeze players from the scoreboard.",
    },
}

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
local A = {}
LifeRP.Internal.Admin = A

A.registered = A.registered or {}
A.warned = A.warned or false
A.retries = A.retries or 0

function A.CAMI()
    return _G.CAMI
end

function A.Available()
    return type(_G.CAMI) == "table" and type(_G.CAMI.PlayerHasAccess) == "function"
end

function A.RegisterPrivileges()
    local cami = A.CAMI()
    if type(cami) ~= "table" or type(cami.RegisterPrivilege) ~= "function" then return false end

    for id, definition in pairs(LifeRP.Privileges) do
        if not A.registered[id] then
            local exists = type(cami.GetPrivilege) == "function" and cami.GetPrivilege(id) or nil
            if not exists then
                local ok = pcall(cami.RegisterPrivilege, {
                    Name = id,
                    MinAccess = definition.MinAccess,
                    Description = definition.Description,
                })
                if not ok then return false end
            end
            A.registered[id] = true
        end
    end
    return true
end

function A.TryRegisterPrivileges()
    if A.RegisterPrivileges() then return true end

    if A.retries < 10 then
        A.retries = A.retries + 1
        PrivilegesNode.TimerSimple(1, A.TryRegisterPrivileges)
    elseif not A.warned then
        A.warned = true
        if SERVER then
            print("[LifeRP] CAMI was not found. Install CAMI and a CAMI-compatible admin mod.")
            print("[LifeRP] Until then, four built-in GMod groups are used as a fallback.")
        end
    end
    return false
end

function A.Fallback(actor, definition)
    if not IsValid(actor) then return false end
    if definition.MinAccess == "superadmin" then return actor:IsSuperAdmin() == true end
    if definition.MinAccess == "user" then return true end
    return actor:IsAdmin() == true
end

function A.Definition(privilege)
    if not Enums.Is(Privilege, privilege) then return nil end
    return LifeRP.Privileges[privilege]
end

function A.Check(actor, privilege, callback)
    if type(callback) ~= "function" then return end

    if actor == LifeRP.Core.Console then return callback(true, "console") end

    local definition = A.Definition(privilege)
    if not definition then return callback(false, "unknown_privilege") end

    if not IsValid(actor) then return callback(false, "invalid_actor") end

    local cami = A.CAMI()
    if A.Available() then
        local ok, err, captured = LifeRP.Core.Diagnostics.Capture(cami.PlayerHasAccess, actor, privilege, function(hasAccess, reason)
            callback(hasAccess == true, reason)
        end)
        if not ok then
            LifeRP.Core.Diagnostics.ReportCaptured("Admin", "cami_query_failed", captured, "CAMI PlayerHasAccess query for privilege " .. tostring(privilege) .. " raised: " .. LifeRP.Core.Diagnostics.ErrorText(captured.error), { privilege = privilege, expected = "CAMI backend answers the access query through the callback", found = LifeRP.Core.Diagnostics.ErrorText(captured.error), error = captured.error })
            callback(false, "cami_query_failed")
        end
        return
    end

    callback(A.Fallback(actor, definition), "gmod_fallback")
end

function A.Can(actor, privilege)
    if actor == LifeRP.Core.Console then return true end
    if not IsValid(actor) then return false end

    local definition = A.Definition(privilege)
    if not definition then return false end

    local cami = A.CAMI()
    if A.Available() then
        -- CAMI only answers through the callback, never by return value; the
        -- installed backends (ULib) reply synchronously, so capture that reply.
        local hasAccess = false
        local ok, err, captured = LifeRP.Core.Diagnostics.Capture(cami.PlayerHasAccess, actor, privilege, function(result)
            hasAccess = result == true
        end)
        if not ok then
            LifeRP.Core.Diagnostics.ReportCaptured("Admin", "cami_sync_query_failed", captured, "synchronous CAMI PlayerHasAccess query for privilege " .. tostring(privilege) .. " raised: " .. LifeRP.Core.Diagnostics.ErrorText(captured.error), { privilege = privilege, expected = "CAMI backend answers the access query synchronously through the callback", found = LifeRP.Core.Diagnostics.ErrorText(captured.error), error = captured.error })
            return A.Fallback(actor, definition)
        end
        return hasAccess
    end

    return A.Fallback(actor, definition)
end

function A.CheckSet(actor, callback)
    local result = {}
    local ids = Enums.ValuesCopy(Privilege)
    local remaining = #ids
    if remaining == 0 then return callback(result) end

    for _, privilege in ipairs(ids) do
        A.Check(actor, privilege, function(hasAccess)
            result[privilege] = hasAccess == true
            remaining = remaining - 1
            if remaining == 0 then callback(result) end
        end)
    end
end

function A.CanAny(actor, privileges)
    for _, privilege in ipairs(privileges or {}) do
        if A.Can(actor, privilege) then return true end
    end
    return false
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================
PrivilegesNode.Init(function(ctx)
    ctx.SetService(A)
end)
