-- =========================================================================================================
-- LifeRP / shared/core/reload.lua
-- Controlled module reload with staging and rollback.
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local AdminInternal = LifeRP.Internal.Admin
local Diagnostics = LifeRP.Core.Diagnostics

local function compileCandidate(record)
    local target = record.desc.file or record.desc.directory
    if type(target) ~= "string" then return nil, "Module has no reload target" end

    Core._stage = { target = record.id, candidate = nil }
    local ok, executeError
    if target:match("%.lua$") then
        local path = "gamemodes/liferp/gamemode/" .. target
        local source = file.Read(path, "GAME")
        if not source then
            Core._stage = nil
            return nil, "Could not read " .. path
        end
        local chunk, compileError = CompileString(source, "@" .. target, false)
        if type(chunk) ~= "function" then
            Core._stage = nil
            return nil, tostring(compileError or chunk)
        end
        local env = setmetatable({}, { __index = _G })
        env.LifeRP = LifeRP
        setfenv(chunk, env)
        local capOk, capErr = Diagnostics.Capture(chunk)
        ok, executeError = capOk, capErr
    else
        local loader = LifeRP.Internal.Loader
        local capOk, capErr = Diagnostics.Capture(loader.LoadModuleFolder, target)
        ok, executeError = capOk, capErr
    end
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
    record.status = Enums.ModuleStatus.REGISTERED
    Core._newContext(record)
    Core._makeFacade(record)

    local ok = Core._runPhase(record, "init")
    if not ok then
        Core._markDown(record, "init_failed")
        Core._cleanupRecord(record)
        return false
    end
    record.status = Enums.ModuleStatus.INITIALIZED
    return true
end

local function startRecord(record, state)
    if state ~= nil and type(record.desc.importState) == "function" then
        local ok, _, captured = Diagnostics.Capture(record.desc.importState, record.ctx, state)
        if not ok then
            local message = "importState of module " .. record.id .. " raised: " .. Diagnostics.ErrorText(captured.error)
            Diagnostics.ReportCaptured(record.id, "import_state_failed", captured, message, {
                module = record.id,
                expected = "importState(ctx, state) restores exported state without raising",
                error = captured.error,
            })
            Core._markDown(record, "import_state_failed")
            Core._cleanupRecord(record)
            return false, message
        end
    end

    local ok, err = Core._runPhase(record, "start")
    if not ok then
        Core._markDown(record, "start_failed")
        Core._cleanupRecord(record)
        return false, err
    end
    record.status = Enums.ModuleStatus.RUNNING
    return true
end

local function reloadNodeInternal(record)
    local moduleId = record.id
    local desc = record.desc or {}
    if desc.protected then
        return U.Err("protected_module", "Module " .. moduleId .. " cannot be reloaded while running.")
    end
    if not record.file then
        return U.Err("module_not_reloadable", "Module " .. moduleId .. " has no file to reload from.")
    end
    if type(desc.canReload) == "function" then
        local ok, packed, captured = Diagnostics.Capture(function(ctx)
            local allowed, reason = desc.canReload(ctx)
            return { allowed, reason }
        end, record.ctx)
        local allowed, reason = ok and packed[1] or nil, ok and packed[2] or nil
        if not ok then
            local message = "canReload of module " .. moduleId .. " raised: " .. Diagnostics.ErrorText(captured.error)
            Diagnostics.ReportCaptured(moduleId, "can_reload_failed", captured, message, {
                module = moduleId,
                expected = "canReload(ctx) returns allowed, reason without raising",
                error = captured.error,
            })
            return U.Err("module_busy", "Module " .. moduleId .. " cannot be reloaded: " .. message)
        end
        if allowed == false then
            return U.Err("module_busy", "Module " .. moduleId .. " cannot be reloaded: " .. tostring(reason or "busy"))
        end
    end
    if type(desc.quiesce) == "function" and record.status == Enums.ModuleStatus.RUNNING then
        local ok, allowed, captured = Diagnostics.Capture(desc.quiesce, record.ctx)
        if not ok then
            local message = "quiesce of module " .. moduleId .. " raised: " .. Diagnostics.ErrorText(captured.error)
            Diagnostics.ReportCaptured(moduleId, "quiesce_failed", captured, message, {
                module = moduleId,
                expected = "quiesce(ctx) suspends module work without raising",
                error = captured.error,
            })
            return U.Err("module_busy", "Module " .. moduleId .. " refused to quiesce: " .. message)
        end
        if allowed == false then
            return U.Err("module_busy", "Module " .. moduleId .. " refused to quiesce.")
        end
    end

    local state = nil
    if type(desc.exportState) == "function" and record.status == Enums.ModuleStatus.RUNNING then
        local ok, exported, captured = Diagnostics.Capture(desc.exportState, record.ctx)
        if not ok then
            Diagnostics.ReportCaptured(moduleId, "export_state_failed", captured,
                "exportState of module " .. moduleId .. " raised: " .. Diagnostics.ErrorText(captured.error), {
                    module = moduleId,
                    expected = "exportState(ctx) returns the state table for the next generation without raising",
                    error = captured.error,
                })
            return U.Err("export_state_failed", "exportState of module " .. moduleId .. " raised: " .. Diagnostics.ErrorText(captured.error))
        end
        state = exported
    end

    local isRoot = Core._rootNameOf(record.id) == record.id
    local savedApi = record.api
    record.status = Enums.ModuleStatus.RELOADING
    Core._cleanupRecord(record)
    record.desc.init, record.desc.start, record.desc.stop = nil, nil, nil
    record.generation = record.generation + 1
    record.downReason = nil

    local loader = LifeRP.Internal.Loader
    local okExec, _, execCaptured = Diagnostics.Capture(loader.LoadFile, record.file)
    if not okExec then
        Diagnostics.ReportCaptured(moduleId, "reload_exec_failed", execCaptured,
            "reloading module " .. moduleId .. " from " .. tostring(record.file) .. " raised: " .. Diagnostics.ErrorText(execCaptured.error), {
                module = moduleId,
                file = record.file,
                expected = "module file defines exactly its submodule and registers init/start/stop",
                error = execCaptured.error,
            })
        Core._markDown(record, "reload_failed_module_down")
        return U.Err("reload_failed_module_down", "Reload failed and the previous implementation could not be restored.")
    end

    if not initializeRecord(record) then
        return U.Err("reload_failed_module_down", "Reload failed and the previous implementation could not be restored.")
    end
    if isRoot then record.api = savedApi end

    local started, startError = startRecord(record, state)
    if not started then
        Diagnostics.Report(moduleId, "reload_start_failed", "start phase of reloaded module " .. moduleId .. " failed: " .. tostring(startError), { module = moduleId, expected = "new generation reaches RUNNING after start", found = tostring(startError) })
        return U.Err("reload_failed_module_down", "Reload failed and the previous implementation could not be restored.")
    end

    if SERVER then
        Core.PushAll("core.module_reloaded", {
            module = moduleId,
            version = desc.version,
            generation = record.generation,
        })
    end
    if SERVER then
        LifeRP.Admin.Audit(Core.Console, "module.reload", moduleId, {
            version = desc.version,
            generation = record.generation,
        })
    end
    Core.Log("Core", "Reloaded module %s (generation %d)", moduleId, record.generation)
    return U.Ok({ module = moduleId, generation = record.generation, version = desc.version })
