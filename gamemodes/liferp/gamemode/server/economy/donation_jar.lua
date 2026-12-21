-- =========================================================================================================
-- LifeRP / server/economy/donation_jar.lua
-- Player donation jars: placement, instant wallet tips, history and damage.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local DonationJar = LifeRP.Core.Extend("economy").To("donation_jar")
local Shared = DonationJar.Category().Shared

local JAR_CLASS = "liferp_donation_jar"
local JAR_MODEL = "models/props_lab/jar01a.mdl"
local JAR_HEALTH = 100
local USE_RANGE = 150
local MAX_HISTORY = 100
local SAVE_INTERVAL = 20
local PLACE_DISTANCE = 48
local PLACE_HEIGHT = 16

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function jarsMetaKey(map)
    return "donation_jars:" .. tostring(map)
end

local function jarDisplayName()
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do
        if type(item) == "table" and item.place_class == JAR_CLASS and type(item.name) == "string" and item.name ~= "" then
            return item.name
        end
    end
    return JAR_CLASS
end

local function loadJars(map)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(jarsMetaKey(map)))
    local jars = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(jars) ~= "table" then jars = {} end
    return jars
end

local function saveJars(map, jars)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(jarsMetaKey(map)) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(jars)) .. ")")
end

local function jarRange()
    return USE_RANGE
end

local function jarIdOf(ent)
    if not IsValid(ent) then return nil end
    if type(ent.LifeRPDonationJarId) == "string" and ent.LifeRPDonationJarId ~= "" then
        return ent.LifeRPDonationJarId
    end
    if ent.GetJarId then
        local jarId = ent:GetJarId()
        if type(jarId) == "string" and jarId ~= "" then return jarId end
    end
    return nil
end

local function bindJarIdentity(ent)
    local jarId = jarIdOf(ent)
    if not jarId then return nil end
    local map = game.GetMap()
    local jars = loadJars(map)
    local jar = jars[jarId]
    if type(jar) ~= "table" then return nil end
    ent.LifeRPDonationJarId = jar.id
    ent.LifeRPOwnerCharacterId = jar.characterId
    if ent.LifeRPDonationJarHealth == nil then
        ent.LifeRPDonationJarHealth = tonumber(jar.health) or JAR_HEALTH
        ent:SetMaxHealth(JAR_HEALTH)
        ent:SetHealth(ent.LifeRPDonationJarHealth)
    end
    if jar.stored then
        jar.stored = nil
        jars[jar.id] = jar
        saveJars(map, jars)
    end
    return jar
end

local function findJarEntity(jarId)
    for _, ent in ipairs(ents.FindByClass(JAR_CLASS)) do
        local jar = bindJarIdentity(ent)
        if jar and jar.id == jarId then return ent end
    end
    return nil
end

local function persistEntity(jar, ent)
    if not jar or not ent or not IsValid(ent) then return jar end
    local pos = ent:GetPos()
    jar.x, jar.y, jar.z = pos.x, pos.y, pos.z
    jar.heading = ent:GetAngles().y
    jar.health = tonumber(ent.LifeRPDonationJarHealth) or JAR_HEALTH
    return jar
end

local function spawnJarEntity(jar)
    local existing = findJarEntity(jar.id)
    if IsValid(existing) then return existing end
    local className = type(jar.className) == "string" and jar.className ~= "" and jar.className or JAR_CLASS
    local ent = ents.Create(className)
    if not IsValid(ent) then
        Core.Diagnostics.Report("Economy", "donation_jar_create_failed", tostring(className) .. " is not registered")
        return nil
    end
    ent:SetPos(Vector(tonumber(jar.x) or 0, tonumber(jar.y) or 0, tonumber(jar.z) or 0))
    ent:SetAngles(Angle(0, tonumber(jar.heading) or 0, 0))
    ent:Spawn()
    ent:Activate()
    ent.LifeRPDonationJarId = jar.id
    ent.LifeRPOwnerCharacterId = jar.characterId
    ent.LifeRPDonationJarHealth = tonumber(jar.health) or JAR_HEALTH
    ent:SetMaxHealth(JAR_HEALTH)
    ent:SetHealth(ent.LifeRPDonationJarHealth)
    ent:SetJarId(jar.id)
    ent:SetOwnerName(jar.ownerName or "Unknown")
    ent:SetJarTitle(jarDisplayName())
    ent:SetModel(JAR_MODEL)
    return ent
