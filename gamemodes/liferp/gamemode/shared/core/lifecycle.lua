-- =========================================================================================================
-- LifeRP / shared/core/lifecycle.lua
-- Module lifecycle: boot order, start/stop and gameplay readiness.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local AdminInternal = LifeRP.Internal.Admin
local Diagnostics = LifeRP.Core.Diagnostics

-- Handle-based categories register under lowercase ids; keep this list in sync with them.
local REQUIRED_GAMEPLAY_MODULES = { "storage", "config", "players", "inventory", "economy" }

local function runPhase(record, phase)
    local fn = record.desc[phase]
    if type(fn) ~= "function" then return true end
    local ok, result, captured = Diagnostics.Capture(fn, record.ctx)
    if ok then return true, result end
    local message = Diagnostics.ErrorText(captured.error)
    Diagnostics.ReportCaptured(record.id, phase .. "_failed", captured, message, {
        phase = phase,
        expected = "module " .. record.id .. " " .. phase .. " phase completes without raising",
        help = "the module is DOWN until fixed and restarted; see liferp_health",
        error = captured.error,
    })
    return false, message
end

local function markDown(record, message)
    record.status = Enums.ModuleStatus.DOWN
    record.downReason = message
end

local function nodeDependencies(record)
    local deps, seen = {}, {}
    local function add(name)
        if name and not seen[name] then
            seen[name] = true
            deps[#deps + 1] = name
        end
    end
    if record.desc then
        for _, name in ipairs(record.desc.dependencies or {}) do add(name) end
    end
    for _, name in ipairs(record.requires or {}) do add(name) end
    add(Core._parentNameOf(record.id))
    return deps
end

local function resolveOrder()
    local selected = {}
    for _, id in ipairs(Core._moduleOrder) do
        local record = Core.modules[id]
        if record and record.defined then
            local realm = record.realm or (record.desc and record.desc.realm)
            if realm == Enums.Realm.SHARED or realm == Core._realm then
                selected[id] = record
            end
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
        for _, dependency in ipairs(nodeDependencies(record)) do
            local found = Core._findNode(dependency)
            local dep = found and selected[found.id]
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
        if state[record.id] ~= 2 and record.status == Enums.ModuleStatus.REGISTERED then
            markDown(record, "unresolved_dependency")
        end
    end

    return ordered
end

function Core.IsGameplayReady()
    if not SERVER then return false end
    for _, id in ipairs(REQUIRED_GAMEPLAY_MODULES) do
        local record = Core.modules[id]
        if not record or record.status ~= Enums.ModuleStatus.RUNNING then return false end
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
        if record.status == Enums.ModuleStatus.REGISTERED then
            local ok = runPhase(record, "init")
            if ok then
                record.status = Enums.ModuleStatus.INITIALIZED
            else
                markDown(record, "init_failed")
                Core._cleanupRecord(record)
            end
        end
    end

    for _, record in ipairs(order) do
        if record.status == Enums.ModuleStatus.INITIALIZED then
            local blocked
            for _, dependency in ipairs(nodeDependencies(record)) do
                local dep = Core._findNode(dependency)
                if not dep or dep.status ~= Enums.ModuleStatus.RUNNING then blocked = dependency break end
            end
            if blocked then
                markDown(record, "dependency_down:" .. blocked)
                Core._cleanupRecord(record)
            else
                local ok = runPhase(record, "start")
                if ok then
                    record.status = Enums.ModuleStatus.RUNNING
                else
                    markDown(record, "start_failed")
                    Core._cleanupRecord(record)
                end
            end
        end
    end

    Core._RegisterNetwork()
    if not SERVER then
        timer.Simple(1, function()
            Core._sendHello()
        end)
    end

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
        -- KeyPress/KeyRelease receive IN_* key codes (PlayerButtonDown/Up receive
        -- KEY_*/MOUSE_* codes and never matched IN_USE). Press must not clear the
        -- latch: a claim can land before this hook runs in the same tick.
        hook.Add("KeyPress", "LifeRP.Core.UsePress", function(ply, key)
            if key == IN_USE then ply._LifeRPUseDown = true end
        end)
        hook.Add("KeyRelease", "LifeRP.Core.UseRelease", function(ply, key)
            if key == IN_USE then
                ply._LifeRPUseHeld = nil
                ply._LifeRPUseDown = nil
            end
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

    LifeRP.Extensions._RunReady()
    Core.Log("Core", "LifeRP %s, API %d, protocol %d, realm %s", Core.VERSION, Core.API_VERSION, Core.PROTOCOL, Core._realm)
    return true
end

function Core.StopAll()
    for i = #Core._moduleOrder, 1, -1 do
        local record = Core.modules[Core._moduleOrder[i]]
        if record and (record.status == Enums.ModuleStatus.RUNNING or record.status == Enums.ModuleStatus.INITIALIZED) then
            runPhase(record, "stop")
            Core._cleanupRecord(record)
            record.status = Enums.ModuleStatus.STOPPED
        end
    end
end

Core._runPhase = runPhase
Core._markDown = markDown

