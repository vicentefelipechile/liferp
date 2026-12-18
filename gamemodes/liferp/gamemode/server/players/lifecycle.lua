-- =========================================================================================================
-- LifeRP / server/players/lifecycle.lua
-- Session lifecycle helpers: last-seen updates, death drops and player lookup.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Internal = LifeRP.Modules.Folder("players")
local PLAYERS = LifeRP.Modules.Table("players", "PLAYERS")

local function updateLastSeen(characterId)
    if not characterId then return end
    pcall(function()
        Internal.Storage.Query("UPDATE liferp_characters SET last_seen = " .. Internal.now() .. " WHERE id = " .. Internal.Storage.Escape(characterId))
    end)
end

local function dropOnDeath(ply)
    local session = Internal.getSession(ply)
    if not session or not session.characterId or session.deathHandled then return end
    session.deathHandled = true
    if not LifeRP.Config.Get("general.death_drop") then return end

    local inventory = Core.Service("Inventory")
    if inventory and inventory.DropAll then
        local ok, result = pcall(inventory.DropAll, ply, "death")
        if not ok or (type(result) == "table" and result.ok == false) then
            Core.Diagnostics.Report("Players", "death_drop_failed", tostring(ok and result.error and result.error.message or result))
            Core.Notify(ply, "Your inventory could not be dropped; it remains stored.", "error")
        elseif type(result) == "table" and result.data and (result.data.failed or 0) > 0 then
            Core.Notify(ply, "Some items could not be dropped. They remain stored or pending reconciliation.", "warning")
        end
        if ok and type(result) == "table" and result.data and (result.data.recovered or 0) > 0 then
            Core.Notify(ply, "World item capacity was reached. Some items were moved to recovery; contact an administrator.", "warning")
        end
    end
end

local function findPlayer(actor, query)
    query = string.lower(U.Trim(query or ""))
    if query == "" then return nil, "Write a player name." end
    local exact, partial = {}, {}
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            local nick = string.lower(ply:Nick())
            local character = string.lower(ply:GetNWString("LifeRP.Character", ""))
            if nick == query or character == query then
                exact[#exact + 1] = ply
            elseif nick:find(query, 1, true) or character:find(query, 1, true) then
                partial[#partial + 1] = ply
            end
        end
    end
    if #exact == 1 then return exact[1] end
    if #exact > 1 then return nil, "That name is ambiguous." end
    if #partial == 1 then return partial[1] end
    if #partial > 1 then return nil, "That name is ambiguous." end
    return nil, "Player not found."
end

function PLAYERS.Heal(actor, targetPly)
    if not IsValid(actor) or not IsValid(targetPly) then
        return U.Err("invalid_target", "Invalid target.")
    end
    local session = Internal.getSession(actor)
    if not session or not session.characterId then
        return U.Err("no_character", "Select a character first.")
    end
    if not Internal.hasJobCapability(actor, "players.heal") then
        return U.Err("not_authorized", "Only medical jobs can heal.")
    end
    if not targetPly:Alive() then
        return U.Err("target_dead", "The target is not alive.")
    end
    if actor:GetPos():Distance(targetPly:GetPos()) > Internal.HEAL_RANGE then
        return U.Err("too_far", "The target is too far away.")
    end
    if Internal.now() < session.healReadyAt then
        return U.Err("cooldown", "You are not ready to heal yet.")
    end
    if targetPly:Health() >= targetPly:GetMaxHealth() then
        return U.Err("full_health", "The target is already at full health.")
    end

    session.healReadyAt = Internal.now() + Internal.HEAL_COOLDOWN
    targetPly:SetHealth(math.min(targetPly:GetMaxHealth(), targetPly:Health() + Internal.HEAL_AMOUNT))
    Core.Notify(actor, "You healed " .. targetPly:Nick() .. ".", "success")
    Core.Notify(targetPly, actor:Nick() .. " healed you.", "success")
    return U.Ok(true)
end

LifeRP.Modules.Define("players", {
    updateLastSeen = updateLastSeen,
    dropOnDeath = dropOnDeath,
    findPlayer = findPlayer,
})

