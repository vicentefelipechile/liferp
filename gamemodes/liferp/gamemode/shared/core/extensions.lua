-- =========================================================================================================
-- LifeRP / shared/core/extensions.lua
-- Public extension registry for third-party LifeRP addons.
-- Addon scripts live under garrysmod/addons/<addon>/lua/liferp_addons/<extension>/{shared,server,client}/.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}
LifeRP.Extensions = LifeRP.Extensions or {}
LifeRP.UI = LifeRP.UI or {}

local Core = LifeRP.Core
local Extensions = LifeRP.Extensions
local UI = LifeRP.UI

local function registerModule(id, spec)
    if type(id) ~= "string" or id == "" then
        error("LifeRP.Extensions.Module requires a module id", 2)
    end
    if type(spec) ~= "table" then
        error("LifeRP.Extensions.Module requires a module spec table", 2)
    end
    LifeRP.Core.Module(id, spec)
    return LifeRP[id]
end

local function registerAction(name, handler, options)
    local entry, err = Core.RegisterAction(name, handler, options or {}, nil)
    if not entry then error("LifeRP.Extensions.Action failed: " .. tostring(err or name), 2) end
    return entry
end

local function registerCommand(name, help, handler, options)
    local entry, err = Core.RegisterCommand(name, help, handler, options or {}, nil)
    if not entry then error("LifeRP.Extensions.Command failed: " .. tostring(err or name), 2) end
    return entry
end

local function registerWorkPanel(kind, spec)
    if type(kind) ~= "string" or kind == "" then return false, "invalid_kind" end
    if type(spec) == "function" then spec = { build = spec } end
    if type(spec) ~= "table" or type(spec.build) ~= "function" then return false, "invalid_builder" end
    spec.kind = kind
    spec.title = tostring(spec.title or kind)
    UI.WorkPanels = UI.WorkPanels or {}
    UI.WorkPanels[kind] = spec
    return true
end

local function isWorkPanel(kind)
    return UI.WorkPanels ~= nil and UI.WorkPanels[kind] ~= nil
end

local function registerMenu(id, open)
    if type(id) ~= "string" or id == "" or type(open) ~= "function" then return false, "invalid_menu" end
    UI.Menus = UI.Menus or {}
    UI.Menus[id] = open
    return true
end

local function onReady(fn)
    if type(fn) ~= "function" then
        error("LifeRP.Extensions.Ready requires a function", 2)
    end
    if Core._booted then
        if Core._ensureDiagnosticsCompat then Core._ensureDiagnosticsCompat() end
        local ok, _, captured = Core.Diagnostics.Capture(fn)
        if not ok then
            Core.Diagnostics.ReportCaptured("Extensions", "ready_callback_failed", captured,
                "extension Ready callback raised: " .. Core.Diagnostics.ErrorText(captured.error), {
                    expected = "Ready callbacks registered after boot run without raising",
                    error = captured.error,
                })
        end
        return true
    end
    Extensions._readyCallbacks = Extensions._readyCallbacks or {}
    Extensions._readyCallbacks[#Extensions._readyCallbacks + 1] = fn
    return true
end

function Extensions._RunReady()
    local callbacks = Extensions._readyCallbacks or {}
    Extensions._readyCallbacks = {}
    for _, fn in ipairs(callbacks) do
        if Core._ensureDiagnosticsCompat then Core._ensureDiagnosticsCompat() end
        local ok, _, captured = Core.Diagnostics.Capture(fn)
        if not ok then
            Core.Diagnostics.ReportCaptured("Extensions", "ready_callback_failed", captured,
                "extension Ready callback raised: " .. Core.Diagnostics.ErrorText(captured.error), {
                    expected = "Ready callbacks run without raising once Core has booted",
                    error = captured.error,
                })
        end
    end
end

Extensions.Module = registerModule
Extensions.Action = registerAction
Extensions.Command = registerCommand
Extensions.Ready = onReady
Extensions.RegisterModule = registerModule
Extensions.RegisterAction = registerAction
Extensions.RegisterCommand = registerCommand
Extensions.OnReady = onReady

UI.WorkPanels = UI.WorkPanels or {}
UI.Menus = UI.Menus or {}
UI.RegisterWorkPanel = registerWorkPanel
UI.IsWorkPanel = isWorkPanel
UI.RegisterMenu = registerMenu
