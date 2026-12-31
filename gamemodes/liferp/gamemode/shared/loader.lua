-- =========================================================================================================
-- LifeRP / shared/loader.lua
-- Auto-discovers gamemode scripts and third-party LifeRP addons. No hardcoded script manifests.
--
-- Conventions:
--   gamemode/shared/<domain>/*.lua   shared module folder (alphabetical)
--   gamemode/server/<domain>/*.lua   server module folder (alphabetical)
--   gamemode/client/<domain>/*.lua   client module folder (alphabetical)
--   addons/<addon>/lua/liferp_addons/<extension>/shared/*.lua
--   addons/<addon>/lua/liferp_addons/<extension>/server/*.lua
--   addons/<addon>/lua/liferp_addons/<extension>/client/*.lua
--
-- Folder scripts run as independent chunks in the global environment, like
-- include()d gamemode files: each file declares its own imports and locals.
-- Files in a folder share state and cross-file helpers through one holder
-- table (created by LifeRP.Core on first use). Submodules share helpers through
-- their category holder; file-private helpers stay
-- plain `local function`. No context/api dump files, no concatenation.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

local Loader = {}
LifeRP.Internal.Loader = Loader

local GAMEMODE_ROOT = "gamemodes/liferp/gamemode/"
local ADDON_PREFIX = "liferp_addons"

Loader.loaded = Loader.loaded or {}
Loader.addonScripts = Loader.addonScripts or nil
Loader.addonErrors = Loader.addonErrors or {}

-- =========================================================================================================
-- Module registry bootstrap: LifeRP.Core table exists before any folder file loads.
-- =========================================================================================================

LifeRP.Core = LifeRP.Core or {}

local function traceError(err)
    return debug.traceback(tostring(err), 2)
end

local function reportFailure(label, err)
    local message = tostring(err or "unknown error")
    LifeRP.Core.Diagnostics.Report("Loader", "script_error", message, { script = label })
    local text = "[LifeRP] Script failed: " .. tostring(label) .. " -> " .. message .. "\n"
    ErrorNoHalt(text)
end

local function safeFind(pattern, realm)
    -- Diagnostics may not exist yet while the shared tree is being collected,
    -- and a stale diagnostics.lua without Capture must not break loading.
    local diagnostics = LifeRP.Core and LifeRP.Core.Diagnostics
    local canCapture = diagnostics ~= nil and diagnostics.Capture ~= nil
    local ok, packed, captured
    if canCapture then
        ok, packed, captured = diagnostics.Capture(function()
            local foundFiles, foundDirs = file.Find(pattern, realm)
            return { foundFiles, foundDirs }
        end)
    else
        local findOk, foundFiles, foundDirs = pcall(file.Find, pattern, realm)
        ok, packed, captured = findOk, { foundFiles, foundDirs }, { error = foundFiles }
    end
    local files, dirs = ok and packed[1] or nil, ok and packed[2] or nil
    if not ok then
        if canCapture then
            diagnostics.ReportCaptured("Loader", "find_failed", captured,
                "file.Find failed for pattern " .. tostring(pattern) .. " in realm " .. tostring(realm) .. ": "
                    .. diagnostics.ErrorText(captured.error), {
                    pattern = pattern,
                    realm = realm,
                    expected = "file.Find(pattern, realm) returns files and dirs tables (possibly empty)",
                    found = diagnostics.ErrorText(captured.error),
                    error = captured.error,
                })
        else
            ErrorNoHalt("[LifeRP][Loader] error[find_failed] file.Find failed for pattern "
                .. tostring(pattern) .. " in realm " .. tostring(realm) .. ": " .. tostring(captured.error) .. "\n")
        end
        return {}, {}
    end
    table.sort(files or {})
    table.sort(dirs or {})
    return files or {}, dirs or {}
end

local function readFile(path, realm)
    local ok, source = pcall(file.Read, path, realm)
    if ok and type(source) == "string" then return source end
    return nil
end

local function readGamemodeFile(relPath)
    return readFile(GAMEMODE_ROOT .. relPath, "GAME")
        or readFile(GAMEMODE_ROOT .. relPath, "LUA")
        or readFile(relPath, "GAME")
        or readFile(relPath, "LUA")
end

-- Lists a directory either from the gamemode tree or from the virtual downloaded path on clients.
local function listDir(relDir)
    local files, dirs
    files, dirs = safeFind(GAMEMODE_ROOT .. relDir .. "/*", "GAME")
    if #files == 0 and #dirs == 0 then
        files, dirs = safeFind(GAMEMODE_ROOT .. relDir .. "/*", "LUA")
    end
    if #files == 0 and #dirs == 0 then
        files, dirs = safeFind(relDir .. "/*", "GAME")
    end
    if #files == 0 and #dirs == 0 then
        files, dirs = safeFind(relDir .. "/*", "LUA")
    end
    return files, dirs
end

local function collectFolderFiles(relFolder, prefix, out)
    out = out or {}
    prefix = prefix or ""
    local files, dirs = listDir(relFolder)
    for _, name in ipairs(files) do
        if name:match("%.lua$") and name:sub(1, 1) ~= "." then
            out[#out + 1] = { rel = prefix .. name }
        end
    end
    for _, dir in ipairs(dirs) do
        collectFolderFiles(relFolder .. "/" .. dir, prefix .. dir .. "/", out)
    end
    table.sort(out, function(a, b) return a.rel < b.rel end)
    return out
end

-- Folder scripts run as independent chunks in the global environment, like
-- include()d gamemode files: each file declares its own imports and locals.
-- Files in a folder share state and cross-file helpers through one holder
-- table (created by LifeRP.Core on first use). Submodules share helpers through
-- their category holder; file-private helpers stay
-- plain `local function`.

local function runChunk(chunk, label)
    local ok, err = xpcall(chunk, traceError)
    if not ok then error("[" .. tostring(label) .. "] " .. tostring(err), 0) end
end

local function compileSource(source, label)
    local chunk, err = CompileString(source, "@" .. tostring(label), false)
    if type(chunk) ~= "function" then
        error(tostring((type(chunk) == "string" and chunk) or err or ("Could not compile " .. tostring(label))), 0)
    end
    return chunk
end

local function expectedNameForPath(relPath)
    local stem = relPath:gsub("%.lua$", "")
    local parts = {}
    for part in stem:gmatch("[^/]+") do parts[#parts + 1] = part end
    table.remove(parts, 1)
    return table.concat(parts, ".")
end

local function execGamemodeFile(relPath)
    local label = GAMEMODE_ROOT .. relPath
    local source = readGamemodeFile(relPath)
    if not source then error("Could not read " .. tostring(relPath), 0) end
    local chunk = compileSource(source, label)

    local Core = LifeRP.Core
    local beforeTouch = Core and Core._touchCounter or 0
    local beforeDef = Core and Core._defCounter or 0
    local previousFile = Core and Core._loadingFile or nil
    if Core then Core._loadingFile = relPath end
    local ok, err = pcall(function() runChunk(chunk, label) end)
    if Core then Core._loadingFile = previousFile end
    if not ok then error(err, 0) end

    if Core and (Core._touchCounter or 0) > beforeTouch then
        local definedHere = {}
        for _, record in pairs(Core.modules) do
            if record._defStamp and record._defStamp > beforeDef and record._defFile == relPath then
                definedHere[#definedHere + 1] = record
            end
        end
        if #definedHere ~= 1 then
            error("[LifeRP] " .. relPath .. " must define exactly one submodule (got " .. #definedHere .. ")", 0)
        end
        local node = definedHere[1]
        if not node.legacy then
            local expected = expectedNameForPath(relPath)
            if node.id ~= expected then
                error("[LifeRP] " .. relPath .. " defines '" .. node.id .. "', expected '" .. expected .. "'", 0)
            end
        end
    end

    Loader.loaded[#Loader.loaded + 1] = label
end

function Loader.LoadModuleFolder(relDir)
    local list = collectFolderFiles(relDir)
    if #list == 0 then error("No Lua scripts found in " .. tostring(relDir), 0) end
    for _, item in ipairs(list) do
        execGamemodeFile(relDir .. "/" .. item.rel)
    end
end

function Loader.LoadFile(relPath)
    execGamemodeFile(relPath)
end

-- Addon discovery ---------------------------------------------------------------------------------------

local function classifyAddonPath(rel)
    local ext, realm = rel:match("^([^/]+)/([^/]+)%.lua$")
    if ext and (realm == "shared" or realm == "server" or realm == "client") then return ext, realm end
    ext, realm = rel:match("^([^/]+)/([^/]+)/.+%.lua$")
    if ext and (realm == "shared" or realm == "server" or realm == "client") then return ext, realm end
    return nil, nil
end

local function collectAddonFiles(base, realm)
    local files, dirs = safeFind(base .. "/*", realm)
    local out = {}
    local function walk(prefixFiles, prefixDirs, relPrefix)
        for _, name in ipairs(prefixFiles) do
            if name:match("%.lua$") and name:sub(1, 1) ~= "." then
                out[#out + 1] = { rel = relPrefix .. name, full = base .. "/" .. relPrefix .. name }
            end
        end
        for _, dir in ipairs(prefixDirs) do
            local subFiles, subDirs = safeFind(base .. "/" .. relPrefix .. dir .. "/*", realm)
            walk(subFiles, subDirs, relPrefix .. dir .. "/")
        end
    end
    walk(files, dirs, "")
    return out
end

local function discoverAddonScripts()
    if Loader.addonScripts then return Loader.addonScripts end
    local scripts, seen = {}, {}

    local function addEntry(rel, virtual, gamePath)
        local ext, realm = classifyAddonPath(rel)
        if not ext or seen[virtual] then return end
        seen[virtual] = true
        scripts[#scripts + 1] = {
            ext = ext,
            realm = realm,
            rel = rel,
            virtual = virtual,
            gamePath = gamePath,
        }
    end

    -- Mounted addons merge lua/liferp_addons into the virtual lua root.
    for _, virtualRealm in ipairs({ "LUA", "GAME" }) do
        for _, item in ipairs(collectAddonFiles(ADDON_PREFIX, virtualRealm)) do
            addEntry(item.rel, ADDON_PREFIX .. "/" .. item.rel, nil)
        end
    end

    -- Fallback: explicit mounted addon paths.
    local _, addons = safeFind("addons/*", "GAME")
    for _, addon in ipairs(addons) do
        local base = "addons/" .. addon .. "/lua/" .. ADDON_PREFIX
        for _, item in ipairs(collectAddonFiles(base, "GAME")) do
            addEntry(item.rel, ADDON_PREFIX .. "/" .. item.rel, item.full)
        end
    end

    table.sort(scripts, function(a, b) return a.virtual < b.virtual end)
    Loader.addonScripts = scripts
    return scripts
end

local function readAddonScript(script)
    return readFile(script.virtual, "GAME")
        or readFile(script.virtual, "LUA")
        or (script.gamePath and readFile(script.gamePath, "GAME"))
        or (script.gamePath and readFile(script.gamePath, "LUA"))
end

function Loader.GetAddonScripts()
    return discoverAddonScripts()
end

function Loader.PrepareAddonNetwork()
    if not SERVER then return end
    for _, script in ipairs(discoverAddonScripts()) do
        if script.realm == "shared" or script.realm == "client" then
            AddCSLuaFile(script.virtual)
        end
    end
end

function Loader.LoadAddonScripts(realm)
    Loader.addonErrors = {}
    for _, script in ipairs(discoverAddonScripts()) do
        if script.realm == realm then
            local source = readAddonScript(script)
            if not source then
                local err = "Could not read addon script " .. tostring(script.virtual)
                Loader.addonErrors[#Loader.addonErrors + 1] = { script = script.virtual, error = err }
                reportFailure(script.virtual, err)
            else
                local chunk, compileError = CompileString(source, "@" .. script.virtual, false)
                if type(chunk) ~= "function" then
                    local err = tostring(compileError or "compile error")
                    Loader.addonErrors[#Loader.addonErrors + 1] = { script = script.virtual, error = err }
                    reportFailure(script.virtual, err)
                else
                    local ok, err = xpcall(chunk, traceError)
                    if not ok then
                        Loader.addonErrors[#Loader.addonErrors + 1] = { script = script.virtual, error = tostring(err) }
                        reportFailure(script.virtual, err)
                    else
                        Loader.loaded[#Loader.loaded + 1] = script.virtual
                    end
                end
            end
        end
    end
end

-- Gamemode discovery -----------------------------------------------------------------------------------

local function loadSharedFile(relPath)
    if SERVER then AddCSLuaFile(relPath) end
    execGamemodeFile(relPath)
end

function Loader.LoadShared(realm)
    -- Extend lives in modules.lua; base libraries and category roots call it at load.
    loadSharedFile("shared/core/modules.lua")
    loadSharedFile("shared/base.lua")
    if SERVER then
        for _, item in ipairs(collectFolderFiles("shared/base")) do
            AddCSLuaFile("shared/base/" .. item.rel)
        end
    end
    Loader.LoadModuleFolder("shared/base")

    for _, item in ipairs(collectFolderFiles("shared/core")) do
        if item.rel ~= "modules.lua" then
            loadSharedFile("shared/core/" .. item.rel)
        end
    end

    local files, dirs = listDir("shared")
    for _, name in ipairs(files) do
        if name:match("%.lua$") and name ~= "loader.lua" and name ~= "base.lua" then
            loadSharedFile("shared/" .. name)
        end
    end
    for _, dir in ipairs(dirs) do
        if dir ~= "core" and dir ~= "base" then
            local relDir = "shared/" .. dir
            if SERVER then
                for _, item in ipairs(collectFolderFiles(relDir)) do
                    AddCSLuaFile(relDir .. "/" .. item.rel)
                end
            end
            Loader.LoadModuleFolder(relDir)
        end
    end
    if SERVER then Loader.PrepareAddonNetwork() end
    Loader.LoadAddonScripts("shared")
end

function Loader.LoadServer()
    local files, dirs = listDir("server")
    for _, name in ipairs(files) do
        if name:match("%.lua$") then
            execGamemodeFile("server/" .. name)
        end
    end
    for _, dir in ipairs(dirs) do
        Loader.LoadModuleFolder("server/" .. dir)
    end

    -- Queue every client script for delivery before anyone connects.
    local clientFiles, clientDirs = listDir("client")
    for _, name in ipairs(clientFiles) do
        if name:match("%.lua$") then AddCSLuaFile("client/" .. name) end
    end
    for _, dir in ipairs(clientDirs) do
        for _, item in ipairs(collectFolderFiles("client/" .. dir)) do
            AddCSLuaFile("client/" .. dir .. "/" .. item.rel)
        end
    end

    Loader.LoadAddonScripts("server")
end

function Loader.LoadClient()
    local files, dirs = listDir("client")
    for _, name in ipairs(files) do
        if name:match("%.lua$") then
            execGamemodeFile("client/" .. name)
        end
    end
    for _, dir in ipairs(dirs) do
        Loader.LoadModuleFolder("client/" .. dir)
    end
    Loader.LoadAddonScripts("client")
end

return Loader
