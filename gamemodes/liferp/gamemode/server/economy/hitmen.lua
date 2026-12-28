-- =========================================================================================================
-- LifeRP / server/economy/hitmen.lua
-- Paid hit contracts: a customer hires a nearby hitman, the price is held in
-- escrow and paid only when the target actually dies to that hitman.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Hitmen = LifeRP.Core.Extend("economy").To("hitmen")
local Shared = Hitmen.Category().Shared

local MIN_PRICE = 200
local MAX_PRICE = 10000
local OFFER_RANGE = 400
local MIN_ACCEPT_DISTANCE = 100
local OFFER_TTL = 30
local CONTRACT_TTL = 600
local TARGET_COOLDOWN = 120
local CUSTOMER_COOLDOWN = 240

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

-- Hit offers, contracts and cooldowns are session-only (AGENTS.md §6.2).
local liveState = { offers = {}, contracts = {}, cooldowns = {} }

local function state()
    return liveState
end

local function saveState(value)
    liveState = value
end

local function findPlayer(query)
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

local function isHitman(ply)
    if not IsValid(ply) then return false end
    return Core.Service("Players").HasCapability(ply, "hitman.contracts") == true
end

local function cooldownsFor(value, characterId)
    value.cooldowns[characterId] = type(value.cooldowns[characterId]) == "table" and value.cooldowns[characterId] or {}
    return value.cooldowns[characterId]
end

local function notifyCharacter(characterId, message, kind)
    local ply = Core.Service("Players").GetPlayerByCharacterId(characterId)
    if IsValid(ply) then Core.Notify(ply, message, kind or "info") end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function offerContract(customer, args)
    local players = Core.Service("Players")
    local customerCharacter = players.GetCharacter(customer)
    if not customerCharacter then
        Core.Notify(customer, "Select a character first.", "error")
        return
    end
    if customerCharacter.arrested then
        Core.Notify(customer, "You cannot hire a hitman while arrested.", "error")
        return
    end

    local target, message = findPlayer(args[1])
    if not target then
        Core.Notify(customer, message or "Player not found.", "error")
        return
    end
    if target == customer then
        Core.Notify(customer, "You cannot hire a hitman on yourself.", "error")
        return
    end
    local targetCharacter = players.GetCharacter(target)
    if not targetCharacter then
        Core.Notify(customer, "The target has no active character.", "error")
        return
    end

    local price = U.ToInt(args[2], MIN_PRICE, MAX_PRICE)
    if not price then
        Core.Notify(customer, string.format("Usage: /contract <target> <price between %d and %d>", MIN_PRICE, MAX_PRICE), "warning")
        return
    end

    local value = state()
    local customerCooldowns = cooldownsFor(value, customerCharacter.id)
    if (customerCooldowns.customer or 0) > Shared.now() then
        Core.Notify(customer, "You must wait before hiring another hitman.", "warning")
        return
    end
    local targetCooldowns = cooldownsFor(value, targetCharacter.id)
    if (targetCooldowns.target or 0) > Shared.now() then
        Core.Notify(customer, "That player cannot be targeted right now.", "warning")
        return
    end

    local bestHitman, bestDistance = nil, nil
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply ~= customer and ply ~= target and ply:Alive() and isHitman(ply) then
            local distance = customer:GetPos():Distance(ply:GetPos())
            if distance <= OFFER_RANGE and (not bestDistance or distance < bestDistance) then
                local hitmanCharacter = players.GetCharacter(ply)
                if hitmanCharacter and not value.offers[hitmanCharacter.id] and not value.contracts[hitmanCharacter.id] then
                    bestHitman, bestDistance = ply, distance
                end
            end
        end
    end
    if not bestHitman then
        Core.Notify(customer, "No available hitman is nearby.", "warning")
        return
    end

    local hitmanCharacter = players.GetCharacter(bestHitman)
    value.offers[hitmanCharacter.id] = {
        customerId = customerCharacter.id,
        targetId = targetCharacter.id,
        targetName = target:Nick(),
        price = price,
        expiresAt = Shared.now() + OFFER_TTL,
    }
    saveState(value)
    Core.Notify(bestHitman, string.format("Contract offered: eliminate %s for $%d. Type /acceptcontract or /declinecontract (30 seconds).", target:Nick(), price), "warning")
    Core.Notify(customer, string.format("Offer sent to %s. Waiting for their answer.", bestHitman:Nick()), "success")
end