end

function Core.ReloadModuleInternal(moduleId)
    local record = Core.modules[moduleId]
    if not record then return U.Err("module_not_found", "Unknown module: " .. tostring(moduleId)) end

    if not record.legacy then
        return reloadNodeInternal(record)
    end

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
        local ok, packed, captured = Diagnostics.Capture(function(ctx)
            local allowed, reason = oldDesc.canReload(ctx)
            return { allowed, reason }
        end, record.ctx)
        local allowed, reason = ok and packed[1] or nil, ok and packed[2] or nil
        if not ok then
            local message = "canReload of module " .. moduleId .. " raised: " .. Diagnostics.ErrorText(captured.error)
            Diagnostics.ReportCaptured(moduleId, "can_reload_failed", captured, message, {
                module = moduleId,
                expected = "canReload(ctx) returns allowed, reason without raising",
                error = captured.error,
            })
            return U.Err("module_busy", "Module " .. moduleId .. " cannot be reloaded: " .. message)
        end
        if allowed == false then
            return U.Err("module_busy", "Module " .. moduleId .. " cannot be reloaded: " .. tostring(reason or "busy"))
        end
    end

    if type(oldDesc.quiesce) == "function" and record.status == Enums.ModuleStatus.RUNNING then
        local ok, allowed, captured = Diagnostics.Capture(oldDesc.quiesce, record.ctx)
        if not ok then
            local message = "quiesce of module " .. moduleId .. " raised: " .. Diagnostics.ErrorText(captured.error)
            Diagnostics.ReportCaptured(moduleId, "quiesce_failed", captured, message, {
                module = moduleId,
                expected = "quiesce(ctx) suspends module work without raising",
                error = captured.error,
            })
            return U.Err("module_busy", "Module " .. moduleId .. " refused to quiesce: " .. message)
        end
        if allowed == false then
            return U.Err("module_busy", "Module " .. moduleId .. " refused to quiesce.")
        end
    end

    local state = nil
    if type(oldDesc.exportState) == "function" and record.status == Enums.ModuleStatus.RUNNING then
        local ok, exported, captured = Diagnostics.Capture(oldDesc.exportState, record.ctx)
        if not ok then
            Diagnostics.ReportCaptured(moduleId, "export_state_failed", captured,
                "exportState of module " .. moduleId .. " raised: " .. Diagnostics.ErrorText(captured.error), {
                    module = moduleId,
                    expected = "exportState(ctx) returns the state table for the next generation without raising",
                    error = captured.error,
                })
            return U.Err("export_state_failed", "exportState of module " .. moduleId .. " raised: " .. Diagnostics.ErrorText(captured.error))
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

    record.status = Enums.ModuleStatus.RELOADING
    Core._cleanupRecord(record)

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
            if SERVER then
                LifeRP.Admin.Audit(Core.Console, "module.reload", moduleId, {
                    version = candidate.version,
                    generation = record.generation,
                })
            end
            Core.Log("Core", "Reloaded module %s (generation %d)", moduleId, record.generation)
            return U.Ok({ module = moduleId, generation = record.generation, version = candidate.version })
        end
        Diagnostics.Report(moduleId, "reload_start_failed", "start phase of reloaded module " .. moduleId .. " failed: " .. tostring(startError), { module = moduleId, expected = "new generation reaches RUNNING after start", found = tostring(startError) })
    end

    -- The new implementation failed. Restore the previous implementation from memory.
    Diagnostics.Report(moduleId, "reload_rolled_back", "new implementation of module " .. moduleId .. " failed and was rolled back", { module = moduleId, expected = "new generation initializes and starts", help = "previous implementation was restored; fix the new file and reload again" })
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
    Core._markDown(record, "reload_failed_manual_intervention")
    return U.Err("reload_failed_module_down", "Reload failed and the previous implementation could not be restored.")
end

function Core.ReloadModule(actor, moduleId)
    if not AdminInternal.Can(actor, Enums.Privilege.MODULE_RELOAD) then
        return U.Err("not_authorized", "You are not allowed to reload modules.")
    end
    return Core.ReloadModuleInternal(moduleId)
end

