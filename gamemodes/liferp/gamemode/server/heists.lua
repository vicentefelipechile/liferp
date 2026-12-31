-- =========================================================================================================
-- LifeRP / server/heists.lua
-- Bank vaults, washers, raid flow, dirty bags and wash payouts.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Heists = LifeRP.Core.Extend("heists")
local Shared = Heists.Shared

Heists.Requires("Storage", "Config", "Players", "Inventory", "Economy")

local BAG_ITEM = "dirty_money_bag"
local USE_RANGE = 140
local TICK_SECONDS = 1
local FALLBACK_VAULT_MODEL = "models/props_c17/FurnitureDrawer001a.mdl"
local FALLBACK_WASHER_MODEL = "models/Humans/Group01/male_07.mdl"
local ALARM_SOUND = "ambient/alarms/alarm1.wav"

Shared.raids = Shared.raids or {}
Shared.wanted = Shared.wanted or {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function now()
    return os.time()
end

local function cfg(key, fallback)
    local value = LifeRP.Config.Get("heists." .. key)
    if value == nil then return fallback end
    return value
end

local function enabled()
    return cfg("enabled", true) ~= false
end

local function sitesKey(map)
    return "heist_sites:" .. tostring(map)
end

local function bagsKey()
    return "heist_bags"
end

local function loadSites(map)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(sitesKey(map)))
    local sites = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(sites) ~= "table" then sites = {} end
    sites.vaults = type(sites.vaults) == "table" and sites.vaults or {}
    sites.washers = type(sites.washers) == "table" and sites.washers or {}
    return sites
end

local function saveSites(map, sites)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(sitesKey(map)) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(sites)) .. ")")
end

local function loadBags()
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(bagsKey()))
    local bags = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(bags) ~= "table" then bags = {} end
    return bags
end

local function saveBags(bags)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(bagsKey()) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(bags)) .. ")")
end

local function newId(prefix, map, x, y, z)
    return prefix .. "_" .. util.SHA1(string.format("%s|%.2f|%.2f|%.2f|%d|%d", map, x, y, z, now(), math.random(1, 1000000000))):sub(1, 16)
end

local function aimPosition(actor)
    local trace = actor:GetEyeTrace()
    if trace and trace.Hit and trace.HitPos:Distance(actor:GetPos()) <= 600 then
        return trace.HitPos.x, trace.HitPos.y, trace.HitPos.z + 2
    end
    local position = actor:GetPos() + actor:GetAimVector() * 64
    return position.x, position.y, position.z
end

local function validModel(path, fallback)
    if type(path) == "string" and path ~= "" and util.IsValidModel(path) then return path end
    return fallback
end

local function characterOf(ply)
    local players = Core.Service("Players")
    return players.GetCharacter(ply)
end

local function hasCap(ply, capability)
    local players = Core.Service("Players")
    return players.HasCapability(ply, capability)
end

local function isPolice(ply)
    return hasCap(ply, "police.arrest")
end

local function isCriminal(ply)
    return hasCap(ply, "heists.rob")
end

local function policeOnline()
    local count = 0
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:Alive() and isPolice(ply) then count = count + 1 end
    end
    return count
end

local function distTo(ply, site)
    return ply:GetPos():Distance(Vector(tonumber(site.x) or 0, tonumber(site.y) or 0, tonumber(site.z) or 0))
end

local function nearestSite(ply, group, range)
    local sites = loadSites(game.GetMap())
    local best, bestDist
    for id, site in pairs(sites[group] or {}) do
        if type(site) == "table" then
            site.id = site.id or id
            local distance = distTo(ply, site)
            if distance <= range and (not bestDist or distance < bestDist) then
                best, bestDist = site, distance
            end
        end
    end
    return best
end

local function rechargeVault(vault, timestamp)
    vault.cash = math.max(0, math.floor(tonumber(vault.cash) or 0))
    vault.updatedAt = tonumber(vault.updatedAt) or timestamp
    local cap = math.max(1, math.floor(tonumber(cfg("vault_max", 50000)) or 50000))
    local amount = math.max(0, math.floor(tonumber(cfg("recharge_amount", 250)) or 250))
    local interval = math.max(5, math.floor(tonumber(cfg("recharge_interval", 60)) or 60))
    if vault.cash >= cap then
        vault.cash = cap
        vault.updatedAt = timestamp
        return false
    end
    if timestamp < vault.updatedAt + interval then return false end
    local steps = math.floor((timestamp - vault.updatedAt) / interval)
    if steps <= 0 or amount <= 0 then return false end
    vault.cash = math.min(cap, vault.cash + steps * amount)
    vault.updatedAt = vault.updatedAt + steps * interval
    return true
