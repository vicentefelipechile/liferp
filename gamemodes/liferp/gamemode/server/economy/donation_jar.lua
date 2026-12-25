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
local PLACE_DISTANCE = 48
local PLACE_HEIGHT = 16
local STORED_JARS_PREFIX = "donation_jars:"

-- Session-only: a donation jar is a disposable world prop, not durable server state.
local liveJars = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function jarDisplayName()
    for _, item in ipairs(LifeRP.Config.Get("items") or {}) do
        if type(item) == "table" and item.place_class == JAR_CLASS and type(item.name) == "string" and item.name ~= "" then
            return item.name
        end
    end
    return JAR_CLASS
end

local function forgetStoredJars()
    -- Drop leftover rows from the old persistence so a restart cannot revive disposable jars.
    Shared.Storage.Query("DELETE FROM liferp_meta WHERE key LIKE " .. Shared.Storage.Escape(STORED_JARS_PREFIX .. "%"))
end

local function jarRange()
    return USE_RANGE
end

local function findJarEntity(jarId)
    for _, ent in ipairs(ents.FindByClass(JAR_CLASS)) do
        if IsValid(ent) and ent.LifeRPDonationJarId == jarId then return ent end
    end
    return nil
end

local function rememberEntity(jar, ent)
    if not jar or not IsValid(ent) then return jar end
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

local function forgetJar(jarId)
    if type(jarId) ~= "string" or jarId == "" then return end
    liveJars[jarId] = nil
end

local function removeJarEntities()
    for _, ent in ipairs(ents.FindByClass(JAR_CLASS)) do
        if IsValid(ent) then ent:Remove() end
    end
end

local function jarById(jarId)
    if type(jarId) ~= "string" or jarId == "" then return nil end
    return liveJars[jarId]
end

local function nearestJar(ply)
    if not IsValid(ply) then return nil, nil end
    local origin = ply:GetPos()
    local best, bestJar, bestDist = nil, nil, jarRange()
    for _, ent in ipairs(ents.FindByClass(JAR_CLASS)) do
        if IsValid(ent) and ent.LifeRPDonationJarId then
            local dist = origin:Distance(ent:GetPos())
            if dist <= bestDist then
                best, bestDist = ent, dist
                bestJar = liveJars[ent.LifeRPDonationJarId]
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
    local characterId = players.GetCharacterId(actor)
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
    local allowed, reason = protection.constructionCheck(ply, position)
    if allowed then return end
    local message = protection.constructionMessage(reason)
        or "You cannot place that here."
    Shared.throw("placement_blocked", message)
end

local function countOwned(characterId, item)
    local className = type(item) == "table" and item.place_class or JAR_CLASS
    local total = 0
    for _, jar in pairs(liveJars) do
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
    local character = players.GetCharacter(actor)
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
    local newBalance
    local result
    -- Keep the debit and idempotent request in one commit so a crash cannot charge twice.
    Shared.Storage.Transaction(function()
        local balance = Shared.balanceOf(characterId)
        if balance == nil then Shared.throw("account_not_found", "Your character has no account.") end
        if balance < price then Shared.throw("insufficient_funds", "You do not have enough money.") end
        Shared.setBalance(characterId, balance - price)
        Shared.ledger(actor, characterId, "system:commerce", price, "Purchase:" .. offer.id, requestId)
        newBalance = balance - price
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

    liveJars[jar.id] = jar
    local ent = spawnJarEntity(jar)
    if not IsValid(ent) then
        liveJars[jar.id] = nil
        Shared.Storage.Transaction(function()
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
        local donor = players.GetCharacter(actor)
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

        local live = liveJars[jar.id]
        if live then
            rememberEntity(live, ent)
            appendDonation(live, donorName, amount)
        end

        Shared.notifyCharacter(donorId)
        Shared.notifyCharacter(jar.characterId)
        Core.Notify(actor, "Donation sent.", "success")
        local ownerPly = players.GetPlayerByCharacterId(jar.characterId)
        if ownerPly then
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
        if liveJars[jar.id] then
            liveJars[jar.id].donations = {}
        end
        Shared.storeRequest(requestId, "economy.donationJarClear", actor, characterId, { jarId = jar.id, cleared = true })
        return U.Ok({ jarId = jar.id, cleared = true })
    end)
end

local function openJar(ply, ent)
    if not IsValid(ply) or not IsValid(ent) or not ent.LifeRPDonationJarId then return end
    local jar = jarById(ent.LifeRPDonationJarId)
    if not jar then return end
    -- Holding E fires Use every tick; open the panel once per press instead of rebuilding it.
    if ply._LifeRPJarOpenId == jar.id and CurTime() - (ply._LifeRPJarOpenAt or -1) < 0.5 then return end
    ply._LifeRPJarOpenId = jar.id
    ply._LifeRPJarOpenAt = CurTime()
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
    if not IsValid(ent) or not ent.LifeRPDonationJarId then return end
    local amount = 0
    if damageInfo then
        amount = math.max(0, tonumber(damageInfo:GetDamage()) or 0)
    end
    if amount <= 0 then return end
    if ent._liferpJarDamageAt == CurTime() then return end
    ent._liferpJarDamageAt = CurTime()
    ent.LifeRPDonationJarHealth = (tonumber(ent.LifeRPDonationJarHealth) or JAR_HEALTH) - amount
    if IsValid(ent) then ent:SetHealth(math.max(0, ent.LifeRPDonationJarHealth)) end
    local jar = liveJars[ent.LifeRPDonationJarId]
    if jar then
        rememberEntity(jar, ent)
    end
    if (tonumber(ent.LifeRPDonationJarHealth) or 0) <= 0 then
        if jar then
            forgetJar(jar.id)
        end
        ent:Remove()
    end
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
    forgetStoredJars()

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
        if not IsValid(ent) or not ent.LifeRPDonationJarId then return end
        openJar(ply, ent)
        return false
    end)

    DonationJar.Hook("EntityTakeDamage", function(target, damageInfo)
        if not IsValid(target) or not target.LifeRPDonationJarId then return end
        applyDamage(target, damageInfo)
        return true
    end)

    DonationJar.Hook("PhysgunDrop", function(_, ent)
        if not IsValid(ent) or not ent.LifeRPDonationJarId then return end
        local jar = liveJars[ent.LifeRPDonationJarId]
        if jar then rememberEntity(jar, ent) end
    end)

    DonationJar.Hook("EntityRemoved", function(ent)
        -- The entity is already gone; only drop the session record.
        if not ent then return end
        forgetJar(ent.LifeRPDonationJarId)
    end)

    local configService = Core.Service("Config")
    configService.OnChange("economy.donation_jar", function()
        local title = jarDisplayName()
        for _, ent in ipairs(ents.FindByClass(JAR_CLASS)) do
            if IsValid(ent) then ent:SetJarTitle(title) end
        end
    end)
    DonationJar.OnCleanup(function()
        local live = Core.Service("Config")
        live.OnChange("economy.donation_jar", nil)
    end)
end)

DonationJar.Stop(function()
    removeJarEntities()
end)
