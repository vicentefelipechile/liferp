-- =========================================================================================================
-- LifeRP / server/economy/crafting/sessions.lua
-- Persistent craft sessions: start, status, claim and processing.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Sessions = LifeRP.Core.Extend("economy").To("crafting").To("sessions")
local Shared = Sessions.Category().Shared
local Crafting = Sessions.Parent().Service

Sessions.Requires("economy.crafting")

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function processCraftSessions()
    local snapshot = Crafting.LoadCraftSessions()
    if next(snapshot) == nil then return 0 end
    local timestamp = Shared.now()
    local players = Core.Service("Players")
    local inventory = Core.Service("Inventory")
    local changedIds = {}
    for characterId, session in pairs(snapshot) do
        if type(session) == "table" and session.status == Enums.CraftStatus.CRAFTING then
            local changed = false
            local ply = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(characterId) or nil
            local character = IsValid(ply) and players.GetCharacter and players.GetCharacter(ply) or nil
            local active = IsValid(ply) and ply:Alive() and character and not character.arrested
            if active and session.stationName ~= "hand" then
                local station = Crafting.FindCraftStationByName(session.stationName, game.GetMap())
                if not station or ply:GetPos():Distance(Vector(station.x, station.y, station.z)) > Crafting.CraftRange() then
                    active = false
                end
            end
            local paused = not active
            if session.paused ~= paused then
                session.paused = paused
                changed = true
            end
            if not paused then
                local lastTick = tonumber(session.lastTick) or timestamp
                local delta = math.max(0, timestamp - lastTick)
                if delta > 0 then
                    session.remaining = math.max(0, (tonumber(session.remaining) or 0) - delta)
                    changed = true
                end
            end
            session.lastTick = timestamp
            if (tonumber(session.remaining) or 0) <= 0 then
                local delivered, claimable = nil, false
                local ok = pcall(function()
                    Shared.Storage.Transaction(function()
                        local fresh = Crafting.LoadCraftSessions()
                        local current = fresh[characterId]
                        if type(current) ~= "table" or current.status ~= Enums.CraftStatus.CRAFTING then return end
                        local ids = inventory.DeliverCrafted(characterId, current.results)
                        fresh[characterId] = nil
                        Crafting.SaveCraftSessions(fresh)
                        delivered = ids
                    end)
                end)
                if not ok then
                    -- Output did not fit: keep the finished product claimable exactly once.
                    local fresh = Crafting.LoadCraftSessions()
                    local current = fresh[characterId]
                    if type(current) == "table" and current.status == Enums.CraftStatus.CRAFTING then
                        current.status = Enums.CraftStatus.CLAIMABLE
                        current.paused = true
                        current.remaining = 0
                        current.lastTick = timestamp
                        fresh[characterId] = current
                        Crafting.SaveCraftSessions(fresh)
                        claimable = true
                    end
                end
                if delivered then
                    if inventory.NotifyInventory then pcall(inventory.NotifyInventory, characterId) end
                    local p2 = players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(characterId)
                    if IsValid(p2) then
                        Core.Notify(p2, "Crafting completed: " .. tostring(session.recipeName) .. ".", "success")
                    end
                elseif claimable then
                    local p2 = players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(characterId)
                    if IsValid(p2) then
                        Core.Notify(p2, "Crafting completed, but your inventory is full. The product is claimable once you have space.", "warning")
                    end
                end
                changedIds[characterId] = true
            elseif changed then
                Shared.Storage.Transaction(function()
                    local fresh = Crafting.LoadCraftSessions()
                    local current = fresh[characterId]
                    if type(current) == "table" and current.status == Enums.CraftStatus.CRAFTING then
                        current.paused = session.paused
                        current.remaining = session.remaining
                        current.lastTick = session.lastTick
                        fresh[characterId] = current
                        Crafting.SaveCraftSessions(fresh)
                    end
                end)
                changedIds[characterId] = true
            end
        end
    end
    for characterId in pairs(changedIds) do Crafting.PushCraftState(characterId) end
    return 0
end