end

local function refreshJarEntities()
    for _, ent in ipairs(ents.FindByClass(JAR_CLASS)) do
        if IsValid(ent) then
            bindJarIdentity(ent)
            -- Inventory owns restored jars that still carry an item instance id.
            if not ent.LifeRPInstanceId then ent:Remove() end
        end
    end
    local map = game.GetMap()
    for _, jar in pairs(loadJars(map)) do
        if type(jar) == "table" and type(jar.id) == "string" and not jar.stored then
            spawnJarEntity(jar)
        end
    end
end

local function markJarStored(ent)
    if not ent then return end
    if ent.GetClass and ent:GetClass() ~= JAR_CLASS then return end
    local jarId = type(ent.LifeRPDonationJarId) == "string" and ent.LifeRPDonationJarId or nil
    if (not jarId or jarId == "") and ent.GetJarId then
        jarId = ent:GetJarId()
    end
    if type(jarId) ~= "string" or jarId == "" then return end
    local map = game.GetMap()
    local jars = loadJars(map)
    local jar = jars[jarId]
    if type(jar) ~= "table" then return end
    persistEntity(jar, ent)
    jar.stored = true
    jars[jarId] = jar
    saveJars(map, jars)
end

local function saveLivePositions()
    local map = game.GetMap()
    local jars = loadJars(map)
    local dirty = false
    for id, jar in pairs(jars) do
        local ent = findJarEntity(id)
        if IsValid(ent) and type(jar) == "table" then
            persistEntity(jar, ent)
            dirty = true
        end
    end
    if dirty then saveJars(map, jars) end
end

local function jarById(jarId)
    if type(jarId) ~= "string" or jarId == "" then return nil end
    return loadJars(game.GetMap())[jarId]
end

local function nearestJar(ply)
    if not IsValid(ply) then return nil, nil end
    local origin = ply:GetPos()
    local best, bestJar, bestDist = nil, nil, jarRange()
    local jars = loadJars(game.GetMap())
    for _, ent in ipairs(ents.FindByClass(JAR_CLASS)) do
        local jar = bindJarIdentity(ent)
        if jar then
            local dist = origin:Distance(ent:GetPos())
            if dist <= bestDist then
                best, bestDist = ent, dist
                bestJar = jars[jar.id] or jar
            end
        end
    end
    return best, bestJar
end

local function requireNearJar(ply, jarId)
    local jar = jarById(jarId)
    local ent = jar and findJarEntity(jar.id) or nil
    if not jar or not IsValid(ent) then
        Shared.throw("jar_not_found", "That donation jar is gone.")
    end
    if ply:GetPos():Distance(ent:GetPos()) > jarRange() then
        Shared.throw("too_far", "Move closer to the donation jar.")
    end
    return jar, ent
end

local function publicJar(jar, actor)
    local players = Core.Service("Players")
    local characterId = players and players.GetCharacterId(actor) or nil
    local donations = {}
    for _, entry in ipairs(jar.donations or {}) do
        donations[#donations + 1] = {
            name = entry.name,
            amount = entry.amount,
            at = entry.at,
        }
    end
    return {
        id = jar.id,
        ownerName = jar.ownerName,
        ownerCharacterId = jar.characterId,
        isOwner = characterId ~= nil and characterId == jar.characterId,
        donations = donations,
        cash = characterId and (Shared.balanceOf(characterId) or 0) or 0,
        currency = Shared.currency(),
    }
end

local function placePosition(ply)
    local eye = ply:GetEyeTrace()
    local position
    if eye.Hit and eye.HitPos:Distance(ply:GetPos()) <= USE_RANGE then
        position = eye.HitPos + Vector(0, 0, 8)
    else
        position = ply:GetPos() + ply:GetAimVector() * PLACE_DISTANCE + Vector(0, 0, PLACE_HEIGHT)
    end
    return position
end

