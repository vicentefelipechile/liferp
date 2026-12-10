-- LifeRP / shared/core.lua
-- Module lifecycle, stable public facades, diagnostics, commands and net.
-- Public API: LifeRP.Core.<Function>. Gameplay modules expose LifeRP.<Module>.<Function>.

LifeRP = LifeRP or {}
LifeRP.Core = LifeRP.Core or {}
LifeRP.Internal = LifeRP.Internal or {}

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local AdminInternal = LifeRP.Internal.Admin

Core.VERSION = "0.1.0"
Core.API_VERSION = 1
Core.PROTOCOL = 1
Core.CONSOLE_NAME = "console"
Core.Console = Core.Console or { __liferp_console = true, name = Core.CONSOLE_NAME }

Core.modules = Core.modules or {}
Core._moduleOrder = Core._moduleOrder or {}
Core._commands = Core._commands or {}
Core._actions = Core._actions or {}
Core._pushHandlers = Core._pushHandlers or {}
Core._booted = Core._booted or false
Core._netRegistered = Core._netRegistered or false
Core._stage = nil
Core._realm = SERVER and Enums.Realm.SERVER or Enums.Realm.CLIENT

local unpack = unpack or table.unpack
local REQUIRED_GAMEPLAY_MODULES = { "Storage", "Config", "Players", "Inventory", "Economy" }

---------------------------------------------------------------------------
-- Diagnostics
---------------------------------------------------------------------------

Core.Diagnostics = {}
local Diagnostics = Core.Diagnostics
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

---------------------------------------------------------------------------
-- Module constructor and registry
---------------------------------------------------------------------------

