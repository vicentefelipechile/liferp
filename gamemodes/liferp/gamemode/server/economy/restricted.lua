-- =========================================================================================================
-- LifeRP / server/economy/restricted.lua
-- Restricted merchandise configuration, clandestine points and clandestine sales.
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

local Restricted = LifeRP.Core.Extend("economy").To("restricted")
local Shared = Restricted.Category().Shared

Restricted.Requires("economy.crafting")

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function crafting()
    return Core.Service("economy.crafting")
end

local function loadJsonMeta(key)
    return crafting().LoadJsonMeta(key)
end

local function saveJsonMeta(key, value)
    crafting().SaveJsonMeta(key, value)
end

local function loadRestrictedGoods()
    local goods = loadJsonMeta("restricted_goods")
    return goods
end

local function saveRestrictedGoods(goods)
    saveJsonMeta("restricted_goods", goods)
end

local function isRestrictedItem(itemId)
    local goods = loadRestrictedGoods()
    return goods[itemId] ~= nil, goods[itemId]
end

local function restrictedGoodInfo(itemId)
    return loadRestrictedGoods()[itemId]
end

Restricted.Service.IsRestrictedItem = isRestrictedItem
Restricted.Service.GoodInfo = restrictedGoodInfo

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function saveRestrictedGood(actor, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to configure restricted merchandise.")
    end
    if type(data) ~= "table" then return U.Err("invalid_request", "Invalid restricted good.") end
    local def = Shared.itemById(data.itemId)
    if not def or def.enabled == false then return U.Err("item_not_found", "That item does not exist or is disabled.") end
    local price = U.ToInt(data.price, 1, 1000000000)
    if not price then return U.Err("invalid_price", "Price must be an integer from 1 to 1000000000.") end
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
    local label = U.Trim(tostring(data.label or def.name or def.id))
    if #label < 1 or #label > 48 or U.HasControlCharacters(label) then
        return U.Err("invalid_label", "Label must be 1-48 visible characters.")
    end
    local goods = loadRestrictedGoods()
    goods[def.id] = {
        itemId = def.id, label = label, price = price, requirements = requirements, updatedAt = Shared.now(),
    }
    saveRestrictedGoods(goods)
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.restrictedGoodSave", def.id, {
            price = price, requirements = requirements, label = label,
        })
    end
    return U.Ok(goods[def.id])
end

