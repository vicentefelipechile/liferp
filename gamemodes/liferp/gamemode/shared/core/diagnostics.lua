-- =========================================================================================================
-- LifeRP / shared/core/diagnostics.lua
-- Diagnostics reporting and core logging helpers.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.Core = LifeRP.Core or {}
LifeRP.Internal = LifeRP.Internal or {}

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

local Diagnostics = {}
Core.Diagnostics = Diagnostics
Diagnostics.entries = Diagnostics.entries or {}
Diagnostics.byKey = Diagnostics.byKey or {}
Diagnostics.lastPrint = Diagnostics.lastPrint or {}
Diagnostics.limit = 250

local function now()
    return os.time()
end

function Diagnostics.Report(moduleId, code, message, context)
    local key = tostring(moduleId or "?") .. ":" .. tostring(code or "error")
    local entry = Diagnostics.byKey[key]
    if entry then
        entry.count = entry.count + 1
        entry.last = now()
        entry.message = U.Truncate(message, 1000)
        entry.context = context
    else
        entry = {
            module = tostring(moduleId or "?"),
            code = tostring(code or "error"),
            message = U.Truncate(message, 1000),
            context = context,
            count = 1,
            first = now(),
            last = now(),
        }
        Diagnostics.byKey[key] = entry
        Diagnostics.entries[#Diagnostics.entries + 1] = entry
        while #Diagnostics.entries > Diagnostics.limit do
            table.remove(Diagnostics.entries, 1)
        end
    end

    local lastPrint = Diagnostics.lastPrint[key] or 0
    if now() - lastPrint >= 10 then
        Diagnostics.lastPrint[key] = now()
        print(string.format("[LifeRP][%s] %s: %s", entry.module, entry.code, entry.message))
    end
    return entry
end

function Diagnostics.List()
    local list = {}
    for _, entry in ipairs(Diagnostics.entries) do
        list[#list + 1] = {
            module = entry.module,
            code = entry.code,
            message = entry.message,
            count = entry.count,
            first = entry.first,
            last = entry.last,
        }
    end
    return list
end

function Core.Log(moduleId, message, ...)
    if select("#", ...) > 0 then
        print(string.format("[LifeRP][%s] %s", tostring(moduleId), string.format(message, ...)))
    else
        print(string.format("[LifeRP][%s] %s", tostring(moduleId), tostring(message)))
    end
end

function Core.IsConsole(actor)
    return actor == Core.Console
end
