-- =========================================================================================================
-- LifeRP / server/economy/collection.lua
-- Collection resources (persisted in liferp_meta under one key per map).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Collection = LifeRP.Core.Extend("economy").To("collection")
local Shared = Collection.Category().Shared

Collection.Requires("economy.buyers", "economy.contracts")

local COLLECTION_RANGE = 140
local collectionSessions = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function collectionKey(map)
    return "collection_nodes:" .. tostring(map)
end

local function loadCollectionNodes(map)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(collectionKey(map)))
    local nodes = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(nodes) ~= "table" then nodes = {} end
    return nodes
end

local function saveCollectionNodes(map, nodes)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(collectionKey(map)) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(nodes)) .. ")")
end

local function refreshCollectionNode(node, timestamp)
    node.remaining = tonumber(node.remaining) or 0
    node.quantity = tonumber(node.quantity) or 1
    node.respawn = tonumber(node.respawn) or 60
    node.readyAt = tonumber(node.readyAt) or 0
    if node.remaining >= node.quantity then
        node.remaining = node.quantity
        if node.readyAt ~= 0 then
            node.readyAt = 0
            return true
        end
        return false
    end
    if node.readyAt <= 0 then
        node.readyAt = timestamp + node.respawn
        return true
    end
    if timestamp < node.readyAt then return false end
    local steps = math.floor((timestamp - node.readyAt) / math.max(1, node.respawn)) + 1
    local before = node.remaining
    node.remaining = math.min(node.quantity, node.remaining + steps)
    if node.remaining >= node.quantity then
        node.remaining = node.quantity
        node.readyAt = 0
    else
        node.readyAt = node.readyAt + steps * node.respawn
    end
    return node.remaining ~= before or true
end

local function collectionNodeList(map, timestamp)
    local nodes = loadCollectionNodes(map)
    local changed = false
    local list = {}
    for id, node in pairs(nodes) do
        if type(node) == "table" then
            node.id = node.id or id
            if refreshCollectionNode(node, timestamp) then changed = true end
            local item = Shared.itemById(node.itemId)
            list[#list + 1] = {
                id = node.id,
                itemId = node.itemId,
                itemName = item and item.name or tostring(node.itemId),
                quantity = node.quantity,
                remaining = node.remaining,
                duration = tonumber(node.duration) or 5,
                respawn = node.respawn,
                readyAt = node.readyAt,
                availableAt = node.remaining <= 0 and node.readyAt or nil,
                refillAt = node.remaining > 0 and node.remaining < node.quantity and node.readyAt or nil,
                x = tonumber(node.x) or 0,
                y = tonumber(node.y) or 0,
                z = tonumber(node.z) or 0,
            }
        end
    end
    if changed then saveCollectionNodes(map, nodes) end
    table.sort(list, function(a, b) return tostring(a.id) < tostring(b.id) end)
    return list, nodes
end

local function notifyCollectionState()
    local timestamp = Shared.now()
    local map = game.GetMap()
    local list = collectionNodeList(map, timestamp)
    local payload = { map = map, nodes = list, serverTime = timestamp }
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then Core.Push(ply, "collection.state", payload) end
    end
end

local function notifyCollectionProgress(ply, session)
    if not IsValid(ply) then return end
    if not session then
        Core.Push(ply, "collection.progress", { active = false })
        return
    end
    Core.Push(ply, "collection.progress", {
        active = true,
        nodeId = session.nodeId,
        itemId = session.itemId,
        startedAt = session.startedAt,
        duration = session.duration,
    })
end

local function collectionDistance(ply, node)
    if not IsValid(ply) then return math.huge end
    local position = ply:GetPos()
    local target = Vector(tonumber(node.x) or 0, tonumber(node.y) or 0, tonumber(node.z) or 0)
    return position:Distance(target)
end

local function collectionDepletedError(node, timestamp)
    local seconds = math.max(1, (tonumber(node.readyAt) or timestamp) - timestamp)
    return U.Err("resource_depleted", string.format("Resource depleted. Next unit available in %ds.", seconds), {
        readyAt = node.readyAt,
        secondsRemaining = seconds,
    })
end

