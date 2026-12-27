-- =========================================================================================================
-- LifeRP / client/config.lua
-- Read-only public configuration cache. Clients never publish or validate authority.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Schema = LifeRP.ConfigSchema

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Config = LifeRP.Core.Extend("config")
local Shared = Config.Shared

local CONFIG = {}
local state = {
    revision = 0,
    payload = Schema.SanitizePublic(Schema.Defaults()),
}
local listeners = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function notifyListeners()
    for ownerId, listener in pairs(listeners) do
        local ok, _, captured = Core.Diagnostics.Capture(listener, state.revision)
        if not ok then
            Core.Diagnostics.ReportCaptured("Config", "client_listener_failed", captured,
                "client config listener " .. tostring(ownerId) .. " raised: " .. Core.Diagnostics.ErrorText(captured.error), {
                    owner = ownerId,
                    revision = state.revision,
                    expected = "client config listeners refresh from the new revision without raising",
                    found = Core.Diagnostics.ErrorText(captured.error),
                    error = captured.error,
                })
        end
    end
end

local function apply(data)
    if type(data) ~= "table" or type(data.payload) ~= "table" then return end
    local revision = tonumber(data.revision)
    if revision and revision < state.revision then return end
    state.payload = U.Copy(data.payload)
    state.revision = revision or state.revision
    notifyListeners()
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function CONFIG.Get(key)
    local value = U.GetPath(state.payload, key)
    if value == nil then
        value = U.GetPath(Schema.SanitizePublic(Schema.Defaults()), key)
    end
    if value == nil then
        value = U.GetPath(Schema.Defaults(), key)
    end
    if value == nil and Core.Diagnostics then
        Core.Diagnostics.Report("Config", "unknown_key",
            "Config.Get(" .. tostring(key) .. ") returned nil on the client: key is missing from the public payload and from public schema defaults", {
                key = key,
                location = { source = "config:" .. tostring(key), line = 0 },
                expected = "every client Config.Get key is public in schema entries and has a value in Defaults()",
                found = "nil",
                help = "mark the entry public in shared/schema/entries.lua and add it to shared/schema/defaults.lua, or fix the caller",
            })
    end
    if type(value) == "table" then return U.Copy(value) end
    return value
end

function CONFIG.GetPublic()
    return U.Copy(state.payload)
end

function CONFIG.GetRevision()
    return state.revision
end

function CONFIG.OnChange(ownerId, fn)
    if type(ownerId) ~= "string" then return false end
    if fn == nil then
        listeners[ownerId] = nil
        return true
    end
    if type(fn) ~= "function" then return false end
    listeners[ownerId] = fn
    return true
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Config.RawApi("Get")
Config.Api("Get", CONFIG.Get)
Config.RawApi("GetPublic")
Config.Api("GetPublic", CONFIG.GetPublic)
Config.RawApi("GetRevision")
Config.Api("GetRevision", CONFIG.GetRevision)
Config.RawApi("OnChange")
Config.Api("OnChange", CONFIG.OnChange)

Config.Init(function(ctx)
    ctx.SetService(CONFIG)
end)

Config.Start(function(ctx)
    Config.OnPush("config.sync", function(data) apply(data) end)

    local function request()
        Core.Request("config.public", {}, function(result)
            if result.ok then
                apply(result.data)
            else
                Config.TimerSimple(5, request)
            end
        end)
    end
    request()
end)
