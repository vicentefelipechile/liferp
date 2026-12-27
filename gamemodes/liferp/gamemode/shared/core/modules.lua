-- =========================================================================================================
-- LifeRP / shared/core/modules.lua
-- Module constructor, registry, facades and per-module contexts.
-- =========================================================================================================

local Core = LifeRP.Core

-- Core loads before base libraries, so this file publishes the enums it needs.
LifeRP.Enums = LifeRP.Enums or {}
local Enums = LifeRP.Enums
local function defineEnum(name, values)
    if Enums[name] then return Enums[name] end
    local enum = { __name = name, Values = values }
    for _, value in ipairs(values) do
        enum[string.upper(value):gsub("[^%w]", "_")] = value
    end
    Enums[name] = enum
    return enum
end
defineEnum("ModuleStatus", { "shell", "registered", "initialized", "running", "reloading", "stopped", "down" })
defineEnum("ResourceKind", { "action", "push", "hook", "timer", "command" })
defineEnum("Realm", { "shared", "server", "client" })

local function util()
    return LifeRP.Internal.Util
end
local function diagnostics()
    local diag = LifeRP.Core.Diagnostics
    -- A stale diagnostics.lua (older build without Capture) must not break
    -- every Capture caller: install compatible implementations on the table.
    if diag and diag.Capture == nil and not diag._compatInstalled then
        diag._compatInstalled = true
        diag.Capture = function(fn, ...)
            local args = { ... }
            local nargs = select("#", ...)
            local captured = nil
            local ok, result = xpcall(function()
                return fn(unpack(args, 1, nargs))
            end, function(err)
                local traceback = debug.traceback(tostring(err), 2)
                local location = nil
                for line in traceback:gmatch("[^\n]+") do
                    if not line:find("core/diagnostics%.lua", 1) then
                        local source, lineNumber = line:match("(%S-%.lua):(%d+)")
                        if source and lineNumber then
                            location = { source = source, line = tonumber(lineNumber) }
                            break
                        end
                    end
                end
                captured = { error = err, traceback = traceback, location = location }
                return captured
            end)
            if ok then return true, result end
            return false, captured and captured.error or result, captured
        end
        diag.ErrorText = diag.ErrorText or function(value)
            if type(value) == "table" and value.liferp == true then
                return tostring(value.code or "error") .. ": " .. tostring(value.message or "Error")
            end
            return tostring(value)
        end
        diag.ReportCaptured = diag.ReportCaptured or function(moduleId, code, captured, message, context)
            local merged = {}
            if type(context) == "table" then
                for key, value in pairs(context) do merged[key] = value end
            end
            if type(captured) == "table" then
                merged.traceback = merged.traceback or captured.traceback
                merged.location = merged.location or captured.location
                merged.error = captured.error
                if message == nil then message = diag.ErrorText(captured.error) end
            end
            return diag.Report(moduleId, code, message or "error", merged)
        end
    end
    return diag
end
Core._ensureDiagnosticsCompat = diagnostics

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
    if type(id) ~= "string" or not id:match("^[%a][%w_]*(%.[%a][%w_]*)*$") then
        error("module id must be dotted segments like \"economy.bank\"", 3)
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
        schemaVersion = util().ToInt(spec.schemaVersion, 0) or 1,
        protocol = util().ToInt(spec.protocol, 1) or Core.PROTOCOL,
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
        if reload.schemaVersion ~= nil then definition.schemaVersion = util().ToInt(reload.schemaVersion, 0) or definition.schemaVersion end
        if reload.protocol ~= nil then definition.protocol = util().ToInt(reload.protocol, 1) or definition.protocol end
    elseif reload == true then
        definition.reloadable = true
        definition.file = spec.file
    else
        definition.reloadable = false
        definition.file = spec.file
    end

    if definition.reloadable then
        local target = definition.file
        local safe = type(target) == "string" and target:match("^[%w_%-/%.]+$")
        if not safe or target:find("..", 1, true) or string.StartsWith(target, "/") or string.EndsWith(target, "/") then
            error("reloadable module " .. id .. " needs a safe relative file or folder path", 3)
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

local function rootNameOf(name)
    return name:match("^[^.]+") or name
end

local function parentNameOf(name)
    return name:match("^(.+)%.[^.]+$")
end

local function shortNameOf(name)
    return name:match("([^.]+)$") or name
end

local getOrCreateNode

local function facadeKeyFor(id)
    return (id:gsub("^%l", string.upper))
end

