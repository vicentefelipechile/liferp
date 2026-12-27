-- =========================================================================================================
-- LifeRP / shared/core/health.lua
-- Core health reporting for diagnostics and the admin panel.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local AdminInternal = LifeRP.Internal.Admin
local Diagnostics = LifeRP.Core.Diagnostics

function Core.GetHealthInternal()
    local modules = {}
    for _, id in ipairs(Core._moduleOrder) do
        local record = Core.modules[id]
        if record and record.defined then
            local health = nil
            if record.status == Enums.ModuleStatus.RUNNING and type(record.desc.health) == "function" then
                local ok, result, captured = Diagnostics.Capture(record.desc.health, record.ctx)
                if ok then
                    health = result
                else
                    Diagnostics.ReportCaptured(id, "healthcheck_failed", captured,
                        "Health callback of module " .. id .. " raised: " .. Diagnostics.ErrorText(captured.error), {
                            module = id,
                            expected = "Health(ctx) returns a plain health table without raising",
                            error = captured.error,
                        })
                end
            end
            modules[#modules + 1] = {
                id = id,
                version = record.desc.version,
                realm = record.desc.realm,
                status = record.status,
                generation = record.generation,
                reloadable = record.desc.reloadable,
                protected = record.desc.protected,
                downReason = record.downReason,
                health = health,
            }
        end
    end

    local revision = nil
    if Core.modules.Config and Core.modules.Config.status == Enums.ModuleStatus.RUNNING then
        local ok, value, captured = Diagnostics.Capture(function() return LifeRP.Config.GetRevision() end)
        if ok then
            revision = value
        else
            Diagnostics.ReportCaptured("Config", "revision_read_failed", captured,
                "LifeRP.Config.GetRevision raised: " .. Diagnostics.ErrorText(captured.error), {
                    expected = "Config module is RUNNING and GetRevision returns the current revision",
                    error = captured.error,
                })
        end
    end

    return {
        ok = true,
        data = {
            version = Core.VERSION,
            apiVersion = Core.API_VERSION,
            protocol = Core.PROTOCOL,
            realm = Core._realm,
            booted = Core._booted,
            gameplayReady = Core.IsGameplayReady(),
            configRevision = revision,
            cami = AdminInternal.Available(),
            modules = modules,
            diagnostics = Diagnostics.List(),
        },
    }
end

function Core.GetHealth(actor)
    if not AdminInternal.Can(actor, Enums.Privilege.PANEL_VIEW) then
        return U.Err("not_authorized", "You are not allowed to read LifeRP health.")
    end
    return Core.GetHealthInternal()
end

function Core.PrintHealth(actor, health)
    if not health or not health.ok then
        print("[LifeRP] Health unavailable")
        return
    end
    local data = health.data
    print(string.format("[LifeRP] v%s api=%d protocol=%d realm=%s config=%s cami=%s ready=%s",
        data.version, data.apiVersion, data.protocol, data.realm,
        tostring(data.configRevision), tostring(data.cami), tostring(data.gameplayReady)))
    for _, module in ipairs(data.modules) do
        print(string.format("  %-12s %-9s gen=%d v%s %s", module.id, module.status, module.generation, module.version,
            module.downReason and ("down: " .. module.downReason) or ""))
    end
    for _, entry in ipairs(data.diagnostics) do
        print(string.format("  ! error[%s] %s x%d @ %s: %s", entry.code, entry.module, entry.count, entry.location or "?", entry.message))
        if entry.expected then print("      expected: " .. tostring(entry.expected)) end
        if entry.found then print("      found:    " .. tostring(entry.found)) end
        if entry.help then print("      help:     " .. tostring(entry.help)) end
    end
end

