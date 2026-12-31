-- =========================================================================================================
-- LifeRP / shared/core/api.lua
-- Public action, push handling and menu APIs exposed on Core.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
Enums.Define("NotifyKind", { "info", "success", "warning", "error" })
-- This file loads before diagnostics.lua, so resolve Diagnostics at call
-- time instead of capturing a nil local during load.
local function diagnostics()
    if Core._ensureDiagnosticsCompat then return Core._ensureDiagnosticsCompat() end
    return LifeRP.Core.Diagnostics
end


function Core.RegisterAction(name, handler, options, owner)
    if not SERVER then return false, "server_only" end
    if type(name) ~= "string" or #name > 80 or not name:match("^[%a][%w_%-%.]*$") then
        return false, "invalid_action_name"
    end
    if type(handler) ~= "function" then return false, "invalid_handler" end
    if Core._actions[name] then return false, "duplicate_action" end

    local entry = {
        name = name,
        handler = handler,
        rate = (options and options.rate) or Core._DEFAULT_RATE,
        owner = owner and owner.id or "Core",
    }
    Core._actions[name] = entry
    if owner then
        owner.resources[#owner.resources + 1] = { kind = Enums.ResourceKind.ACTION, name = name, entry = entry }
    end
    return entry
end

function Core.RegisterPushHandler(name, fn, owner)
    if type(name) ~= "string" or type(fn) ~= "function" then return nil end
    local id = string.format("LifeRP.%s.%s.%d", owner and owner.id or "Core", name, Core._nextSequence())
    Core._pushHandlers[name] = Core._pushHandlers[name] or {}
    Core._pushHandlers[name][id] = fn
    if owner then
        owner.resources[#owner.resources + 1] = { kind = Enums.ResourceKind.PUSH, name = name, id = id }
    end
    return function()
        local handlers = Core._pushHandlers[name]
        if handlers then handlers[id] = nil end
    end
end

function Core.On(name, fn)
    if not SERVER then return Core.RegisterPushHandler(name, fn, nil) end
    return nil
end

function Core.Request(action, payload, callback)
    if SERVER then return nil end
    if Core.ProtocolMismatch then
        if type(callback) == "function" then
            callback(U.Err("protocol_mismatch", Core.ProtocolMessage or "LifeRP protocol mismatch. Restart Garry's Mod and reconnect."))
        end
        return nil
    end
    if type(action) ~= "string" or not action:match("^[%a][%w_%-%.]*$") then
        if type(callback) == "function" then callback(U.Err("invalid_action", "Invalid action name.")) end
        return nil
    end
    payload = payload or {}
    if type(payload) ~= "table" then
        if type(callback) == "function" then callback(U.Err("invalid_payload", "Payload must be a table.")) end
        return nil
    end

    local requestId = Core._newRequestId()
    if type(callback) == "function" then
        Core._net.pending[requestId] = { callback = callback, created = CurTime(), action = action }
        timer.Simple(Core._REQUEST_TIMEOUT, function()
            local pending = Core._net.pending[requestId]
            if not pending then return end
            Core._net.pending[requestId] = nil
            local ok, _, captured = diagnostics().Capture(pending.callback, U.Err("timeout", "The server did not answer."))
            if not ok then
                diagnostics().ReportCaptured("Core", "request_timeout_callback_failed", captured,
                    "timeout callback for action " .. tostring(action) .. " raised: " .. diagnostics().ErrorText(captured.error), {
                        action = action,
                        requestId = requestId,
                        expected = "timeout callback handles the timeout result without raising",
                        error = captured.error,
                    })
            end
        end)
    end

    Core._sendEnvelope(nil, { type = "req", action = action, id = requestId, data = payload })
    return requestId
end

function Core.Push(ply, action, data)
    if not SERVER or not IsValid(ply) then return false end
    if type(action) ~= "string" then return false end
    return Core._sendEnvelope(ply, { type = "push", action = action, data = data })
end

function Core.PushAll(action, data, predicate)
    if not SERVER then return false end
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and (not predicate or predicate(ply)) then
            Core.Push(ply, action, data)
        end
    end
    return true
end

function Core.Notify(ply, message, kind)
    if not SERVER then return end
    message = U.Truncate(message, 300)
    Core.Push(ply, "core.notify", { message = message, kind = kind or Enums.NotifyKind.INFO })
end

function Core.OpenMenu(ply, menu, data)
    if not SERVER then return end
    Core.Push(ply, "ui.open", { menu = menu, data = data })
end

-- Holding +use fires PlayerUse every tick until release, so one press may
-- claim only once. KeyDown(IN_USE) is not reliable inside that tick and must
-- not clear the latch, so lifecycle.lua owns the latch through the
-- KeyPress/KeyRelease edges (which receive IN_* codes); KeyDown is only the
-- fallback that lets callers without E held (chat commands) through.
function Core.ClaimUse(ply)
    if not SERVER then return true end
    if not ply._LifeRPUseDown and not ply:KeyDown(IN_USE) then
        ply._LifeRPUseHeld = nil
        return true
    end
    if ply._LifeRPUseHeld then return false end
    ply._LifeRPUseHeld = true
    return true
end