local function makeApiDelegate(record, apiName, raw)
    return function(...)
        local current = Core.modules[record.id]
        if not current or current.status ~= Enums.ModuleStatus.RUNNING then
            if raw then return nil end
            return util().Err("module_unavailable", record.id .. " is not running")
        end
        local fn = current.api[apiName]
        if type(fn) ~= "function" then
            if raw then return nil end
            return util().Err("api_unavailable", record.id .. "." .. apiName .. " is unavailable")
        end
        local ok, result, captured = diagnostics().Capture(fn, ...)
        if ok then return result end
        local diag = diagnostics()
        if util().IsThrown(captured.error) then
            diag.ReportCaptured(record.id, captured.error.code or "api_error", captured,
                "public API " .. record.id .. "." .. apiName .. " threw " .. diag.ErrorText(captured.error), {
                    api = record.id .. "." .. apiName,
                    expected = "API implementation returns a value or throws a structured U.Thrown error",
                    error = captured.error,
                })
            if raw then return nil end
            return util().FromThrown(captured.error)
        end
        diag.ReportCaptured(record.id, "api_error", captured,
            "public API " .. record.id .. "." .. apiName .. " raised: " .. diag.ErrorText(captured.error), {
                api = record.id .. "." .. apiName,
                expected = "API implementation returns a value or throws a structured U.Thrown error",
                found = type(captured.error),
                error = captured.error,
            })
        if raw then return nil end
        return util().Err("internal_error", record.id .. "." .. apiName .. " failed")
    end
end

local function ensureFacadeFn(record, apiName)
    local key = facadeKeyFor(record.id)
    local facade = LifeRP[key]
    if type(facade) ~= "table" then
        facade = {}
        LifeRP[key] = facade
    end
    if facade[apiName] == nil then
        local raw = false
        for _, name in ipairs(record.desc and record.desc.rawApi or {}) do
            if name == apiName then raw = true break end
        end
        facade[apiName] = makeApiDelegate(record, apiName, raw)
    elseif type(facade[apiName]) ~= "function" then
        error("public API collision for " .. record.id .. "." .. apiName, 0)
    end
    return facade
end

local function makeFacade(record)
    for _, name in ipairs(record.desc.api) do
        ensureFacadeFn(record, name)
    end
    return LifeRP[facadeKeyFor(record.id)]
end

