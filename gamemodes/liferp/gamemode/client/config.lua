-- =========================================================================================================
-- LifeRP / client/config.lua
-- Read-only public configuration cache. Clients never publish or validate authority.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Schema = LifeRP.ConfigSchema

-- =========================================================================================================
-- Constants
-- =========================================================================================================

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
    for _, listener in pairs(listeners) do
        local ok, err = pcall(listener, state.revision)
        if not ok then Core.Diagnostics.Report("Config", "client_listener_failed", tostring(err)) end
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
-- Public API
-- =========================================================================================================

function CONFIG.Get(key)
    local value = U.GetPath(state.payload, key)
    if value == nil then
        value = U.GetPath(Schema.SanitizePublic(Schema.Defaults()), key)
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
-- Module
-- =========================================================================================================

LifeRP.Core.Module("Config", {
    version = "0.1.0",
    realm = Enums.Realm.CLIENT,
    api = { "Get", "GetPublic", "GetRevision", "OnChange" },
    rawApi = { "Get", "GetPublic", "GetRevision", "OnChange" },
    description = "Client cache for public configuration.",

    init = function(ctx)
        ctx.Api.Get = CONFIG.Get
        ctx.Api.GetPublic = CONFIG.GetPublic
        ctx.Api.GetRevision = CONFIG.GetRevision
        ctx.Api.OnChange = CONFIG.OnChange
    end,

    start = function(ctx)
        ctx.OnPush("config.sync", function(data) apply(data) end)

        local function request()
            Core.Request("config.public", {}, function(result)
                if result.ok then
                    apply(result.data)
                else
                    timer.Simple(5, request)
                end
            end)
        end
        request()
    end,
})
