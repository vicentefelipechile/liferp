-- =========================================================================================================
-- LifeRP / server/economy/stats.lua
-- Aggregate economy figures for the F4 dashboard: total money and the richest character.
-- =========================================================================================================
-- =========================================================================================================
-- Imports
-- =========================================================================================================
local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================
local Stats = LifeRP.Core.Extend("economy").To("stats")
local Shared = Stats.Category().Shared

Stats.Requires("Storage")

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
local function dashboardStats(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local total = tonumber(Shared.Storage.Scalar(
        "SELECT COALESCE(SUM(balance + bank), 0) AS total FROM liferp_accounts")) or 0
    local row = Shared.Storage.Row(
        "SELECT c.name AS name, c.steamid AS steamid, (a.balance + a.bank) AS amount "
        .. "FROM liferp_accounts a JOIN liferp_characters c ON c.id = a.character_id "
        .. "ORDER BY amount DESC LIMIT 1")
    local richestModel = nil
    if row then
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) and tostring(ply:SteamID64()) == row.steamid then
                richestModel = ply:GetModel()
                break
            end
        end
    end
    return U.Ok({
        totalMoney = total,
        richestName = row and row.name or nil,
        richestAmount = row and tonumber(row.amount) or 0,
        richestSteamId = row and row.steamid or nil,
        richestModel = richestModel,
    })
end

Shared.DashboardStats = dashboardStats

-- =========================================================================================================
-- Registration
-- =========================================================================================================
Stats.Api("DashboardStats", dashboardStats)

Stats.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Stats.Start(function()
    Stats.Action("economy.dashboard", function(ply)
        return dashboardStats(ply)
    end, { rate = { max = 6, window = 10 } })
end)
