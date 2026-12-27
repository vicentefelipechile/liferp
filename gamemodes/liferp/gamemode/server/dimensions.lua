-- =========================================================================================================
-- LifeRP / server/dimensions.lua
-- Dimension registry overlaying independent worlds on the same map: persistent definitions, runtime assignments.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Dimensions = LifeRP.Core.Extend("dimensions")
local Shared = Dimensions.Shared

Dimensions.Requires("Storage")

local MAIN_DIMENSION = 0
local META_KEY = "dimensions:definitions"
local MAX_LABEL_LENGTH = 48
local NPC_SWEEP_INTERVAL = 1

Shared.playerDimensions = Shared.playerDimensions or {}
Shared.entityDimensions = Shared.entityDimensions or {}
Shared.definitions = Shared.definitions or {}
Shared.nextId = Shared.nextId or 1

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function configEnabled()
    -- Absent on old config revisions means enabled; an explicit false is the kill switch.
    return LifeRP.Config.Get("dimensions.enabled") ~= false
end

local function maxDimensions()
    local value = tonumber(LifeRP.Config.Get("dimensions.max_dimensions"))
    if value == nil then value = 64 end
    return math.max(0, math.floor(value))
end

local function normalizeId(value)
    local id = tonumber(value)
    if id == nil or id ~= math.floor(id) or id < 0 then return nil end
    return id
end

local function definitionExists(id)
    return id == MAIN_DIMENSION or Shared.definitions[id] ~= nil
end

local function definitionCount()
    local count = 0
    for _ in pairs(Shared.definitions) do count = count + 1 end
    return count
end

local function playerDimension(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return nil end
    return Shared.playerDimensions[ply] or MAIN_DIMENSION
end

local function entityDimension(ent)
    if not IsValid(ent) then return nil end
    if ent:IsPlayer() then return playerDimension(ent) end
    return Shared.entityDimensions[ent] or MAIN_DIMENSION
end

local function sameDimension(a, b)
    if not configEnabled() then return true end
    local first, second = entityDimension(a), entityDimension(b)
    return first ~= nil and first == second
end

local function copyDefinitions()
    local copy = {}
    for id, label in pairs(Shared.definitions) do copy[tostring(id)] = label end
    return copy
end

local function persistDefinitions(definitions, nextId)
    local storage = Shared.Storage
    local payload = { nextId = nextId, definitions = definitions }
    storage.Transaction(function()
        storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
            .. storage.Escape(META_KEY) .. ", " .. storage.Escape(storage.JsonEncode(payload)) .. ")")
    end)
    return true
end

local function loadDefinitions()
    local storage = Shared.Storage
    local row = storage.Row("SELECT value FROM liferp_meta WHERE key = " .. storage.Escape(META_KEY))
    if not row then return end
    local decoded = storage.JsonDecode(row.value, {})
    if type(decoded) ~= "table" then return end

    Shared.definitions = {}
    local nextId = tonumber(decoded.nextId) or 1
    for key, label in pairs(type(decoded.definitions) == "table" and decoded.definitions or {}) do
        local id = normalizeId(key)
        if id ~= nil and id > MAIN_DIMENSION then
            Shared.definitions[id] = tostring(label or "")
            if id + 1 > nextId then nextId = id + 1 end
        end
    end
    Shared.nextId = math.max(1, math.floor(nextId))
end

local function applyEntityToAll(ent)
    local dim = entityDimension(ent)
    if dim == nil then return end
    for _, viewer in ipairs(player.GetAll()) do
        if IsValid(viewer) then ent:SetPreventTransmit(viewer, dim ~= playerDimension(viewer)) end
    end
end

-- Held weapons transmit as independent entities, so the owner's dimension must scope them too.
local function applyWeaponsToViewer(viewer, viewerDim)
    for _, other in ipairs(player.GetAll()) do
        if IsValid(other) and other ~= viewer then
            local hidden = playerDimension(other) ~= viewerDim
            for _, weapon in ipairs(other:GetWeapons()) do
                if IsValid(weapon) then weapon:SetPreventTransmit(viewer, hidden) end
            end
        end
    end
end

local function applyToViewer(viewer)
    if not IsValid(viewer) then return end
    local viewerDim = playerDimension(viewer)
    for ent, dim in pairs(Shared.entityDimensions) do
        if not IsValid(ent) then
            Shared.entityDimensions[ent] = nil
        elseif not ent:IsPlayer() then
            ent:SetPreventTransmit(viewer, dim ~= viewerDim)
        end
    end
    for _, other in ipairs(player.GetAll()) do
        if IsValid(other) and other ~= viewer then
            other:SetPreventTransmit(viewer, playerDimension(other) ~= viewerDim)
        end
    end
    applyWeaponsToViewer(viewer, viewerDim)
end

local function refreshAll()
    for _, viewer in ipairs(player.GetAll()) do applyToViewer(viewer) end
end