local function answerContract(ply, accept)
    local players = Core.Service("Players")
    local hitmanCharacter = players.GetCharacter(ply)
    if not hitmanCharacter then
        Core.Notify(ply, "Select a character first.", "error")
        return
    end
    local value = state()
    local offer = value.offers[hitmanCharacter.id]
    if not offer then
        Core.Notify(ply, "You have no contract offer.", "warning")
        return
    end
    value.offers[hitmanCharacter.id] = nil

    if not accept then
        saveState(value)
        notifyCharacter(offer.customerId, "Your hitman declined the contract.", "warning")
        Core.Notify(ply, "Contract declined.", "info")
        return
    end

    if offer.expiresAt <= Shared.now() then
        saveState(value)
        notifyCharacter(offer.customerId, "Your contract offer expired.", "warning")
        Core.Notify(ply, "That offer already expired.", "warning")
        return
    end

    local customerPly = players.GetPlayerByCharacterId(offer.customerId)
    if IsValid(customerPly) and customerPly:GetPos():Distance(ply:GetPos()) < MIN_ACCEPT_DISTANCE then
        saveState(value)
        Core.Notify(ply, "Move away from your customer before accepting.", "warning")
        notifyCharacter(offer.customerId, "The hitman is too close to you to accept.", "warning")
        return
    end

    local economy = Core.Service("Economy")
    local ok = pcall(economy.Debit, offer.customerId, offer.price, "Hit contract escrow", Shared.Storage.GenerateId("hit"), ply)
    if not ok then
        saveState(value)
        Core.Notify(ply, "The customer cannot afford the contract.", "error")
        notifyCharacter(offer.customerId, "Your contract was cancelled: insufficient funds.", "warning")
        return
    end

    value.contracts[hitmanCharacter.id] = {
        customerId = offer.customerId,
        targetId = offer.targetId,
        price = offer.price,
        createdAt = Shared.now(),
    }
    saveState(value)
    Core.Notify(ply, string.format("Contract accepted: eliminate %s for $%d.", offer.targetName, offer.price), "success")
    notifyCharacter(offer.customerId, "Your hitman accepted the contract.", "success")
end

local function tick()
    local value = state()
    local changed = false
    local now = Shared.now()

    for hitmanId, offer in pairs(value.offers) do
        if offer.expiresAt <= now then
            value.offers[hitmanId] = nil
            changed = true
            notifyCharacter(offer.customerId, "Your contract offer expired.", "warning")
        end
    end

    for hitmanId, contract in pairs(value.contracts) do
        if contract.createdAt + CONTRACT_TTL <= now then
            value.contracts[hitmanId] = nil
            changed = true
            local economy = Core.Service("Economy")
            pcall(economy.Credit, contract.customerId, contract.price, "Hit contract refund", Shared.Storage.GenerateId("hitrefund"), Core.Console)
            notifyCharacter(contract.customerId, "Your hit contract expired and was refunded.", "info")
            notifyCharacter(hitmanId, "Your hit contract expired.", "warning")
        end
    end

    if changed then saveState(value) end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Hitmen.Start(function()
    -- Refund any contract persisted under the old durable state, then drop it.
    local stored = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = 'hitmen.state'")
    if stored then
        local decoded = Shared.Storage.JsonDecode(stored.value, nil)
        if type(decoded) == "table" and type(decoded.contracts) == "table" then
            local economy = Core.Service("Economy")
            for _, contract in pairs(decoded.contracts) do
                if type(contract) == "table" and contract.customerId and contract.price then
                    pcall(economy.Credit, contract.customerId, contract.price, "Hit contract refund", Shared.Storage.GenerateId("hitrefund"), Core.Console)
                end
            end
        end
        Shared.Storage.Query("DELETE FROM liferp_meta WHERE key = 'hitmen.state'")
    end

    Hitmen.Timer(5, 0, tick)

    Hitmen.Command("contract", "Hire a nearby hitman. Usage: /contract <target> <price>", function(ply, args)
        offerContract(ply, args)
    end)

    Hitmen.Command("acceptcontract", "Accept the pending hit contract (hitman only).", function(ply)
        answerContract(ply, true)
    end)

    Hitmen.Command("declinecontract", "Decline the pending hit contract (hitman only).", function(ply)
        answerContract(ply, false)
    end)

    hook.Add("PlayerDeath", "LifeRP_HitmenPayout", function(victim, inflictor, attacker)
        if not IsValid(attacker) or not attacker:IsPlayer() or not IsValid(victim) or not victim:IsPlayer() then return end
        local players = Core.Service("Players")
        local attackerCharacter = players.GetCharacter(attacker)
        local victimCharacter = players.GetCharacter(victim)
        if not attackerCharacter or not victimCharacter then return end

        local value = state()
        local contract = value.contracts[attackerCharacter.id]
        if not contract or contract.targetId ~= victimCharacter.id then return end

        value.contracts[attackerCharacter.id] = nil
        cooldownsFor(value, victimCharacter.id).target = Shared.now() + TARGET_COOLDOWN
        cooldownsFor(value, contract.customerId).customer = Shared.now() + CUSTOMER_COOLDOWN
        saveState(value)

        local economy = Core.Service("Economy")
        local ok = pcall(economy.Credit, attackerCharacter.id, contract.price, "Hit contract completed", Shared.Storage.GenerateId("hitpay"), Core.Console)
        if ok then
            Core.Notify(attacker, string.format("Contract completed: earned $%d.", contract.price), "success")
        end
        notifyCharacter(contract.customerId, "Your hit contract was fulfilled.", "success")
    end)
end)