end

local function refreshVaultCash(map)
    local sites = loadSites(map)
    local timestamp = now()
    local changed = false
    for _, vault in pairs(sites.vaults) do
        if type(vault) == "table" and not Shared.raids[vault.id] then
            if rechargeVault(vault, timestamp) then changed = true end
        end
    end
    if changed then saveSites(map, sites) end
    return sites
end

local function resetVaultCashOnStart()
    -- Vault cash resets to its configured base at boot and never accrues
    -- while the server is down (AGENTS.md §6.2).
    local map = game.GetMap()
    local sites = loadSites(map)
    local timestamp = now()
    local base = math.max(0, math.floor(tonumber(cfg("vault_start", 5000)) or 5000))
    local changed = false
    for _, vault in pairs(sites.vaults) do
        if type(vault) == "table" then
            vault.cash = base
            vault.updatedAt = timestamp
            changed = true
        end
    end
    if changed then saveSites(map, sites) end
end

local function removeSiteEntities()
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and (ent.LifeRPHeistVaultId or ent.LifeRPHeistWasherId) then
            ent:Remove()
        end
    end
end

local function spawnSites()
    removeSiteEntities()
    local map = game.GetMap()
    local sites = refreshVaultCash(map)
    local vaultModel = validModel(cfg("vault_model", FALLBACK_VAULT_MODEL), FALLBACK_VAULT_MODEL)
    local washerModel = validModel(cfg("washer_model", FALLBACK_WASHER_MODEL), FALLBACK_WASHER_MODEL)
    for id, vault in pairs(sites.vaults) do
        if type(vault) == "table" then
            local ent = ents.Create("prop_dynamic")
            if IsValid(ent) then
                ent:SetModel(vaultModel)
                ent:SetPos(Vector(tonumber(vault.x) or 0, tonumber(vault.y) or 0, tonumber(vault.z) or 0))
                ent:Spawn()
                ent:SetSolid(SOLID_BBOX)
                ent:SetMoveType(MOVETYPE_NONE)
                ent:SetUseType(SIMPLE_USE)
                ent.LifeRPHeistVaultId = vault.id or id
                ent:SetNWString("LifeRP.HeistVault", vault.id or id)
                ent:SetNWInt("LifeRP.HeistCash", math.floor(tonumber(vault.cash) or 0))
            end
        end
    end
    for id, washer in pairs(sites.washers) do
        if type(washer) == "table" then
            local ent = ents.Create("prop_dynamic")
            if IsValid(ent) then
                ent:SetModel(washerModel)
                ent:SetPos(Vector(tonumber(washer.x) or 0, tonumber(washer.y) or 0, tonumber(washer.z) or 0))
                ent:Spawn()
                ent:SetSolid(SOLID_BBOX)
                ent:SetMoveType(MOVETYPE_NONE)
                ent:SetUseType(SIMPLE_USE)
                ent.LifeRPHeistWasherId = washer.id or id
                ent:SetNWString("LifeRP.HeistWasher", washer.id or id)
            end
        end
    end
end

local function vaultEntity(vaultId)
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and ent.LifeRPHeistVaultId == vaultId then return ent end
    end
    return nil
end

local function syncVaultCash(vault)
    local ent = vaultEntity(vault.id)
    if IsValid(ent) then ent:SetNWInt("LifeRP.HeistCash", math.floor(tonumber(vault.cash) or 0)) end
end

