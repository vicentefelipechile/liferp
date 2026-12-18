-- =========================================================================================================
-- LifeRP / server/economy/bank/terminals.lua
-- Bank terminal placement, removal and entities (economy.bank child).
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

local Terminals = LifeRP.Core.Extend("economy").To("bank").To("terminals")
local Shared = Terminals.Category().Shared

local BANK_TERMINAL_MODEL = "models/props_lab/monitor01a.mdl"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function bankRange()
    return math.max(32, tonumber(LifeRP.Config.Get("economy.bank_range")) or 150)
end

local function bankTerminalMetaKey(map)
    return "bank_terminals:" .. tostring(map)
end

local function loadBankTerminals(map)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(bankTerminalMetaKey(map)))
    local terminals = row and Shared.Storage.JsonDecode(row.value, {}) or {}
    if type(terminals) ~= "table" then terminals = {} end
    return terminals
end

local function saveBankTerminals(map, terminals)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(bankTerminalMetaKey(map)) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(terminals)) .. ")")
end

local function removeBankTerminalEntities()
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and ent.LifeRPBankTerminalId then ent:Remove() end
    end
end

local function spawnBankTerminalEntity(terminal)
    local ent = ents.Create("prop_dynamic")
    if not IsValid(ent) then return nil end
    ent:SetModel(BANK_TERMINAL_MODEL)
    ent:SetPos(Vector(tonumber(terminal.x) or 0, tonumber(terminal.y) or 0, tonumber(terminal.z) or 0))
    ent:SetAngles(Angle(0, tonumber(terminal.heading) or 0, 0))
    ent:Spawn()
    ent:SetSolid(SOLID_BBOX)
    ent:SetMoveType(MOVETYPE_NONE)
    ent:SetNWString("LifeRP.BankTerminal", terminal.label or "Bank Terminal")
    ent.LifeRPBankTerminalId = terminal.id
    ent:DrawShadow(false)
    return ent
end

local function refreshBankTerminalEntities()
    removeBankTerminalEntities()
    local map = game.GetMap()
    for _, terminal in pairs(loadBankTerminals(map)) do
        if type(terminal) == "table" then spawnBankTerminalEntity(terminal) end
    end
end

local function nearestBankTerminal(ply)
    if not IsValid(ply) then return nil end
    local pos = ply:GetPos()
    local map = game.GetMap()
    local best, bestDist
    for id, terminal in pairs(loadBankTerminals(map)) do
        if type(terminal) == "table" then
            local target = Vector(tonumber(terminal.x) or 0, tonumber(terminal.y) or 0, tonumber(terminal.z) or 0)
            local dist = pos:Distance(target)
            if dist <= bankRange() and (not bestDist or dist < bestDist) then
                best = terminal
                best.id = best.id or id
                bestDist = dist
            end
        end
    end
    return best, bestDist
end

Terminals.Service.Nearest = nearestBankTerminal

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function bankTerminals(actor)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    local map = game.GetMap()
    local pos = actor:GetPos()
    local list = {}
    for id, terminal in pairs(loadBankTerminals(map)) do
        if type(terminal) == "table" then
            local target = Vector(tonumber(terminal.x) or 0, tonumber(terminal.y) or 0, tonumber(terminal.z) or 0)
            local distance = pos:Distance(target)
            list[#list + 1] = {
                id = terminal.id or id, label = terminal.label, x = terminal.x, y = terminal.y, z = terminal.z,
                heading = terminal.heading, distance = math.floor(distance), available = distance <= bankRange(),
            }
        end
    end
    table.sort(list, function(a, b) return tostring(a.id) < tostring(b.id) end)
    local near = nearestBankTerminal(actor)
    return U.Ok({ map = map, range = bankRange(), terminals = list, near = near and near.id or nil })
end

local function placeBankTerminal(actor, data)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to place bank terminals.")
    end
    data = type(data) == "table" and data or {}
    local label = U.Trim(tostring(data.label or "ChaoBank ATM"))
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
    local terminals = loadBankTerminals(map)
    local id
    repeat
        id = "bank_" .. util.SHA1(string.format("%s|%.2f|%.2f|%.2f|%d|%d", map, x, y, z, Shared.now(),
            math.random(1, 1000000000))):sub(1, 16)
    until terminals[id] == nil
    local terminal = {
        id = id, label = label, x = x, y = y, z = z,
        heading = tonumber(data.heading) or (IsValid(actor) and actor:EyeAngles().y or 0),
        createdAt = Shared.now(),
    }
    Shared.Storage.Transaction(function()
        local current = loadBankTerminals(map)
        current[id] = terminal
        saveBankTerminals(map, current)
    end)
    spawnBankTerminalEntity(terminal)
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.bankTerminalPlace", id, {
            map = map, label = label, x = x, y = y, z = z,
        })
    end
    return U.Ok(terminal)
end

local function removeBankTerminal(actor, terminalId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to remove bank terminals.")
    end
    if type(terminalId) ~= "string" or terminalId == "" then return U.Err("invalid_terminal", "Invalid terminal.") end
    local map = game.GetMap()
    local removed = false
    Shared.Storage.Transaction(function()
        local terminals = loadBankTerminals(map)
        if terminals[terminalId] ~= nil then
            terminals[terminalId] = nil
            saveBankTerminals(map, terminals)
            removed = true
        end
    end)
    if not removed then return U.Err("terminal_not_found", "That bank terminal does not exist on this map.") end
    for _, ent in ipairs(ents.GetAll()) do
        if IsValid(ent) and ent.LifeRPBankTerminalId == terminalId then ent:Remove() end
    end
    if LifeRP.Admin and LifeRP.Admin.Audit then
        pcall(LifeRP.Admin.Audit, actor, "economy.bankTerminalRemove", terminalId, { map = map })
    end
    return U.Ok({ removed = terminalId })
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Terminals.Api("BankTerminals", bankTerminals)
Terminals.Api("PlaceBankTerminal", placeBankTerminal)
Terminals.Api("RemoveBankTerminal", removeBankTerminal)

Terminals.Start(function()
    Terminals.Action("economy.bankTerminals", function(ply)
        return bankTerminals(ply)
    end, { rate = { max = 8, window = 10 } })

    Terminals.Action("admin.bankTerminalPlace", function(ply, data)
        return placeBankTerminal(ply, data)
    end, { rate = { max = 4, window = 10 } })

    Terminals.Action("admin.bankTerminalRemove", function(ply, data)
        return removeBankTerminal(ply, data and data.id)
    end, { rate = { max = 6, window = 10 } })

    Terminals.Command("bank", "Open the bank terminal you are near.", function(ply)
        local terminal = nearestBankTerminal(ply)
        if not terminal then
            Core.Notify(ply, "Find and use a bank terminal first.", "warning")
            return
        end
        Core.OpenMenu(ply, "bank", { terminalId = terminal.id, label = terminal.label,
            x = terminal.x, y = terminal.y, z = terminal.z })
    end)

    Terminals.Hook("PlayerUse", function(ply, ent)
        if not IsValid(ent) or not ent.LifeRPBankTerminalId then return end
        local terminal = nearestBankTerminal(ply)
        if terminal and terminal.id == ent.LifeRPBankTerminalId then
            Core.OpenMenu(ply, "bank", { terminalId = terminal.id, label = terminal.label,
                x = terminal.x, y = terminal.y, z = terminal.z })
            return false
        end
    end)

    removeBankTerminalEntities()
    timer.Simple(0.5, function() refreshBankTerminalEntities() end)
end)