local function normalizeCraftSessionsOnStart()
    local sessions = Crafting.LoadCraftSessions()
    local changed = false
    for _, session in pairs(sessions) do
        if type(session) == "table" and session.status == Enums.CraftStatus.CRAFTING then
            session.paused = true
            session.lastTick = Shared.now()
            changed = true
        end
    end
    if changed then Crafting.SaveCraftSessions(sessions) end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function craftStart(actor, recipeId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(recipeId) ~= "string" or recipeId == "" then return U.Err("recipe_not_found", "Invalid recipe.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.craftStart")
        if existing then return existing end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local characterId = Shared.currentCharacter(actor)
        local map = game.GetMap()
        local recipe = Crafting.LoadCraftRecipes(map)[recipeId]
        if type(recipe) ~= "table" then Shared.throw("recipe_not_found", "That recipe does not exist on this map.") end
        if recipe.stationName ~= "hand" then
            local station = Crafting.FindCraftStationByName(recipe.stationName, map)
            if not station then Shared.throw("station_not_found", "The required crafting station is not placed on this map.") end
            local distance = actor:GetPos():Distance(Vector(station.x, station.y, station.z))
            if distance > Crafting.CraftRange() then
                Shared.throw("station_required", string.format("Move closer to the %s station (range %d).", recipe.stationName, Crafting.CraftRange()))
            end
        end
        local character = Core.Service("Players").GetCharacter(actor)
        if #(recipe.requirements or {}) > 0 then
            local allowed = false
            for _, jobId in ipairs(recipe.requirements) do
                if jobId == character.jobId then allowed = true; break end
            end
            if not allowed then Shared.throw("requirement_not_met", "Your current job does not meet the recipe requirements.") end
        end
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.CountItem or not inventory.ConsumeItem then
            Shared.throw("module_unavailable", "Inventory is unavailable.")
        end
        local session
        Shared.Storage.Transaction(function()
            local sessions = Crafting.LoadCraftSessions()
            local active = sessions[characterId]
            if type(active) == "table" then
                if active.status == Enums.CraftStatus.CLAIMABLE then Shared.throw("claim_pending", "Claim your finished craft before starting another.") end
                Shared.throw("already_crafting", "Finish or pause your current craft first.")
            end
            for _, ingredient in ipairs(recipe.ingredients) do
                if inventory.CountItem(characterId, ingredient.itemId) < ingredient.quantity then
                    Shared.throw("missing_materials", string.format("Missing %d x %s.",
                        ingredient.quantity, Crafting.CraftItemName(ingredient.itemId)))
                end
            end
            for _, ingredient in ipairs(recipe.ingredients) do
                inventory.ConsumeItem(characterId, ingredient.itemId, ingredient.quantity)
            end
            session = {
                characterId = characterId, recipeId = recipeId, recipeName = recipe.name,
                stationName = recipe.stationName, duration = recipe.duration, remaining = recipe.duration,
                status = Enums.CraftStatus.CRAFTING, paused = false, startedAt = Shared.now(), lastTick = Shared.now(),
                ingredients = U.Copy(recipe.ingredients), results = U.Copy(recipe.results),
                requirements = U.Copy(recipe.requirements or {}),
            }
            sessions[characterId] = session
            Crafting.SaveCraftSessions(sessions)
            Shared.storeRequest(requestId, "economy.craftStart", actor, characterId, Crafting.CraftPublicSession(session))
        end)
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.craftStart", recipeId, {
                characterId = characterId, duration = recipe.duration, station = recipe.stationName,
            })
        end
        if inventory.NotifyInventory then pcall(inventory.NotifyInventory, characterId) end
        Crafting.PushCraftState(characterId)
        Core.Notify(actor, string.format("Crafting started: %s (%ds).", recipe.name, recipe.duration), "success")
        return U.Ok(Crafting.CraftPublicSession(session))
    end)
end

local function craftStatus(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local players = Core.Service("Players")
    local characterId = players and players.GetCharacterId and players.GetCharacterId(actor) or nil
    if not characterId then return U.Err("no_character", "Select a character first.") end
    return U.Ok(Crafting.CraftPublicSession(Crafting.LoadCraftSessions()[characterId]))
end

local function craftClaim(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.craftClaim")
        if existing then return existing end
        local characterId = Shared.currentCharacter(actor)
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.DeliverCrafted then Shared.throw("module_unavailable", "Inventory is unavailable.") end
        local receipt
        local okErr, txError = pcall(function()
            Shared.Storage.Transaction(function()
                local sessions = Crafting.LoadCraftSessions()
                local session = sessions[characterId]
                if type(session) ~= "table" then Shared.throw("no_claim", "You have no craft to claim.") end
                if session.status ~= Enums.CraftStatus.CLAIMABLE then Shared.throw("not_claimable", "Your craft is not finished yet.") end
                local ids = inventory.DeliverCrafted(characterId, session.results)
                sessions[characterId] = nil
                Crafting.SaveCraftSessions(sessions)
                receipt = {
                    recipeId = session.recipeId, recipeName = session.recipeName,
                    items = ids, results = session.results, at = Shared.now(),
                }
                Shared.storeRequest(requestId, "economy.craftClaim", actor, characterId, receipt)
            end)
        end)
        if not okErr then
            if U.IsThrown(txError) then Shared.throw(txError.code, txError.message) end
            Shared.throw("craft_claim_failed", tostring(txError))
        end
        if inventory.NotifyInventory then pcall(inventory.NotifyInventory, characterId) end
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.craftClaim", receipt.recipeId, {
                characterId = characterId, items = receipt.items,
            })
        end
        Crafting.PushCraftState(characterId)
        Core.Notify(actor, "Crafted items claimed: " .. tostring(receipt.recipeName) .. ".", "success")
        return U.Ok(receipt)
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Sessions.Api("CraftStart", craftStart)
Sessions.Api("CraftStatus", craftStatus)
Sessions.Api("CraftClaim", craftClaim)

Sessions.Start(function()
    Sessions.Action("economy.craftStart", function(ply, data)
        return craftStart(ply, data and data.recipeId, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Sessions.Action("economy.craftStatus", function(ply)
        return craftStatus(ply)
    end, { rate = { max = 12, window = 10 } })

    Sessions.Action("economy.craftClaim", function(ply, data)
        return craftClaim(ply, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    normalizeCraftSessionsOnStart()
    Sessions.Timer(1, 0, function() processCraftSessions() end)
end)
