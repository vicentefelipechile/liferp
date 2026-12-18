-- =========================================================================================================
-- LifeRP / server/inventory/module.lua
-- Module declaration and lifecycle of the Inventory module.
-- =========================================================================================================

LifeRP.Core.Module("Inventory", {
    version = "0.3.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Storage", "Config", "Players" },
    api = {
        "Move", "Stack", "Equip", "Unequip", "Use", "Drop", "Snapshot",
        "GetDefinition", "RegisterWeaponAdapter", "ValidateConfig", "Recover",
        "Inspect", "SyncEquipment",
    },
    rawApi = { "GetDefinition" },
    reload = "server/inventory",
    description = "Grid inventory, equipment, world items and recovery.",

    init = function(ctx)
        Storage = ctx.Service("Storage")
        adapters.swep = adapters.swep or {
            Equip = function(ply, item, def)
                local class = weaponClassFor(item, def)
                if not class or class == "" then
                    error("Weapon class missing", 0)
                end
                if ply:HasWeapon(class) then
                    error("Weapon class already in use", 0)
                end
                local weapon = ply:Give(class)
                if not IsValid(weapon) then error("Could not give weapon", 0) end
                return weapon
            end,
            Unequip = function(ply, item)
                local weapon = findWeaponByInstance(ply, item.id)
                if IsValid(weapon) then
                    weapon.LifeRPInstanceId = nil
                    weapon:Remove()
                end
            end,
        }

        for _, name in ipairs({
            "Move", "Stack", "Equip", "Unequip", "Use", "Drop", "Snapshot",
            "GetDefinition", "RegisterWeaponAdapter", "ValidateConfig", "Recover",
            "Inspect", "SyncEquipment",
        }) do
            ctx.Api[name] = INVENTORY[name]
        end
        ctx.SetService(SERVICE)
    end,

    canReload = function()
        local pending = tonumber(Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_operations WHERE status = "
            .. Storage.Escape(Enums.OperationStatus.PENDING))) or 0
        if pending > 0 then return false, "pending operations need reconciliation" end
        local transit = tonumber(Storage.Scalar("SELECT COUNT(*) AS count FROM liferp_items WHERE location = "
            .. Storage.Escape(LOCATION.TRANSIT))) or 0
        if transit > 0 then return false, "items are in transit" end
        return true
    end,

    exportState = function()
        return {
            adapters = adapters,
            worldEntities = worldEntities,
        }
    end,

    importState = function(_, state)
        if type(state) == "table" then
            if type(state.adapters) == "table" then adapters = state.adapters end
            if type(state.worldEntities) == "table" then worldEntities = state.worldEntities end
        end
    end,

    start = function(ctx)
        refreshDefinitions(LifeRP.Config.GetAll())


        local configService = Core.Service("Config")
        if configService and configService.OnChange then
            configService.OnChange("Inventory", applyConfig)
            ctx.OnCleanup(function()
                local live = Core.Service("Config")
                if live and live.OnChange then live.OnChange("Inventory", nil) end
            end)
        end

        ctx.Hook("InitPostEntity", function()
            timer.Simple(1, function() SERVICE.Reconcile() end)
        end)
        ctx.Hook("PostCleanupMap", function()
            timer.Simple(2, function() SERVICE.Reconcile() end)
        end)
        timer.Simple(1, function() SERVICE.Reconcile() end)
        ctx.Hook("ShutDown", function() shuttingDown = true end)
        ctx.Hook("PlayerDroppedWeapon", function(ply, weapon)
            if IsValid(weapon) and weapon.LifeRPInstanceId then return true end
        end)
        ctx.Hook("PlayerCanPickupWeapon", function(ply, weapon)
            if IsValid(weapon) and weapon.LifeRPInstanceId then return false end
        end)
        ctx.Hook("AllowPlayerPickup", function(ply, ent)
            if IsValid(ent) and ent:GetClass() == "liferp_item" then return false end
        end)

        ctx.Timer(60, 0, function() SERVICE.Reconcile() end)

        ctx.Command("inventory", "Open the inventory.", function(ply)
            Core.OpenMenu(ply, "inventory")
        end)

        ctx.Action("inventory.snapshot", function(ply)
            return INVENTORY.Snapshot(ply)
        end, { rate = { max = 10, window = 10 } })

        ctx.Action("inventory.move", function(ply, data)
            return INVENTORY.Move(ply, data)
        end, { rate = { max = 40, window = 10 } })

        ctx.Action("inventory.stack", function(ply, data)
            return INVENTORY.Stack(ply, data.itemId, data.requestId)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("inventory.equip", function(ply, data)
            return INVENTORY.Equip(ply, data.itemId, data.requestId)
        end, { rate = { max = 10, window = 10 } })

        ctx.Action("inventory.unequip", function(ply, data)
            return INVENTORY.Unequip(ply, data.itemId, data.requestId)
        end, { rate = { max = 10, window = 10 } })

        ctx.Action("inventory.use", function(ply, data)
            return INVENTORY.Use(ply, data.itemId, data.requestId)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("inventory.drop", function(ply, data)
            return INVENTORY.Drop(ply, data.itemId, data.quantity, data.requestId)
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("admin.inspectItem", function(ply, data)
            return function(done)
                A.Check(ply, Enums.Privilege.INVENTORY_INSPECT, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to inspect items.")) return end
                    done(SERVICE.InspectItem(data.itemId))
                end)
            end
        end, { rate = { max = 8, window = 10 } })

        ctx.Action("admin.returnItem", function(ply, data)
            return function(done)
                A.Check(ply, Enums.Privilege.INVENTORY_REPAIR, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to repair items.")) return end
                    local ok, result = pcall(SERVICE.ReturnItemToBag, data.itemId)
                    if not ok then
                        result = U.IsThrown(result) and U.FromThrown(result) or U.Err("internal_error", tostring(result))
                    end
                    if LifeRP.Admin and LifeRP.Admin.Audit then
                        pcall(LifeRP.Admin.Audit, ply, "inventory.return", data.itemId, { ok = result.ok })
                    end
                    done(result)
                end)
            end
        end, { rate = { max = 6, window = 10 } })

        ctx.Action("admin.reconcile", function(ply)
            return function(done)
                A.Check(ply, Enums.Privilege.INVENTORY_REPAIR, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to reconcile inventory.")) return end
                    local result = SERVICE.Reconcile()
                    if LifeRP.Admin and LifeRP.Admin.Audit then
                        pcall(LifeRP.Admin.Audit, ply, "inventory.reconcile", nil, { ok = result.ok })
                    end
                    done(result)
                end)
            end
        end, { rate = { max = 2, window = 30 } })

        ctx.Action("admin.repairSearch", function(ply, data)
            return function(done)
                A.Check(ply, Enums.Privilege.INVENTORY_INSPECT, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to inspect inventory.")) return end
                    done(SERVICE.RepairSearch(data and data.query))
                end)
            end
        end, { rate = { max = 10, window = 10 } })

        ctx.Action("admin.repairPreview", function(ply, data)
            return function(done)
                A.Check(ply, Enums.Privilege.INVENTORY_INSPECT, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to inspect inventory.")) return end
                    done(SERVICE.RepairPreview(ply, data))
                end)
            end
        end, { rate = { max = 10, window = 10 } })

        ctx.Action("admin.repairCommit", function(ply, data)
            return function(done)
                A.Check(ply, Enums.Privilege.INVENTORY_REPAIR, function(allowed)
                    if not allowed then done(U.Err("not_authorized", "You are not allowed to repair items.")) return end
                    local ok, result = pcall(SERVICE.RepairCommit, ply, data)
                    if not ok then
                        result = U.IsThrown(result) and U.FromThrown(result) or U.Err("internal_error", tostring(result))
                    end
                    done(result)
                end)
            end
        end, { rate = { max = 4, window = 10 } })
    end,

    health = function()
        return {
            definitions = U.Count(definitions),
            adapters = U.Count(adapters),
            worldEntities = U.Count(worldEntities),
            worldEntityLimit = LifeRP.Config.Get("inventory.max_world_items"),
        }
    end,
})