local function refreshCollectionNodeEntities()
    Shared.removeMarkerEntities("LifeRPCollectionNodeId")
    for id, node in pairs(loadCollectionNodes(game.GetMap())) do
        if type(node) == "table" then
            local def = Shared.itemById(node.itemId)
            local model = def and def.model or nil
            if not model or not util.IsValidModel(model) then model = "models/props_lab/monitor01a.mdl" end
            local ent = ents.Create("prop_dynamic")
            if IsValid(ent) then
                ent:SetModel(model)
                ent:SetPos(Vector(tonumber(node.x) or 0, tonumber(node.y) or 0, tonumber(node.z) or 0))
                ent:Spawn()
                ent:SetSolid(SOLID_BBOX)
                ent:SetMoveType(MOVETYPE_NONE)
                ent:SetNWString("LifeRP.CollectionNode", def and def.name or node.itemId)
                ent.LifeRPCollectionNodeId = node.id or id
                ent:DrawShadow(false)
            end
        end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function collectionList(ply)
    local map = game.GetMap()
    local list = collectionNodeList(map, Shared.now())
    return U.Ok({ map = map, nodes = list, serverTime = Shared.now() })
end

local function collectStart(ply, nodeId)
    if not IsValid(ply) then return U.Err("invalid_actor", "Invalid player.") end
    if not ply:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if type(nodeId) ~= "string" or nodeId == "" then return U.Err("invalid_resource", "Invalid resource.") end
    local players = Core.Service("Players")
    local character = players.GetCharacter(ply)
    if not character then return U.Err("no_character", "Select a character first.") end
    if character.arrested then return U.Err("arrested", "You cannot collect while arrested.") end
    local inventory = Core.Service("Inventory")
    local map = game.GetMap()
    local timestamp = Shared.now()
    local list, nodes = collectionNodeList(map, timestamp)
    local node = nodes[nodeId]
    if type(node) ~= "table" then return U.Err("resource_not_found", "That resource does not exist on this map.") end
    if collectionDistance(ply, node) > COLLECTION_RANGE then
        return U.Err("too_far", "Move closer to the resource.")
    end
    if (tonumber(node.remaining) or 0) <= 0 then return collectionDepletedError(node, timestamp) end
    local okSpace, spaceError = inventory.CanDeliver(character.id, node.itemId, 1)
    if not okSpace then
        if spaceError == "inventory_full" then
            return U.Err("inventory_full", "Your containers have no space for that item.")
        end
        return U.Err(spaceError or "item_unavailable", "That resource cannot be collected right now.")
    end
    local duration = math.max(1, tonumber(node.duration) or 5)
    local session = {
        nodeId = nodeId,
        characterId = character.id,
        itemId = node.itemId,
        startedAt = CurTime(),
        duration = duration,
    }
    collectionSessions[ply] = session
    notifyCollectionProgress(ply, session)
    return U.Ok({
        nodeId = nodeId,
        itemId = node.itemId,
        itemName = (Shared.itemById(node.itemId) or {}).name or node.itemId,
        duration = duration,
        startedAt = session.startedAt,
        remaining = tonumber(node.remaining) or 0,
    })
end

