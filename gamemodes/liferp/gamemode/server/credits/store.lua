-- =========================================================================================================
-- LifeRP / server/credits/store.lua
-- Credit shop store: unified catalog, purchases, store inventory, equip/claim actions and cosmetic replication.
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

local Store = LifeRP.Core.Extend("credits").To("store")
local Shared = Store.Category().Shared

Store.Requires("Storage", "Config", "Players", "Jobs", "Inventory")

local ACCESSORY_SLOTS = { "hat", "face", "neck", "back", "pet" }
local EQUIPPABLE_KINDS = {
    playermodel = true, accessory = true, title = true, trail = true,
    death_sound = true, kill_card = true, finisher = true, weapon_skin = true,
}
local PERMANENT_KINDS = {
    playermodel = true, accessory = true, title = true, trail = true,
    death_sound = true, kill_card = true, finisher = true, weapon_skin = true, job = true,
    permanent_weapon = true,
}
local FALLBACK_MODEL = "models/player/Group01/male_07.mdl"

Shared.catalogEntries = Shared.catalogEntries or {}
Shared.catalogIndex = Shared.catalogIndex or {}

local liveTrails = {}
local knownSkinClasses = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function entryById(entryId)
    return Shared.catalogIndex[entryId]
end

local function finalPrice(entry)
    return math.floor(entry.price * (100 - entry.promo_percent) / 100 + 0.5)
end

local function exclusiveGroupOf(entry)
    if entry.kind ~= "permanent_weapon" then return nil end
    if entry.exclusive_group == nil or entry.exclusive_group == "" then return nil end
    return entry.exclusive_group
end

local function canEquipEntry(entry)
    if EQUIPPABLE_KINDS[entry.kind] then return true end
    return exclusiveGroupOf(entry) ~= nil
end

local function groupKey(entry)
    if entry.kind == "accessory" then return "accessory:" .. entry.slot end
    if entry.kind == "weapon_skin" then return "weapon_skin:" .. entry.weapon_class end
    local exclusive = exclusiveGroupOf(entry)
    if exclusive then return "permanent_weapon:exclusive:" .. exclusive end
    if EQUIPPABLE_KINDS[entry.kind] then return entry.kind end
    return ""
end