local function cleanupRecord(record)
    local ctx = record.ctx
    if ctx and ctx._cleanupCallbacks then
        for i = #ctx._cleanupCallbacks, 1, -1 do
            local ok, _, captured = diagnostics().Capture(ctx._cleanupCallbacks[i])
            if not ok then
                diagnostics().ReportCaptured(record.id, "cleanup_callback_failed", captured,
                    "cleanup callback #" .. i .. " of module " .. record.id .. " raised: "
                        .. diagnostics().ErrorText(captured.error), {
                        module = record.id,
                        generation = record.generation,
                        expected = "OnCleanup callbacks release module resources without raising",
                        error = captured.error,
                    })
            end
        end
    end

    for i = #record.resources, 1, -1 do
        local resource = record.resources[i]
        if resource.kind == Enums.ResourceKind.HOOK then
            hook.Remove(resource.event, resource.id)
        elseif resource.kind == Enums.ResourceKind.TIMER then
            timer.Remove(resource.id)
        elseif resource.kind == Enums.ResourceKind.ACTION then
            if Core._actions[resource.name] == resource.entry then Core._actions[resource.name] = nil end
        elseif resource.kind == Enums.ResourceKind.COMMAND then
            if Core._commands[resource.name] == resource.entry then Core._commands[resource.name] = nil end
        elseif resource.kind == Enums.ResourceKind.PUSH then
            local handlers = Core._pushHandlers[resource.name]
            if handlers then handlers[resource.id] = nil end
        end
    end
    if record.contributed then
        local root = Core.modules[rootNameOf(record.id)]
        if root then
            for name, fn in pairs(record.contributed) do
                if root.api[name] == fn then root.api[name] = nil end
            end
        end
        record.contributed = {}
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
    function ctx.Report(code, message, context) return diagnostics().Report(record.id, code, message, context) end
    function ctx.SetService(service)
        record.service = service
        if record.handle then record.handle.Service = service end
    end
    function ctx.Service(moduleId) return Core.Service(moduleId) end
    function ctx.Category() return getOrCreateNode(rootNameOf(record.id)).handle end
    function ctx.Parent()
        local parent = parentNameOf(record.id)
        return parent and getOrCreateNode(parent).handle or nil
    end

    local sequence = 0
    local function nextId(kind)
        sequence = sequence + 1
        return string.format("LifeRP.%s.%d.%s.%d", record.id, record.generation, kind, sequence)
    end

    function ctx.Hook(event, fn)
        if type(event) ~= "string" or type(fn) ~= "function" then error("Hook(event, fn) required", 2) end
        local id = nextId("hook")
        hook.Add(event, id, function(...)
            local ok, result, captured = diagnostics().Capture(fn, ...)
            if not ok then
                diagnostics().ReportCaptured(record.id, "hook_failed", captured,
                    "hook " .. event .. " of module " .. record.id .. " raised: " .. diagnostics().ErrorText(captured.error), {
                        hook = event,
                        module = record.id,
                        expected = "hook handler returns normally or a single override value",
                        error = captured.error,
                    })
                return nil
            end
            return result
        end)
        record.resources[#record.resources + 1] = { kind = Enums.ResourceKind.HOOK, event = event, id = id }
        return id
    end

    function ctx.Timer(delay, repetitions, fn)
        if type(fn) ~= "function" then error("Timer(delay, repetitions, fn) required", 2) end
        local id = nextId("timer")
        timer.Create(id, delay, repetitions, function()
            if not ctx.IsCurrent() then return end
            local ok, _, captured = diagnostics().Capture(fn)
            if not ok then
                diagnostics().ReportCaptured(record.id, "timer_failed", captured,
                    "timer of module " .. record.id .. " raised: " .. diagnostics().ErrorText(captured.error), {
                        timer = id,
                        module = record.id,
                        expected = "timer callback completes without raising",
                        error = captured.error,
                    })
            end
        end)
        record.resources[#record.resources + 1] = { kind = Enums.ResourceKind.TIMER, id = id }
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

-- =========================================================================================================
-- Module hierarchy: Extend().To() handles, category aggregation and node registry.
-- =========================================================================================================

local function findNodeByName(name)
    if type(name) ~= "string" then return nil end
    local record = Core.modules[name]
    if record then return record end
    local alias = Core._aliases and Core._aliases[name:lower()]
    return alias and Core.modules[alias] or nil
end

local function ensureDesc(record)
    if record.desc then return record.desc end
    record.desc = {
        id = record.id,
        version = "1.0.0",
        realm = record.realm,
        dependencies = {},
        api = {},
        rawApi = {},
        protected = false,
        schemaVersion = 1,
        protocol = Core.PROTOCOL,
        description = "",
        reloadable = true,
        file = record.file,
    }
    return record.desc
end

local function markDefined(record)
    record.defined = true
    if record.status == Enums.ModuleStatus.SHELL then record.status = Enums.ModuleStatus.REGISTERED end
    record._defFile = Core._loadingFile
    Core._defCounter = (Core._defCounter or 0) + 1
    record._defStamp = Core._defCounter
end

local HandleMethods = {}

local function handleRecord(self)
    return Core.modules[self.Name]
end

local function handleCtx(self)
    local record = handleRecord(self)
    local ctx = record and record.ctx or nil
    if not ctx then error("Module resources can only be registered during init/start", 2) end
    return ctx
end

function HandleMethods.To(self, child)
    if type(child) ~= "string" or not child:match("^[%a][%w_]*$") then
        error("To(name) requires a single name segment", 2)
    end
    return getOrCreateNode(self.Name .. "." .. child).handle
end

function HandleMethods.Parent(self)
    local parent = parentNameOf(self.Name)
    if not parent then return nil end
    return getOrCreateNode(parent).handle
end

function HandleMethods.Category(self)
    return getOrCreateNode(rootNameOf(self.Name)).handle
end

function HandleMethods.Requires(self, ...)
    local record = handleRecord(self)
    local args = { ... }
    if type(args[1]) == "table" then args = args[1] end
    for _, name in ipairs(args) do
        local found = false
        for _, existing in ipairs(record.requires) do
            if existing == name then found = true break end
        end
        if not found then record.requires[#record.requires + 1] = name end
    end
    markDefined(record)
    return self
end

local function setLifecycle(self, phase, fn)
    if type(fn) ~= "function" then error(phase .. "(fn) requires a function", 2) end
    local record = handleRecord(self)
    ensureDesc(record)[phase] = fn
    markDefined(record)
    return self
end

function HandleMethods.Init(self, fn) return setLifecycle(self, "init", fn) end
function HandleMethods.Start(self, fn) return setLifecycle(self, "start", fn) end
function HandleMethods.Stop(self, fn) return setLifecycle(self, "stop", fn) end

function HandleMethods.Api(self, name, fn)
    if type(name) ~= "string" or name == "" or type(fn) ~= "function" then
        error("Api(name, fn) required", 2)
    end
    local record = handleRecord(self)
    local root = getOrCreateNode(rootNameOf(self.Name))
    local rootDesc = ensureDesc(root)
    local exists = false
    for _, existing in ipairs(rootDesc.api) do
        if existing == name then exists = true break end
    end
    if not exists then rootDesc.api[#rootDesc.api + 1] = name end
    root.api[name] = fn
    record.contributed[name] = fn
    ensureFacadeFn(root, name)
    markDefined(record)
    return fn
end

function HandleMethods.RawApi(self, name)
    local record = handleRecord(self)
    local desc = ensureDesc(record)
    for _, existing in ipairs(desc.rawApi) do
        if existing == name then return self end
    end
    desc.rawApi[#desc.rawApi + 1] = name
    markDefined(record)
    return self
end

function HandleMethods.Health(self, fn)
    if type(fn) ~= "function" then error("Health(fn) requires a function", 2) end
    ensureDesc(handleRecord(self)).health = fn
    markDefined(handleRecord(self))
    return self
end

function HandleMethods.Protected(self, value)
    ensureDesc(handleRecord(self)).protected = value == true
    markDefined(handleRecord(self))
    return self
end

function HandleMethods.Action(self, ...) return handleCtx(self).Action(...) end
function HandleMethods.Hook(self, ...) return handleCtx(self).Hook(...) end
function HandleMethods.Timer(self, ...) return handleCtx(self).Timer(...) end
function HandleMethods.TimerSimple(self, ...) return handleCtx(self).TimerSimple(...) end
function HandleMethods.Command(self, ...) return handleCtx(self).Command(...) end
function HandleMethods.OnPush(self, ...) return handleCtx(self).OnPush(...) end
function HandleMethods.OnCleanup(self, ...) return handleCtx(self).OnCleanup(...) end
function HandleMethods.Log(self, ...) return handleCtx(self).Log(...) end
function HandleMethods.Report(self, ...) return handleCtx(self).Report(...) end

getOrCreateNode = function(name)
    if Core._loadingFile then
        Core._touchCounter = (Core._touchCounter or 0) + 1
    end
    local record = Core.modules[name]
    if record then return record end

    local realm = Enums.Realm.SHARED
    local loadingFile = Core._loadingFile or ""
    if loadingFile:sub(1, 7) == "server/" then
        realm = Enums.Realm.SERVER
    elseif loadingFile:sub(1, 7) == "client/" then
        realm = Enums.Realm.CLIENT
    end

    record = {
        id = name,
        desc = nil,
        generation = 1,
        status = Enums.ModuleStatus.SHELL,
        api = {},
        resources = {},
        service = {},
        requires = {},
        contributed = {},
        defined = false,
        legacy = false,
        realm = realm,
        file = Core._loadingFile,
    }
    -- Handles are used with dot calls (Bank.Api(...), Extend("economy").To("bank")), so bind
    -- each method to this handle instead of relying on colon syntax at every call site.
    local handle = {
        Name = name,
        ShortName = shortNameOf(name),
        Service = record.service,
    }
    for methodName, methodFn in pairs(HandleMethods) do
        handle[methodName] = function(...) return methodFn(handle, ...) end
    end
    if name == rootNameOf(name) then handle.Shared = {} end
    record.handle = handle
    Core.modules[name] = record
    Core._moduleOrder[#Core._moduleOrder + 1] = name
    Core._aliases = Core._aliases or {}
    Core._aliases[name:lower()] = name
    newContext(record)
    return record
end

function Core.Extend(name)
    if type(name) ~= "string" or not name:match("^[%a][%w_]*$") then
        error("Extend(name) requires a single category name", 2)
    end
    return getOrCreateNode(name).handle
end

Core._findNode = findNodeByName
Core._rootNameOf = rootNameOf
Core._parentNameOf = parentNameOf

-- Compatibility shim for categories not yet migrated to handles: the old
-- folder-holder registry (Folder/Table/Define) maps onto handle fields.
LifeRP.Modules = LifeRP.Modules or {}
LifeRP.Modules.Folder = function(name)
    return getOrCreateNode(name).handle
end
LifeRP.Modules.Table = function(folder, field)
    local handle = getOrCreateNode(folder).handle
    local shared = handle[field]
    if type(shared) ~= "table" then
        shared = {}
        handle[field] = shared
    end
    return shared
end
LifeRP.Modules.Define = function(folder, exports)
    local handle = getOrCreateNode(folder).handle
    for key, value in pairs(exports or {}) do
        handle[key] = value
    end
    return handle
end

function Core.Service(moduleId)
    local record = findNodeByName(moduleId)
    if not record or (record.status ~= Enums.ModuleStatus.RUNNING and record.status ~= Enums.ModuleStatus.INITIALIZED) then return nil end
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

    local record = getOrCreateNode(definition.id)
    if record.legacy or record.defined then
        error("module already registered: " .. definition.id .. " (use Core.ReloadModule)", 2)
    end

    record.legacy = true
    record.desc = definition
    record.realm = definition.realm
    record.file = definition.file or Core._loadingFile
    record.status = Enums.ModuleStatus.REGISTERED
    markDefined(record)
    makeFacade(record)
    return record
end

function Core.Module(id, spec)
    local definition = normalizeModule(id, spec)
    Core.RegisterModule(definition)
    return definition
end

LifeRP.Module = Core.Module

Core._cleanupRecord = cleanupRecord
Core._makeFacade = makeFacade
Core._newContext = newContext