local function normalizeApiList(value, label)
    if value == nil then return {} end
    if type(value) ~= "table" then error(label .. " must be a table", 3) end
    local list, seen = {}, {}
    for _, name in ipairs(value) do
        if type(name) ~= "string" or name == "" then error(label .. " entries must be strings", 3) end
        if seen[name] then error("duplicate " .. label .. " entry: " .. name, 3) end
        seen[name] = true
        list[#list + 1] = name
    end
    return list
end

local function normalizeModule(id, spec)
    if type(id) ~= "string" or not id:match("^[%a][%w_]*$") then
        error("module id must match ^[%a][%w_]*$", 3)
    end
    if type(spec) ~= "table" then error("module spec must be a table", 3) end

    local realm = spec.realm or Enums.Realm.SHARED
    Enums.Assert(Enums.Realm, realm, "realm")

    local definition = {
        id = id,
        version = tostring(spec.version or "1.0.0"),
        realm = realm,
        dependencies = normalizeApiList(spec.dependencies, "dependencies"),
        api = normalizeApiList(spec.api, "api"),
        rawApi = normalizeApiList(spec.rawApi, "rawApi"),
        protected = spec.protected == true,
        schemaVersion = U.ToInt(spec.schemaVersion, 0) or 1,
        protocol = U.ToInt(spec.protocol, 1) or Core.PROTOCOL,
        description = type(spec.description) == "string" and spec.description or "",
        init = spec.init,
        start = spec.start,
        quiesce = spec.quiesce,
        stop = spec.stop,
        exportState = spec.exportState,
        importState = spec.importState,
        health = spec.health,
        canReload = spec.canReload,
    }

    local reload = spec.reload
    if type(reload) == "string" then
        definition.reloadable = true
        definition.file = reload
    elseif type(reload) == "table" then
        definition.reloadable = true
        definition.file = reload.file
        if reload.schemaVersion ~= nil then definition.schemaVersion = U.ToInt(reload.schemaVersion, 0) or definition.schemaVersion end
        if reload.protocol ~= nil then definition.protocol = U.ToInt(reload.protocol, 1) or definition.protocol end
    elseif reload == true then
        definition.reloadable = true
        definition.file = spec.file
    else
        definition.reloadable = false
        definition.file = spec.file
    end

    if definition.reloadable then
        if type(definition.file) ~= "string" or not definition.file:match("^[%w_%-/%.]+%.lua$") or definition.file:find("..", 1, true) then
            error("reloadable module " .. id .. " needs a safe relative .lua file", 3)
        end
    end

    for _, name in ipairs(definition.rawApi) do
        local found = false
        for _, apiName in ipairs(definition.api) do
            if apiName == name then found = true break end
        end
        if not found then error("rawApi entry " .. name .. " is not in api", 3) end
    end

    for _, key in ipairs({ "init", "start", "quiesce", "stop", "exportState", "importState", "health", "canReload" }) do
        if definition[key] ~= nil and type(definition[key]) ~= "function" then
            error("module " .. id .. " field " .. key .. " must be a function", 3)
        end
    end

    return definition
end

local function makeFacade(record)
    local facade = LifeRP[record.id]
    if type(facade) ~= "table" then
        facade = {}
        LifeRP[record.id] = facade
    end

    local raw = {}
    for _, name in ipairs(record.desc.rawApi) do raw[name] = true end

    for _, name in ipairs(record.desc.api) do
        if facade[name] == nil then
            local moduleId, apiName = record.id, name
            facade[name] = function(...)
                local current = Core.modules[moduleId]
                if not current or current.status ~= "running" then
                    if raw[apiName] then return nil end
                    return U.Err("module_unavailable", moduleId .. " is not running")
                end
                local fn = current.api[apiName]
                if type(fn) ~= "function" then
                    if raw[apiName] then return nil end
                    return U.Err("api_unavailable", moduleId .. "." .. apiName .. " is unavailable")
                end
                local ok, result = pcall(fn, ...)
                if ok then return result end
                if U.IsThrown(result) then
                    Diagnostics.Report(moduleId, result.code or "api_error", result.message or "API error")
                    if raw[apiName] then return nil end
                    return U.FromThrown(result)
                end
                Diagnostics.Report(moduleId, "api_error", string.format("%s: %s", apiName, tostring(result)))
                if raw[apiName] then return nil end
                return U.Err("internal_error", moduleId .. "." .. apiName .. " failed")
            end
        elseif type(facade[name]) ~= "function" then
            error("public API collision for " .. record.id .. "." .. name, 0)
        end
    end
    return facade
end

local function cleanupRecord(record)
    local ctx = record.ctx
    if ctx and ctx._cleanupCallbacks then
        for i = #ctx._cleanupCallbacks, 1, -1 do
            pcall(ctx._cleanupCallbacks[i])
        end
    end

    for i = #record.resources, 1, -1 do
        local resource = record.resources[i]
        if resource.kind == "hook" then
            hook.Remove(resource.event, resource.id)
        elseif resource.kind == "timer" then
            timer.Remove(resource.id)
        elseif resource.kind == "action" then
            if Core._actions[resource.name] == resource.entry then Core._actions[resource.name] = nil end
        elseif resource.kind == "command" then
            if Core._commands[resource.name] == resource.entry then Core._commands[resource.name] = nil end
        elseif resource.kind == "push" then
            local handlers = Core._pushHandlers[resource.name]
            if handlers then handlers[resource.id] = nil end
        end
    end
    record.resources = {}
    record.service = nil
end

local function newContext(record)
    local ctx = {
        moduleId = record.id,
        generation = record.generation,
        Api = record.api,
        _cleanupCallbacks = {},
    }

    function ctx.IsCurrent()
        return Core.modules[record.id] == record and record.generation == ctx.generation
    end

    function ctx.Log(message, ...) Core.Log(record.id, message, ...) end
    function ctx.Report(code, message, context) return Diagnostics.Report(record.id, code, message, context) end
    function ctx.SetService(service) record.service = service end
    function ctx.Service(moduleId) return Core.Service(moduleId) end

    local sequence = 0
    local function nextId(kind)
        sequence = sequence + 1
        return string.format("LifeRP.%s.%d.%s.%d", record.id, record.generation, kind, sequence)
    end

    function ctx.Hook(event, fn, priority)
        if type(event) ~= "string" or type(fn) ~= "function" then error("Hook(event, fn) required", 2) end
        local id = nextId("hook")
        hook.Add(event, id, fn, priority)
        record.resources[#record.resources + 1] = { kind = "hook", event = event, id = id }
        return id
    end

    function ctx.Timer(delay, repetitions, fn)
        if type(fn) ~= "function" then error("Timer(delay, repetitions, fn) required", 2) end
        local id = nextId("timer")
        timer.Create(id, delay, repetitions, function()
            if ctx.IsCurrent() then fn() end
        end)
        record.resources[#record.resources + 1] = { kind = "timer", id = id }
        return id
    end

    function ctx.TimerSimple(delay, fn)
        return ctx.Timer(delay, 1, fn)
    end

    function ctx.Action(name, fn, options)
        if not SERVER then error("ctx.Action is server-only", 2) end
        return Core.RegisterAction(name, fn, options, record)
    end

    function ctx.Command(name, help, fn, options)
        return Core.RegisterCommand(name, help, fn, options, record)
    end

    function ctx.OnPush(name, fn)
        return Core.RegisterPushHandler(name, fn, record)
    end

    function ctx.OnCleanup(fn)
        if type(fn) ~= "function" then error("OnCleanup(fn) required", 2) end
        ctx._cleanupCallbacks[#ctx._cleanupCallbacks + 1] = fn
    end

    record.ctx = ctx
    return ctx
end

function Core.Service(moduleId)
    local record = Core.modules[moduleId]
    if not record or (record.status ~= "running" and record.status ~= "initialized") then return nil end
    return record.service
end

function Core.GetRecord(moduleId)
    return Core.modules[moduleId]
end

function Core.RegisterModule(definition)
    if type(definition) ~= "table" or type(definition.id) ~= "string" then
        error("Core.RegisterModule expects a module definition", 2)
    end

    if Core._stage then
        if definition.id ~= Core._stage.target then
            error("reload staging registered unexpected module " .. definition.id, 2)
        end
        Core._stage.candidate = definition
        return definition
    end

    if Core.modules[definition.id] then
        error("module already registered: " .. definition.id .. " (use Core.ReloadModule)", 2)
    end

    local record = {
        id = definition.id,
        desc = definition,
        generation = 1,
        status = "registered",
        api = {},
        resources = {},
        service = nil,
    }
    Core.modules[definition.id] = record
    Core._moduleOrder[#Core._moduleOrder + 1] = definition.id
    makeFacade(record)
    newContext(record)
    return record
end

function Core.Module(id, spec)
    local definition = normalizeModule(id, spec)
    Core.RegisterModule(definition)
    return definition
end

LifeRP.Module = Core.Module

local function runPhase(record, phase)
    local fn = record.desc[phase]
    if type(fn) ~= "function" then return true end
    local ok, result = pcall(fn, record.ctx)
    if ok then return true, result end
    local message
    if U.IsThrown(result) then
        message = tostring(result.code) .. ": " .. tostring(result.message)
    else
        message = tostring(result)
    end
    Diagnostics.Report(record.id, phase .. "_failed", message)
    return false, message
end

local function markDown(record, message)
    record.status = "down"
    record.downReason = message
end

local function resolveOrder()
    local selected = {}
    for _, id in ipairs(Core._moduleOrder) do
        local record = Core.modules[id]
        if record and (record.desc.realm == Enums.Realm.SHARED or record.desc.realm == Core._realm) then
            selected[id] = record
        end
    end

    local state = {}
    local ordered = {}

    local function dfs(record)
        if state[record.id] == 2 then return true end
        if state[record.id] == 1 then
            Diagnostics.Report(record.id, "dependency_cycle", "Dependency cycle detected")
            return false
        end

        state[record.id] = 1
        for _, dependency in ipairs(record.desc.dependencies) do
            local dep = selected[dependency]
            if not dep then
                Diagnostics.Report(record.id, "missing_dependency", "Missing dependency: " .. dependency)
                state[record.id] = nil
                markDown(record, "missing_dependency:" .. dependency)
                return false
            end
            if not dfs(dep) then
                state[record.id] = nil
                markDown(record, "dependency_failed:" .. dependency)
                return false
            end
        end
        state[record.id] = 2
        ordered[#ordered + 1] = record
        return true
    end

    local ids = {}
    for id in pairs(selected) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        dfs(selected[id])
    end

    for _, id in ipairs(ids) do
        local record = selected[id]
        if state[record.id] ~= 2 and record.status == "registered" then
            markDown(record, "unresolved_dependency")
        end
    end

    return ordered
end

function Core.IsGameplayReady()
    if not SERVER then return false end
    for _, id in ipairs(REQUIRED_GAMEPLAY_MODULES) do
        local record = Core.modules[id]
        if not record or record.status ~= "running" then return false end
    end
    local storage = Core.Service("Storage")
    return storage ~= nil and storage.Ready() == true
end

function Core.Boot()
    if Core._booted then return false end
    Core._booted = true

    AdminInternal.TryRegisterPrivileges()

    local order = resolveOrder()
    for _, record in ipairs(order) do
        if record.status == "registered" then
            local ok = runPhase(record, "init")
            if ok then
                record.status = "initialized"
            else
                markDown(record, "init_failed")
                cleanupRecord(record)
            end
        end
    end

    for _, record in ipairs(order) do
        if record.status == "initialized" then
            local blocked
            for _, dependency in ipairs(record.desc.dependencies) do
                local dep = Core.modules[dependency]
                if not dep or dep.status ~= "running" then blocked = dependency break end
            end
            if blocked then
                markDown(record, "dependency_down:" .. blocked)
                cleanupRecord(record)
            else
                local ok = runPhase(record, "start")
                if ok then
                    record.status = "running"
                else
                    markDown(record, "start_failed")
                    cleanupRecord(record)
                end
            end
        end
    end

    Core._RegisterNetwork()

    if SERVER then
        hook.Add("CheckPassword", "LifeRP.Core.Ready", function()
            if not Core.IsGameplayReady() then
                return false, "LifeRP persistence is unavailable. Contact the server administrator."
            end
        end)
        hook.Add("PlayerInitialSpawn", "LifeRP.Core.Ready", function(ply)
            if not Core.IsGameplayReady() then
                ply:Kick("LifeRP persistence is unavailable. Contact the server administrator.")
            end
        end)
        for _, event in ipairs({ "PlayerSpawnProp", "PlayerSpawnRagdoll", "PlayerNoClip" }) do
            hook.Add(event, "LifeRP.Core.Ready", function()
                if not Core.IsGameplayReady() then return false end
            end)
        end
        if not Core.IsGameplayReady() then
            Diagnostics.Report("Core", "gameplay_blocked", "Required services failed; connections and gameplay are blocked until restart.")
            for _, ply in ipairs(player.GetAll()) do
                ply:Kick("LifeRP persistence is unavailable. Contact the server administrator.")
            end
        end
        hook.Add("PlayerDisconnected", "LifeRP.Core.PlayerDisconnected", function(ply)
            Core._net.buckets[tostring(ply:SteamID64() or ply:EntIndex())] = nil
        end)
        concommand.Add("liferp_health", function(actor)
            if IsValid(actor) and not AdminInternal.Can(actor, Enums.Privilege.PANEL_VIEW) then
                print("[LifeRP] Not authorized.")
                return
            end
            Core.PrintHealth(actor, Core.GetHealthInternal())
        end)
        concommand.Add("liferp_modules", function(actor)
            if IsValid(actor) and not AdminInternal.Can(actor, Enums.Privilege.PANEL_VIEW) then
                print("[LifeRP] Not authorized.")
                return
            end
            Core.PrintHealth(actor, Core.GetHealthInternal())
        end)
        concommand.Add("liferp_reload", function(actor, _, args)
            if IsValid(actor) and not AdminInternal.Can(actor, Enums.Privilege.MODULE_RELOAD) then
                print("[LifeRP] Not authorized.")
                return
            end
            local moduleId = args[1]
            if not moduleId then
                print("Usage: liferp_reload <moduleId>")
                return
            end
            local result = Core.ReloadModuleInternal(moduleId)
            print(result.ok and "[LifeRP] Module reloaded." or ("[LifeRP] Reload failed: " .. result.error.message))
        end)
        concommand.Add("liferp_privileges", function()
            print("[LifeRP] CAMI available: " .. tostring(AdminInternal.Available()))
            for id, definition in pairs(LifeRP.Privileges) do
                print(string.format("  %s (%s): %s", id, definition.MinAccess, definition.Description))
            end
        end)
        hook.Add("ShutDown", "LifeRP.Core.Shutdown", function() Core.StopAll() end)
    end

    Core.Log("Core", "LifeRP %s, API %d, protocol %d, realm %s", Core.VERSION, Core.API_VERSION, Core.PROTOCOL, Core._realm)
    return true
end

function Core.StopAll()
    for i = #Core._moduleOrder, 1, -1 do
        local record = Core.modules[Core._moduleOrder[i]]
        if record and (record.status == "running" or record.status == "initialized") then
            runPhase(record, "stop")
            cleanupRecord(record)
            record.status = "stopped"
        end
    end
end

---------------------------------------------------------------------------
-- Health
---------------------------------------------------------------------------

function Core.GetHealthInternal()
    local modules = {}
    for _, id in ipairs(Core._moduleOrder) do
        local record = Core.modules[id]
        if record then
            local health = nil
            if record.status == "running" and type(record.desc.health) == "function" then
                local ok, result = pcall(record.desc.health, record.ctx)
                if ok then health = result else Diagnostics.Report(id, "healthcheck_failed", tostring(result)) end
            end
            modules[#modules + 1] = {
                id = id,
                version = record.desc.version,
                realm = record.desc.realm,
                status = record.status,
                generation = record.generation,
                reloadable = record.desc.reloadable,
                protected = record.desc.protected,
                downReason = record.downReason,
                health = health,
            }
        end
    end

    local revision = nil
    if Core.modules.Config and Core.modules.Config.status == "running" then
        local ok, value = pcall(function() return LifeRP.Config.GetRevision() end)
        if ok then revision = value end
    end

    return {
        ok = true,
        data = {
            version = Core.VERSION,
            apiVersion = Core.API_VERSION,
            protocol = Core.PROTOCOL,
            realm = Core._realm,
            booted = Core._booted,
            gameplayReady = Core.IsGameplayReady(),
            configRevision = revision,
            cami = AdminInternal.Available(),
            modules = modules,
            diagnostics = Diagnostics.List(),
        },
    }
end

function Core.GetHealth(actor)
    if not AdminInternal.Can(actor, Enums.Privilege.PANEL_VIEW) then
        return U.Err("not_authorized", "You are not allowed to read LifeRP health.")
    end
    return Core.GetHealthInternal()
end

function Core.PrintHealth(actor, health)
    if not health or not health.ok then
        print("[LifeRP] Health unavailable")
        return
    end
    local data = health.data
    print(string.format("[LifeRP] v%s api=%d protocol=%d realm=%s config=%s cami=%s ready=%s",
        data.version, data.apiVersion, data.protocol, data.realm,
        tostring(data.configRevision), tostring(data.cami), tostring(data.gameplayReady)))
    for _, module in ipairs(data.modules) do
        print(string.format("  %-12s %-9s gen=%d v%s %s", module.id, module.status, module.generation, module.version,
            module.downReason and ("down: " .. module.downReason) or ""))
    end
    for _, entry in ipairs(data.diagnostics) do
        print(string.format("  ! %s %s x%d: %s", entry.module, entry.code, entry.count, entry.message))
    end
end

---------------------------------------------------------------------------
-- Controlled reload
---------------------------------------------------------------------------

local function compileCandidate(record)
    local path = "gamemodes/liferp/gamemode/" .. record.desc.file
    local source = file.Read(path, "GAME")
    if not source then return nil, "Could not read " .. path end

    local chunk, compileError = CompileString(source, "@" .. record.desc.file, false)
    if type(chunk) ~= "function" then
        return nil, tostring(compileError or chunk)
    end

    Core._stage = { target = record.id, candidate = nil }
    local env = setmetatable({}, { __index = _G })
    env.LifeRP = LifeRP
    setfenv(chunk, env)

    local ok, executeError = pcall(chunk)
    local stage = Core._stage
    Core._stage = nil

    if not ok then return nil, tostring(executeError) end
    if not stage or not stage.candidate then return nil, "Module did not register itself during reload staging" end
    return stage.candidate
end

local function initializeRecord(record)
    record.api = {}
    record.resources = {}
    record.service = nil
    record.status = "registered"
    newContext(record)
    makeFacade(record)

    local ok = runPhase(record, "init")
    if not ok then
        markDown(record, "init_failed")
        cleanupRecord(record)
        return false
    end
    record.status = "initialized"
    return true
end

local function startRecord(record, state)
    if state ~= nil and type(record.desc.importState) == "function" then
        local ok, err = pcall(record.desc.importState, record.ctx, state)
        if not ok then
            markDown(record, "import_state_failed")
            cleanupRecord(record)
            return false, err
        end
    end

    local ok, err = runPhase(record, "start")
    if not ok then
        markDown(record, "start_failed")
        cleanupRecord(record)
        return false, err
    end
    record.status = "running"
    return true
end

function Core.ReloadModuleInternal(moduleId)
    local record = Core.modules[moduleId]
    if not record then return U.Err("module_not_found", "Unknown module: " .. tostring(moduleId)) end

    local oldDesc = record.desc
    if oldDesc.protected then
        return U.Err("protected_module", "Module " .. moduleId .. " cannot be reloaded while running.")
    end
    if not oldDesc.reloadable or not oldDesc.file then
        return U.Err("module_not_reloadable", "Module " .. moduleId .. " is not declared reloadable.")
    end
    if oldDesc.realm == Enums.Realm.CLIENT and SERVER then
        return U.Err("wrong_realm", "Client-only modules cannot be reloaded from the server.")
    end

    if type(oldDesc.canReload) == "function" then
        local ok, allowed, reason = pcall(oldDesc.canReload, record.ctx)
        if not ok or allowed == false then
            return U.Err("module_busy", "Module " .. moduleId .. " cannot be reloaded: " .. tostring(reason or "busy"))
        end
    end

    if type(oldDesc.quiesce) == "function" and record.status == "running" then
        local ok, allowed = pcall(oldDesc.quiesce, record.ctx)
        if not ok or allowed == false then
            return U.Err("module_busy", "Module " .. moduleId .. " refused to quiesce.")
        end
    end

    local state = nil
    if type(oldDesc.exportState) == "function" and record.status == "running" then
        local ok, exported = pcall(oldDesc.exportState, record.ctx)
        if not ok then
            return U.Err("export_state_failed", tostring(exported))
        end
        state = exported
    end

    local candidate, compileError = compileCandidate(record)
    if not candidate then
        return U.Err("reload_compile_failed", "Reload staging failed: " .. tostring(compileError))
    end
    if candidate.id ~= moduleId then
        return U.Err("reload_id_mismatch", "Staged module id does not match " .. moduleId)
    end
    if candidate.realm ~= oldDesc.realm then
        return U.Err("reload_realm_mismatch", "A module cannot change realm during reload.")
    end
    if candidate.protocol ~= oldDesc.protocol or candidate.protocol ~= Core.PROTOCOL then
        return U.Err("reload_protocol_mismatch", "Protocol changes require a client update and restart.")
    end
    if candidate.schemaVersion ~= oldDesc.schemaVersion then
        return U.Err("reload_schema_mismatch", "Schema changes require an explicit migration and restart.")
    end

    record.status = "reloading"
    cleanupRecord(record)

    local oldGeneration = record.generation
    record.desc = candidate
    record.generation = oldGeneration + 1
    record.downReason = nil

    local initialized = initializeRecord(record)
    if initialized then
        local started, startError = startRecord(record, state)
        if started then
            if SERVER then
                Core.PushAll("core.module_reloaded", {
                    module = moduleId,
                    version = candidate.version,
                    generation = record.generation,
                })
            end
            if SERVER and LifeRP.Admin and LifeRP.Admin.Audit then
                pcall(LifeRP.Admin.Audit, Core.Console, "module.reload", moduleId, {
                    version = candidate.version,
                    generation = record.generation,
                })
            end
            Core.Log("Core", "Reloaded module %s (generation %d)", moduleId, record.generation)
            return U.Ok({ module = moduleId, generation = record.generation, version = candidate.version })
        end
        Diagnostics.Report(moduleId, "reload_start_failed", tostring(startError))
    end

    -- The new implementation failed. Restore the previous implementation from memory.
    Diagnostics.Report(moduleId, "reload_rolled_back", "New implementation failed; previous implementation restored.")
    local newGeneration = record.generation
    record.desc = oldDesc
    record.generation = newGeneration + 1
    record.downReason = nil
    if initializeRecord(record) then
        local restored = startRecord(record, state)
        if restored then
            return U.Err("reload_failed_rolled_back", "Reload failed; previous implementation restored.")
        end
    end
    markDown(record, "reload_failed_manual_intervention")
    return U.Err("reload_failed_module_down", "Reload failed and the previous implementation could not be restored.")
end

function Core.ReloadModule(actor, moduleId)
    if not AdminInternal.Can(actor, Enums.Privilege.MODULE_RELOAD) then
        return U.Err("not_authorized", "You are not allowed to reload modules.")
    end
    return Core.ReloadModuleInternal(moduleId)
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------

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
        owner.resources[#owner.resources + 1] = { kind = "command", name = name, entry = entry }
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

---------------------------------------------------------------------------
-- Network protocol
---------------------------------------------------------------------------

local NET_C2S = "liferp_net_c2s"
local NET_S2C = "liferp_net_s2c"
local CHUNK_SIZE = 48000
local MAX_CHUNKS = 32
local MAX_TRANSFER_BYTES = CHUNK_SIZE * MAX_CHUNKS
local MAX_DECOMPRESSED = 1024 * 1024
local TRANSFER_TIMEOUT = 15
local REQUEST_TIMEOUT = 25
local DEFAULT_RATE = { max = 12, window = 10 }
local GLOBAL_RATE = { max = 80, window = 10 }

Core._net = Core._net or {
    pending = {},
    pushes = {},
    incoming = {},
    buckets = {},
    sequence = 0,
    handlers = {},
}

local Net = Core._net

local function nextSequence()
    Net.sequence = Net.sequence + 1
    return Net.sequence
end

local function newRequestId()
    return string.format("c%d_%d_%d", os.time(), nextSequence(), math.random(100, 999))
end

local function newTransferId()
    return string.format("t%x_%x", os.time(), math.random(1, 2147483646))
end

local function encode(value)
    local ok, json = pcall(util.TableToJSON, value)
    if not ok or not json then return nil end
    local compressed = util.Compress(json)
    if not compressed then return nil end
    if #compressed > MAX_TRANSFER_BYTES then return nil end
    return compressed
end

local function decode(data)
    local ok, json = pcall(util.Decompress, data, MAX_DECOMPRESSED)
    if not ok or not json or #json > MAX_DECOMPRESSED then return nil end
    local parsed, value = pcall(util.JSONToTable, json)
    if not parsed or type(value) ~= "table" then return nil end
    return value
end

local function sendPackets(ply, data)
    if type(data) ~= "string" or #data == 0 then return false end
    local total = math.ceil(#data / CHUNK_SIZE)
    if total < 1 or total > MAX_CHUNKS then return false end

    local transferId = newTransferId()
    local directionMessage = SERVER and NET_S2C or NET_C2S

    for index = 0, total - 1 do
        local chunk = data:sub(index * CHUNK_SIZE + 1, (index + 1) * CHUNK_SIZE)
        net.Start(directionMessage)
        net.WriteString(transferId)
        net.WriteUInt(total, 8)
        net.WriteUInt(index, 8)
        net.WriteUInt(#chunk, 32)
        net.WriteData(chunk, #chunk)
        if SERVER then
            if not IsValid(ply) then return false end
            net.Send(ply)
        else
            net.SendToServer()
        end
    end
    return true
end

local function sendEnvelope(ply, envelope)
    envelope.v = Core.PROTOCOL
    local data = encode(envelope)
    if not data then
        Diagnostics.Report("Core", "encode_failed", "Could not encode network envelope.")
        return false
    end
    return sendPackets(ply, data)
end

local function validatePayload(value, limits)
    limits = limits or {}
    local maxDepth = limits.depth or 8
    local maxKeys = limits.keys or 20000
    local maxString = limits.string or 200000
    local maxBytes = limits.bytes or 768 * 1024
    local seen = {}
    local keys, bytes = 0, 0

    local function walk(current, depth)
        local kind = type(current)
        if kind == "nil" or kind == "boolean" then return true end
        if kind == "number" then
            if not U.IsFiniteNumber(current) then return false, "invalid_number" end
            bytes = bytes + 8
            return bytes <= maxBytes, "payload_too_large"
        end
        if kind == "string" then
            if #current > maxString then return false, "string_too_long" end
            bytes = bytes + #current
            return bytes <= maxBytes, "payload_too_large"
        end
        if kind ~= "table" then return false, "unsupported_type" end
        if depth >= maxDepth then return false, "too_deep" end
        if seen[current] then return false, "cyclic_table" end
        seen[current] = true
        for key, child in pairs(current) do
            keys = keys + 1
            if keys > maxKeys then return false, "too_many_keys" end
            if type(key) ~= "string" and type(key) ~= "number" then return false, "invalid_key_type" end
            if type(key) == "string" and #key > 256 then return false, "key_too_long" end
            bytes = bytes + (type(key) == "string" and #key or 8)
            if bytes > maxBytes then return false, "payload_too_large" end
            local ok, reason = walk(child, depth + 1)
            if not ok then return false, reason end
        end
        seen[current] = nil
        return true
    end

    return walk(value, 0)
end

Core.ValidatePayload = validatePayload

local function allowRequest(ply, action, rate)
    local key = tostring(ply:SteamID64() or ply:EntIndex())
    local bucket = Net.buckets[key]
    if not bucket then
        bucket = { global = { start = CurTime(), count = 0 }, actions = {} }
        Net.buckets[key] = bucket
    end

    local function consume(entry, max, window)
        local current = CurTime()
        if current - entry.start >= window then
            entry.start = current
            entry.count = 0
        end
        if entry.count >= max then return false end
        entry.count = entry.count + 1
        return true
    end

    if not consume(bucket.global, GLOBAL_RATE.max, GLOBAL_RATE.window) then return false end

    local entry = bucket.actions[action]
    if not entry then
        entry = { start = CurTime(), count = 0 }
        bucket.actions[action] = entry
    end
    rate = rate or DEFAULT_RATE
    return consume(entry, rate.max or DEFAULT_RATE.max, rate.window or DEFAULT_RATE.window)
end

local function sendReply(ply, requestId, result)
    if not IsValid(ply) then return end
    if type(result) ~= "table" or type(result.ok) ~= "boolean" then
        result = U.Err("internal_error", "Handler returned an invalid result.")
    end
    if result.ok then
        sendEnvelope(ply, { type = "reply", id = requestId, ok = true, data = result.data })
    else
        sendEnvelope(ply, { type = "reply", id = requestId, ok = false, error = result.error })
    end
end

local function handleRequest(ply, envelope)
    if not IsValid(ply) then return end
    local action = envelope.action
    local requestId = envelope.id
    if type(action) ~= "string" or #action > 80 or not action:match("^[%a][%w_%-%.]*$") then return end
    if not U.ValidateRequestId(requestId) then return end

    local entry = Core._actions[action]
    if not entry then
        sendReply(ply, requestId, U.Err("unknown_action", "Unknown action: " .. action))
        return
    end

    if not allowRequest(ply, action, entry.rate) then
        sendReply(ply, requestId, U.Err("rate_limited", "Too many requests. Slow down."))
        return
    end

    if not Core.IsGameplayReady() then
        sendReply(ply, requestId, U.Err("server_unavailable", "LifeRP persistence is unavailable. Try again after maintenance."))
        return
    end

    local payload = envelope.data
    if payload == nil then payload = {} end
    if type(payload) ~= "table" then
        sendReply(ply, requestId, U.Err("invalid_payload", "Payload must be a table."))
        return
    end
    local valid, reason = validatePayload(payload)
    if not valid then
        sendReply(ply, requestId, U.Err("invalid_payload", "Malformed payload: " .. tostring(reason)))
        return
    end

    local ok, result = pcall(entry.handler, ply, payload)
    if not ok then
        Diagnostics.Report(entry.owner or "Core", "action_failed", action .. ": " .. tostring(result))
        sendReply(ply, requestId, U.Err("internal_error", "The action failed on the server."))
        return
    end

    if type(result) == "function" then
        local replied = false
        local function done(deferredResult)
            if replied then return end
            replied = true
            sendReply(ply, requestId, deferredResult)
        end
        local deferredOk, deferredError = pcall(result, done)
        if not deferredOk then
            done(U.Err("internal_error", tostring(deferredError)))
        end
        timer.Simple(REQUEST_TIMEOUT, function()
            if not replied then
                replied = true
                sendReply(ply, requestId, U.Err("timeout", "The server did not finish the request in time."))
            end
        end)
        return
    end

    if type(result) ~= "table" then
        sendReply(ply, requestId, U.Err("internal_error", "Handler did not return a result."))
        return
    end
    sendReply(ply, requestId, result)
end

local function dispatchClient(envelope)
    if envelope.type == "reply" then
        local requestId = envelope.id
        local pending = Net.pending[requestId]
        if not pending then return end
        Net.pending[requestId] = nil
        local result
        if envelope.ok == true then
            result = { ok = true, data = envelope.data }
        else
            local errorInfo = type(envelope.error) == "table" and envelope.error or { code = "error", message = "Request failed." }
            result = { ok = false, error = errorInfo }
        end
        if type(pending.callback) == "function" then
            local ok, err = pcall(pending.callback, result)
            if not ok then Diagnostics.Report("Core", "request_callback_failed", tostring(err)) end
        end
    elseif envelope.type == "push" then
        local action = envelope.action
        if type(action) ~= "string" then return end
        local handlers = Core._pushHandlers[action]
        if not handlers then return end
        for _, fn in pairs(handlers) do
            local ok, err = pcall(fn, envelope.data)
            if not ok then Diagnostics.Report("Core", "push_handler_failed", action .. ": " .. tostring(err)) end
        end
    end
end

local function processIncoming(ply, data)
    local envelope = decode(data)
    if not envelope or envelope.v ~= Core.PROTOCOL then
        Diagnostics.Report("Core", "invalid_envelope", "Dropped malformed network envelope.")
        return
    end

    if SERVER then
        if envelope.type ~= "req" then return end
        handleRequest(ply, envelope)
    else
        dispatchClient(envelope)
    end
end

local function sweepTransfers()
    local current = CurTime()
    for key, transfer in pairs(Net.incoming) do
        if current - transfer.created > TRANSFER_TIMEOUT then Net.incoming[key] = nil end
    end
end

local function receivePackets(ply)
    local transferId = net.ReadString()
    local total = net.ReadUInt(8)
    local index = net.ReadUInt(8)
    local length = net.ReadUInt(32)

    if type(transferId) ~= "string" or #transferId == 0 or #transferId > 64 then return end
    if total < 1 or total > MAX_CHUNKS or index >= total then return end
    if length < 1 or length > CHUNK_SIZE then return end

    local chunk = net.ReadData(length)
    if not chunk or #chunk ~= length then return end

    local sender = SERVER and tostring(ply:SteamID64() or ply:EntIndex()) or "server"
    local key = sender .. ":" .. transferId
    local transfer = Net.incoming[key]
    if not transfer then
        local count = 0
        local prefix = sender .. ":"
        for existingKey in pairs(Net.incoming) do
            if existingKey:sub(1, #prefix) == prefix then count = count + 1 end
        end
        if count >= 4 then return end
        transfer = { chunks = {}, received = 0, total = total, size = 0, created = CurTime() }
        Net.incoming[key] = transfer
    end
    if transfer.total ~= total or transfer.chunks[index] then return end

    transfer.chunks[index] = chunk
    transfer.received = transfer.received + 1
    transfer.size = transfer.size + #chunk
    if transfer.size > MAX_TRANSFER_BYTES then
        Net.incoming[key] = nil
        return
    end
    if transfer.received ~= transfer.total then return end

    local ordered = {}
    for i = 0, transfer.total - 1 do
        if not transfer.chunks[i] then
            Net.incoming[key] = nil
            return
        end
        ordered[#ordered + 1] = transfer.chunks[i]
    end
    Net.incoming[key] = nil
    processIncoming(ply, table.concat(ordered))
end

function Core._RegisterNetwork()
    if Core._netRegistered then return end
    Core._netRegistered = true

    if SERVER then
        util.AddNetworkString(NET_C2S)
        util.AddNetworkString(NET_S2C)
        net.Receive(NET_C2S, function(_, ply)
            if not IsValid(ply) then return end
            receivePackets(ply)
        end)
    else
        net.Receive(NET_S2C, function()
            receivePackets(nil)
        end)
    end

    timer.Create("LifeRP.Core.NetSweep", 5, 0, sweepTransfers)
end

function Core.RegisterAction(name, handler, options, owner)
    if not SERVER then return false, "server_only" end
    if type(name) ~= "string" or #name > 80 or not name:match("^[%a][%w_%-%.]*$") then
        return false, "invalid_action_name"
    end
    if type(handler) ~= "function" then return false, "invalid_handler" end
    if Core._actions[name] then return false, "duplicate_action" end

    local entry = {
        name = name,
        handler = handler,
        rate = (options and options.rate) or DEFAULT_RATE,
        owner = owner and owner.id or "Core",
    }
    Core._actions[name] = entry
    if owner then
        owner.resources[#owner.resources + 1] = { kind = "action", name = name, entry = entry }
    end
    return entry
end

function Core.RegisterPushHandler(name, fn, owner)
    if type(name) ~= "string" or type(fn) ~= "function" then return nil end
    local id = string.format("LifeRP.%s.%s.%d", owner and owner.id or "Core", name, nextSequence())
    Core._pushHandlers[name] = Core._pushHandlers[name] or {}
    Core._pushHandlers[name][id] = fn
    if owner then
        owner.resources[#owner.resources + 1] = { kind = "push", name = name, id = id }
    end
    return function()
        local handlers = Core._pushHandlers[name]
        if handlers then handlers[id] = nil end
    end
end

function Core.On(name, fn)
    if not SERVER then return Core.RegisterPushHandler(name, fn, nil) end
    return nil
end

function Core.Request(action, payload, callback)
    if SERVER then return nil end
    if type(action) ~= "string" or not action:match("^[%a][%w_%-%.]*$") then
        if type(callback) == "function" then callback(U.Err("invalid_action", "Invalid action name.")) end
        return nil
    end
    payload = payload or {}
    if type(payload) ~= "table" then
        if type(callback) == "function" then callback(U.Err("invalid_payload", "Payload must be a table.")) end
        return nil
    end

    local requestId = newRequestId()
    if type(callback) == "function" then
        Net.pending[requestId] = { callback = callback, created = CurTime() }
        timer.Simple(REQUEST_TIMEOUT, function()
            local pending = Net.pending[requestId]
            if not pending then return end
            Net.pending[requestId] = nil
            local ok, err = pcall(pending.callback, U.Err("timeout", "The server did not answer."))
            if not ok then Diagnostics.Report("Core", "request_timeout_callback_failed", tostring(err)) end
        end)
    end

    sendEnvelope(nil, { type = "req", action = action, id = requestId, data = payload })
    return requestId
end

function Core.Push(ply, action, data)
    if not SERVER or not IsValid(ply) then return false end
    if type(action) ~= "string" then return false end
    return sendEnvelope(ply, { type = "push", action = action, data = data })
end

function Core.PushAll(action, data, predicate)
    if not SERVER then return false end
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and (not predicate or predicate(ply)) then
            Core.Push(ply, action, data)
        end
    end
    return true
end

function Core.Notify(ply, message, kind)
    if not SERVER then return end
    message = U.Truncate(message, 300)
    Core.Push(ply, "core.notify", { message = message, kind = kind or "info" })
end

function Core.OpenMenu(ply, menu, data)
    if not SERVER then return end
    Core.Push(ply, "ui.open", { menu = menu, data = data })
end
