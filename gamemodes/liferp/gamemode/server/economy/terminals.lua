-- =========================================================================================================
-- LifeRP / server/economy/terminals.lua
-- Service terminal entities and placement (pay/trade/contracts/market).
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
Enums.Define("TerminalKind", { "bank", "pay", "trade", "contracts", "market" })
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Terminals = LifeRP.Core.Extend("economy").To("terminals")
local Shared = Terminals.Category().Shared

Terminals.Requires("economy.crafting")

local SERVICE_TERMINAL_KINDS = { [Enums.TerminalKind.PAY] = true, [Enums.TerminalKind.TRADE] = true, [Enums.TerminalKind.CONTRACTS] = true, [Enums.TerminalKind.MARKET] = true }

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function crafting()
    return Core.Service("economy.crafting")
end

local function serviceRange()
    return math.max(32, tonumber(LifeRP.Config.Get("economy.service_range")) or 180)
end

local function serviceTerminalsMetaKey(map) return "service_terminals:" .. tostring(map) end
local function loadServiceTerminals(map) return crafting().LoadJsonMeta(serviceTerminalsMetaKey(map)) end
local function saveServiceTerminals(map, data) crafting().SaveJsonMeta(serviceTerminalsMetaKey(map), data) end

local function removeServiceTerminalEntities()
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and ent.LifeRPServiceTerminalId then ent:Remove() end
    end
end

local function spawnServiceTerminalEntity(terminal)
    local ent = ents.Create("prop_dynamic")
    if not IsValid(ent) then return nil end
    ent:SetModel("models/props_c17/consolebox01a.mdl")
    ent:SetPos(Vector(tonumber(terminal.x) or 0, tonumber(terminal.y) or 0, tonumber(terminal.z) or 0))
    ent:SetAngles(Angle(0, tonumber(terminal.heading) or 0, 0))
    ent:Spawn()
    ent:SetSolid(SOLID_BBOX)
    ent:SetMoveType(MOVETYPE_NONE)
    ent:SetNWString("LifeRP.ServiceTerminal", terminal.label or terminal.kind)
    ent.LifeRPServiceTerminalId = terminal.id
    ent.LifeRPServiceTerminalKind = terminal.kind
    ent:DrawShadow(false)
    return ent
end

local function refreshServiceTerminalEntities()
    removeServiceTerminalEntities()
    for _, terminal in pairs(loadServiceTerminals(game.GetMap())) do
        if type(terminal) == "table" then spawnServiceTerminalEntity(terminal) end
    end
end

local function findNearestServiceTerminal(ply, kind)
    if not IsValid(ply) then return nil end
    local pos = ply:GetPos()
    local best, bestDist
    for id, terminal in pairs(loadServiceTerminals(game.GetMap())) do
        if type(terminal) == "table" and (kind == nil or terminal.kind == kind) then
            local dist = pos:Distance(Vector(tonumber(terminal.x) or 0, tonumber(terminal.y) or 0, tonumber(terminal.z) or 0))
            if dist <= serviceRange() and (not bestDist or dist < bestDist) then
                best = terminal
                best.id = best.id or id
                bestDist = dist
            end
        end
    end
    return best, bestDist
end

Terminals.Service.FindNearest = findNearestServiceTerminal
Terminals.Service.Range = serviceRange
Terminals.Service.Kinds = SERVICE_TERMINAL_KINDS

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function placeServiceTerminal(actor, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to place service terminals.")
    end
    data = type(data) == "table" and data or {}
    local kind = tostring(data.kind or "")
    if not SERVICE_TERMINAL_KINDS[kind] then
        return U.Err("invalid_kind", "Terminal kind must be pay, trade, contracts or market.")
    end
    local label = U.Trim(tostring(data.label or kind))
    if #label < 1 or #label > 32 or U.HasControlCharacters(label) then
        return U.Err("invalid_label", "Terminal label must be 1-32 visible characters.")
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
    local terminals = loadServiceTerminals(map)
    local id
    repeat
        id = "service_" .. util.SHA1(string.format("%s|%s|%s|%.2f|%.2f|%.2f|%d|%d", map, kind, label, x, y, z, Shared.now(),
            math.random(1, 1000000000))):sub(1, 16)
    until terminals[id] == nil
    local terminal = { id = id, kind = kind, label = label, x = x, y = y, z = z,
        heading = tonumber(data.heading) or (IsValid(actor) and actor:EyeAngles().y or 0), createdAt = Shared.now() }
    Shared.Storage.Transaction(function()
        local current = loadServiceTerminals(map)
        current[id] = terminal
        saveServiceTerminals(map, current)
    end)
    spawnServiceTerminalEntity(terminal)
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.serviceTerminalPlace", id, { map = map, kind = kind, label = label, x = x, y = y, z = z })
    end
    return U.Ok(terminal)
end

local function removeServiceTerminal(actor, terminalId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to remove service terminals.")
    end
    if type(terminalId) ~= "string" or terminalId == "" then return U.Err("invalid_terminal", "Invalid terminal.") end
    local map = game.GetMap()
    local removed = false
    Shared.Storage.Transaction(function()
        local terminals = loadServiceTerminals(map)
        if terminals[terminalId] ~= nil then
            terminals[terminalId] = nil
            saveServiceTerminals(map, terminals)
            removed = true
        end
    end)
    if not removed then return U.Err("terminal_not_found", "That service terminal does not exist on this map.") end
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and ent.LifeRPServiceTerminalId == terminalId then ent:Remove() end
    end
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.serviceTerminalRemove", terminalId, { map = map })
    end
    return U.Ok({ removed = terminalId })
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Terminals.Api("PlaceServiceTerminal", placeServiceTerminal)
Terminals.Api("RemoveServiceTerminal", removeServiceTerminal)

Terminals.Start(function()
    Terminals.Action("admin.serviceTerminalPlace", function(ply, data)
        return placeServiceTerminal(ply, data)
    end, { rate = { max = 4, window = 10 } })

    Terminals.Action("admin.serviceTerminalRemove", function(ply, data)
        return removeServiceTerminal(ply, data and data.id)
    end, { rate = { max = 6, window = 10 } })

    Terminals.Hook("PlayerUse", function(ply, ent)
        if not IsValid(ent) or not ent.LifeRPServiceTerminalId then return end
        local terminal = loadServiceTerminals(game.GetMap())[ent.LifeRPServiceTerminalId]
        if type(terminal) == "table" and SERVICE_TERMINAL_KINDS[terminal.kind]
            and ply:GetPos():Distance(Vector(tonumber(terminal.x) or 0, tonumber(terminal.y) or 0,
                tonumber(terminal.z) or 0)) <= serviceRange() then
            Core.OpenMenu(ply, terminal.kind, { terminalId = terminal.id, label = terminal.label,
                kind = terminal.kind })
            return false
        end
    end)

    removeServiceTerminalEntities()
    timer.Simple(0.5, function() refreshServiceTerminalEntities() end)
end)
