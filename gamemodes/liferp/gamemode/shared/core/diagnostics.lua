-- =========================================================================================================
-- LifeRP / shared/core/diagnostics.lua
-- Diagnostics reporting and core logging helpers.
-- Encapsulated errors keep their code, location, expected/found values and
-- traceback, rendered like a compiler diagnostic so the cause is visible in
-- the server console and in liferp_health without attaching a debugger.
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
Diagnostics.repeatWindow = 10

local RESERVED = {
    expected = true, found = true, help = true, note = true,
    traceback = true, location = true, error = true, fields = true,
}
local sourceCache = {}

local function now()
    return os.time()
end

local function oneLine(value, limit)
    local text = tostring(value or "")
    text = text:gsub("[\r\n\t]+", " ")
    return U.Truncate(text, limit or 300)
end

local function shortSource(source)
    local text = tostring(source or "?")
    text = text:gsub("^@", "")
    return text
end

local function locationText(location)
    if type(location) ~= "table" then return "?" end
    local source = shortSource(location.source)
    if source == "" or source == "[C]" then return "?" end
    return source .. ":" .. tostring(location.line or 0)
end

local function locationFromTraceback(traceback)
    if type(traceback) ~= "string" then return nil end
    for line in traceback:gmatch("[^\n]+") do
        -- Frames inside Capture/handler belong to this file, not to the error site.
        if not line:find("core/diagnostics%.lua", 1) then
            local source, lineNumber = line:match("(%S-%.lua):(%d+)")
            if source and lineNumber then
                return { source = source, line = tonumber(lineNumber) }
            end
        end
    end
    return nil
end

local function callerLocation(level)
    local info = debug.getinfo(level or 2, "Sl")
    if not info or not info.source or info.source == "[C]" then return nil end
    return { source = info.source, line = info.currentline or 0 }
end

