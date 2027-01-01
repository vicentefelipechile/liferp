-- =========================================================================================================
-- Live News / lua/liferp_addons/live_news/server/integration.lua
-- LifeRP profiles: Live News admin permissions use LifeRP admin groups and the admin job.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local MANAGE_FLAG = "LiveNews.CanManage"
local REFRESH_INTERVAL = 5

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function canManage(ply)
    if LifeRP.Admin.Can(ply, Enums.Privilege.CONFIG_EDIT) then return true end
    local character = Core.Service("Players").GetCharacter(ply)
    return character ~= nil and Core.Service("categories").IsAdminJobId(character.jobId)
end

local function refreshPlayer(ply)
    if not IsValid(ply) then return end
    local allowed = canManage(ply)
    if ply:GetNWBool(MANAGE_FLAG, false) ~= allowed then
        ply:SetNWBool(MANAGE_FLAG, allowed)
    end
end

local function refreshAllPlayers()
    for _, ply in ipairs(player.GetAll()) do
        refreshPlayer(ply)
    end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

LifeRP.Extensions.Ready(function()
    hook.Add("PlayerInitialSpawn", "LiveNews.Permissions", function(ply)
        timer.Simple(0, function() refreshPlayer(ply) end)
    end)
    hook.Add("PlayerSpawn", "LiveNews.Permissions", function(ply)
        timer.Simple(0, function() refreshPlayer(ply) end)
    end)
    timer.Create("LiveNews.PermissionsRefresh", REFRESH_INTERVAL, 0, refreshAllPlayers)
    refreshAllPlayers()
end)
