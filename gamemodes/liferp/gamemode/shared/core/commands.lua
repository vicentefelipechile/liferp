-- =========================================================================================================
-- LifeRP / shared/core/commands.lua
-- Chat command registry owned by Core.
-- =========================================================================================================

local Core = LifeRP.Core
local Enums = LifeRP.Enums

function Core.RegisterCommand(name, help, fn, options, owner)
    name = string.lower(tostring(name or ""))
    if not name:match("^[%a][%w_%-]*$") then return false, "invalid_command_name" end
    if type(fn) ~= "function" then return false, "invalid_handler" end
    if Core._commands[name] then return false, "duplicate_command" end

    local entry = {
        name = name,
        help = tostring(help or ""),
        handler = fn,
        module = owner and owner.id or "Core",
        options = options or {},
    }
    Core._commands[name] = entry
    if owner then
        owner.resources[#owner.resources + 1] = { kind = Enums.ResourceKind.COMMAND, name = name, entry = entry }
    end
    return entry
end

function Core.GetCommands()
    local list = {}
    for _, entry in pairs(Core._commands) do
        list[#list + 1] = { name = entry.name, help = entry.help, module = entry.module, options = entry.options }
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function Core.GetCommand(name)
    return Core._commands[string.lower(tostring(name or ""))]
end

