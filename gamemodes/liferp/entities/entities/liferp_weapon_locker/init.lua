-- =========================================================================================================
-- LifeRP / entities/liferp_weapon_locker/init.lua
-- Server police weapon locker: weapon packages with per-player cooldowns.
-- Police (or mayor/chief) open it normally; a locker lockpick breaches it and
-- anyone can then take packages, dropping a physical weapon crate that police
-- must bring back to unlock that package again.
-- =========================================================================================================

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

util.AddNetworkString("liferp_locker_open")
util.AddNetworkString("liferp_locker_take")
util.AddNetworkString("liferp_locker_takeammo")
util.AddNetworkString("liferp_locker_takearmor")
util.AddNetworkString("liferp_locker_getpackages")
util.AddNetworkString("liferp_locker_packages")
util.AddNetworkString("liferp_locker_setpackages")

local FALLBACK_MODEL = "models/props_c17/lockers001a.mdl"
local LOCKED_MODELS = {
    ["models/yukon/cod/props/military/h1_fng_armory.mdl"] = true,
    ["models/props_lab/lockers.mdl"] = true,
    ["models/props_c17/lockers001a.mdl"] = true,
}
local AMMO_TYPES = { "pistol", "smg1", "ar2", "buckshot", "357", "smg1_grenade", "slam", "xbowbolt" }
local LOCKERS_BY_ID = {}

local function cfg(key, fallback)
    local value = LifeRP.Config.Get("locker." .. key)
    if value == nil then return fallback end
    return value
end

local function cfgInt(key, fallback)
    return math.floor(tonumber(cfg(key, fallback)) or fallback)
end

local function ammoOffers()
    local list = {}
    for _, ammoType in ipairs(AMMO_TYPES) do
        local amount = cfgInt("ammo_" .. ammoType, 0)
        if amount > 0 then
            list[#list + 1] = { type = ammoType, amount = amount }
        end
    end
    return list
end

local function ammoCooldown() return math.max(0, cfgInt("ammo_cooldown", 5)) end
local function armorCooldown() return math.max(0, cfgInt("armor_cooldown", 15)) end
local function packageCooldown() return math.max(0, cfgInt("package_cooldown", 30)) end

local function storage()
    return LifeRP.Core.Service("Storage")
end

local function now()
    return os.time()
end

local function breachDuration()
    return math.max(1, cfgInt("breach_duration", 120))
end

local function robberyDuration()
    return math.max(0, cfgInt("robbery_lock_duration", 600))
end

local function lockerEnabled()
    return cfg("enabled", true) ~= false
end

local function defaultPackages()
    local cooldown = packageCooldown()
    local stock = math.max(0, cfgInt("default_stock", 3))
    local regen = math.max(1, cfgInt("default_regen", 120))
    return {
        { id = "sidearm", name = "Sidearm Package", size = "small", cooldown = cooldown, stock = stock, regen = regen,
            weapons = { { class = "tfa_cso_pp2000", ammo_type = "smg1", ammo = 60 } } },
        { id = "patrol", name = "Patrol Package", size = "medium", cooldown = cooldown, stock = stock, regen = regen,
            weapons = { { class = "tfa_cso_pp2000", ammo_type = "pistol", ammo = 60 },
                        { class = "tfa_cso_mp5", ammo_type = "smg1", ammo = 120 } } },
        { id = "assault", name = "Assault Package", size = "large", cooldown = cooldown, stock = stock, regen = regen,
            weapons = { { class = "tfa_cso_m4a1", ammo_type = "ar2", ammo = 180 },
                        { class = "tfa_cso_pp2000", ammo_type = "pistol", ammo = 60 } } },
    }
end

local function getPackages()
    local storedRow = storage().Row("SELECT value FROM liferp_meta WHERE key = 'locker.packages'")
    if storedRow then
        local stored = storage().JsonDecode(storedRow.value, nil)
        if type(stored) == "table" and #stored > 0 then return stored end
    end
    return defaultPackages()
end

local function findPackage(pkgId)
    for _, pkg in ipairs(getPackages()) do
        if pkg.id == pkgId then return pkg end
    end
    return nil
end

-- Locker stock, breach/locks and cooldowns are session-only (AGENTS.md §6.2);
-- placements and package definitions stay in DB.
local sessionMeta = {}

local function isSessionKey(key)
    return string.sub(key, 1, 13) == "locker.state."
        or key == "locker.cooldowns" or key == "locker.ammo_cooldowns" or key == "locker.armor_cooldowns"
end

local function metaGet(key, fallback)
    if isSessionKey(key) then
        local value = sessionMeta[key]
        if value == nil then return fallback end
        return value
    end
    local row = storage().Row("SELECT value FROM liferp_meta WHERE key = " .. storage().Escape(key))
    if not row then return fallback end
    local decoded = storage().JsonDecode(row.value, nil)
    if decoded == nil then return fallback end
    return decoded
end

local function metaSet(key, value)
    if isSessionKey(key) then
        sessionMeta[key] = value
        return
    end
    storage().Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. storage().Escape(key) .. ", " .. storage().Escape(storage().JsonEncode(value)) .. ")")