local function ensurePlaceAllowed(ply, position)
    local protection = Core.Service("protection")
    if not protection or not protection.constructionCheck then return end
    local allowed, reason = protection.constructionCheck(ply, position)
    if allowed then return end
    local message = protection.constructionMessage and protection.constructionMessage(reason)
        or "You cannot place that here."
    Shared.throw("placement_blocked", message)
end

local function countOwned(characterId, item)
    local className = type(item) == "table" and item.place_class or JAR_CLASS
    local total = 0
    for _, jar in pairs(loadJars(game.GetMap())) do
        if type(jar) == "table" and jar.characterId == characterId then
            if not className or className == "" or className == JAR_CLASS then
                total = total + 1
            end
        end
    end
    return total
end

local function appendDonation(jar, name, amount)
    jar.donations = type(jar.donations) == "table" and jar.donations or {}
    local last = jar.donations[#jar.donations]
    if last and last.name == name then
        last.amount = (tonumber(last.amount) or 0) + amount
        last.at = Shared.now()
    else
        jar.donations[#jar.donations + 1] = { name = name, amount = amount, at = Shared.now() }
    end
    while #jar.donations > MAX_HISTORY do
        table.remove(jar.donations, 1)
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function countOwnedJars(characterId, item)
    return countOwned(characterId, item)
end

local function placePurchased(actor, characterId, item, offer, price, categoryId, requestId)
    local maxOwned = U.ToInt(item.max_owned, 1, 99) or 1
    if countOwned(characterId, item) >= maxOwned then
        Shared.throw("owned_limit", "You already have a donation jar.")
    end

    local players = Core.Service("Players")
    local character = players and players.GetCharacter(actor) or nil
    if not character then Shared.throw("no_character", "Select a character first.") end

    local position = placePosition(actor)
    ensurePlaceAllowed(actor, position)

    local jar = {
        id = Shared.Storage.GenerateId("jar"),
        className = item.place_class,
        characterId = characterId,
        steamid = Shared.steamidOf(actor),
        ownerName = character.name or "Unknown",
        x = position.x, y = position.y, z = position.z,
        heading = actor:EyeAngles().y,
        health = JAR_HEALTH,
        donations = {},
    }
    local map = game.GetMap()
    local newBalance
    local result
    -- Keep the debit, jar record and idempotent request in one commit so a crash cannot charge twice.
    Shared.Storage.Transaction(function()
        local balance = Shared.balanceOf(characterId)
        if balance == nil then Shared.throw("account_not_found", "Your character has no account.") end
        if balance < price then Shared.throw("insufficient_funds", "You do not have enough money.") end
        Shared.setBalance(characterId, balance - price)
        Shared.ledger(actor, characterId, "system:commerce", price, "Purchase:" .. offer.id, requestId)
        newBalance = balance - price
        local jars = loadJars(map)
        jars[jar.id] = jar
        saveJars(map, jars)
        result = {
            offerId = offer.id,
            itemId = item.id,
            categoryId = categoryId,
            quantity = 1,
            price = price,
            balance = newBalance,
            jarId = jar.id,
            placed = true,
        }
        Shared.storeRequest(requestId, "economy.purchase", actor, characterId, result)
    end)

    local ent = spawnJarEntity(jar)
    if not IsValid(ent) then
        Shared.Storage.Transaction(function()
            local jars = loadJars(map)
            jars[jar.id] = nil
            saveJars(map, jars)
            local balance = Shared.balanceOf(characterId) or 0
            Shared.setBalance(characterId, balance + price)
            Shared.ledger(actor, "system:commerce", characterId, price, "Refund:" .. offer.id, Shared.Storage.GenerateId("refund"))
            Shared.Storage.Query("DELETE FROM liferp_requests WHERE id = " .. Shared.Storage.Escape(requestId))
        end)
        Shared.throw("jar_spawn_failed", "The donation jar could not be placed.")
    end

    Shared.notifyCharacter(characterId)
    Core.Notify(actor, "Donation jar placed.", "success")
    return U.Ok(result)
end

local function jarState(actor, jarId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        Shared.currentCharacter(actor)
        local jar = requireNearJar(actor, jarId)
        return U.Ok(publicJar(jar, actor))
    end)
end

local function donate(actor, jarId, amount, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.donationJarDonate")
        if existing then return existing end

        Shared.ensureTradingAllowed(actor)
        local donorId = Shared.currentCharacter(actor)
        local jar, ent = requireNearJar(actor, jarId)
        if jar.characterId == donorId then
            Shared.throw("own_jar", "You cannot donate to your own jar.")
        end
        if not Shared.characterExists(jar.characterId) then
            Shared.throw("owner_missing", "The jar owner is no longer available.")
        end
        amount = U.ToInt(amount, 1, Shared.maxBalance())
        if not amount then Shared.throw("invalid_amount", "Invalid amount.") end

        local players = Core.Service("Players")
        local donor = players and players.GetCharacter(actor) or nil
        local donorName = donor and donor.name or "Unknown"
        local receipt
        Shared.Storage.Transaction(function()
            local source = Shared.balanceOf(donorId)
            if source == nil then Shared.throw("account_not_found", "Your character has no account.") end
            if source < amount then Shared.throw("insufficient_funds", "You do not have enough money.") end
            local target = Shared.balanceOf(jar.characterId)
            if target == nil then Shared.throw("target_account_not_found", "The owner has no account.") end
            if target + amount > Shared.maxBalance() then
                Shared.throw("balance_limit", "The owner account would exceed the maximum.")
            end
            Shared.setBalance(donorId, source - amount)
            Shared.setBalance(jar.characterId, target + amount)
            Shared.ledger(actor, donorId, jar.characterId, amount, "Donation jar", requestId)
            receipt = {
                jarId = jar.id,
                amount = amount,
                balance = source - amount,
                ownerName = jar.ownerName,
            }
            Shared.storeRequest(requestId, "economy.donationJarDonate", actor, donorId, receipt)
        end)

        local map = game.GetMap()
        local jars = loadJars(map)
        local live = jars[jar.id]
        if live then
            persistEntity(live, ent)
            appendDonation(live, donorName, amount)
            saveJars(map, jars)
        end

        Shared.notifyCharacter(donorId)
        Shared.notifyCharacter(jar.characterId)
        Core.Notify(actor, "Donation sent.", "success")
        local ownerPly = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(jar.characterId) or nil
        if IsValid(ownerPly) then
            Core.Notify(ownerPly, donorName .. " donated to your jar.", "success")
        end
        if IsValid(ent) then
            ent:EmitSound("ambient/alarms/warningbell1.wav")
            Core.PushAll("economy.donationJarFx", {
                entIndex = ent:EntIndex(),
                amount = amount,
                label = Shared.currency() .. tostring(amount),
            })
        end
        return U.Ok(receipt)
    end)
end

local function clearHistory(actor, jarId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.donationJarClear")
        if existing then return existing end
        local characterId = Shared.currentCharacter(actor)
        local jar = requireNearJar(actor, jarId)
        if jar.characterId ~= characterId then
            Shared.throw("not_owner", "Only the owner can clear this history.")
        end
        local map = game.GetMap()
        local jars = loadJars(map)
        if jars[jar.id] then
            jars[jar.id].donations = {}
            saveJars(map, jars)
        end
        Shared.storeRequest(requestId, "economy.donationJarClear", actor, characterId, { jarId = jar.id, cleared = true })
        return U.Ok({ jarId = jar.id, cleared = true })
    end)
end

local function openJar(ply, ent)
    if not IsValid(ply) or not IsValid(ent) then return end
    local jar = bindJarIdentity(ent)
    if not jar then return end
    if ply:GetPos():Distance(ent:GetPos()) > jarRange() then
        Core.Notify(ply, "Move closer to the donation jar.", "warning")
        return
    end
    Core.OpenMenu(ply, "donation_jar", {
        jarId = jar.id,
        label = jar.ownerName or jarDisplayName(),
    })
end

local function applyDamage(ent, damageInfo)
    if not IsValid(ent) then return end
    if not bindJarIdentity(ent) then return end
    local amount = 0
    if damageInfo and damageInfo.GetDamage then
        amount = math.max(0, tonumber(damageInfo:GetDamage()) or 0)
    end
    if amount <= 0 then return end
    if ent._liferpJarDamageAt == CurTime() then return end
    ent._liferpJarDamageAt = CurTime()
    ent.LifeRPDonationJarHealth = (tonumber(ent.LifeRPDonationJarHealth) or JAR_HEALTH) - amount
    if IsValid(ent) then ent:SetHealth(math.max(0, ent.LifeRPDonationJarHealth)) end
    local map = game.GetMap()
    local jars = loadJars(map)
    local jar = jars[ent.LifeRPDonationJarId]
    if jar then
        persistEntity(jar, ent)
        jars[jar.id] = jar
    end
    if (tonumber(ent.LifeRPDonationJarHealth) or 0) <= 0 then
        if jar then
            jars[jar.id] = nil
        end
        saveJars(map, jars)
        if ent.LifeRPInstanceId and LifeRP.Inventory and LifeRP.Inventory.DestroyWorldItem then
            LifeRP.Inventory.DestroyWorldItem(ent)
            return
        end
        ent:Remove()
        return
    end
    saveJars(map, jars)
end

local function ensureSpawned(jarId)
    local jar = jarById(jarId)
    if not jar then return nil end
    return spawnJarEntity(jar)
end

DonationJar.Service.CountOwned = countOwnedJars
DonationJar.Service.PlacePurchased = placePurchased
DonationJar.Service.EnsureSpawned = ensureSpawned
DonationJar.Service.Open = openJar
DonationJar.Service.ApplyDamage = applyDamage

-- =========================================================================================================
-- Registration
-- =========================================================================================================

DonationJar.Api("DonationJarState", jarState)
DonationJar.Api("DonationJarDonate", donate)
DonationJar.Api("DonationJarClear", clearHistory)

DonationJar.Start(function()
    DonationJar.Action("economy.donationJarState", function(ply, data)
        return jarState(ply, data and data.jarId)
    end, { rate = { max = 8, window = 10 } })

    DonationJar.Action("economy.donationJarDonate", function(ply, data)
        return donate(ply, data and data.jarId, data and data.amount, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    DonationJar.Action("economy.donationJarClear", function(ply, data)
        return clearHistory(ply, data and data.jarId, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    DonationJar.Command("jar", "Open the donation jar you are near.", function(ply)
        local ent = nearestJar(ply)
        if not ent then
            Core.Notify(ply, "Find and use a donation jar first.", "warning")
            return
        end
        openJar(ply, ent)
    end)

    DonationJar.Hook("PlayerUse", function(ply, ent)
        if not IsValid(ent) then return end
        if not bindJarIdentity(ent) then return end
        openJar(ply, ent)
        return false
    end)

    DonationJar.Hook("EntityTakeDamage", function(target, damageInfo)
        if not IsValid(target) or not bindJarIdentity(target) then return end
        applyDamage(target, damageInfo)
        return true
    end)

    DonationJar.Hook("PhysgunDrop", function(_, ent)
        if not IsValid(ent) or not bindJarIdentity(ent) then return end
        saveLivePositions()
    end)

    DonationJar.Hook("LifeRPInventoryEntityStored", function(ent)
        markJarStored(ent)
    end)

    DonationJar.Hook("LifeRPInventoryEntityRestored", function(ent)
        bindJarIdentity(ent)
    end)

    DonationJar.Hook("InitPostEntity", function()
        DonationJar.TimerSimple(1, refreshJarEntities)
    end)

    DonationJar.Hook("PostCleanupMap", function()
        DonationJar.TimerSimple(1, refreshJarEntities)
    end)

    DonationJar.Timer(SAVE_INTERVAL, 0, saveLivePositions)
    DonationJar.TimerSimple(1, refreshJarEntities)

    local configService = Core.Service("Config")
    if configService and configService.OnChange then
        configService.OnChange("economy.donation_jar", function()
            local title = jarDisplayName()
            for _, ent in ipairs(ents.FindByClass(JAR_CLASS)) do
                if IsValid(ent) then ent:SetJarTitle(title) end
            end
        end)
        DonationJar.OnCleanup(function()
            local live = Core.Service("Config")
            if live and live.OnChange then live.OnChange("economy.donation_jar", nil) end
        end)
    end
end)

DonationJar.Stop(function()
    saveLivePositions()
    for _, ent in ipairs(ents.FindByClass(JAR_CLASS)) do
        if IsValid(ent) then
            ent._lrpRemoving = true
            ent:Remove()
        end
    end
end)