local function removeRestrictedGood(actor, itemId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to configure restricted merchandise.")
    end
    if type(itemId) ~= "string" or itemId == "" then return U.Err("invalid_item", "Invalid item.") end
    local goods = loadRestrictedGoods()
    if goods[itemId] == nil then return U.Err("not_restricted", "That item is not configured as restricted.") end
    goods[itemId] = nil
    saveRestrictedGoods(goods)
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.restrictedGoodRemove", itemId, {})
    end
    return U.Ok({ removed = itemId })
end

local function clandestineRange()
    return math.max(32, tonumber(LifeRP.Config.Get("economy.clandestine_range")) or 180)
end

local function clandestinePointsMetaKey(map) return "clandestine_points:" .. tostring(map) end
local function loadClandestinePoints(map) return loadJsonMeta(clandestinePointsMetaKey(map)) end
local function saveClandestinePoints(map, data) saveJsonMeta(clandestinePointsMetaKey(map), data) end

local function removeClandestinePointEntities()
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and ent.LifeRPClandestinePointId then ent:Remove() end
    end
end

local function spawnClandestinePointEntity(point)
    local ent = ents.Create("prop_dynamic")
    if not IsValid(ent) then return nil end
    ent:SetModel("models/props_lab/monitor01a.mdl")
    ent:SetPos(Vector(tonumber(point.x) or 0, tonumber(point.y) or 0, tonumber(point.z) or 0))
    ent:SetAngles(Angle(0, tonumber(point.heading) or 0, 0))
    ent:Spawn()
    ent:SetSolid(SOLID_BBOX)
    ent:SetMoveType(MOVETYPE_NONE)
    ent:SetNWString("LifeRP.ClandestinePoint", point.name or "Punto clandestino")
    ent.LifeRPClandestinePointId = point.id
    ent:DrawShadow(false)
    return ent
end

local function refreshClandestinePointEntities()
    removeClandestinePointEntities()
    for _, point in pairs(loadClandestinePoints(game.GetMap())) do
        if type(point) == "table" then spawnClandestinePointEntity(point) end
    end
end

local function findNearestClandestinePoint(ply)
    if not IsValid(ply) then return nil end
    local pos = ply:GetPos()
    local best, bestDist
    for id, point in pairs(loadClandestinePoints(game.GetMap())) do
        if type(point) == "table" then
            local dist = pos:Distance(Vector(tonumber(point.x) or 0, tonumber(point.y) or 0, tonumber(point.z) or 0))
            if dist <= clandestineRange() and (not bestDist or dist < bestDist) then
                best = point
                best.id = best.id or id
                bestDist = dist
            end
        end
    end
    return best, bestDist
end

local function placeClandestinePoint(actor, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to place clandestine points.")
    end
    data = type(data) == "table" and data or {}
    local name = U.Trim(tostring(data.name or "Punto clandestino"))
    if #name < 1 or #name > 32 or U.HasControlCharacters(name) then
        return U.Err("invalid_name", "Point name must be 1-32 visible characters.")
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
    local map = game.GetMap()
    local points = loadClandestinePoints(map)
    local id
    repeat
        id = "clandestine_" .. util.SHA1(string.format("%s|%s|%.2f|%.2f|%.2f|%d|%d", map, name, x, y, z, Shared.now(),
            math.random(1, 1000000000))):sub(1, 16)
    until points[id] == nil
    local point = { id = id, name = name, x = x, y = y, z = z,
        heading = tonumber(data.heading) or (IsValid(actor) and actor:EyeAngles().y or 0), createdAt = Shared.now() }
    Shared.Storage.Transaction(function()
        local current = loadClandestinePoints(map)
        current[id] = point
        saveClandestinePoints(map, current)
    end)
    spawnClandestinePointEntity(point)
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.clandestinePointPlace", id, { map = map, name = name, x = x, y = y, z = z })
    end
    return U.Ok(point)
end

local function removeClandestinePoint(actor, pointId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to remove clandestine points.")
    end
    if type(pointId) ~= "string" or pointId == "" then return U.Err("invalid_point", "Invalid point.") end
    local map = game.GetMap()
    local removed = false
    Shared.Storage.Transaction(function()
        local points = loadClandestinePoints(map)
        if points[pointId] ~= nil then
            points[pointId] = nil
            saveClandestinePoints(map, points)
            removed = true
        end
    end)
    if not removed then return U.Err("point_not_found", "That clandestine point does not exist on this map.") end
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and ent.LifeRPClandestinePointId == pointId then ent:Remove() end
    end
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.clandestinePointRemove", pointId, { map = map })
    end
    return U.Ok({ removed = pointId })
end

local function clandestineInfo(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local goods = loadRestrictedGoods()
    local list = {}
    for itemId, info in pairs(goods) do
        if type(info) == "table" then
            local def = Shared.itemById(itemId)
            list[#list + 1] = {
                itemId = itemId, label = info.label, price = info.price,
                requirements = info.requirements or {},
                name = def and def.name or itemId,
            }
        end
    end
    table.sort(list, function(a, b) return tostring(a.itemId) < tostring(b.itemId) end)
    local points = {}
    for id, point in pairs(loadClandestinePoints(game.GetMap())) do
        if type(point) == "table" then
            points[#points + 1] = { id = point.id or id, name = point.name, x = point.x, y = point.y, z = point.z }
        end
    end
    local near = findNearestClandestinePoint(actor)
    local players = Core.Service("Players")
    local characterId = players and players.GetCharacterId and players.GetCharacterId(actor) or nil
    return U.Ok({
        goods = list, points = points, near = near and near.id or nil,
        range = clandestineRange(), characterId = characterId,
        isNear = near ~= nil,
    })
end

local function clandestineSell(actor, instanceId, quantity, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if type(instanceId) ~= "string" or instanceId == "" then return U.Err("invalid_item", "Invalid item.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "economy.clandestineSale")
        if existing then return existing end
        if not actor:Alive() then Shared.throw("dead", "Wait until you respawn.") end
        Shared.ensureTradingAllowed(actor)
        local characterId = Shared.currentCharacter(actor)
        local inventory = Core.Service("Inventory")
        if not inventory or not inventory.GetItem or not inventory.TakeFromBag then
            Shared.throw("module_unavailable", "Inventory is unavailable.")
        end
        local item = inventory.GetItem(instanceId)
        if not item or item.characterId ~= characterId then Shared.throw("item_not_found", "The item was not found.") end
        local container = item.containerId and Shared.Storage.Row("SELECT kind FROM liferp_containers WHERE id = "
            .. Shared.Storage.Escape(item.containerId)) or nil
        if container and container.kind == Enums.ContainerKind.CONFISCATED then
            Shared.throw("item_in_custody", "Merchandise under police custody cannot be sold, exchanged or consumed.")
        end
        if item.location ~= Enums.InventoryLocation.GRID then
            Shared.throw("item_unavailable", "Only carried grid merchandise can be sold clandestinely.")
        end
        local info = restrictedGoodInfo(item.definitionId)
        if type(info) ~= "table" then Shared.throw("not_restricted", "That item is not restricted merchandise.") end
        local character = Core.Service("Players").GetCharacter(actor)
        if #(info.requirements or {}) > 0 then
            local allowed = false
            for _, jobId in ipairs(info.requirements) do
                if jobId == character.jobId then allowed = true; break end
            end
            if not allowed then Shared.throw("requirement_not_met", "Your job does not meet the clandestine sale requirements.") end
        end
        local point = findNearestClandestinePoint(actor)
        if not point then Shared.throw("no_clandestine_point", "You must be near a clandestine sale point.") end
        quantity = U.ToInt(quantity, 1, item.quantity)
        if not quantity then Shared.throw("invalid_quantity", "Invalid quantity.") end
        local total = info.price * quantity
        local receipt
        Shared.Storage.Transaction(function()
            local cash = Shared.balanceOf(characterId)
            if cash == nil then Shared.throw("account_not_found", "Your character has no account.") end
            inventory.TakeFromBag(characterId, item.id, quantity)
            Shared.setBalance(characterId, cash + total)
            Shared.ledger(actor, "system:clandestine", characterId, total, "Clandestine sale:" .. item.definitionId, requestId)
            local ledgerId = tonumber(Shared.Storage.Scalar("SELECT last_insert_rowid() AS id"))
            receipt = {
                pointId = point.id, pointName = point.name, characterId = characterId,
                itemId = item.id, definitionId = item.definitionId, itemName = info.label or item.definitionId,
                quantity = quantity, unitPrice = info.price, total = total,
                cashAfter = cash + total, ledgerId = ledgerId, requestId = requestId, at = Shared.now(),
            }
            Shared.storeRequest(requestId, "economy.clandestineSale", actor, characterId, receipt)
            local sales = loadJsonMeta("clandestine_sales")
            sales[#sales + 1] = receipt
            if #sales > 500 then table.remove(sales, 1) end
            saveJsonMeta("clandestine_sales", sales)
        end)
        if inventory.NotifyInventory then pcall(inventory.NotifyInventory, characterId) end
        Shared.notifyCharacter(characterId)
        if LifeRP.Admin and LifeRP.Admin.Audit then
            pcall(LifeRP.Admin.Audit, actor, "economy.clandestineSale", receipt.pointId, {
                characterId = characterId, itemId = receipt.definitionId, quantity = quantity,
                total = total, ledgerId = receipt.ledgerId,
            })
        end
        Core.Push(actor, "economy.clandestineReceipt", receipt)
        Core.Notify(actor, string.format("Clandestine sale: %d x %s for %s%d.", quantity, receipt.itemName,
            Shared.currency(), total), "success")
        return U.Ok(receipt)
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Restricted.Api("SaveRestrictedGood", saveRestrictedGood)
Restricted.Api("RemoveRestrictedGood", removeRestrictedGood)
Restricted.Api("PlaceClandestinePoint", placeClandestinePoint)
Restricted.Api("RemoveClandestinePoint", removeClandestinePoint)
Restricted.Api("ClandestineInfo", clandestineInfo)
Restricted.Api("ClandestineSell", clandestineSell)

Restricted.Start(function()
    Restricted.Action("economy.clandestineInfo", function(ply)
        return clandestineInfo(ply)
    end, { rate = { max = 8, window = 10 } })

    Restricted.Action("economy.clandestineSell", function(ply, data)
        return clandestineSell(ply, data and data.itemId, data and data.quantity, data and data.requestId)
    end, { rate = { max = 6, window = 10 } })

    Restricted.Action("admin.restrictedGoodSave", function(ply, data)
        return saveRestrictedGood(ply, data)
    end, { rate = { max = 6, window = 10 } })

    Restricted.Action("admin.restrictedGoodRemove", function(ply, data)
        return removeRestrictedGood(ply, data and data.itemId)
    end, { rate = { max = 6, window = 10 } })

    Restricted.Action("admin.clandestinePointPlace", function(ply, data)
        return placeClandestinePoint(ply, data)
    end, { rate = { max = 4, window = 10 } })

    Restricted.Action("admin.clandestinePointRemove", function(ply, data)
        return removeClandestinePoint(ply, data and data.id)
    end, { rate = { max = 6, window = 10 } })

    Restricted.Command("clandestine", "Open the clandestine sale point you are near.", function(ply)
        local point = findNearestClandestinePoint(ply)
        if not point then
            Core.Notify(ply, "Find a clandestine sale point first.", "warning")
            return
        end
        Core.OpenMenu(ply, "clandestine", { pointId = point.id, name = point.name })
    end)

    Restricted.Hook("PlayerUse", function(ply, ent)
        if not IsValid(ent) or not ent.LifeRPClandestinePointId then return end
        local point = loadClandestinePoints(game.GetMap())[ent.LifeRPClandestinePointId]
        if type(point) == "table" and ply:GetPos():Distance(Vector(tonumber(point.x) or 0,
            tonumber(point.y) or 0, tonumber(point.z) or 0)) <= clandestineRange() then
            Core.OpenMenu(ply, "clandestine", { pointId = point.id, name = point.name })
            return false
        end
    end)

    removeClandestinePointEntities()
    timer.Simple(0.5, function() refreshClandestinePointEntities() end)
end)
