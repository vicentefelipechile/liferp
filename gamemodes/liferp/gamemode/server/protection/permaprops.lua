-- =========================================================================================================
-- LifeRP / server/protection/permaprops.lua
-- Permanent map props: superadmins save entities to the map's permadeath list
-- (in liferp_meta) with the PermaProps tool; they respawn on every map load.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Perma = LifeRP.Core.Extend("protection").To("permaprops")
local Shared = Perma.Category().Shared

local MAX_PERMAPROPS = 500
local BLACKLIST_PREFIXES = { "func_", "info_", "env_", "light", "logic_", "point_", "skybox" }

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function metaKey()
    return "permaprops." .. game.GetMap()
end

local function loadList()
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(metaKey()))
    if not row then return {} end
    local decoded = Shared.Storage.JsonDecode(row.value, nil)
    if type(decoded) ~= "table" then return {} end
    return decoded
end

local function saveList(list)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(metaKey()) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(list)) .. ")")
end

local function isSuperAdmin(actor)
    return IsValid(actor) and actor:IsSuperAdmin() == true
end

local function isSaveable(ent)
    if not IsValid(ent) or ent:IsPlayer() or ent:IsNPC() or ent:IsWeapon() then return false end
    local class = ent:GetClass()
    if class == "worldspawn" then return false end
    for _, prefix in ipairs(BLACKLIST_PREFIXES) do
        if string.sub(class, 1, #prefix) == prefix then return false end
    end
    return ent:GetModel() ~= ""
end

local function capture(ent, existingId)
    local pos = ent:GetPos()
    local ang = ent:GetAngles()
    local color = ent:GetColor()
    local physics = ent:GetPhysicsObject()
    return {
        id = existingId or Shared.Storage.GenerateId("perma"),
        class = ent:GetClass(),
        model = ent:GetModel(),
        pos = { x = pos.x, y = pos.y, z = pos.z },
        ang = { p = ang.p, y = ang.y, r = ang.r },
        skin = ent:GetSkin(),
        material = ent:GetMaterial() or "",
        color = { r = color.r, g = color.g, b = color.b, a = color.a },
        frozen = IsValid(physics) and not physics:IsMotionEnabled(),
    }
end

local function spawnEntry(entry)
    if type(entry) ~= "table" or type(entry.class) ~= "string" or type(entry.pos) ~= "table" then return nil end
    local ent = ents.Create(entry.class)
    if not IsValid(ent) then return nil end
    if type(entry.model) == "string" and entry.model ~= "" then ent:SetModel(entry.model) end
    ent:SetPos(Vector(tonumber(entry.pos.x) or 0, tonumber(entry.pos.y) or 0, tonumber(entry.pos.z) or 0))
    if type(entry.ang) == "table" then
        ent:SetAngles(Angle(tonumber(entry.ang.p) or 0, tonumber(entry.ang.y) or 0, tonumber(entry.ang.r) or 0))
    end
    if type(entry.skin) == "number" then ent:SetSkin(entry.skin) end
    if type(entry.material) == "string" and entry.material ~= "" then ent:SetMaterial(entry.material) end
    if type(entry.color) == "table" then
        ent:SetColor(Color(
            tonumber(entry.color.r) or 255, tonumber(entry.color.g) or 255,
            tonumber(entry.color.b) or 255, tonumber(entry.color.a) or 255))
    end
    ent:Spawn()
    ent:Activate()
    ent.LifeRPPermaProp = true
    ent.LifeRPPermaID = entry.id
    local physics = ent:GetPhysicsObject()
    if IsValid(physics) and entry.frozen then
        physics:EnableMotion(false)
        physics:Sleep()
    end
    return ent
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function savePermaProp(actor, ent)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not isSuperAdmin(actor) then return U.Err("not_authorized", "Only superadmins can manage permaprops.") end
    if not isSaveable(ent) then return U.Err("not_saveable", "That entity cannot be saved as a permaprop.") end

    local list = loadList()
    local savedId = ent.LifeRPPermaID
    local updated = false
    for index, entry in ipairs(list) do
        if savedId and entry.id == savedId then
            list[index] = capture(ent, savedId)
            updated = true
            break
        end
    end
    if not updated then
        if #list >= MAX_PERMAPROPS then return U.Err("permaprop_limit", "This map already has the maximum number of permaprops.") end
        local entry = capture(ent, nil)
        list[#list + 1] = entry
        ent.LifeRPPermaID = entry.id
    end
    ent.LifeRPPermaProp = true
    saveList(list)
    Core.Notify(actor, updated and "Permaprop updated." or "Permaprop saved.", "success")
    return U.Ok({ id = ent.LifeRPPermaID, updated = updated, count = #list })
end

local function removePermaProp(actor, ent)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not isSuperAdmin(actor) then return U.Err("not_authorized", "Only superadmins can manage permaprops.") end
    if not IsValid(ent) or not ent.LifeRPPermaID then return U.Err("not_permaprop", "That entity is not a permaprop.") end

    local list = loadList()
    local kept = {}
    for _, entry in ipairs(list) do
        if entry.id ~= ent.LifeRPPermaID then kept[#kept + 1] = entry end
    end
    saveList(kept)
    ent:Remove()
    Core.Notify(actor, "Permaprop removed.", "success")
    return U.Ok({ count = #kept })
end

local function restorePermaProps()
    local spawned = 0
    for _, entry in ipairs(loadList()) do
        if IsValid(spawnEntry(entry)) then spawned = spawned + 1 end
    end
    return spawned
end

local function reloadPermaProps(actor)
    if actor ~= nil and IsValid(actor) and not isSuperAdmin(actor) then
        return U.Err("not_authorized", "Only superadmins can manage permaprops.")
    end
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and ent.LifeRPPermaProp then ent:Remove() end
    end
    local spawned = restorePermaProps()
    if IsValid(actor) then
        Core.Notify(actor, string.format("Reloaded %d permaprop(s).", spawned), "success")
    end
    return U.Ok({ spawned = spawned })
end

Shared.SavePermaProp = savePermaProp
Shared.RemovePermaProp = removePermaProp
Shared.ReloadPermaProps = reloadPermaProps
Shared.RestorePermaProps = restorePermaProps

Perma.Api("SavePermaProp", savePermaProp)
Perma.Api("RemovePermaProp", removePermaProp)
Perma.Api("ReloadPermaProps", reloadPermaProps)

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Perma.Start(function()
    Perma.Hook("InitPostEntity", function()
        Perma.TimerSimple(3, restorePermaProps)
    end)
end)
