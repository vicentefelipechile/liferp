-- =========================================================================================================
-- LifeRP / server/credits/cases.lua
-- Credit cases: weighted server roll, drop grant and duplicate compensation in credits.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Cases = LifeRP.Core.Extend("credits").To("cases")
local Shared = Cases.Category().Shared

Cases.Requires("Storage", "Config", "Players")

local PERMANENT_KINDS = {
    playermodel = true, accessory = true, title = true, trail = true,
    death_sound = true, kill_card = true, finisher = true, weapon_skin = true, job = true,
    permanent_weapon = true,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function rollDrop(entry)
    local total = 0
    for _, drop in ipairs(entry.drops) do total = total + drop.weight end
    local roll = math.random(1, total)
    for _, drop in ipairs(entry.drops) do
        if roll <= drop.weight then return drop end
        roll = roll - drop.weight
    end
    return entry.drops[#entry.drops]
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function openCase(actor, entryId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        if not Shared.enabled() then Shared.throw("credits_disabled", "The credit shop is disabled.") end
        local existing = Shared.requestResult(requestId, "credits.caseOpen")
        if existing then return existing end

        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end

        local entry = Shared.entryById(entryId)
        if not entry or entry.kind ~= "case" then Shared.throw("case_not_found", "That case does not exist.") end

        local steamid = tostring(actor:SteamID64())
        local result
        Shared.Storage.Transaction(function()
            Shared.consumeOwnedTx(steamid, entry.id, 1)
            local drop = rollDrop(entry)
            local target = Shared.entryById(drop.entry_id)
            if not target then Shared.throw("entry_not_found", "A case drop is no longer available.") end

            local granted = {}
            local compensated = 0
            local balance = Shared.balanceOf(steamid)
            if PERMANENT_KINDS[target.kind] and Shared.ownedRow(steamid, target.id) then
                compensated = math.floor(Shared.finalPrice(target)
                    * LifeRP.Config.Get("credits.case_duplicate_refund_percent") / 100 + 0.5)
                if compensated > 0 then
                    balance, compensated = Shared.addCreditsTx(steamid, compensated,
                        "CaseDuplicate:" .. target.id, requestId .. "_comp", actor)
                end
                granted[#granted + 1] = {
                    entryId = target.id, kind = target.kind, quantity = 0,
                    compensated = compensated, skipped = compensated == 0,
                }
            else
                Shared.grantEntryTx(steamid, target, drop.quantity, granted)
                balance = Shared.balanceOf(steamid)
            end

            result = {
                caseId = entry.id,
                dropId = target.id,
                dropName = target.name,
                quantity = drop.quantity,
                compensated = compensated,
                balance = balance,
                granted = granted,
            }
            Shared.storeRequest(requestId, "credits.caseOpen", actor, result)
        end)

        for _, grant in ipairs(result.granted or {}) do
            if grant.kind == "permanent_weapon" and not grant.skipped then
                local players = Core.Service("Players")
                if IsValid(actor) and actor:Alive() and players and players.RefreshLoadout then players.RefreshLoadout(actor) end
                break
            end
        end
        Shared.SendState(actor)
        if result.compensated > 0 then
            Core.Notify(actor, string.format("You already own %s: +%d credits.", result.dropName, result.compensated), "warning")
        else
            Core.Notify(actor, string.format("Case opened: %s.", result.dropName), "success")
        end
        return U.Ok(result)
    end)
end

Shared.OpenCase = openCase

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Cases.Api("OpenCase", openCase)

Cases.Start(function()
    Cases.Action("credits.openCase", function(ply, data)
        return openCase(ply, data and data.entryId, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })
end)