local function publicState()
    local map = game.GetMap()
    local sites = refreshVaultCash(map)
    local vaults, washers, raids = {}, {}, {}
    for id, vault in pairs(sites.vaults) do
        if type(vault) == "table" then
            vaults[#vaults + 1] = {
                id = vault.id or id, cash = math.floor(tonumber(vault.cash) or 0),
                x = tonumber(vault.x) or 0, y = tonumber(vault.y) or 0, z = tonumber(vault.z) or 0,
            }
        end
    end
    for id, washer in pairs(sites.washers) do
        if type(washer) == "table" then
            washers[#washers + 1] = {
                id = washer.id or id,
                x = tonumber(washer.x) or 0, y = tonumber(washer.y) or 0, z = tonumber(washer.z) or 0,
            }
        end
    end
    local players = Core.Service("Players")
    for vaultId, raid in pairs(Shared.raids) do
        local robbers = {}
        for memberPly in pairs(raid.members or {}) do
            if IsValid(memberPly) then
                local ch = players and players.GetCharacter(memberPly)
                robbers[#robbers + 1] = ch and ch.name or memberPly:Nick()
            end
        end
        table.sort(robbers)
        raids[#raids + 1] = {
            vaultId = vaultId, phase = raid.phase, endsAt = raid.endsAt, haloUntil = raid.haloUntil,
            x = raid.x, y = raid.y, z = raid.z, radius = raid.radius,
            remaining = math.max(0, (tonumber(raid.endsAt) or 0) - CurTime()),
            duration = tonumber(raid.duration) or 0,
            cash = math.floor(tonumber(raid.cash) or 0),
            robbers = robbers,
        }
    end
    local wanted = {}
    local timestamp = now()
    for characterId, untilAt in pairs(Shared.wanted) do
        if tonumber(untilAt) and untilAt > timestamp then
            wanted[#wanted + 1] = { characterId = characterId, untilAt = untilAt }
        else
            Shared.wanted[characterId] = nil
        end
    end
    return {
        map = map, vaults = vaults, washers = washers, raids = raids, wanted = wanted, serverTime = timestamp,
        vaultMax = math.max(1, math.floor(tonumber(cfg("vault_max", 50000)) or 50000)),
        vaultMin = math.max(0, math.floor(tonumber(cfg("vault_min", 1000)) or 1000)),
        washPercent = math.max(1, math.min(100, math.floor(tonumber(cfg("wash_percent", 100)) or 100))),
    }
end

local function pushState()
    Core.PushAll("heists.state", publicState())
end

local function notifyPolice(message)
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and isPolice(ply) then Core.Notify(ply, message, "warning") end
    end
end

local function raidByPlayer(ply)
    for vaultId, raid in pairs(Shared.raids) do
        if raid.members[ply] then return vaultId, raid end
    end
    return nil
end

local function livingMembers(raid)
    local list = {}
    for ply, member in pairs(raid.members) do
        if IsValid(ply) and ply:Alive() and member.active then list[#list + 1] = ply end
    end
    return list
end

local function cancelRaid(vaultId, reason)
    local raid = Shared.raids[vaultId]
    if not raid then return end
    Shared.raids[vaultId] = nil
    local ent = vaultEntity(vaultId)
    if IsValid(ent) then ent:StopSound(ALARM_SOUND) end
    for ply in pairs(raid.members) do
        if IsValid(ply) then Core.Notify(ply, reason or "The heist was cancelled.", "warning") end
    end
    notifyPolice("The bank heist was cancelled.")
    pushState()
end

local function listCharacterBags(characterId)
    local rows = Shared.Storage.Query("SELECT id FROM liferp_items WHERE character_id = "
        .. Shared.Storage.Escape(characterId) .. " AND definition_id = " .. Shared.Storage.Escape(BAG_ITEM)
        .. " AND location IN ('grid', 'equipment')") or {}
    local bags = loadBags()
    local list = {}
    for _, row in ipairs(rows) do
        local info = bags[row.id]
        if type(info) == "table" then
            list[#list + 1] = { id = row.id, amount = math.floor(tonumber(info.amount) or 0), vaultId = info.vaultId }
        end
    end
    return list
end

local function creditVault(vaultId, amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return end
    local map = game.GetMap()
    local sites = loadSites(map)
    local vault = sites.vaults[vaultId]
    if type(vault) ~= "table" then
        local firstId, first
        for id, candidate in pairs(sites.vaults) do
            firstId, first = id, candidate
            break
        end
        vault = first
        vaultId = firstId
    end
    if type(vault) ~= "table" then return end
    local cap = math.max(1, math.floor(tonumber(cfg("vault_max", 50000)) or 50000))
    vault.cash = math.min(cap, math.floor(tonumber(vault.cash) or 0) + amount)
    vault.updatedAt = now()
    sites.vaults[vaultId] = vault
    saveSites(map, sites)
    syncVaultCash(vault)
end

local function clearBagRecord(instanceId)
    local bags = loadBags()
    if bags[instanceId] ~= nil then
        bags[instanceId] = nil
        saveBags(bags)
    end
end

local function seizeBags(ply, characterId, returnToVault)
    local inventory = Core.Service("Inventory")
    local held = listCharacterBags(characterId)
    if #held == 0 then return 0 end
    local total = 0
    for _, bag in ipairs(held) do
        total = total + bag.amount
        if returnToVault then creditVault(bag.vaultId, bag.amount) end
        clearBagRecord(bag.id)
    end
    local count = inventory.CountItem(characterId, BAG_ITEM)
    if count > 0 then
        local consumed, consumeError = pcall(inventory.ConsumeItem, characterId, BAG_ITEM, count)
        if not consumed then
            Core.Diagnostics.Report("Heists", "bag_consume_failed", tostring(consumeError))
        end
    end
    if IsValid(ply) then
        if returnToVault then
            Core.Notify(ply, "Dirty money returned to the bank.", "success")
        end
    end
    pushState()
    return total
end

local function markWanted(characterId)
    Shared.wanted[characterId] = now() + math.max(30, math.floor(tonumber(cfg("wanted_seconds", 600)) or 600))
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function placeSite(actor, kind)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to place heist sites.")
    end
    local x, y, z = aimPosition(actor)
    local map = game.GetMap()
    local sites = loadSites(map)
    local id = newId(kind, map, x, y, z)
    if kind == "vault" then
        sites.vaults[id] = {
            id = id, cash = math.max(0, math.floor(tonumber(cfg("vault_start", 5000)) or 5000)),
            x = x, y = y, z = z, updatedAt = now(),
        }
    else
        sites.washers[id] = { id = id, x = x, y = y, z = z }
    end
    saveSites(map, sites)
    LifeRP.Admin.Audit(actor, "heists.place", id, { kind = kind, map = map })
    spawnSites()
    pushState()
    return U.Ok({ id = id, kind = kind, x = x, y = y, z = z })
end

local function removeAimedSite(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to remove heist sites.")
    end
    local trace = actor:GetEyeTrace()
    local ent = trace and trace.Entity
    if not IsValid(ent) then return U.Err("no_target", "Look at a vault or washer.") end
    local map = game.GetMap()
    local sites = loadSites(map)
    local removed
    if ent.LifeRPHeistVaultId then
        if Shared.raids[ent.LifeRPHeistVaultId] then
            return U.Err("heist_active", "Cancel or finish the heist before removing this vault.")
        end
        sites.vaults[ent.LifeRPHeistVaultId] = nil
        removed = ent.LifeRPHeistVaultId
    elseif ent.LifeRPHeistWasherId then
        sites.washers[ent.LifeRPHeistWasherId] = nil
        removed = ent.LifeRPHeistWasherId
    else
        return U.Err("no_target", "Look at a vault or washer.")
    end
    saveSites(map, sites)
    LifeRP.Admin.Audit(actor, "heists.remove", removed, { map = map })
    spawnSites()
    pushState()
    return U.Ok({ removed = removed })
end

local function startOrJoin(ply, vaultId)
    if not enabled() then return U.Err("disabled", "Heists are disabled.") end
    if not IsValid(ply) or not ply:Alive() then return U.Err("dead", "Wait until you respawn.") end
    local character = characterOf(ply)
    if not character then return U.Err("no_character", "Select a character first.") end
    if character.arrested then return U.Err("arrested", "You cannot rob while arrested.") end
    if not isCriminal(ply) then return U.Err("not_criminal", "Only criminal jobs can rob the bank.") end
    local currentId = raidByPlayer(ply)
    if currentId and currentId ~= vaultId then return U.Err("already_in_heist", "You are already in another heist.") end
    local map = game.GetMap()
    local sites = refreshVaultCash(map)
    local vault = sites.vaults[vaultId]
    if type(vault) ~= "table" then return U.Err("vault_not_found", "That vault does not exist.") end
    vault.id = vault.id or vaultId
    if distTo(ply, vault) > USE_RANGE then return U.Err("too_far", "Move closer to the vault.") end
    local raid = Shared.raids[vaultId]
    if raid then
        if raid.phase ~= "join" then return U.Err("heist_started", "This heist already started.") end
        raid.members[ply] = { characterId = character.id, active = true }
        Core.Notify(ply, "You joined the bank heist.", "success")
        pushState()
        return U.Ok({ vaultId = vaultId, phase = raid.phase })
    end
    local minCash = math.max(0, math.floor(tonumber(cfg("vault_min", 1000)) or 1000))
    if (tonumber(vault.cash) or 0) < minCash then
        return U.Err("vault_empty", "The vault does not have enough cash yet.")
    end
    local needed = math.max(0, math.floor(tonumber(cfg("min_police", 3)) or 3))
    if policeOnline() < needed then
        return U.Err("not_enough_police", "Not enough police are online to start a heist.")
    end
    local joinSeconds = math.max(5, math.floor(tonumber(cfg("join_seconds", 30)) or 30))
    Shared.raids[vaultId] = {
        phase = "join",
        vaultId = vaultId,
        cash = math.floor(tonumber(vault.cash) or 0),
        x = tonumber(vault.x) or 0, y = tonumber(vault.y) or 0, z = tonumber(vault.z) or 0,
        radius = math.max(80, math.floor(tonumber(cfg("radius", 400)) or 400)),
        endsAt = CurTime() + joinSeconds,
        duration = joinSeconds,
        haloUntil = 0,
        members = { [ply] = { characterId = character.id, active = true } },
    }
    Core.Notify(ply, "Heist started. Wait for others to join.", "success")
    pushState()
    return U.Ok({ vaultId = vaultId, phase = "join" })
end

local function beginHold(vaultId, raid)
    local needed = math.max(0, math.floor(tonumber(cfg("min_police", 3)) or 3))
    if policeOnline() < needed then
        cancelRaid(vaultId, "Not enough police stayed online.")
        return
    end
    if #livingMembers(raid) == 0 then
        cancelRaid(vaultId, "Nobody stayed to rob the bank.")
        return
    end
    local duration = math.max(30, math.floor(tonumber(cfg("duration_seconds", 300)) or 300))
    raid.phase = "hold"
    raid.endsAt = CurTime() + duration
    raid.duration = duration
    raid.haloUntil = CurTime() + math.max(5, math.floor(tonumber(cfg("halo_seconds", 45)) or 45))
    local ent = vaultEntity(vaultId)
    if IsValid(ent) then ent:EmitSound(ALARM_SOUND, 90, 100) end
    notifyPolice("Bank alarm: a heist is in progress.")
    Core.PushAll("heists.alert", {
        vaultId = vaultId, x = raid.x, y = raid.y, z = raid.z,
        haloUntil = raid.haloUntil, endsAt = raid.endsAt, radius = raid.radius,
    })
    for ply in pairs(raid.members) do
        if IsValid(ply) then Core.Notify(ply, "Stay inside the marked area until the vault opens.", "warning") end
    end
    pushState()
end

local function payout(vaultId, raid)
    local winners = livingMembers(raid)
    if #winners == 0 then
        cancelRaid(vaultId, "The crew was wiped out.")
        return
    end
    local inventory = Core.Service("Inventory")
    local share = math.floor((tonumber(raid.cash) or 0) / #winners)
    if share <= 0 then
        cancelRaid(vaultId, "The vault had nothing to split.")
        return
    end
    local paid = 0
    local paidPlayers = {}
    local unpaidPlayers = {}
    local eligible = {}
    for _, ply in ipairs(winners) do
        local character = characterOf(ply)
        if character then
            local okSpace = inventory.CanDeliver(character.id, BAG_ITEM, 1)
            if okSpace then
                eligible[#eligible + 1] = { ply = ply, characterId = character.id }
            else
                unpaidPlayers[#unpaidPlayers + 1] = ply
            end
        end
    end
    local payoutOk, payoutError = pcall(function()
        Shared.Storage.Transaction(function()
            local bags = loadBags()
            for _, entry in ipairs(eligible) do
                local ids = inventory.DeliverPurchase(entry.characterId, BAG_ITEM, 1)
                local instanceId = type(ids) == "table" and ids[1] or nil
                if not instanceId then
                    error(U.Thrown("delivery_failed", "Could not give the dirty money bag."), 0)
                end
                bags[instanceId] = { amount = share, vaultId = vaultId, characterId = entry.characterId }
                paid = paid + share
                paidPlayers[#paidPlayers + 1] = entry.ply
            end
            saveBags(bags)
            local map = game.GetMap()
            local sites = loadSites(map)
            local vault = sites.vaults[vaultId]
            if type(vault) == "table" then
                vault.cash = math.max(0, (tonumber(raid.cash) or 0) - paid)
                vault.updatedAt = now()
                sites.vaults[vaultId] = vault
                saveSites(map, sites)
            end
        end)
    end)
    if not payoutOk then
        Core.Diagnostics.Report("Heists", "payout_failed", tostring(payoutError))
        for _, ply in ipairs(winners) do
            if IsValid(ply) then Core.Notify(ply, "The vault payout failed. Stay nearby.", "error") end
        end
        return
    end
    local map = game.GetMap()
    local vault = loadSites(map).vaults[vaultId]
    if type(vault) == "table" then syncVaultCash(vault) end
    for _, ply in ipairs(paidPlayers) do
        if IsValid(ply) then Core.Notify(ply, "You received a dirty money bag.", "success") end
    end
    for _, ply in ipairs(unpaidPlayers) do
        if IsValid(ply) then Core.Notify(ply, "No space for the dirty money bag.", "error") end
    end
    Shared.raids[vaultId] = nil
    local ent = vaultEntity(vaultId)
    if IsValid(ent) then ent:StopSound(ALARM_SOUND) end
    notifyPolice("The bank heist ended.")
    pushState()
end

local function tickRaids()
    if not enabled() then
        local active = {}
        for vaultId in pairs(Shared.raids) do active[#active + 1] = vaultId end
        for _, vaultId in ipairs(active) do
            cancelRaid(vaultId, "Heists were disabled.")
        end
        return
    end
    refreshVaultCash(game.GetMap())
    for vaultId, raid in pairs(Shared.raids) do
        for ply, member in pairs(raid.members) do
            if not IsValid(ply) then
                raid.members[ply] = nil
            elseif not ply:Alive() then
                member.active = false
            elseif raid.phase == "hold" and distTo(ply, raid) > raid.radius then
                member.active = false
                Core.Notify(ply, "You left the heist area and lost your share.", "warning")
            end
        end
        if raid.phase == "join" and CurTime() >= raid.endsAt then
            beginHold(vaultId, raid)
        elseif raid.phase == "hold" then
            if #livingMembers(raid) == 0 then
                cancelRaid(vaultId, "The crew was wiped out or left the area.")
            elseif CurTime() >= raid.endsAt then
                payout(vaultId, raid)
            end
        end
    end
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            local character = characterOf(ply)
            if character then
                local inventory = Core.Service("Inventory")
                local count = inventory.CountItem(character.id, BAG_ITEM)
                if count > 0 then
                    if isPolice(ply) then
                        seizeBags(ply, character.id, true)
                    elseif not isCriminal(ply) then
                        local already = Shared.wanted[character.id]
                        markWanted(character.id)
                        if not already or already <= now() then
                            Core.Notify(ply, "Police marked you for taking a stolen bag.", "warning")
                            notifyPolice("A civilian picked up a stolen money bag.")
                            pushState()
                        end
                    end
                end
            end
        end
    end
end

local function washBags(ply, requestId)
    if not IsValid(ply) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        if not ply:Alive() then return U.Err("dead", "Wait until you respawn.") end
        local character = characterOf(ply)
        if not character then return U.Err("no_character", "Select a character first.") end
        local washer = nearestSite(ply, "washers", USE_RANGE)
        if not washer then return U.Err("too_far", "Move closer to a washer.") end
        local held = listCharacterBags(character.id)
        if #held == 0 then return U.Err("no_bag", "You have no dirty money to wash.") end
        local total = 0
        for _, bag in ipairs(held) do total = total + bag.amount end
        local percent = math.max(1, math.min(100, math.floor(tonumber(cfg("wash_percent", 100)) or 100)))
        local payoutAmount = math.floor(total * percent / 100)
        local inventory = Core.Service("Inventory")
        local economy = Core.Service("Economy")
        Shared.Storage.Transaction(function()
            local count = inventory.CountItem(character.id, BAG_ITEM)
            if count > 0 then inventory.ConsumeItem(character.id, BAG_ITEM, count) end
            for _, bag in ipairs(held) do clearBagRecord(bag.id) end
            economy.Credit(character.id, payoutAmount, "Heist wash", requestId, ply)
        end)
        economy.SendState(ply)
        Core.Notify(ply, "The washer cleaned your dirty money.", "success")
        pushState()
        return U.Ok({ washed = total, paid = payoutAmount })
    end)
end

local function restoreDisconnect(ply)
    local character = characterOf(ply)
    if not character then return end
    seizeBags(ply, character.id, true)
    local vaultId, raid = raidByPlayer(ply)
    if raid then
        raid.members[ply] = nil
        if raid.phase == "hold" and #livingMembers(raid) == 0 then
            cancelRaid(vaultId, "The crew disconnected.")
        else
            pushState()
        end
    end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Heists.Api("PlaceVault", function(actor) return placeSite(actor, "vault") end)
Heists.Api("PlaceWasher", function(actor) return placeSite(actor, "washer") end)
Heists.Api("RemoveSite", removeAimedSite)

Heists.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
end)

Heists.Start(function()
    Heists.Action("heists.state", function()
        return U.Ok(publicState())
    end, { rate = { max = 8, window = 10 } })

    Heists.Action("heists.start", function(ply, data)
        return startOrJoin(ply, data and data.vaultId)
    end, { rate = { max = 4, window = 10 } })

    Heists.Action("heists.wash", function(ply, data)
        return washBags(ply, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Heists.Command("heist", "Start or join the bank vault you are near.", function(ply)
        local vault = nearestSite(ply, "vaults", USE_RANGE)
        if not vault then Core.Notify(ply, "Find a bank vault first.", "warning") return end
        local result = startOrJoin(ply, vault.id)
        if not result.ok then Core.Notify(ply, result.error.message, "error") end
    end)

    Heists.Command("wash", "Wash dirty money at the washer you are near.", function(ply)
        local washer = nearestSite(ply, "washers", USE_RANGE)
        if not washer then Core.Notify(ply, "Find a washer first.", "warning") return end
        Core.OpenMenu(ply, "wash", { washerId = washer.id, label = "Washer" })
    end)

    Heists.Hook("PlayerUse", function(ply, ent)
        if not IsValid(ent) then return end
        if ent.LifeRPHeistVaultId then
            if not Core.ClaimUse(ply) then return false end
            local result = startOrJoin(ply, ent.LifeRPHeistVaultId)
            if not result.ok then Core.Notify(ply, result.error.message, "error") end
            return false
        end
        if ent.LifeRPHeistWasherId then
            if not Core.ClaimUse(ply) then return false end
            Core.OpenMenu(ply, "wash", { washerId = ent.LifeRPHeistWasherId, label = "Washer" })
            return false
        end
        if ent.LifeRPInstanceId then
            local inventory = Core.Service("Inventory")
            local item = inventory.GetItem(ent.LifeRPInstanceId)
            if item and item.definitionId == BAG_ITEM and isPolice(ply) then
                if not Core.ClaimUse(ply) then return false end
                local bags = loadBags()
                local info = bags[item.id]
                local picked = inventory.PickupWorld(ply, item.id)
                if picked and picked.ok then
                    local character = characterOf(ply)
                    if character then seizeBags(ply, character.id, true) end
                elseif info then
                    Core.Notify(ply, picked and picked.error and picked.error.message or "Could not seize the bag.", "error")
                end
                return false
            end
        end
    end)

    Heists.Hook("PlayerDeath", function(ply)
        local vaultId, raid = raidByPlayer(ply)
        if raid then
            raid.members[ply].active = false
            if raid.phase == "hold" and #livingMembers(raid) == 0 then
                cancelRaid(vaultId, "The crew was wiped out.")
            end
        end
    end)

    Heists.Hook("PlayerDisconnected", function(ply)
        restoreDisconnect(ply)
    end)

    Heists.Timer(TICK_SECONDS, 0, function()
        tickRaids()
        for _, vault in pairs(loadSites(game.GetMap()).vaults) do
            if type(vault) == "table" then syncVaultCash(vault) end
        end
    end)

    resetVaultCashOnStart()

    timer.Simple(0.5, function()
        spawnSites()
        pushState()
    end)
end)

Heists.Stop(function()
    removeSiteEntities()
    Shared.raids = {}
end)