end

local function placementsKey()
    return "lockers." .. game.GetMap()
end

local function loadPlacements()
    local list = metaGet(placementsKey(), nil)
    if type(list) ~= "table" then return {} end
    return list
end

local function savePlacements(list)
    metaSet(placementsKey(), list)
end

local function registerPlacement(ent)
    if not ent.LifeRPLockerId then return end
    local pos = ent:GetPos()
    local ang = ent:GetAngles()
    local entry = {
        id = ent.LifeRPLockerId,
        x = pos.x, y = pos.y, z = pos.z,
        pitch = ang.p, yaw = ang.y, roll = ang.r,
        scale = ent.LifeRPLockerScale,
        openJobs = ent.LifeRPLockerOpenJobs,
        pickJobs = ent.LifeRPLockerPickJobs,
        height = ent.LifeRPLockerHeight,
        model = ent.LifeRPLockerModel,
        skin = ent.LifeRPLockerSkin,
        bodygroups = ent.LifeRPLockerBodygroups,
    }
    local list = loadPlacements()
    local kept = {}
    for _, existing in ipairs(list) do
        if existing.id ~= ent.LifeRPLockerId then kept[#kept + 1] = existing end
    end
    if not ent.LifeRPVolatile then kept[#kept + 1] = entry end
    savePlacements(kept)
end

local function loadState(lockerId)
    local state = metaGet("locker.state." .. lockerId, nil)
    if type(state) ~= "table" then state = {} end
    state.locks = type(state.locks) == "table" and state.locks or {}
    state.stock = type(state.stock) == "table" and state.stock or {}
    state.breachedUntil = tonumber(state.breachedUntil) or 0
    return state
end

local function saveState(lockerId, state)
    metaSet("locker.state." .. lockerId, state)
end

-- Stock per package for one locker: nil max means unlimited (legacy packages).
-- An emptied batch refills in full once its regen timestamp is reached.
local function packageStock(lockerId, state, pkg)
    local maxStock = math.floor(tonumber(pkg.stock) or 0)
    if maxStock <= 0 then return nil, nil end
    local entry = state.stock[pkg.id]
    if type(entry) ~= "table" then
        entry = { count = maxStock, regenEnds = 0 }
        state.stock[pkg.id] = entry
    end
    entry.count = math.Clamp(math.floor(tonumber(entry.count) or maxStock), 0, maxStock)
    entry.regenEnds = math.floor(tonumber(entry.regenEnds) or 0)
    if entry.count <= 0 and entry.regenEnds > 0 and now() >= entry.regenEnds then
        entry.count = maxStock
        entry.regenEnds = 0
        saveState(lockerId, state)
    end
    return entry, maxStock
end

local function refreshStockNW(ent, state)
    local data = {}
    for _, pkg in ipairs(getPackages()) do
        local entry, maxStock = packageStock(ent.LifeRPLockerId, state, pkg)
        if entry then
            data[pkg.id] = {
                name = pkg.name or pkg.id, count = entry.count, max = maxStock, regenEnds = entry.regenEnds,
                regenLeft = math.max(0, entry.regenEnds - now()),
            }
        end
    end
    ent:SetNW2String("LifeRPLockerStock", util.TableToJSON(data))
end

local function loadCooldowns()
    local cooldowns = metaGet("locker.cooldowns", nil)
    if type(cooldowns) ~= "table" then return {} end
    return cooldowns
end

local function maxCooldownEnds(cooldowns, characterId)
    local bestEnds, bestTotal = 0, 0
    local prefix = characterId .. "|"
    for key, endsAt in pairs(cooldowns) do
        if type(key) == "string" and string.sub(key, 1, #prefix) == prefix then
            local ends = tonumber(endsAt) or 0
            if ends > bestEnds then bestEnds = ends end
        end
    end
    return bestEnds, bestTotal
end

-- Syncs this player's longest remaining cooldown per category (timestamps + totals)
-- so the client can draw the facing-locker cooldown graphic.
local function refreshPlayerCooldownNW(ply)
    if not IsValid(ply) then return end
    local character = LifeRP.Core.Service("Players").GetCharacter(ply)
    if not character then return end

    local packageEnds = 0
    local packageTotal = packageCooldown()
    local cooldowns = loadCooldowns()
    for _, pkg in ipairs(getPackages()) do
        local ends = tonumber(cooldowns[character.id .. "|" .. pkg.id]) or 0
        if ends > packageEnds then
            packageEnds = ends
            packageTotal = math.max(1, math.floor(tonumber(pkg.cooldown) or packageCooldown()))
        end
    end

    local ammoEnds = maxCooldownEnds(metaGet("locker.ammo_cooldowns", {}), character.id)
    local armorEnds = maxCooldownEnds(metaGet("locker.armor_cooldowns", {}), character.id)

    ply:SetNW2Float("LifeRPLockerCdPackageUntil", packageEnds)
    ply:SetNW2Float("LifeRPLockerCdPackageTotal", packageTotal)
    ply:SetNW2Float("LifeRPLockerCdAmmoUntil", ammoEnds)
    ply:SetNW2Float("LifeRPLockerCdAmmoTotal", math.max(1, ammoCooldown()))
    ply:SetNW2Float("LifeRPLockerCdArmorUntil", armorEnds)
    ply:SetNW2Float("LifeRPLockerCdArmorTotal", math.max(1, armorCooldown()))
end

local function canConfigureLocker(ply)
    if not IsValid(ply) then return false end
    local adminApi = LifeRP.Internal and LifeRP.Internal.Admin
    if adminApi and adminApi.Can and LifeRP.Enums and LifeRP.Enums.Privilege then
        local ok, allowed = pcall(adminApi.Can, ply, LifeRP.Enums.Privilege.CONFIG_PUBLISH)
        if ok then return allowed == true end
    end
    return ply:IsSuperAdmin() == true
end

local function isPolice(ply)
    if not IsValid(ply) then return false end
    local players = LifeRP.Core.Service("Players")
    return players.HasCapability(ply, "police.arrest") == true
        or players.HasCapability(ply, "mayor.manage") == true
        or players.HasCapability(ply, "police.chief") == true
end

local function jobInList(ply, list)
    local character = LifeRP.Core.Service("Players").GetCharacter(ply)
    if not character or not character.jobId then return false end
    for _, jobId in ipairs(list) do
        if jobId == character.jobId then return true end
    end
    return false
end

local function alarmPolice(message)
    local players = LifeRP.Core.Service("Players")
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and isPolice(ply) then
            LifeRP.Core.Notify(ply, message, "warning")
        end
    end
end

local function refreshDisplay(ent)
    local state = loadState(ent.LifeRPLockerId)
    local display = {}
    for _, pkg in ipairs(getPackages()) do
        local first = (pkg.weapons or {})[1]
        if type(first) == "table" and first.class then
            local entry = packageStock(ent.LifeRPLockerId, state, pkg)
            display[#display + 1] = { class = first.class, stockLeft = entry and entry.count or nil }
        end
    end
    ent:SetNW2String("LifeRPLockerDisplay", util.TableToJSON(display))
    refreshStockNW(ent, state)
end

function ENT:Initialize()
    local chosen = self.LifeRPLockerModel
    local model = (LOCKED_MODELS[chosen] and util.IsValidModel(chosen) and chosen)
        or (util.IsValidModel("models/yukon/cod/props/military/h1_fng_armory.mdl")
            and "models/yukon/cod/props/military/h1_fng_armory.mdl"
            or (util.IsValidModel(FALLBACK_MODEL) and FALLBACK_MODEL or "models/props_junk/wood_crate001a.mdl"))
    self:SetModel(model)
    if self.LifeRPLockerSkin then self:SetSkin(self.LifeRPLockerSkin) end
    if type(self.LifeRPLockerBodygroups) == "table" then
        for groupId, subModel in pairs(self.LifeRPLockerBodygroups) do
            self:SetBodygroup(tonumber(groupId), tonumber(subModel))
        end
    end
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    if self.LifeRPLockerScale then self:SetModelScale(self.LifeRPLockerScale, 0) end
    refreshDisplay(self)
    local physics = self:GetPhysicsObject()
    if IsValid(physics) then physics:EnableMotion(false) end

    if not self.LifeRPLockerId then
        self.LifeRPLockerId = storage().GenerateId("locker")
    end
    self:SetNW2String("LifeRPLockerId", self.LifeRPLockerId)
    LOCKERS_BY_ID[self.LifeRPLockerId] = self

    local state = loadState(self.LifeRPLockerId)
    local breached = state.breachedUntil > now()
    self:SetNW2Bool("LifeRPBreached", breached)
    self:SetNW2Float("LifeRPBreachedUntil", breached and state.breachedUntil or 0)

    if not self.LifeRPRestored then registerPlacement(self) end
    self:NextThink(CurTime() + 1)
end

function ENT:Think()
    local state = loadState(self.LifeRPLockerId)
    if state.breachedUntil > 0 and state.breachedUntil <= now() then
        state.breachedUntil = 0
        saveState(self.LifeRPLockerId, state)
        self:SetNW2Bool("LifeRPBreached", false)
        self:SetNW2Float("LifeRPBreachedUntil", 0)
        self:SetNW2Float("LifeRPBreachedRemaining", 0)
    elseif state.breachedUntil > now() then
        self:SetNW2Bool("LifeRPBreached", true)
        self:SetNW2Float("LifeRPBreachedUntil", state.breachedUntil)
        self:SetNW2Float("LifeRPBreachedRemaining", state.breachedUntil - now())
    end
    refreshStockNW(self, state)
    self:NextThink(CurTime() + 1)
    return true
end

function ENT:OnRemove()
    if self.LifeRPLockerId and LOCKERS_BY_ID[self.LifeRPLockerId] == self then
        LOCKERS_BY_ID[self.LifeRPLockerId] = nil
    end
end

function ENT:IsBreached()
    local state = loadState(self.LifeRPLockerId)
    return state.breachedUntil > now()
end

function ENT:BreachLocker()
    local state = loadState(self.LifeRPLockerId)
    state.breachedUntil = now() + breachDuration()
    saveState(self.LifeRPLockerId, state)
    self:SetNW2Bool("LifeRPBreached", true)
    self:SetNW2Float("LifeRPBreachedUntil", state.breachedUntil)
    self:SetNW2Float("LifeRPBreachedRemaining", math.max(0, state.breachedUntil - now()))
    self:EmitSound("ambient/alarms/klaxon1.wav", 80, 100, 0.6)
    alarmPolice("A weapon locker is being broken into!")
    return true
end

function ENT:CanOpen(ply)
    if not IsValid(ply) then return false end
    if type(self.LifeRPLockerOpenJobs) == "table" then return jobInList(ply, self.LifeRPLockerOpenJobs) end
    local defaults = cfg("default_open_jobs", {})
    if type(defaults) == "table" and #defaults > 0 then return jobInList(ply, defaults) end
    return isPolice(ply)
end

function ENT:CanLockpick(ply)
    if not IsValid(ply) then return false end
    if type(self.LifeRPLockerPickJobs) == "table" then return jobInList(ply, self.LifeRPLockerPickJobs) end
    local defaults = cfg("default_pick_jobs", {})
    if type(defaults) == "table" and #defaults > 0 then return jobInList(ply, defaults) end
    return true
end

function ENT:ApplyToolConfig(openJobs, pickJobs, scale, ang, height, model, skin, bodygroups, permanent)
    self.LifeRPLockerOpenJobs = openJobs
    self.LifeRPLockerPickJobs = pickJobs
    self.LifeRPLockerScale = scale
    self.LifeRPLockerVolatile = permanent == false
    if ang then self:SetAngles(ang) end
    if height ~= nil then
        local delta = height - (self.LifeRPLockerHeight or 40)
        if delta ~= 0 then
            local offset = Vector(0, 0, delta)
            offset:Rotate(ang or self:GetAngles())
            self:SetPos(self:GetPos() + offset * scale)
        end
        self.LifeRPLockerHeight = height
    end
    if LOCKED_MODELS[model] and util.IsValidModel(model) then
        self.LifeRPLockerModel = model
        self:SetModel(model)
    end
    if skin ~= nil then
        self.LifeRPLockerSkin = skin
        self:SetSkin(math.Clamp(skin, 0, self:SkinCount() - 1))
    end
    if type(bodygroups) == "table" then
        self.LifeRPLockerBodygroups = bodygroups
        for groupId, subModel in pairs(bodygroups) do
            self:SetBodygroup(tonumber(groupId), tonumber(subModel))
        end
    end
    self:SetModelScale(scale, 0)
    registerPlacement(self)
end

function ENT:ReceiveCrate(crate)
    local state = loadState(self.LifeRPLockerId)
    if crate.LifeRPPackageId then state.locks[crate.LifeRPPackageId] = nil end
    saveState(self.LifeRPLockerId, state)
    return true
end

function ENT:RemoveLocker()
    local list = loadPlacements()
    local kept = {}
    for _, entry in ipairs(list) do
        if entry.id ~= self.LifeRPLockerId then kept[#kept + 1] = entry end
    end
    savePlacements(kept)
    storage().Query("DELETE FROM liferp_meta WHERE key = " .. storage().Escape("locker.state." .. self.LifeRPLockerId))
    self:Remove()
end

function ENT:MenuData(actor)
    refreshPlayerCooldownNW(actor)
    local state = loadState(self.LifeRPLockerId)
    local players = LifeRP.Core.Service("Players")
    local character = players.GetCharacter(actor)
    local cooldowns = loadCooldowns()
    local packages = {}
    for _, pkg in ipairs(getPackages()) do
        local weapons = {}
        for _, entry in ipairs(pkg.weapons or {}) do
            weapons[#weapons + 1] = {
                class = tostring(entry.class or ""),
                label = string.gsub(tostring(entry.class or ""), "^tfa_cso_", ""),
            }
        end
        local stockEntry, stockMax = packageStock(self.LifeRPLockerId, state, pkg)
        packages[#packages + 1] = {
            id = pkg.id,
            name = pkg.name or pkg.id,
            size = pkg.size or "",
            weapons = weapons,
            cooldownLeft = character and math.max(0, (tonumber(cooldowns[character.id .. "|" .. pkg.id]) or 0) - now()) or 0,
            lockedLeft = math.max(0, (tonumber(state.locks[pkg.id]) or 0) - now()),
            stockLeft = stockEntry and stockEntry.count or nil,
            stockMax = stockMax,
            regenLeft = stockEntry and math.max(0, stockEntry.regenEnds - now()) or 0,
        }
    end

    local ammoCooldowns = metaGet("locker.ammo_cooldowns", {})
    if type(ammoCooldowns) ~= "table" then ammoCooldowns = {} end
    local ammo = {}
    for _, offer in ipairs(ammoOffers()) do
        ammo[#ammo + 1] = {
            type = offer.type,
            amount = offer.amount,
            cooldownLeft = character and math.max(0, (tonumber(ammoCooldowns[character.id .. "|" .. offer.type]) or 0) - now()) or 0,
        }
    end

    local armorCooldowns = metaGet("locker.armor_cooldowns", {})
    if type(armorCooldowns) ~= "table" then armorCooldowns = {} end
    local armor = {}
    for _, item in ipairs(LifeRP.Catalog.Items()) do
        if LifeRP.Catalog.ArmorValue(item) > 0 then
            armor[#armor + 1] = {
                id = item.id,
                name = item.name or item.id,
                value = math.floor(LifeRP.Catalog.ArmorValue(item)),
                model = item.model or "",
                cooldownLeft = character and math.max(0, (tonumber(armorCooldowns[character.id .. "|" .. item.id]) or 0) - now()) or 0,
            }
        end
    end

    return {
        breached = state.breachedUntil > now(),
        packages = packages,
        ammo = ammo,
        armor = armor,
        currentArmor = actor:Armor(),
        canConfigure = canConfigureLocker(actor),
    }
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return false end
    if not LifeRP.Core.ClaimUse(activator) then return false end
    if not lockerEnabled() then
        LifeRP.Core.Notify(activator, "Weapon lockers are disabled on this server.", "warning")
        return false
    end
    local breached = self:IsBreached()
    if not breached and not self:CanOpen(activator) then
        if activator:HasWeapon("liferp_locker_lockpick") and self:CanLockpick(activator) then
            LifeRP.Core.Notify(activator, "Mantén clic izquierdo con el lockpick apuntando al locker para forzarlo.", "info")
        else
            LifeRP.Core.Notify(activator, "Your job cannot open this locker.", "error")
        end
        return false
    end
    net.Start("liferp_locker_open")
    net.WriteEntity(self)
    net.WriteString(util.TableToJSON(self:MenuData(activator)))
    net.Send(activator)
    return true
end

function ENT:TakePackage(ply, pkgId)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
    if ply:GetPos():Distance(self:GetPos()) > 300 then
        LifeRP.Core.Notify(ply, "You are too far from the locker.", "error")
        return
    end
    local players = LifeRP.Core.Service("Players")
    local character = players.GetCharacter(ply)
    if not character then
        LifeRP.Core.Notify(ply, "Select a character first.", "error")
        return
    end
    if character.arrested then
        LifeRP.Core.Notify(ply, "You cannot take weapons while arrested.", "error")
        return
    end

    local state = loadState(self.LifeRPLockerId)
    local breached = state.breachedUntil > now()
    if not breached and not self:CanOpen(ply) then
        LifeRP.Core.Notify(ply, "Your job cannot open this locker.", "error")
        return
    end

    if not lockerEnabled() then
        LifeRP.Core.Notify(ply, "Weapon lockers are disabled on this server.", "warning")
        return
    end
    local pkg = findPackage(pkgId)
    if not pkg then
        LifeRP.Core.Notify(ply, "Unknown package.", "error")
        return
    end

    local cooldowns = loadCooldowns()
    local cooldownKey = character.id .. "|" .. pkg.id
    if (tonumber(cooldowns[cooldownKey]) or 0) > now() then
        LifeRP.Core.Notify(ply, string.format("That package is on cooldown for %d more seconds.", tonumber(cooldowns[cooldownKey]) - now()), "warning")
        return
    end
    if breached and (tonumber(state.locks[pkg.id]) or 0) > now() then
        LifeRP.Core.Notify(ply, "That weapon is locked by a robbery in progress. The crate must be returned first.", "warning")
        return
    end

    local stockEntry = packageStock(self.LifeRPLockerId, state, pkg)
    if stockEntry and stockEntry.count <= 0 then
        LifeRP.Core.Notify(ply, string.format("That package is out of stock. It regenerates in %d seconds.", math.max(0, stockEntry.regenEnds - now())), "warning")
        return
    end

    for _, entry in ipairs(pkg.weapons or {}) do
        if type(entry) == "table" and entry.class then
            if not ply:HasWeapon(entry.class) then
                local given = ply:Give(entry.class)
                if IsValid(given) then given.LifeRPLockerWeapon = true end
            end
            local ammo = tonumber(entry.ammo) or 0
            if ammo > 0 and entry.ammo_type and entry.ammo_type ~= "" then
                ply:GiveAmmo(ammo, entry.ammo_type, true)
            end
        end
    end

    cooldowns[cooldownKey] = now() + (tonumber(pkg.cooldown) or packageCooldown())
    refreshPlayerCooldownNW(ply)
    metaSet("locker.cooldowns", cooldowns)

    if stockEntry then
        stockEntry.count = stockEntry.count - 1
        if stockEntry.count <= 0 then
            stockEntry.count = 0
            stockEntry.regenEnds = now() + math.max(1, math.floor(tonumber(pkg.regen) or 120))
        end
        state.stock[pkg.id] = stockEntry
        saveState(self.LifeRPLockerId, state)
        refreshDisplay(self)
    end

    if breached then
        state.locks[pkg.id] = now() + robberyDuration()
        saveState(self.LifeRPLockerId, state)

        local crate = ents.Create("liferp_weapon_crate")
        if IsValid(crate) then
            crate.LifeRPPackageId = pkg.id
            crate.LifeRPLockerId = self.LifeRPLockerId
            crate.LifeRPItemName = pkg.name or pkg.id
            local firstWeapon = type(pkg.weapons) == "table" and pkg.weapons[1] or nil
            local wclass = type(firstWeapon) == "table" and firstWeapon.class or nil
            local wmodel = ""
            if type(wclass) == "string" and wclass ~= "" then
                local ok, def = pcall(weapons.Get, wclass)
                if ok and type(def) == "table" then wmodel = tostring(def.WorldModel or "") end
                if wmodel == "" then
                    local entries = list.Get("Weapon") or {}
                    local entry = entries[wclass]
                    if type(entry) == "table" then wmodel = tostring(entry.WorldModel or "") end
                end
            end
            crate.LifeRPWeaponModel = wmodel
            crate:SetPos(self:GetPos() + self:GetForward() * 60 + Vector(0, 0, 30))
            crate:SetAngles(Angle(0, self:GetAngles().y, 0))
            crate:Spawn()
            crate:Activate()
        end

        LifeRP.Core.Notify(ply, string.format("You stole the %s package. Its crate dropped here — move it!", pkg.name or pkg.id), "warning")
        alarmPolice("A police weapon locker was robbed! Recover the weapon crate.")
    else
        LifeRP.Core.Notify(ply, string.format("Took the %s package.", pkg.name or pkg.id), "success")
    end
end

function ENT:TakeAmmo(ply, ammoType)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
    if ply:GetPos():Distance(self:GetPos()) > 300 then
        LifeRP.Core.Notify(ply, "You are too far from the locker.", "error")
        return
    end
    local players = LifeRP.Core.Service("Players")
    local character = players.GetCharacter(ply)
    if not character then
        LifeRP.Core.Notify(ply, "Select a character first.", "error")
        return
    end
    if character.arrested then
        LifeRP.Core.Notify(ply, "You cannot take ammo while arrested.", "error")
        return
    end
    if not lockerEnabled() then
        LifeRP.Core.Notify(ply, "Weapon lockers are disabled on this server.", "warning")
        return
    end
    if not self:IsBreached() and not self:CanOpen(ply) then
        LifeRP.Core.Notify(ply, "Your job cannot open this locker.", "error")
        return
    end

    local offer
    for _, entry in ipairs(ammoOffers()) do
        if entry.type == ammoType then offer = entry break end
    end
    if not offer then
        LifeRP.Core.Notify(ply, "Unknown ammo type.", "error")
        return
    end

    local cooldowns = metaGet("locker.ammo_cooldowns", {})
    if type(cooldowns) ~= "table" then cooldowns = {} end
    local key = character.id .. "|" .. offer.type
    if (tonumber(cooldowns[key]) or 0) > now() then
        LifeRP.Core.Notify(ply, string.format("That ammo is on cooldown for %d more seconds.", tonumber(cooldowns[key]) - now()), "warning")
        return
    end

    ply:GiveAmmo(offer.amount, offer.type, true)
    cooldowns[key] = now() + ammoCooldown()
    refreshPlayerCooldownNW(ply)
    metaSet("locker.ammo_cooldowns", cooldowns)
    LifeRP.Core.Notify(ply, string.format("Took %d %s ammo.", offer.amount, offer.type), "success")
end

function ENT:TakeArmor(ply, itemId)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
    if ply:GetPos():Distance(self:GetPos()) > 300 then
        LifeRP.Core.Notify(ply, "You are too far from the locker.", "error")
        return
    end
    local players = LifeRP.Core.Service("Players")
    local character = players.GetCharacter(ply)
    if not character then
        LifeRP.Core.Notify(ply, "Select a character first.", "error")
        return
    end
    if character.arrested then
        LifeRP.Core.Notify(ply, "You cannot take armor while arrested.", "error")
        return
    end
    if not lockerEnabled() then
        LifeRP.Core.Notify(ply, "Weapon lockers are disabled on this server.", "warning")
        return
    end
    if not self:IsBreached() and not self:CanOpen(ply) then
        LifeRP.Core.Notify(ply, "Your job cannot open this locker.", "error")
        return
    end

    local definition
    for _, item in ipairs(LifeRP.Catalog.Items()) do
        if item.id == itemId and LifeRP.Catalog.ArmorValue(item) > 0 then definition = item break end
    end
    if not definition then
        LifeRP.Core.Notify(ply, "Unknown armor.", "error")
        return
    end
    local value = math.floor(LifeRP.Catalog.ArmorValue(definition))
    if value <= 0 then
        LifeRP.Core.Notify(ply, "That armor has no value.", "error")
        return
    end
    if ply:Armor() >= value then
        LifeRP.Core.Notify(ply, "You already have better armor.", "warning")
        return
    end

    local cooldowns = metaGet("locker.armor_cooldowns", {})
    if type(cooldowns) ~= "table" then cooldowns = {} end
    local key = character.id .. "|" .. definition.id
    if (tonumber(cooldowns[key]) or 0) > now() then
        LifeRP.Core.Notify(ply, string.format("That armor is on cooldown for %d more seconds.", tonumber(cooldowns[key]) - now()), "warning")
        return
    end

    ply:SetArmor(value)
    cooldowns[key] = now() + armorCooldown()
    refreshPlayerCooldownNW(ply)
    metaSet("locker.armor_cooldowns", cooldowns)
    LifeRP.Core.Notify(ply, string.format("Took %s armor (%d).", definition.name or definition.id, value), "success")
end

net.Receive("liferp_locker_take", function(_, ply)
    local lockerId = net.ReadString()
    local packageId = net.ReadString()
    local locker = LOCKERS_BY_ID[lockerId]
    if IsValid(locker) then locker:TakePackage(ply, packageId) end
end)

net.Receive("liferp_locker_takeammo", function(_, ply)
    local lockerId = net.ReadString()
    local ammoType = net.ReadString()
    local locker = LOCKERS_BY_ID[lockerId]
    if IsValid(locker) then locker:TakeAmmo(ply, ammoType) end
end)

net.Receive("liferp_locker_takearmor", function(_, ply)
    local lockerId = net.ReadString()
    local itemId = net.ReadString()
    local locker = LOCKERS_BY_ID[lockerId]
    if IsValid(locker) then locker:TakeArmor(ply, itemId) end
end)

hook.Add("InitPostEntity", "LifeRP_LockerRestore", function()
    storage().Query("DELETE FROM liferp_meta WHERE key LIKE 'locker.state.%'")
    storage().Query("DELETE FROM liferp_meta WHERE key IN ('locker.cooldowns', 'locker.ammo_cooldowns', 'locker.armor_cooldowns')")
    timer.Simple(3, function()
        for _, entry in ipairs(loadPlacements()) do
            local duplicate = false
            for _, existing in ipairs(ents.FindByClass("liferp_weapon_locker")) do
                if IsValid(existing) and existing.LifeRPLockerId == entry.id then duplicate = true break end
            end
            if duplicate then continue end
            local ent = ents.Create("liferp_weapon_locker")
            if IsValid(ent) then
                ent.LifeRPLockerId = entry.id
                ent.LifeRPLockerScale = entry.scale
                ent.LifeRPLockerOpenJobs = entry.openJobs
                ent.LifeRPLockerPickJobs = entry.pickJobs
                ent.LifeRPLockerHeight = entry.height
                ent.LifeRPLockerModel = entry.model
                ent.LifeRPLockerSkin = entry.skin
                ent.LifeRPLockerBodygroups = entry.bodygroups
                ent.LifeRPRestored = true
                ent:SetPos(Vector(tonumber(entry.x) or 0, tonumber(entry.y) or 0, tonumber(entry.z) or 0))
                ent:SetAngles(Angle(tonumber(entry.pitch) or 0, tonumber(entry.yaw) or 0, tonumber(entry.roll) or 0))
                ent:Spawn()
                ent:Activate()
            end
        end
    end)
end)

net.Receive("liferp_locker_getpackages", function(_, ply)
    local ent = net.ReadEntity()
    if IsValid(ent) and ent:GetClass() ~= "liferp_weapon_locker" then return end
    if not canConfigureLocker(ply) then return end
    net.Start("liferp_locker_packages")
    net.WriteEntity(IsValid(ent) and ent or Entity(0))
    net.WriteString(util.TableToJSON(getPackages()))
    net.Send(ply)
end)

net.Receive("liferp_locker_setpackages", function(_, ply)
    local ent = net.ReadEntity()
    local raw = net.ReadString() or ""
    if IsValid(ent) and ent:GetClass() ~= "liferp_weapon_locker" then return end
    if not canConfigureLocker(ply) then
        LifeRP.Core.Notify(ply, "Only superadmins can configure lockers.", "error")
        return
    end

    local decoded = util.JSONToTable(raw)
    if (type(decoded) ~= "table") then
        LifeRP.Core.Notify(ply, "Invalid package data.", "error")
        return
    end

    local clean = {}
    for _, pkg in ipairs(decoded) do
        if (#clean >= 12) then break end
        if (type(pkg) == "table") then
            local id = string.lower(tostring(pkg.id or ""))
            if (string.match(id, "^[a-z0-9_]+$") and #id <= 32) then
                local weapons = {}
                for _, entry in ipairs(pkg.weapons or {}) do
                    if (type(entry) == "table" and #weapons < 8) then
                        local className = tostring(entry.class or "")
                        if (string.match(className, "^[a-z0-9_%-]+$")) then
                            weapons[#weapons + 1] = {
                                class = className,
                                ammo_type = string.sub(tostring(entry.ammo_type or ""), 1, 48),
                                ammo = math.Clamp(math.floor(tonumber(entry.ammo) or 0), 0, 100000),
                                preview_model = string.sub(tostring(entry.preview_model or ""), 1, 160),
                            }
                        end
                    end
                end
                if (#weapons > 0) then
                    clean[#clean + 1] = {
                        id = id,
                        name = string.sub(tostring(pkg.name or id), 1, 48),
                        size = (pkg.size == "small" or pkg.size == "large") and pkg.size or "medium",
                        cooldown = math.Clamp(math.floor(tonumber(pkg.cooldown) or 60), 0, 86400),
                        stock = math.Clamp(math.floor(tonumber(pkg.stock) or 0), 0, 50),
                        regen = math.Clamp(math.floor(tonumber(pkg.regen) or 120), 0, 86400),
                        weapons = weapons,
                    }
                end
            end
        end
    end

    if (#clean == 0) then
        LifeRP.Core.Notify(ply, "No valid packages in that data.", "error")
        return
    end

    metaSet("locker.packages", clean)
    for _, locker in pairs(LOCKERS_BY_ID) do
        if IsValid(locker) then refreshDisplay(locker) end
    end
    LifeRP.Core.Notify(ply, string.format("Saved %d locker package(s).", #clean), "success")
end)
