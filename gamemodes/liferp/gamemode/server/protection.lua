-- =========================================================================================================
-- LifeRP / server/protection.lua
-- Protection category root: shared prop ownership state, limits and config helpers.
-- Child (protection.ownership) implements tracking, construction checks and hooks via its own handle.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Protection = LifeRP.Core.Extend("protection")
local Shared = Protection.Shared

Protection.Requires("Storage", "Config", "Players", "Properties", "Dimensions")

Shared.owned = Shared.owned or {}
Shared.pickupOrigins = Shared.pickupOrigins or {}
Shared.pendingCleanup = Shared.pendingCleanup or {}
Shared.lastNotice = Shared.lastNotice or {}
Shared.allowedTools = Shared.allowedTools or {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function configEnabled()
    return LifeRP.Config.Get("protection.enabled") == true
end

local function steamidOf(ply)
    return IsValid(ply) and ply:SteamID64() or nil
end

local function ownershipLimit()
    return tonumber(LifeRP.Config.Get("protection.max_props")) or 40
end

local function globalLimit()
    return tonumber(LifeRP.Config.Get("protection.max_props_global")) or 200
end

local function graceSeconds()
    local value = tonumber(LifeRP.Config.Get("protection.disconnect_grace_seconds"))
    if value == nil then value = 120 end
    return math.max(0, value)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

Shared.configEnabled = configEnabled
Shared.steamidOf = steamidOf
Shared.ownershipLimit = ownershipLimit
Shared.OwnershipLimit = ownershipLimit
Shared.globalLimit = globalLimit
Shared.GlobalLimit = globalLimit
Shared.graceSeconds = graceSeconds

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Protection.RawApi("CanInteract")
Protection.RawApi("GetOwner")
Protection.RawApi("SendState")

Protection.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
    if Shared.refreshTools then Shared.refreshTools() end
    local configService = ctx.Service("Config")
    if configService and configService.OnChange then
        configService.OnChange("Protection", function()
            if Shared.refreshTools then Shared.refreshTools() end
        end)
        ctx.OnCleanup(function()
            local live = Core.Service("Config")
            if live and live.OnChange then live.OnChange("Protection", nil) end
        end)
    end
end)

Protection.Health(function()
    return { tracked = U.Count(Shared.owned) }
end)