local function collectFinish(ply, requestId)
    if not IsValid(ply) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local kind = "collection.finish"
        local existing = Shared.requestResult(requestId, kind)
        if existing then return existing end
        if not ply:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        local players = Core.Service("Players")
        local character = players.GetCharacter(ply)
        if not character then Shared.throw("no_character", "Select a character first.") end
        local session = collectionSessions[ply]
        if not session or session.characterId ~= character.id then
            Shared.throw("no_active_collection", "No collection is in progress.")
        end
        local elapsed = CurTime() - session.startedAt
        if elapsed < session.duration - 0.05 then
            Shared.throw("not_ready", string.format("Keep collecting for %.1fs more.", session.duration - elapsed), {
                remaining = session.duration - elapsed,
            })
        end
        local map = game.GetMap()
        local timestamp = Shared.now()
        local startNodes = loadCollectionNodes(map)
        local startNode = startNodes[session.nodeId]
        if type(startNode) ~= "table" then
            collectionSessions[ply] = nil
            notifyCollectionProgress(ply, nil)
            Shared.throw("resource_not_found", "That resource no longer exists.")
        end
        if collectionDistance(ply, startNode) > COLLECTION_RANGE then
            collectionSessions[ply] = nil
            notifyCollectionProgress(ply, nil)
            Shared.throw("too_far", "You moved away from the resource.")
        end
        local inventory = Core.Service("Inventory")
        local definition = inventory.GetDefinition(session.itemId)
        local resultData
        Shared.Storage.Transaction(function()
            local nodes = loadCollectionNodes(map)
            local node = nodes[session.nodeId]
            if type(node) ~= "table" then Shared.throw("resource_not_found", "That resource no longer exists.") end
            refreshCollectionNode(node, timestamp)
            if (tonumber(node.remaining) or 0) <= 0 then
                local depleted = collectionDepletedError(node, timestamp)
                Shared.throw(depleted.error.code, depleted.error.message, depleted.error.fields)
            end
            inventory.DeliverPurchase(character.id, session.itemId, 1)
            node.remaining = node.remaining - 1
            if node.remaining < node.quantity and (tonumber(node.readyAt) or 0) <= 0 then
                node.readyAt = timestamp + (tonumber(node.respawn) or 60)
            end
            node.updatedAt = timestamp
            nodes[session.nodeId] = node
            saveCollectionNodes(map, nodes)
            resultData = {
                nodeId = session.nodeId,
                itemId = session.itemId,
                itemName = definition and definition.name or session.itemId,
                remaining = node.remaining,
                quantity = node.quantity,
                nextAvailableAt = node.remaining <= 0 and node.readyAt or nil,
                refillAt = node.remaining > 0 and node.remaining < node.quantity and node.readyAt or nil,
            }
            Shared.storeRequest(requestId, kind, ply, character.id, resultData)
        end)
        collectionSessions[ply] = nil
        local buyers = Core.Service("economy.buyers")
        buyers.RecordActivityStart(character.id, timestamp)
        notifyCollectionProgress(ply, nil)
        notifyCollectionState()
        inventory.NotifyCharacter(character.id)
        Core.Notify(ply, "Collected " .. tostring(resultData.itemName) .. ".", "success")
        local contracts = Core.Service("economy.contracts")
        contracts.Progress(character.id, "collect", resultData.itemId, 1, "collection")
        Core.Service("credits").EarnActivity(ply, "collect")
        return U.Ok(resultData)
    end)
end

local function collectCancel(ply)
    if not IsValid(ply) then return U.Err("invalid_actor", "Invalid player.") end
    collectionSessions[ply] = nil
    notifyCollectionProgress(ply, nil)
    return U.Ok({ cancelled = true })
end

