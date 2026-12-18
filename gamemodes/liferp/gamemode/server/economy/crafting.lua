-- =========================================================================================================
-- LifeRP / server/economy/crafting.lua
-- Crafting recipes and station placement (per map persistence).
-- Sessions live in economy.crafting.sessions.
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

local Crafting = LifeRP.Core.Extend("economy").To("crafting")
local Shared = Crafting.Category().Shared

local CRAFT_SESSIONS_META_KEY = "craft_sessions"
local CRAFT_STATION_MODEL = "models/props_c17/consolebox01a.mdl"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function craftRange()
    return math.max(32, tonumber(LifeRP.Config.Get("economy.craft_range")) or 180)
end

local function stationsMetaKey(map) return "craft_stations:" .. tostring(map) end
local function recipesMetaKey(map) return "craft_recipes:" .. tostring(map) end

local function loadJsonMeta(key)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(key))
    local value = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(value) ~= "table" then value = {} end
    return value
end

local function saveJsonMeta(key, value)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(key) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(value)) .. ")")
end

local function loadCraftStations(map) return loadJsonMeta(stationsMetaKey(map)) end
local function loadCraftRecipes(map) return loadJsonMeta(recipesMetaKey(map)) end
local function loadCraftSessions() return loadJsonMeta(CRAFT_SESSIONS_META_KEY) end
local function saveCraftSessions(sessions) saveJsonMeta(CRAFT_SESSIONS_META_KEY, sessions) end

local function findCraftStationByName(name, map)
    name = string.lower(tostring(name or ""))
    for id, station in pairs(loadCraftStations(map or game.GetMap())) do
        if type(station) == "table" and string.lower(tostring(station.name or "")) == name then
            station.id = station.id or id
            return station
        end
    end
    return nil
end

local function removeCraftStationEntities()
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and ent.LifeRPCraftStationId then ent:Remove() end
    end
end

local function spawnCraftStationEntity(station)
    local ent = ents.Create("prop_dynamic")
    if not IsValid(ent) then return nil end
    ent:SetModel(CRAFT_STATION_MODEL)
    ent:SetPos(Vector(tonumber(station.x) or 0, tonumber(station.y) or 0, tonumber(station.z) or 0))
    ent:SetAngles(Angle(0, tonumber(station.heading) or 0, 0))
    ent:Spawn()
    ent:SetSolid(SOLID_BBOX)
    ent:SetMoveType(MOVETYPE_NONE)
    ent:SetNWString("LifeRP.CraftStation", station.name or "Crafting Station")
    ent.LifeRPCraftStationId = station.id
    ent:DrawShadow(false)
    return ent
end

local function refreshCraftStationEntities()
    removeCraftStationEntities()
    for _, station in pairs(loadCraftStations(game.GetMap())) do
        if type(station) == "table" then spawnCraftStationEntity(station) end
    end
end

local function craftItemName(id)
    local def = Shared.itemById(id)
    return def and def.name or tostring(id)
end