-- Engine AI picks enemies by sight and PVS, blind to dimensions; drop cross-dimension targets best-effort.
local function sweepNPCs()
    for _, class in ipairs({ "npc_*", "monster_*" }) do
        for _, npc in ipairs(ents.FindByClass(class)) do
            if IsValid(npc) then
                local ok, enemy, captured = Core.Diagnostics.Capture(function() return npc:GetEnemy() end)
                if not ok then
                    Core.Diagnostics.ReportCaptured("Dimensions", "npc_get_enemy_failed", captured,
                        "GetEnemy raised for NPC class " .. npc:GetClass() .. ": " .. Core.Diagnostics.ErrorText(captured.error), {
                            class = npc:GetClass(),
                            expected = "NPC entity exposes GetEnemy() returning an entity or NULL",
                            error = captured.error,
                        })
                end
                if ok and IsValid(enemy) and enemy:IsPlayer() and not sameDimension(npc, enemy) then
                    local setOk, _, setCaptured = Core.Diagnostics.Capture(function() npc:SetEnemy(nil) end)
                    if not setOk then
                        Core.Diagnostics.ReportCaptured("Dimensions", "npc_set_enemy_failed", setCaptured,
                            "SetEnemy(nil) raised for NPC class " .. npc:GetClass() .. ": " .. Core.Diagnostics.ErrorText(setCaptured.error), {
                                class = npc:GetClass(),
                                expected = "NPC entity accepts SetEnemy(nil) to drop a cross-dimension target",
                                error = setCaptured.error,
                            })
                    end
                end
            end
        end
    end
    for _, owner in ipairs(player.GetAll()) do
        if IsValid(owner) then
            local ownerDim = playerDimension(owner)
            for _, weapon in ipairs(owner:GetWeapons()) do
                if IsValid(weapon) then
                    for _, viewer in ipairs(player.GetAll()) do
                        if IsValid(viewer) and viewer ~= owner then
                            weapon:SetPreventTransmit(viewer, ownerDim ~= playerDimension(viewer))
                        end
                    end
                end
            end
        end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function createDimension(label)
    if not configEnabled() then return U.Err("dimensions_disabled", "Dimensions are disabled.") end
    local maximum = maxDimensions()
    if maximum > 0 and definitionCount() >= maximum then
        return U.Err("dimension_limit", "The maximum number of dimensions has been reached.")
    end
    label = label == nil and "" or U.Trim(tostring(label))
    if #label > MAX_LABEL_LENGTH or U.HasControlCharacters(label) then
        return U.Err("invalid_label", "Dimension label must be at most 48 visible characters.")
    end

    local id = Shared.nextId
    local definitions = copyDefinitions()
    definitions[tostring(id)] = label
    local result = U.Try(function()
        if not persistDefinitions(definitions, id + 1) then
            return U.Err("storage_unavailable", "Dimension definitions could not be saved.")
        end
    end)
    if not result.ok then return result end

    Shared.definitions[id] = label
    Shared.nextId = id + 1
    return U.Ok(id)
end