local function collectionPlace(actor, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(data) ~= "table" then return U.Err("invalid_request", "Invalid resource data.") end
    local def = Shared.itemById(data.itemId)
    if not def or def.enabled == false then return U.Err("item_not_found", "That item does not exist or is disabled.") end
    local quantity = U.ToInt(data.quantity, 1, 100)
    if not quantity then return U.Err("invalid_quantity", "Quantity must be an integer from 1 to 100.") end
    local duration = U.ToInt(data.duration, 1, 600)
    if not duration then return U.Err("invalid_duration", "Duration must be an integer from 1 to 600 seconds.") end
    local respawn = U.ToInt(data.respawn, 1, 86400)
    if not respawn then return U.Err("invalid_respawn", "Respawn must be an integer from 1 to 86400 seconds.") end
    local x, y, z = tonumber(data.x), tonumber(data.y), tonumber(data.z)
    if not (x and y and z) then
        local trace = actor:GetEyeTrace()
        if trace and trace.Hit and trace.HitPos:Distance(actor:GetPos()) <= 600 then
            x, y, z = trace.HitPos.x, trace.HitPos.y, trace.HitPos.z + 2
        else
            local position = actor:GetPos() + actor:GetAimVector() * 64
            x, y, z = position.x, position.y, position.z
        end
    end
    local map = game.GetMap()
    local nodes = loadCollectionNodes(map)
    local id
    repeat
        id = "node_" .. util.SHA1(string.format("%s|%s|%.2f|%.2f|%.2f|%d|%d", map, tostring(data.itemId), x, y, z,
            Shared.now(), math.random(1, 1000000000))):sub(1, 16)
    until nodes[id] == nil
    local node = {
        id = id, itemId = def.id, quantity = quantity, remaining = quantity,
        duration = duration, respawn = respawn, x = x, y = y, z = z,
        readyAt = 0, updatedAt = Shared.now(),
    }
    Shared.Storage.Transaction(function()
        local current = loadCollectionNodes(map)
        current[id] = node
        saveCollectionNodes(map, current)
    end)
    LifeRP.Admin.Audit(actor, "collection.place", id, {
        map = map, itemId = def.id, quantity = quantity, duration = duration, respawn = respawn,
    })
    notifyCollectionState()
    refreshCollectionNodeEntities()
    return U.Ok({
        id = id, itemId = def.id, itemName = def.name, quantity = quantity, remaining = quantity,
        duration = duration, respawn = respawn, x = x, y = y, z = z, map = map,
    })
end

local function collectionRemove(actor, nodeId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(nodeId) ~= "string" or nodeId == "" then return U.Err("invalid_resource", "Invalid resource.") end
    local map = game.GetMap()
    local removed = false
    Shared.Storage.Transaction(function()
        local nodes = loadCollectionNodes(map)
        if nodes[nodeId] ~= nil then
            nodes[nodeId] = nil
            saveCollectionNodes(map, nodes)
            removed = true
        end
    end)
    if not removed then return U.Err("resource_not_found", "That resource does not exist on this map.") end
    LifeRP.Admin.Audit(actor, "collection.remove", nodeId, { map = map })
    notifyCollectionState()
    refreshCollectionNodeEntities()
    return U.Ok({ removed = nodeId })
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Collection.Service.List = collectionList

Collection.Start(function()
    Collection.Action("collection.list", function(ply)
        return collectionList(ply)
    end, { rate = { max = 10, window = 10 } })

    Collection.Action("collection.start", function(ply, data)
        return collectStart(ply, data and data.nodeId)
    end, { rate = { max = 6, window = 10 } })

    Collection.Action("collection.finish", function(ply, data)
        return collectFinish(ply, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Collection.Action("collection.cancel", function(ply)
        return collectCancel(ply)
    end, { rate = { max = 10, window = 10 } })

    Collection.Action("admin.collectionPlace", function(ply, data)
        return function(done)
            LifeRP.Admin.Check(ply, LifeRP.Enums.Privilege.CONFIG_EDIT, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to place collection resources.")) return end
                done(collectionPlace(ply, data))
            end)
        end
    end, { rate = { max = 4, window = 10 } })

    Collection.Action("admin.collectionRemove", function(ply, data)
        return function(done)
            LifeRP.Admin.Check(ply, LifeRP.Enums.Privilege.CONFIG_EDIT, function(allowed)
                if not allowed then done(U.Err("not_authorized", "You are not allowed to remove collection resources.")) return end
                done(collectionRemove(ply, data and data.nodeId))
            end)
        end
    end, { rate = { max = 6, window = 10 } })

    Collection.Command("collect", "Open the collection node you are near.", function(ply)
        local best, bestDist
        for id, node in pairs(loadCollectionNodes(game.GetMap())) do
            if type(node) == "table" then
                local dist = ply:GetPos():Distance(Vector(tonumber(node.x) or 0, tonumber(node.y) or 0, tonumber(node.z) or 0))
                if dist <= COLLECTION_RANGE and (not bestDist or dist < bestDist) then
                    best = node; best.id = best.id or id; bestDist = dist
                end
            end
        end
        if not best then Core.Notify(ply, "Find a resource node first.", "warning") return end
        local def = Shared.itemById(best.itemId)
        Core.OpenMenu(ply, "collect", { nodeId = best.id, label = def and def.name or best.itemId })
    end)

    Collection.Hook("PlayerUse", function(ply, ent)
        if not IsValid(ent) or not ent.LifeRPCollectionNodeId then return end
        if not Core.ClaimUse(ply) then return false end
        local node = loadCollectionNodes(game.GetMap())[ent.LifeRPCollectionNodeId]
        if type(node) == "table" and ply:GetPos():Distance(Vector(tonumber(node.x) or 0,
            tonumber(node.y) or 0, tonumber(node.z) or 0)) <= COLLECTION_RANGE then
            local def = Shared.itemById(node.itemId)
            Core.OpenMenu(ply, "collect", { nodeId = node.id or ent.LifeRPCollectionNodeId,
                label = def and def.name or node.itemId })
            return false
        end
    end)

    Collection.Hook("PlayerDisconnected", function(ply)
        collectionSessions[ply] = nil
    end)

    Shared.removeMarkerEntities("LifeRPCollectionNodeId")
    -- Node stock resets to full at boot; nothing refills while the server is
    -- down (AGENTS.md §6.2).
    do
        local map = game.GetMap()
        local nodes = loadCollectionNodes(map)
        local changed = false
        for _, node in pairs(nodes) do
            if type(node) == "table" then
                node.quantity = tonumber(node.quantity) or 1
                if node.remaining ~= node.quantity or (tonumber(node.readyAt) or 0) ~= 0 then
                    node.remaining = node.quantity
                    node.readyAt = 0
                    changed = true
                end
            end
        end
        if changed then saveCollectionNodes(map, nodes) end
    end
    timer.Simple(0.5, function() refreshCollectionNodeEntities() end)
    notifyCollectionState()
end)