local function publicRecipe(recipe)
    local ingredients, results = {}, {}
    for _, entry in ipairs(recipe.ingredients or {}) do
        ingredients[#ingredients + 1] = { itemId = entry.itemId, name = craftItemName(entry.itemId), quantity = entry.quantity }
    end
    for _, entry in ipairs(recipe.results or {}) do
        results[#results + 1] = { itemId = entry.itemId, name = craftItemName(entry.itemId), quantity = entry.quantity }
    end
    return {
        id = recipe.id, name = recipe.name, stationName = recipe.stationName,
        duration = recipe.duration, ingredients = ingredients, results = results,
        requirements = U.Copy(recipe.requirements or {}), updatedAt = recipe.updatedAt,
    }
end

local function craftPublicSession(session)
    if not session then return nil end
    return {
        characterId = session.characterId, recipeId = session.recipeId, recipeName = session.recipeName,
        stationName = session.stationName, duration = session.duration, remaining = session.remaining,
        status = session.status, paused = session.paused, startedAt = session.startedAt,
        ingredients = session.ingredients, results = session.results,
        resultNames = (function()
            local list = {}
            for _, r in ipairs(session.results or {}) do
                list[#list + 1] = { itemId = r.itemId, name = craftItemName(r.itemId), quantity = r.quantity }
            end
            return list
        end)(),
    }
end

local function pushCraftState(characterId)
    local players = Core.Service("Players")
    local ply = players and players.GetPlayerByCharacterId and players.GetPlayerByCharacterId(characterId) or nil
    if IsValid(ply) then
        local sessions = loadCraftSessions()
        Core.Push(ply, "economy.craft", craftPublicSession(sessions[characterId]))
    end
end

local function validateRecipeEntries(entries, label)
    if type(entries) ~= "table" or #entries == 0 then return nil, label .. " must be a non-empty list." end
    if #entries > 20 then return nil, label .. " has too many entries." end
    local out, seen = {}, {}
    for _, entry in ipairs(entries) do
        if type(entry) ~= "table" then return nil, label .. " entries must be objects with itemId and quantity." end
        local def = Shared.itemById(entry.itemId)
        if not def or def.enabled == false then
            return nil, string.format("%s references unknown or disabled item: %s", label, tostring(entry.itemId))
        end
        local quantity = U.ToInt(entry.quantity, 1, 100)
        if not quantity then return nil, label .. " quantity must be 1-100." end
        if seen[def.id] then return nil, label .. " contains duplicate item: " .. def.id end
        seen[def.id] = true
        out[#out + 1] = { itemId = def.id, quantity = quantity }
    end
    return out
end

Crafting.Service.CraftRange = craftRange
Crafting.Service.LoadJsonMeta = loadJsonMeta
Crafting.Service.SaveJsonMeta = saveJsonMeta
Crafting.Service.LoadCraftStations = loadCraftStations
Crafting.Service.LoadCraftRecipes = loadCraftRecipes
Crafting.Service.LoadCraftSessions = loadCraftSessions
Crafting.Service.SaveCraftSessions = saveCraftSessions
Crafting.Service.FindCraftStationByName = findCraftStationByName
Crafting.Service.CraftItemName = craftItemName
Crafting.Service.CraftPublicSession = craftPublicSession
Crafting.Service.PushCraftState = pushCraftState
Crafting.Service.StationsMetaKey = stationsMetaKey
Crafting.Service.RecipesMetaKey = recipesMetaKey

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function recipeList(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local map = game.GetMap()
    local recipes, stations = {}, {}
    for _, recipe in pairs(loadCraftRecipes(map)) do
        if type(recipe) == "table" then recipes[#recipes + 1] = publicRecipe(recipe) end
    end
    table.sort(recipes, function(a, b) return tostring(a.name):lower() < tostring(b.name):lower() end)
    for id, station in pairs(loadCraftStations(map)) do
        if type(station) == "table" then
            stations[#stations + 1] = { id = station.id or id, name = station.name, x = station.x, y = station.y, z = station.z }
        end
    end
    table.sort(stations, function(a, b) return tostring(a.name):lower() < tostring(b.name):lower() end)
    local players = Core.Service("Players")
    local characterId = players and players.GetCharacterId and players.GetCharacterId(actor) or nil
    local session = characterId and loadCraftSessions()[characterId] or nil
    return U.Ok({
        map = map, recipes = recipes, stations = stations, craft = craftPublicSession(session),
        range = craftRange(),
    })
end

local function saveRecipe(actor, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to edit crafting recipes.")
    end
    if type(data) ~= "table" then return U.Err("invalid_request", "Invalid recipe.") end
    local map = game.GetMap()
    local name = U.Trim(tostring(data.name or ""))
    if #name < 1 or #name > 48 or U.HasControlCharacters(name) then
        return U.Err("invalid_name", "Recipe name must be 1-48 visible characters.")
    end
    local stationName = U.Trim(tostring(data.stationName or "hand"))
    if stationName == "" then stationName = "hand" end
    if string.lower(stationName) ~= "hand" and not findCraftStationByName(stationName, map) then
        return U.Err("invalid_station", "Recipe station does not match any placed station on this map: " .. stationName)
    end
    local duration = U.ToInt(data.duration, 1, 3600)
    if not duration then return U.Err("invalid_duration", "Duration must be 1-3600 seconds.") end
    local ingredients, ingErr = validateRecipeEntries(data.ingredients, "Ingredients")
    if not ingredients then return U.Err("invalid_ingredients", ingErr) end
    local results, resErr = validateRecipeEntries(data.results, "Results")
    if not results then return U.Err("invalid_results", resErr) end
    local requirements = {}
    if type(data.requirements) == "table" then
        local jobs = {}
        for _, job in ipairs(LifeRP.Config.Get("jobs") or {}) do jobs[job.id] = true end
        local seen = {}
        for _, jobId in ipairs(data.requirements) do
            if type(jobId) ~= "string" or not jobs[jobId] then
                return U.Err("invalid_requirement", "Requirement references unknown job: " .. tostring(jobId))
            end
            if not seen[jobId] then seen[jobId] = true; requirements[#requirements + 1] = jobId end
        end
    elseif data.requirements ~= nil then
        return U.Err("invalid_requirement", "Requirements must be a list of job ids.")
    end
    local recipes = loadCraftRecipes(map)
    local id = type(data.id) == "string" and data.id ~= "" and data.id or nil
    if not id then
        repeat
            id = "recipe_" .. util.SHA1(string.format("%s|%s|%d|%d", map, name, Shared.now(),
                math.random(1, 1000000000))):sub(1, 16)
        until recipes[id] == nil
    end
    local recipe = {
        id = id, name = name, stationName = stationName == "hand" and "hand" or findCraftStationByName(stationName, map).name,
        duration = duration, ingredients = ingredients, results = results,
        requirements = requirements, updatedAt = Shared.now(),
    }
    Shared.Storage.Transaction(function()
        local current = loadCraftRecipes(map)
        current[id] = recipe
        saveJsonMeta(recipesMetaKey(map), current)
    end)
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.recipeSave", id, {
            map = map, name = name, station = recipe.stationName, duration = duration,
            ingredients = ingredients, results = results, requirements = requirements,
        })
    end
    return U.Ok(publicRecipe(recipe))
end

local function removeRecipe(actor, recipeId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to edit crafting recipes.")
    end
    if type(recipeId) ~= "string" or recipeId == "" then return U.Err("invalid_recipe", "Invalid recipe.") end
    local map = game.GetMap()
    local removed = false
    Shared.Storage.Transaction(function()
        local recipes = loadCraftRecipes(map)
        if recipes[recipeId] ~= nil then
            recipes[recipeId] = nil
            saveJsonMeta(recipesMetaKey(map), recipes)
            removed = true
        end
    end)
    if not removed then return U.Err("recipe_not_found", "That recipe does not exist on this map.") end
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.recipeRemove", recipeId, { map = map })
    end
    return U.Ok({ removed = recipeId })
end

local function placeCraftStation(actor, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to place crafting stations.")
    end
    data = type(data) == "table" and data or {}
    local name = U.Trim(tostring(data.name or "Workbench"))
    if #name < 1 or #name > 32 or U.HasControlCharacters(name) then
        return U.Err("invalid_name", "Station name must be 1-32 visible characters.")
    end
    local map = game.GetMap()
    local stations = loadCraftStations(map)
    for _, existing in pairs(stations) do
        if type(existing) == "table" and string.lower(existing.name or "") == string.lower(name) then
            return U.Err("station_name_exists", "A station with that name already exists on this map.")
        end
    end
    local x, y, z = tonumber(data.x), tonumber(data.y), tonumber(data.z)
    if not (x and y and z) then
        local trace = actor:GetEyeTrace()
        if trace and trace.Hit and trace.HitPos:Distance(actor:GetPos()) <= 600 then
            x, y, z = trace.HitPos.x, trace.HitPos.y, trace.HitPos.z
        else
            local position = actor:GetPos() + actor:GetAimVector() * 64
            x, y, z = position.x, position.y, position.z
        end
    end
    local id
    repeat
        id = "station_" .. util.SHA1(string.format("%s|%s|%.2f|%.2f|%.2f|%d|%d", map, name, x, y, z, Shared.now(),
            math.random(1, 1000000000))):sub(1, 16)
    until stations[id] == nil
    local station = { id = id, name = name, x = x, y = y, z = z,
        heading = tonumber(data.heading) or (IsValid(actor) and actor:EyeAngles().y or 0), createdAt = Shared.now() }
    Shared.Storage.Transaction(function()
        local current = loadCraftStations(map)
        current[id] = station
        saveJsonMeta(stationsMetaKey(map), current)
    end)
    spawnCraftStationEntity(station)
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.craftStationPlace", id, { map = map, name = name, x = x, y = y, z = z })
    end
    return U.Ok(station)
end

local function removeCraftStation(actor, stationId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to remove crafting stations.")
    end
    if type(stationId) ~= "string" or stationId == "" then return U.Err("invalid_station", "Invalid station.") end
    local map = game.GetMap()
    local removed = false
    Shared.Storage.Transaction(function()
        local stations = loadCraftStations(map)
        if stations[stationId] ~= nil then
            stations[stationId] = nil
            saveJsonMeta(stationsMetaKey(map), stations)
            removed = true
        end
    end)
    if not removed then return U.Err("station_not_found", "That station does not exist on this map.") end
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and ent.LifeRPCraftStationId == stationId then ent:Remove() end
    end
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.craftStationRemove", stationId, { map = map })
    end
    return U.Ok({ removed = stationId })
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Crafting.Api("RecipeList", recipeList)
Crafting.Api("SaveRecipe", saveRecipe)
Crafting.Api("RemoveRecipe", removeRecipe)
Crafting.Api("PlaceCraftStation", placeCraftStation)
Crafting.Api("RemoveCraftStation", removeCraftStation)

Crafting.Start(function()
    Crafting.Action("economy.recipes", function(ply)
        return recipeList(ply)
    end, { rate = { max = 10, window = 10 } })

    Crafting.Action("admin.recipeSave", function(ply, data)
        return saveRecipe(ply, data)
    end, { rate = { max = 6, window = 10 } })

    Crafting.Action("admin.recipeRemove", function(ply, data)
        return removeRecipe(ply, data and data.id)
    end, { rate = { max = 6, window = 10 } })

    Crafting.Action("admin.craftStationPlace", function(ply, data)
        return placeCraftStation(ply, data)
    end, { rate = { max = 4, window = 10 } })

    Crafting.Action("admin.craftStationRemove", function(ply, data)
        return removeCraftStation(ply, data and data.id)
    end, { rate = { max = 6, window = 10 } })

    Crafting.Command("craft", "Open crafting (hand recipes or near a crafting station).", function(ply)
        local station
        for id, candidate in pairs(loadCraftStations(game.GetMap())) do
            if type(candidate) == "table" then
                local dist = ply:GetPos():Distance(Vector(tonumber(candidate.x) or 0, tonumber(candidate.y) or 0, tonumber(candidate.z) or 0))
                if dist <= craftRange() then candidate.id = candidate.id or id; station = candidate; break end
            end
        end
        Core.OpenMenu(ply, "craft", station and { stationId = station.id, stationName = station.name } or {})
    end)

    Crafting.Hook("PlayerUse", function(ply, ent)
        if not IsValid(ent) or not ent.LifeRPCraftStationId then return end
        local station = loadCraftStations(game.GetMap())[ent.LifeRPCraftStationId]
        if type(station) == "table" and ply:GetPos():Distance(Vector(tonumber(station.x) or 0,
            tonumber(station.y) or 0, tonumber(station.z) or 0)) <= craftRange() then
            Core.OpenMenu(ply, "craft", { stationId = station.id, stationName = station.name })
            return false
        end
    end)

    removeCraftStationEntities()
    timer.Simple(0.5, function() refreshCraftStationEntities() end)
end)