local function destroyDimension(value)
    local id = normalizeId(value)
    if id == MAIN_DIMENSION then return U.Err("main_dimension", "The main dimension cannot be destroyed.") end
    if id == nil or Shared.definitions[id] == nil then
        return U.Err("invalid_dimension", "That dimension does not exist.")
    end

    local definitions = copyDefinitions()
    definitions[tostring(id)] = nil
    local result = U.Try(function()
        if not persistDefinitions(definitions, Shared.nextId) then
            return U.Err("storage_unavailable", "Dimension definitions could not be saved.")
        end
    end)
    if not result.ok then return result end

    Shared.definitions[id] = nil
    for ply, dim in pairs(Shared.playerDimensions) do
        if not IsValid(ply) or dim == id then Shared.playerDimensions[ply] = nil end
    end
    local affected = {}
    for ent, dim in pairs(Shared.entityDimensions) do
        if not IsValid(ent) or dim == id then
            Shared.entityDimensions[ent] = nil
            if IsValid(ent) then affected[#affected + 1] = ent end
        end
    end
    refreshAll()
    -- Unregistered entities are invisible to refreshAll, so reapply their (now main) state explicitly.
    for _, ent in ipairs(affected) do applyEntityToAll(ent) end
    return U.Ok(true)
end

local function setPlayer(ply, value)
    if not IsValid(ply) or not ply:IsPlayer() then return U.Err("invalid_player", "Invalid player.") end
    local id = normalizeId(value)
    if id == nil or not definitionExists(id) then
        return U.Err("invalid_dimension", "That dimension does not exist.")
    end
    if id ~= MAIN_DIMENSION and not configEnabled() then
        return U.Err("dimensions_disabled", "Dimensions are disabled.")
    end

    if id == MAIN_DIMENSION then Shared.playerDimensions[ply] = nil else Shared.playerDimensions[ply] = id end
    refreshAll()
    return U.Ok(id)
end

local function setEntity(ent, value)
    if not IsValid(ent) then return U.Err("invalid_entity", "Invalid entity.") end
    local world = game.GetWorld()
    if world and ent == world then return U.Err("invalid_entity", "The world cannot belong to a dimension.") end
    if ent:IsPlayer() then return setPlayer(ent, value) end

    local id = normalizeId(value)
    if id == nil or not definitionExists(id) then
        return U.Err("invalid_dimension", "That dimension does not exist.")
    end
    if id ~= MAIN_DIMENSION and not configEnabled() then
        return U.Err("dimensions_disabled", "Dimensions are disabled.")
    end

    if id == MAIN_DIMENSION then Shared.entityDimensions[ent] = nil else Shared.entityDimensions[ent] = id end
    applyEntityToAll(ent)
    return U.Ok(id)
end

local function playersIn(value)
    local id = normalizeId(value)
    local list = {}
    if id == nil then return list end
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and playerDimension(ply) == id then list[#list + 1] = ply end
    end
    return list
end

local function entitiesIn(value)
    local id = normalizeId(value)
    local list = {}
    if id == nil then return list end
    for ent, dim in pairs(Shared.entityDimensions) do
        if not IsValid(ent) then
            Shared.entityDimensions[ent] = nil
        elseif dim == id then
            list[#list + 1] = ent
        end
    end
    return list
end

local function listDimensions()
    local list = { { id = MAIN_DIMENSION, label = "Main" } }
    for id, label in pairs(Shared.definitions) do list[#list + 1] = { id = id, label = label } end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

Shared.Create = createDimension
Shared.Destroy = destroyDimension
Shared.SetPlayer = setPlayer
Shared.SetEntity = setEntity
Shared.GetPlayer = playerDimension
Shared.GetEntity = entityDimension
Shared.SameDimension = sameDimension
Shared.PlayersIn = playersIn
Shared.EntitiesIn = entitiesIn
Shared.List = listDimensions
Shared.RefreshAll = refreshAll

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Dimensions.RawApi("GetPlayer")
Dimensions.RawApi("GetEntity")
Dimensions.RawApi("SameDimension")
Dimensions.RawApi("PlayersIn")
Dimensions.RawApi("EntitiesIn")
Dimensions.RawApi("List")

Dimensions.Api("Create", createDimension)
Dimensions.Api("Destroy", destroyDimension)
Dimensions.Api("SetPlayer", setPlayer)
Dimensions.Api("SetEntity", setEntity)
Dimensions.Api("GetPlayer", playerDimension)
Dimensions.Api("GetEntity", entityDimension)
Dimensions.Api("SameDimension", sameDimension)
Dimensions.Api("PlayersIn", playersIn)
Dimensions.Api("EntitiesIn", entitiesIn)
Dimensions.Api("List", listDimensions)

Dimensions.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
    ctx.SetService(Shared)
end)

Dimensions.Health(function()
    local players, entities = 0, 0
    for _ in pairs(Shared.playerDimensions) do players = players + 1 end
    for _ in pairs(Shared.entityDimensions) do entities = entities + 1 end
    return {
        enabled = configEnabled(),
        dimensions = definitionCount(),
        assignedPlayers = players,
        assignedEntities = entities,
        maxDimensions = maxDimensions(),
    }
end)

Dimensions.Start(function()
    loadDefinitions()

    Dimensions.Hook("PlayerInitialSpawn", function()
        refreshAll()
    end)

    Dimensions.Hook("PlayerDisconnected", function(ply)
        Shared.playerDimensions[ply] = nil
    end)

    Dimensions.Hook("EntityRemoved", function(ent)
        Shared.entityDimensions[ent] = nil
    end)

    -- The world brush always collides; without this exception dimension players fall through the map.
    Dimensions.Hook("ShouldCollide", function(first, second)
        if not configEnabled() then return end
        local world = game.GetWorld()
        if world and (first == world or second == world) then return end
        local firstDim, secondDim = entityDimension(first), entityDimension(second)
        if firstDim ~= nil and secondDim ~= nil and firstDim ~= secondDim then return false end
    end)

    Dimensions.Hook("PlayerCanHearPlayersVoice", function(ply, talker)
        if not sameDimension(ply, talker) then return false end
    end)

    Dimensions.Hook("EntityTakeDamage", function(target, damageInfo)
        if not configEnabled() or not IsValid(target) then return end
        local attacker = damageInfo:GetAttacker()
        if not IsValid(attacker) or attacker == target then return end
        if not sameDimension(attacker, target) then return true end
    end)

    Dimensions.Hook("PlayerUse", function(ply, ent)
        if not sameDimension(ply, ent) then return false end
    end)

    Dimensions.Hook("AllowPlayerPickup", function(ply, ent)
        if not sameDimension(ply, ent) then return false end
    end)

    Dimensions.Hook("PhysgunPickup", function(ply, ent)
        if not sameDimension(ply, ent) then return false end
    end)

    Dimensions.Hook("GravGunPickupAllowed", function(ply, ent)
        if not sameDimension(ply, ent) then return false end
    end)

    Dimensions.Hook("CanTool", function(ply, trace)
        local ent = trace and trace.Entity
        if IsValid(ent) and not sameDimension(ply, ent) then return false end
    end)

    Dimensions.Timer(NPC_SWEEP_INTERVAL, 0, sweepNPCs)
end)
