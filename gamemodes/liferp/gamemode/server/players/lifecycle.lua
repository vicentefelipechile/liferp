-- =========================================================================================================
-- LifeRP / server/players/lifecycle.lua
-- Spawn, death and disconnect hooks for the players category, plus the medical heal action.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Lifecycle = LifeRP.Core.Extend("players").To("lifecycle")
local Shared = Lifecycle.Category().Shared

local HEAL_RANGE = 150
local HEAL_AMOUNT = 25
local HEAL_COOLDOWN = 20

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function updateLastSeen(characterId)
    if not characterId then return end
    local ok, err, captured = Core.Diagnostics.Capture(function()
        Shared.Storage.Query("UPDATE liferp_characters SET last_seen = " .. Shared.now() .. " WHERE id = " .. Shared.Storage.Escape(characterId))
    end)
    if not ok then Core.Diagnostics.ReportCaptured("Players", "last_seen_failed", captured, "last-seen update raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "last-seen closure completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
end

local function dropOnDeath(ply)
    local session = Shared.getSession(ply)
    if not session or not session.characterId or session.deathHandled then return end
    session.deathHandled = true
    if not LifeRP.Config.Get("general.death_drop") then return end

    local inventory = Core.Service("Inventory")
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

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function heal(actor, targetPly)
    if not IsValid(actor) or not IsValid(targetPly) then
        return U.Err("invalid_target", "Invalid target.")
    end
    local session = Shared.getSession(actor)
    if not session or not session.characterId then
        return U.Err("no_character", "Select a character first.")
    end
    if not Shared.hasJobCapability(actor, "players.heal") then
        return U.Err("not_authorized", "Only medical jobs can heal.")
    end
    if not targetPly:Alive() then
        return U.Err("target_dead", "The target is not alive.")
    end
    if actor:GetPos():Distance(targetPly:GetPos()) > HEAL_RANGE then
        return U.Err("too_far", "The target is too far away.")
    end
    if Shared.now() < session.healReadyAt then
        return U.Err("cooldown", "You are not ready to heal yet.")
    end
    if targetPly:Health() >= targetPly:GetMaxHealth() then
        return U.Err("full_health", "The target is already at full health.")
    end

    session.healReadyAt = Shared.now() + HEAL_COOLDOWN
    targetPly:SetHealth(math.min(targetPly:GetMaxHealth(), targetPly:Health() + HEAL_AMOUNT))
    Core.Service("credits").EarnActivity(actor, "heal")
    Core.Notify(actor, "You healed " .. targetPly:Nick() .. ".", "success")
    Core.Notify(targetPly, actor:Nick() .. " healed you.", "success")
    return U.Ok(true)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Lifecycle.Api("Heal", heal)
Shared.Heal = heal

Lifecycle.Start(function()
    Lifecycle.Hook("PlayerInitialSpawn", function(ply)
        if not Shared.isPersistable(ply) then
            Core.Notify(ply, "This server requires a valid Steam account.", "error")
            return
        end
        Shared.ensureSession(ply)
        Lifecycle.TimerSimple(0.5, function()
            if IsValid(ply) then Shared.sendCharacters(ply, true) end
        end)
    end)

    Lifecycle.Hook("PlayerSpawn", function(ply)
        local session = Shared.ensureSession(ply)
        if session then session.deathHandled = false end
        if not session or not session.characterId then
            ply:StripWeapons()
            Lifecycle.TimerSimple(0.2, function()
                if IsValid(ply) then
                    local live = Shared.getSession(ply)
                    if not live or not live.characterId then ply:StripWeapons() end
                end
            end)
            return
        end
        Shared.applyCharacter(ply)
        Shared.sendState(ply)
    end)

    Lifecycle.Hook("PlayerDeath", function(ply)
        local session = Shared.getSession(ply)
        if not session then return end
        dropOnDeath(ply)
        local characterId = session.characterId
        local generation = session.generation
        local delay = LifeRP.Config.Get("players.death_respawn_delay")
        Lifecycle.TimerSimple(delay, function()
            if not IsValid(ply) then return end
            local current = Shared.getSession(ply)
            if not current or current.generation ~= generation or current.characterId ~= characterId then return end
            if not ply:Alive() then ply:Spawn() end
        end)
    end)

    Lifecycle.Hook("PlayerDisconnected", function(ply)
        local session = Shared.getSession(ply)
        if not session then return end
        updateLastSeen(session.characterId)
        local inventory = Core.Service("Inventory")
        local ok, err, captured = Core.Diagnostics.Capture(inventory.SessionCleanup, ply)
        if not ok then Core.Diagnostics.ReportCaptured("Players", "session_cleanup_failed", captured, "SessionCleanup raised: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "inventory.SessionCleanup(ply) completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
        local resetOk, _, resetCaptured = Core.Diagnostics.Capture(Shared.ResetCharacterOnLeave, session.characterId)
        if not resetOk then Core.Diagnostics.ReportCaptured("Players", "character_leave_reset_failed", resetCaptured, "ResetCharacterOnLeave raised: " .. Core.Diagnostics.ErrorText(resetCaptured.error), { expected = "Shared.ResetCharacterOnLeave(characterId) completes without raising", found = Core.Diagnostics.ErrorText(resetCaptured.error), error = captured.error }) end
        Shared.sessions[ply] = nil
    end)

    -- Shutdowns (kill/restart) may not run PlayerDisconnected; reset jobs here too.
    Lifecycle.Hook("ShutDown", function()
        for _, session in pairs(Shared.sessions) do
            if session.characterId then
                local ok, _, captured = Core.Diagnostics.Capture(Shared.ResetCharacterOnLeave, session.characterId)
                if not ok then Core.Diagnostics.ReportCaptured("Players", "character_leave_reset_failed", captured, "ResetCharacterOnLeave raised on shutdown: " .. Core.Diagnostics.ErrorText(captured.error), { expected = "Shared.ResetCharacterOnLeave(characterId) completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
            end
        end
    end)

    Lifecycle.Command("heal", "Heal a nearby player (medical jobs).", function(ply, args)
        local query = table.concat(args or {}, " ")
        local target, errorMessage = findPlayer(ply, query)
        if not target then
            Core.Notify(ply, errorMessage or "Player not found.", "error")
            return
        end
        local result = heal(ply, target)
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Lifecycle.Command("character", "Open the character menu.", function(ply)
        Core.OpenMenu(ply, "characters")
    end)
end)