local function reloadCatalog()
    local entries = LifeRP.Config.Get("credit_shop.entries")
    if type(entries) ~= "table" then entries = {} end
    local index, list = {}, {}
    for _, entry in ipairs(entries) do
        local copy = U.Copy(entry)
        copy.finalPrice = finalPrice(copy)
        index[copy.id] = copy
        list[#list + 1] = copy
    end
    table.sort(list, function(a, b)
        if a.sort ~= b.sort then return a.sort < b.sort end
        return a.name < b.name
    end)
    Shared.catalogEntries = list
    Shared.catalogIndex = index
    for _, entry in ipairs(list) do
        local key = groupKey(entry)
        Shared.Storage.Query("UPDATE liferp_credit_owned SET group_key = " .. Shared.Storage.Escape(key)
            .. " WHERE entry_id = " .. Shared.Storage.Escape(entry.id)
            .. " AND group_key <> " .. Shared.Storage.Escape(key))
    end
    return list
end

local function ownedRow(steamid, entryId)
    return Shared.Storage.Row("SELECT * FROM liferp_credit_owned WHERE steamid = "
        .. Shared.Storage.Escape(steamid) .. " AND entry_id = " .. Shared.Storage.Escape(entryId))
end

local function ownedRows(steamid)
    return Shared.Storage.Query("SELECT * FROM liferp_credit_owned WHERE steamid = "
        .. Shared.Storage.Escape(steamid) .. " ORDER BY kind, name")
end

local function grantEntryTx(steamid, entry, quantity, granted)
    Shared.ensureAccountTx(steamid)
    local row = ownedRow(steamid, entry.id)
    local grantedQty = PERMANENT_KINDS[entry.kind] and 1 or quantity
    if row then
        if PERMANENT_KINDS[entry.kind] then
            granted[#granted + 1] = { entryId = entry.id, kind = entry.kind, quantity = 0, skipped = true }
            return false
        end
        Shared.Storage.Query("UPDATE liferp_credit_owned SET quantity = quantity + " .. grantedQty
            .. ", revision = revision + 1, updated_at = " .. Shared.now()
            .. " WHERE steamid = " .. Shared.Storage.Escape(steamid)
            .. " AND entry_id = " .. Shared.Storage.Escape(entry.id))
    else
        local exclusive = exclusiveGroupOf(entry) ~= nil
        if exclusive then
            Shared.Storage.Query("UPDATE liferp_credit_owned SET equipped = 0, revision = revision + 1, updated_at = "
                .. Shared.now() .. " WHERE steamid = " .. Shared.Storage.Escape(steamid)
                .. " AND group_key = " .. Shared.Storage.Escape(groupKey(entry)))
        end
        Shared.Storage.Query(string.format(
            "INSERT INTO liferp_credit_owned(steamid, entry_id, kind, name, group_key, quantity, equipped, appearance, updated_at) "
                .. "VALUES(%s, %s, %s, %s, %s, %d, %d, '{}', %d)",
            Shared.Storage.Escape(steamid), Shared.Storage.Escape(entry.id), Shared.Storage.Escape(entry.kind),
            Shared.Storage.Escape(entry.name), Shared.Storage.Escape(groupKey(entry)), grantedQty, exclusive and 1 or 0, Shared.now()
        ))
    end
    granted[#granted + 1] = { entryId = entry.id, kind = entry.kind, quantity = grantedQty }
    return true
end

local function consumeOwnedTx(steamid, entryId, quantity)
    local row = ownedRow(steamid, entryId)
    if not row then Shared.throw("not_owned", "You do not own that.") end
    local ownedQty = tonumber(row.quantity)
    if ownedQty < quantity then Shared.throw("not_owned", "You do not own enough of that.") end
    if ownedQty == quantity then
        Shared.Storage.Query("DELETE FROM liferp_credit_owned WHERE steamid = "
            .. Shared.Storage.Escape(steamid) .. " AND entry_id = " .. Shared.Storage.Escape(entryId))
        return 0
    end
    local left = ownedQty - quantity
    Shared.Storage.Query("UPDATE liferp_credit_owned SET quantity = " .. left
        .. ", revision = revision + 1, updated_at = " .. Shared.now()
        .. " WHERE steamid = " .. Shared.Storage.Escape(steamid)
        .. " AND entry_id = " .. Shared.Storage.Escape(entryId))
    return left
end

local function resolvedEntry(entry, steamid)
    local copy = U.Copy(entry)
    copy.finalPrice = finalPrice(entry)
    if entry.kind == "bundle" then
        local contents = {}
        for _, content in ipairs(entry.contents) do
            local target = entryById(content.entry_id)
            contents[#contents + 1] = {
                entryId = content.entry_id,
                name = target and target.name or content.entry_id,
                kind = target and target.kind or "",
                quantity = content.quantity,
                owned = ownedRow(steamid, content.entry_id) ~= nil,
            }
        end
        copy.contentsResolved = contents
    elseif entry.kind == "case" then
        local total = 0
        for _, drop in ipairs(entry.drops) do total = total + drop.weight end
        local drops = {}
        for _, drop in ipairs(entry.drops) do
            local target = entryById(drop.entry_id)
            drops[#drops + 1] = {
                entryId = drop.entry_id,
                name = target and target.name or drop.entry_id,
                kind = target and target.kind or "",
                quantity = drop.quantity,
                weight = drop.weight,
                percent = total > 0 and (drop.weight / total * 100) or 0,
                owned = ownedRow(steamid, drop.entry_id) ~= nil,
            }
        end
        copy.dropsResolved = drops
    end
    return copy
end

local function ownedState(steamid)
    local owned = {}
    for _, row in ipairs(ownedRows(steamid)) do
        local entry = entryById(row.entry_id)
        owned[#owned + 1] = {
            entryId = row.entry_id,
            name = row.name,
            kind = row.kind,
            quantity = tonumber(row.quantity),
            equipped = tonumber(row.equipped) == 1,
            groupKey = row.group_key,
            entry = entry and resolvedEntry(entry, steamid) or nil,
        }
    end
    return owned
end

local function equippedEntry(steamid, kind)
    local rows = Shared.Storage.Query("SELECT o.entry_id FROM liferp_credit_owned o WHERE o.steamid = "
        .. Shared.Storage.Escape(steamid) .. " AND o.equipped = 1 AND o.kind = " .. Shared.Storage.Escape(kind))
    for _, row in ipairs(rows) do
        local entry = entryById(row.entry_id)
        if entry then return entry end
    end
    return nil
end

local function equippedEntries(steamid)
    local byKind, accessories, skins = {}, {}, {}
    for _, row in ipairs(ownedRows(steamid)) do
        if tonumber(row.equipped) == 1 then
            local entry = entryById(row.entry_id)
            if entry then
                byKind[entry.kind] = entry
                if entry.kind == "accessory" then accessories[entry.slot] = entry end
                if entry.kind == "weapon_skin" then skins[entry.weapon_class] = entry end
            end
        end
    end
    return byKind, accessories, skins
end

local function entryColor(entry)
    return Color(entry.color[1], entry.color[2], entry.color[3])
end

local function removeTrail(ply)
    local trail = liveTrails[ply]
    liveTrails[ply] = nil
    if trail and IsValid(trail.ent) then trail.ent:Remove() end
end

local TRAIL_START_SIZE = 32
local TRAIL_END_SIZE = 0
local TRAIL_LIFETIME = 5

local function trailTexture(material)
    local path = material
    if string.EndsWith(path, ".vmt") then path = path:sub(1, -5) end
    return path .. ".vmt"
end

local function syncTrail(ply, entry)
    local current = liveTrails[ply]
    local wantedId = entry and entry.id or ""
    if current and current.entryId == wantedId then return end
    removeTrail(ply)
    if not entry or not LifeRP.Config.Get("credits.trails_enabled") then return end
    local textureRes = 1 / ((TRAIL_START_SIZE + TRAIL_END_SIZE) * 0.5)
    local ent = util.SpriteTrail(ply, 0, entryColor(entry), false,
        TRAIL_START_SIZE, TRAIL_END_SIZE, TRAIL_LIFETIME, textureRes, trailTexture(entry.material))
    if not IsValid(ent) then
        Core.Diagnostics.Report("Credits", "trail_create_failed", "util.SpriteTrail returned no entity")
        return
    end
    ply:DeleteOnRemove(ent)
    liveTrails[ply] = { ent = ent, entryId = entry.id }
end

local function resetAppearance(ply)
    ply:SetSkin(0)
    for group = 0, ply:GetNumBodyGroups() - 1 do
        ply:SetBodygroup(group, 0)
    end
    local raw = ply:GetInfo("cl_playercolor") or ""
    local red, green, blue = string.match(raw, "(%d+) (%d+) (%d+)")
    if red then
        ply:SetPlayerColor(Vector(
            math.Clamp(tonumber(red) / 255, 0, 1),
            math.Clamp(tonumber(green) / 255, 0, 1),
            math.Clamp(tonumber(blue) / 255, 0, 1)))
    else
        ply:SetPlayerColor(Vector(0, 0, 0))
    end
end

local function applyAppearance(ply)
    if not IsValid(ply) then return false end
    local players = Core.Service("Players")
    local character = players.GetCharacter(ply)
    if not character then return false end

    local model = nil
    local storeEntry = equippedEntry(tostring(ply:SteamID64()), "playermodel")
    if storeEntry and util.IsValidModel(storeEntry.model) then
        model = storeEntry.model
    end
    if not model then
        local jobs = Core.Service("Jobs")
        local job = jobs.GetJob(character.jobId)
        local variant = jobs.VariantModel(character.id, character.jobId)
        if not variant and job and type(job.models) == "table" and #job.models > 1 then
            local pick = job.models[math.random(#job.models)]
            if util.IsValidModel(pick) then
                local setResult = jobs.SetVariant(character.id, character.jobId, pick)
                if not setResult or setResult.ok ~= false then variant = pick end
            end
        end
        if variant and util.IsValidModel(variant) then
            model = variant
        elseif job and job.models and job.models[1] and util.IsValidModel(job.models[1]) then
            model = job.models[1]
        elseif job and job.model and job.model ~= "" and util.IsValidModel(job.model) then
            model = job.model
        else
            model = FALLBACK_MODEL
        end
    end

    local modelChanged = ply:GetModel() ~= model
    if modelChanged then
        ply:SetModel(model)
        resetAppearance(ply)
    end

    -- Force the job/credit playermodel hands to match the active model. GMod only
    -- calls SetupHands on spawn, so changing model later left the previous model hands.
    local expectedHands = player_manager and player_manager.TranslatePlayerHands(
        player_manager.TranslateToPlayerModelName(model))
    local hands = ply:GetHands()
    local handsMismatch = not IsValid(hands)
        or (expectedHands and expectedHands.model and hands:GetModel() ~= expectedHands.model)
    if (modelChanged or handsMismatch) and ply:Alive() then
        ply:SetupHands()
    end

    Shared.ApplySavedBodygroups(ply)
    return true
end

local function applyCosmetics(ply)
    if not IsValid(ply) then return false end
    local players = Core.Service("Players")
    local character = players.GetCharacter(ply)
    local steamid = tostring(ply:SteamID64())
    local byKind, accessories, skins = equippedEntries(steamid)

    ply:SetNWString("LifeRP.CreditPM", byKind.playermodel and byKind.playermodel.id or "")
    ply:SetNWString("LifeRP.CreditTitle", byKind.title and byKind.title.id or "")
    for _, slot in ipairs(ACCESSORY_SLOTS) do
        local entry = accessories[slot]
        ply:SetNWString("LifeRP.Acc." .. slot, entry and entry.id or "")
    end

    local previousSkins = knownSkinClasses[ply] or {}
    for class in pairs(previousSkins) do
        if not skins[class] then ply:SetNWString("LifeRP.Skin." .. class, "") end
    end
    local currentSkins = {}
    for class, entry in pairs(skins) do
        ply:SetNWString("LifeRP.Skin." .. class, entry.id)
        currentSkins[class] = true
    end
    knownSkinClasses[ply] = currentSkins

    syncTrail(ply, character and byKind.trail or nil)
    if character then applyAppearance(ply) end
    return true
end

local function onKillCosmetics(attacker, victim)
    local victimSteam = tostring(victim:SteamID64())
    local deathSound = equippedEntry(victimSteam, "death_sound")
    if deathSound then
        victim:EmitSound(deathSound.sound, 80, 100, 1)
    end

    if not IsValid(attacker) or not attacker:IsPlayer() or attacker == victim then return end
    if not attacker:Alive() then return end
    local players = Core.Service("Players")
    if not players.GetCharacter(attacker) then return end
    local attackerSteam = tostring(attacker:SteamID64())

    local finisher = equippedEntry(attackerSteam, "finisher")
    if finisher then
        local gesture = _G[finisher.gesture]
        if gesture then
            attacker:AnimRestartGesture(GESTURE_SLOT_CUSTOM, gesture, true)
        end
        if finisher.effect and finisher.effect ~= "" then
            local data = EffectData()
            data:SetOrigin(victim:GetPos() + Vector(0, 0, 40))
            data:SetEntity(attacker)
            local ok, err, captured = Core.Diagnostics.Capture(util.Effect, finisher.effect, data, true)
            if not ok then Core.Diagnostics.ReportCaptured("Credits", "finisher_effect_failed", captured, "finisher effect raised: " .. Core.Diagnostics.ErrorText(captured.error), { effect = finisher.effect, expected = "util.Effect(effect, data, true) completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error }) end
        end
        if finisher.sound and finisher.sound ~= "" then
            victim:EmitSound(finisher.sound, 80, 100, 1)
        end
    end

    local killCard = equippedEntry(attackerSteam, "kill_card")
    if killCard then
        local victimCharacter = players.GetCharacter(victim)
        Core.Push(attacker, "credits.killcard", {
            entryId = killCard.id,
            material = killCard.material,
            victimName = victimCharacter and victimCharacter.name or victim:Nick(),
        })
    end
end

local function hasEntry(steamid, entryId)
    return ownedRow(steamid, entryId) ~= nil
end

local function ownedJobIds(steamid)
    local owned = {}
    local rows = Shared.Storage.Query("SELECT entry_id FROM liferp_credit_owned WHERE steamid = "
        .. Shared.Storage.Escape(steamid) .. " AND kind = 'job'")
    for _, row in ipairs(rows) do
        local entry = entryById(row.entry_id)
        if entry then owned[entry.job_id] = true end
    end
    return owned
end

local function exclusiveWeaponGroups()
    local catalog = Core.Service("catalog")
    local groups = {}
    for _, entry in ipairs(Shared.catalogEntries) do
        local group = exclusiveGroupOf(entry)
        if group then
            local def = catalog.FindItem(entry.item_id)
            if def then
                local class = catalog.WeaponClass(def)
                if class ~= "" then groups[class] = group end
            end
        end
    end
    return groups
end

local function permanentWeaponClasses(ply)
    if not IsValid(ply) then return {} end
    local steamid = tostring(ply:SteamID64())
    local rows = Shared.Storage.Query("SELECT entry_id, equipped FROM liferp_credit_owned WHERE steamid = "
        .. Shared.Storage.Escape(steamid) .. " AND kind = 'permanent_weapon'")
    local catalog = Core.Service("catalog")
    local classes, seen = {}, {}
    for _, row in ipairs(rows) do
        local entry = entryById(row.entry_id)
        local exclusive = entry ~= nil and exclusiveGroupOf(entry) ~= nil
        if entry and (not exclusive or tonumber(row.equipped) == 1) then
            local def = catalog.FindItem(entry.item_id)
            if def then
                local class = catalog.WeaponClass(def)
                if class ~= "" and not seen[class] then
                    seen[class] = true
                    classes[#classes + 1] = class
                end
            end
        end
    end
    return classes
end

local function grantedPermanentWeapon(granted)
    if type(granted) ~= "table" then return false end
    for _, grant in ipairs(granted) do
        if type(grant) == "table" and grant.kind == "permanent_weapon" and not grant.skipped then return true end
    end
    return false
end

local function refreshLoadoutFor(ply)
    if not IsValid(ply) or not ply:Alive() then return end
    local players = Core.Service("Players")
    if players and players.RefreshLoadout then players.RefreshLoadout(ply) end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function purchase(actor, entryId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        if not Shared.enabled() then Shared.throw("credits_disabled", "The credit shop is disabled.") end
        local existing = Shared.requestResult(requestId, "credits.purchase")
        if existing then return existing end

        local entry = entryById(entryId)
        if not entry then Shared.throw("entry_not_found", "That item is not in the credit shop.") end
        if entry.enabled == false then Shared.throw("entry_disabled", "That item is not available.") end

        local steamid = tostring(actor:SteamID64())
        local price = finalPrice(entry)
        local granted = {}
        local result
        Shared.Storage.Transaction(function()
            local newBalance = Shared.subtractCreditsTx(steamid, price, "Purchase:" .. entry.id, requestId, actor)
            if entry.kind == "bundle" then
                for _, content in ipairs(entry.contents) do
                    local target = entryById(content.entry_id)
                    if not target then Shared.throw("entry_not_found", "A bundle item is no longer available.") end
                    grantEntryTx(steamid, target, content.quantity, granted)
                end
            else
                grantEntryTx(steamid, entry, 1, granted)
            end
            result = { entryId = entry.id, kind = entry.kind, price = price, balance = newBalance, granted = granted }
            Shared.storeRequest(requestId, "credits.purchase", actor, result)
        end)

        if grantedPermanentWeapon(granted) then refreshLoadoutFor(actor) end
        Core.Notify(actor, string.format("Bought %s for %d credits.", entry.name, price), "success")
        Shared.SendState(actor)
        return U.Ok(result)
    end)
end

local function equip(actor, entryId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        local entry = entryById(entryId)
        if not entry then Shared.throw("entry_not_found", "That item is not in the credit shop.") end
        if not canEquipEntry(entry) then Shared.throw("not_equippable", "That item cannot be equipped.") end

        local steamid = tostring(actor:SteamID64())
        local group = groupKey(entry)
        Shared.Storage.Transaction(function()
            if not ownedRow(steamid, entry.id) then Shared.throw("not_owned", "You do not own that.") end
            Shared.Storage.Query("UPDATE liferp_credit_owned SET equipped = 0, revision = revision + 1, updated_at = "
                .. Shared.now() .. " WHERE steamid = " .. Shared.Storage.Escape(steamid)
                .. " AND group_key = " .. Shared.Storage.Escape(group))
            Shared.Storage.Query("UPDATE liferp_credit_owned SET equipped = 1, revision = revision + 1, updated_at = "
                .. Shared.now() .. " WHERE steamid = " .. Shared.Storage.Escape(steamid)
                .. " AND entry_id = " .. Shared.Storage.Escape(entry.id))
        end)

        applyCosmetics(actor)
        if entry.kind == "permanent_weapon" then refreshLoadoutFor(actor) end
        Shared.SendState(actor)
        Core.Notify(actor, string.format("Equipped %s.", entry.name), "success")
        return U.Ok({ entryId = entry.id, equipped = true })
    end)
end

local function unequip(actor, entryId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        local steamid = tostring(actor:SteamID64())
        local entry = entryById(entryId)
        Shared.Storage.Transaction(function()
            if not ownedRow(steamid, entryId) then Shared.throw("not_owned", "You do not own that.") end
            Shared.Storage.Query("UPDATE liferp_credit_owned SET equipped = 0, revision = revision + 1, updated_at = "
                .. Shared.now() .. " WHERE steamid = " .. Shared.Storage.Escape(steamid)
                .. " AND entry_id = " .. Shared.Storage.Escape(entryId))
        end)
        applyCosmetics(actor)
        if entry and entry.kind == "permanent_weapon" then refreshLoadoutFor(actor) end
        Shared.SendState(actor)
        return U.Ok({ entryId = entryId, equipped = false })
    end)
end

local function claim(actor, entryId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        local players = Core.Service("Players")
        local character = players.GetCharacter(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        local entry = entryById(entryId)
        if not entry or entry.kind ~= "special_weapon" then
            Shared.throw("not_claimable", "That item cannot be claimed.")
        end

        local steamid = tostring(actor:SteamID64())
        local requestId = Shared.Storage.GenerateId("credits_claim")
        local result
        Shared.Storage.Transaction(function()
            local left = consumeOwnedTx(steamid, entry.id, 1)
            local inventory = Core.Service("Inventory")
            local def = inventory.GetDefinition and inventory.GetDefinition(entry.item_id) or nil
            if not def then Shared.throw("item_unavailable", "The weapon item is not available.") end
            local catalog = Core.Service("catalog")
            local metadata = {
                adapter = catalog.Adapter(def),
                weapon_class = catalog.WeaponClass(def),
                single_use = true,
                credit_entry = entry.id,
            }
            local ids = inventory.DeliverPurchase(character.id, entry.item_id, 1, {
                metadata = metadata,
                forceInventory = true,
            })
            result = { entryId = entry.id, itemId = entry.item_id, ids = ids, left = left }
            Shared.storeRequest(requestId, "credits.claim", actor, result)
        end)

        local inventory = Core.Service("Inventory")
        inventory.NotifyCharacter(character.id)
        Shared.SendState(actor)
        Core.Notify(actor, string.format("Claimed %s.", entry.name), "success")
        return U.Ok(result)
    end)
end

local function storeState(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local steamid = tostring(actor:SteamID64())
    local info = Shared.AccountInfo(steamid)
    local entries = {}
    for _, entry in ipairs(Shared.catalogEntries) do
        if entry.enabled ~= false then
            entries[#entries + 1] = resolvedEntry(entry, steamid)
        end
    end
    return U.Ok({
        balance = info.balance,
        streak = info.streak,
        lastDaily = info.lastDaily,
        revision = LifeRP.Config.GetRevision(),
        entries = entries,
        owned = ownedState(steamid),
    })
end

local function sendState(ply)
    if not IsValid(ply) then return false end
    local result = storeState(ply)
    if not result.ok then return false end
    Core.Push(ply, "credits.state", result.data)
    return true
end

local function refreshOnline(steamid)
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and tostring(ply:SteamID64()) == steamid then
            applyCosmetics(ply)
            refreshLoadoutFor(ply)
            sendState(ply)
            return ply
        end
    end
    return nil
end

local function adminGrant(actor, steamid, entryId, quantity)
    return U.Try(function()
        local entry = entryById(entryId)
        if not entry then Shared.throw("entry_not_found", "That entry does not exist.") end
        quantity = U.ToInt(quantity, 1, 99)
        if not quantity then Shared.throw("invalid_quantity", "Invalid quantity.") end
        local granted = {}
        Shared.Storage.Transaction(function()
            grantEntryTx(steamid, entry, quantity, granted)
        end)
        LifeRP.Admin.Audit(actor, "credits.grant", steamid, { entryId = entryId, quantity = quantity })
        refreshOnline(steamid)
        return U.Ok({ steamid = steamid, entryId = entryId, granted = granted })
    end)
end

local function adminRevoke(actor, steamid, entryId)
    return U.Try(function()
        local removed = false
        Shared.Storage.Transaction(function()
            if ownedRow(steamid, entryId) then
                Shared.Storage.Query("DELETE FROM liferp_credit_owned WHERE steamid = "
                    .. Shared.Storage.Escape(steamid) .. " AND entry_id = " .. Shared.Storage.Escape(entryId))
                removed = true
            end
        end)
        if not removed then Shared.throw("not_owned", "That account does not own the entry.") end
        LifeRP.Admin.Audit(actor, "credits.revoke", steamid, { entryId = entryId })
        refreshOnline(steamid)
        return U.Ok({ steamid = steamid, entryId = entryId, removed = true })
    end)
end

local function adminAccountState(steamid)
    return U.Try(function()
        if type(steamid) ~= "string" or not steamid:match("^%d+$") then
            Shared.throw("invalid_target", "Invalid target account.")
        end
        local info = Shared.AccountInfo(steamid)
        return U.Ok({
            steamid = steamid,
            balance = info.balance,
            streak = info.streak,
            owned = ownedState(steamid),
        })
    end)
end

Shared.grantEntryTx = grantEntryTx
Shared.consumeOwnedTx = consumeOwnedTx
Shared.ownedRow = ownedRow
Shared.entryById = entryById
Shared.finalPrice = finalPrice
Shared.reloadCatalog = reloadCatalog
Shared.ApplyAppearance = applyAppearance
Shared.ApplyCosmetics = applyCosmetics
Shared.OnKillCosmetics = onKillCosmetics
Shared.HasEntry = hasEntry
Shared.OwnedJobIds = ownedJobIds
Shared.PermanentWeaponClasses = permanentWeaponClasses
Shared.ExclusiveWeaponGroups = exclusiveWeaponGroups
Shared.Purchase = purchase
Shared.Equip = equip
Shared.Unequip = unequip
Shared.Claim = claim
Shared.StoreState = storeState
Shared.SendState = sendState

-- =========================================================================================================
-- Registration
-- =========================================================================================================

local function adminAction(handler)
    return function(ply, data)
        return function(done)
            A.Check(ply, Enums.Privilege.ECONOMY_ADJUST, function(allowed)
                if not allowed then
                    done(U.Err("not_authorized", "You are not allowed to manage credits."))
                    return
                end
                local ok, result, captured = Core.Diagnostics.Capture(handler, ply, data)
                if not ok then
                    if U.IsThrown(captured.error) then
                        done(U.FromThrown(captured.error))
                    else
                        Core.Diagnostics.ReportCaptured("Credits", "admin_action_failed", captured,
                            "credit admin action raised: " .. Core.Diagnostics.ErrorText(captured.error), {
                                actor = tostring(ply:SteamID64() or ply:EntIndex()),
                                expected = "admin handler returns a result table",
                                found = Core.Diagnostics.ErrorText(captured.error),
                                error = captured.error,
                            })
                        done(U.Err("internal_error", "The credit admin action failed on the server."))
                    end
                    return
                end
                done(result)
            end)
        end
    end
end

Store.RawApi("HasEntry")
Store.Api("HasEntry", hasEntry)
Store.RawApi("OwnedJobIds")
Store.Api("OwnedJobIds", ownedJobIds)
Store.RawApi("PermanentWeaponClasses")
Store.Api("PermanentWeaponClasses", permanentWeaponClasses)
Store.RawApi("ExclusiveWeaponGroups")
Store.Api("ExclusiveWeaponGroups", exclusiveWeaponGroups)
Store.RawApi("ApplyAppearance")
Store.Api("ApplyAppearance", applyAppearance)
Store.RawApi("ApplyCosmetics")
Store.Api("ApplyCosmetics", applyCosmetics)
Store.Api("Purchase", purchase)
Store.Api("Equip", equip)
Store.Api("Unequip", unequip)
Store.Api("Claim", claim)
Store.Api("StoreState", storeState)

Store.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Store.Start(function()
    reloadCatalog()
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            applyCosmetics(ply)
            sendState(ply)
        end
    end

    local configService = Core.Service("Config")
    configService.OnChange("credits.store", function()
        reloadCatalog()
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) then
                applyCosmetics(ply)
                sendState(ply)
            end
        end
    end)
    Store.OnCleanup(function()
        local live = Core.Service("Config")
        live.OnChange("credits.store", nil)
    end)

    Store.Action("credits.state", function(ply)
        return storeState(ply)
    end, { rate = { max = 8, window = 10 } })

    Store.Action("credits.purchase", function(ply, data)
        return purchase(ply, data and data.entryId, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Store.Action("credits.equip", function(ply, data)
        return equip(ply, data and data.entryId)
    end, { rate = { max = 8, window = 10 } })

    Store.Action("credits.unequip", function(ply, data)
        return unequip(ply, data and data.entryId)
    end, { rate = { max = 8, window = 10 } })

    Store.Action("credits.claim", function(ply, data)
        return claim(ply, data and data.entryId)
    end, { rate = { max = 4, window = 10 } })

    Store.Action("credits.adminAdjust", adminAction(function(ply, data)
        return Shared.AdjustCredits(ply, data and data.steamid, data and data.delta,
            data and data.reason, data and data.requestId)
    end), { rate = { max = 4, window = 10 } })

    Store.Action("credits.adminGrant", adminAction(function(ply, data)
        return adminGrant(ply, data and data.steamid, data and data.entryId, data and data.quantity)
    end), { rate = { max = 4, window = 10 } })

    Store.Action("credits.adminRevoke", adminAction(function(ply, data)
        return adminRevoke(ply, data and data.steamid, data and data.entryId)
    end), { rate = { max = 4, window = 10 } })

    Store.Action("credits.adminState", adminAction(function(ply, data)
        return adminAccountState(data and data.steamid)
    end), { rate = { max = 8, window = 10 } })

    Store.Command("credits", "Open the credit shop.", function(ply)
        Core.OpenMenu(ply, "credits")
    end)

    Store.Hook("PlayerSpawn", function(ply)
        Store.TimerSimple(0.25, function()
            if IsValid(ply) then
                applyCosmetics(ply)
                refreshLoadoutFor(ply)
            end
        end)
    end)

    Store.Hook("PlayerDeath", function(ply)
        removeTrail(ply)
    end)

    Store.Hook("PlayerDisconnected", function(ply)
        removeTrail(ply)
        knownSkinClasses[ply] = nil
    end)
end)

Store.Stop(function()
    for ply in pairs(liveTrails) do removeTrail(ply) end
end)