local function sourceLine(source, lineNumber)
    if type(lineNumber) ~= "number" or lineNumber < 1 then return nil end
    local path = shortSource(source)
    local lines = sourceCache[path]
    if lines == nil then
        local count = 0
        for _ in pairs(sourceCache) do count = count + 1 end
        if count >= 64 then sourceCache = {} end
        local ok, text = pcall(file.Read, path, "GAME")
        if not ok or type(text) ~= "string" then
            ok, text = pcall(file.Read, path, "LUA")
        end
        if not ok or type(text) ~= "string" then return nil end
        lines = {}
        for line in (text .. "\n"):gmatch("([^\n]*)\n") do
            lines[#lines + 1] = line
        end
        sourceCache[path] = lines
    end
    local line = lines[lineNumber]
    if type(line) ~= "string" then return nil end
    return U.Truncate(line:gsub("\t", "  "), 180)
end

local function contextValue(value)
    local kind = type(value)
    if kind == "table" then
        local count = 0
        for _ in pairs(value) do count = count + 1 end
        return "<table keys=" .. count .. ">"
    end
    if kind == "function" then return "<function>" end
    if kind == "userdata" then return "<userdata>" end
    return oneLine(value, 200)
end

local function helpFor(code, context)
    if type(context) == "table" and context.help ~= nil then return context.help end
    local text = tostring(code or "")
    if text:find("missing_dependency", 1, true) or text:find("dependency_", 1, true) then
        return "run liferp_health and fix the down dependency; gameplay stays blocked until required modules are RUNNING"
    end
    if text:find("gameplay_blocked", 1, true) or text:find("storage", 1, true) or text:find("database", 1, true) then
        return "persistence is unavailable: check the Storage module in liferp_health before allowing connections"
    end
    if text:find("audit", 1, true) then
        return "check Storage readiness in liferp_health and the liferp_audit table"
    end
    if text:find("encode", 1, true) or text:find("decode", 1, true) or text:find("envelope", 1, true) then
        return "check protocol/apiVersion match and payload limits (Core.ValidatePayload)"
    end
    if text:find("reload", 1, true) then
        return "run liferp_health; the module record keeps downReason for the failed reload"
    end
    if text:find("healthcheck", 1, true) then
        return "fix the throwing Health callback or return a plain health table"
    end
    if type(context) == "table" and context.phase ~= nil then
        return "the module is DOWN until fixed and restarted; see liferp_health"
    end
    if text:find("failed", 1, true) then
        return "inspect the backtrace below; the operation returned internal_error to its caller"
    end
    return nil
end

local function buildNote(entry)
    local parts = {}
    if entry.note ~= nil then parts[#parts + 1] = oneLine(entry.note, 400) end
    local keys = {}
    if type(entry.context) == "table" then
        for key in pairs(entry.context) do
            if not RESERVED[key] then keys[#keys + 1] = tostring(key) end
        end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        parts[#parts + 1] = key .. "=" .. contextValue(entry.context[key])
    end
    if #parts == 0 then return nil end
    return table.concat(parts, " | ")
end

function Diagnostics.ErrorText(value)
    if type(value) == "table" and value.liferp == true then
        return tostring(value.code or "error") .. ": " .. tostring(value.message or "Error")
    end
    return tostring(value)
end

function Diagnostics.LocationFromTraceback(traceback)
    return locationFromTraceback(traceback)
end

-- Runs fn under xpcall; on failure returns false, the original error value
-- and a captured table with traceback and parsed location for ReportCaptured.
function Diagnostics.Capture(fn, ...)
    local args = { ... }
    local nargs = select("#", ...)
    local captured = nil
    local ok, result = xpcall(function()
        return fn(unpack(args, 1, nargs))
    end, function(err)
        local traceback = debug.traceback(tostring(err), 2)
        captured = { error = err, traceback = traceback, location = locationFromTraceback(traceback) }
        return captured
    end)
    if ok then return true, result end
    return false, captured and captured.error or result, captured
end

local function render(entry)
    local lines = {}
    local loc = locationText(entry.location)
    lines[#lines + 1] = string.format("[LifeRP] error[%s] %s: %s", entry.code, loc, entry.message)
    local gutter = 3
    if entry.location and entry.location.line and entry.location.line > 0 then
        local source = shortSource(entry.location.source)
        lines[#lines + 1] = "  --> " .. loc
        local snippet = sourceLine(source, entry.location.line)
        if snippet ~= nil then
            gutter = #tostring(entry.location.line)
            local pad = string.rep(" ", gutter)
            lines[#lines + 1] = pad .. " |"
            lines[#lines + 1] = tostring(entry.location.line) .. " | " .. snippet
            lines[#lines + 1] = pad .. " | ^^^"
        end
    end
    local pad = string.rep(" ", gutter)
    if entry.expected ~= nil then lines[#lines + 1] = pad .. " = expected: " .. oneLine(entry.expected, 400) end
    if entry.found ~= nil then lines[#lines + 1] = pad .. " = found:    " .. oneLine(entry.found, 400) end
    local note = buildNote(entry)
    if note ~= nil then lines[#lines + 1] = pad .. " = note:     " .. note end
    if entry.help ~= nil then lines[#lines + 1] = pad .. " = help:     " .. oneLine(entry.help, 400) end
    if type(entry.traceback) == "string" and entry.traceback ~= "" then
        local frames = {}
        for line in entry.traceback:gmatch("[^\n]+") do
            local text = line:gsub("^%s+", "")
            if not text:find("core/diagnostics%.lua", 1)
                and (text:find("%.lua:%d+") or text:find("^in function", 1) or text:find("in upvalue", 1)) then
                frames[#frames + 1] = text
            end
        end
        if #frames > 0 then
            lines[#lines + 1] = "backtrace:"
            for index = 1, math.min(#frames, 12) do
                lines[#lines + 1] = string.format("  %d  %s", index - 1, frames[index])
            end
        end
    end
    print(table.concat(lines, "\n"))
end

function Diagnostics.Report(moduleId, code, message, context)
    context = context or {}
    local errValue = context.error
    local fields = type(errValue) == "table" and errValue.liferp == true and errValue.fields or nil
    local location = context.location
        or (type(errValue) == "table" and errValue.location or nil)
        or locationFromTraceback(context.traceback)
        or callerLocation(2)
    local loc = locationText(location)
    local mod = tostring(moduleId or "?")
    local errCode = tostring(code or "error")
    local key = mod .. ":" .. errCode .. ":" .. loc
    local entry = Diagnostics.byKey[key]
    local timestamp = now()
    if entry then
        entry.count = entry.count + 1
        entry.last = timestamp
    else
        entry = {
            key = key,
            module = mod,
            code = errCode,
            count = 1,
            first = timestamp,
            printedCount = 0,
            lastPrintedMessage = nil,
        }
        Diagnostics.byKey[key] = entry
        Diagnostics.entries[#Diagnostics.entries + 1] = entry
        while #Diagnostics.entries > Diagnostics.limit do
            local removed = table.remove(Diagnostics.entries, 1)
            if removed and removed.key then Diagnostics.byKey[removed.key] = nil end
        end
    end
    entry.message = U.Truncate(tostring(message or "error"), 1000)
    entry.lastMessage = entry.message
    entry.location = location
    entry.locationText = loc
    entry.expected = context.expected or (type(fields) == "table" and fields.expected or nil) or entry.expected
    entry.found = context.found or (type(fields) == "table" and fields.found or nil) or entry.found
    entry.note = context.note or entry.note
    entry.help = helpFor(errCode, context) or entry.help
    if context.traceback ~= nil then entry.traceback = context.traceback end
    local stored = {}
    for key2, value in pairs(context) do stored[key2] = value end
    entry.context = stored

    local lastPrint = Diagnostics.lastPrint[key] or 0
    if entry.count == 1 or entry.message ~= entry.lastPrintedMessage then
        render(entry)
        entry.printedCount = entry.count
        entry.lastPrintedMessage = entry.message
        Diagnostics.lastPrint[key] = timestamp
    elseif timestamp - lastPrint >= Diagnostics.repeatWindow and entry.count > entry.printedCount then
        local repeated = entry.count - entry.printedCount
        print(string.format("[LifeRP] error[%s] %s: %s (repeated %d times, first at %d)",
            entry.code, loc, entry.message, repeated, entry.first))
        entry.printedCount = entry.count
        Diagnostics.lastPrint[key] = timestamp
    end
    return entry
end

-- Reports a Diagnostics.Capture failure with its traceback and location.
-- message may be nil: a structured thrown error then supplies "code: message".
function Diagnostics.ReportCaptured(moduleId, code, captured, message, context)
    local merged = {}
    if type(context) == "table" then
        for key, value in pairs(context) do merged[key] = value end
    end
    if type(captured) == "table" then
        merged.traceback = merged.traceback or captured.traceback
        merged.location = merged.location or captured.location
        merged.error = captured.error
        if message == nil then message = Diagnostics.ErrorText(captured.error) end
    end
    return Diagnostics.Report(moduleId, code, message or "error", merged)
end

function Diagnostics.List()
    local list = {}
    for _, entry in ipairs(Diagnostics.entries) do
        list[#list + 1] = {
            module = entry.module,
            code = entry.code,
            message = entry.message,
            location = entry.locationText,
            expected = entry.expected,
            found = entry.found,
            help = entry.help,
            note = entry.note,
            traceback = entry.traceback,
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
