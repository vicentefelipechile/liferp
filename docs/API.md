# Public API

The public namespace is always `LifeRP.<Module>.<Function>`. Server functions are called by trusted server Lua, not directly by clients. Clients request explicit network actions through `LifeRP.Core.Request`.

## Results

Business operations return:

```lua
{ ok = true, data = ... }
{ ok = false, error = { code = "machine_code", message = "Human text", fields = { ... } } }
```

Do not mix a raw return and a result in the same function. Functions declared in a module's `rawApi` intentionally return raw values (`Get`, `Can`, `GetDefinition`, ...). If the module is down, raw functions return `nil` and operation functions return `module_unavailable`.

Mutating client-facing operations accept a `requestId` matching `^[%w%-%_%.]+$` (8–64 characters). Repeating the same request id returns the stored result and does not repeat effects.

## LifeRP.Core

Shared infrastructure. `LifeRP.Core.Console` is the server-console actor sentinel used by admin APIs.

| Function | Realm | Notes |
| --- | --- | --- |
| `RegisterModule` / `Module(id, spec)` | both | Declares a module. |
| `Boot()` | both | Starts registered modules. Called by the gamemode bootstrap. |
| `IsGameplayReady()` | server | Raw boolean: required Storage/Config/Players/Inventory/Economy modules are running and Storage is ready. |
| `GetHealth(actor)` | server | Requires CAMI `liferp.panel.view`. |
| `ReloadModule(actor, moduleId)` | server | Requires `liferp.module.reload`. |
| `Request(action, payload, callback)` | client | Correlated request; callback receives a result. |
| `On(action, callback)` | client | Subscribe to a server push; returns an unsubscribe function. |
| `Notify(ply, message, kind)` | server | Targeted toast. |
| `Push(ply, action, data)` / `PushAll(action, data, predicate)` | server | Targeted pushes only for private state. |
| `OpenMenu(ply, menu, data)` | server | Requests a client UI view. |
| `Service(moduleId)` | server | Trusted in-process service table; not exposed to clients. |
| `GetRecord(moduleId)` | both | Module diagnostics. |

### Adding actions and commands

Inside a module lifecycle:

```lua
ctx.Action("example.do", function(ply, data)
    -- Return a result synchronously, or return a function(done) for deferred work.
    return { ok = true, data = true }
end, { rate = { max = 4, window = 10 } })

ctx.Command("example", "Help text.", function(ply, args, raw) ... end)
```

Requests are rejected with `server_unavailable` while required persistence/gameplay services are unavailable. Health data includes `gameplayReady`; console health/reload commands remain available for maintenance. A confirmation dialog is only a UI safeguard, never authorization.

Deferred authorization pattern:

```lua
ctx.Action("admin.example", function(ply, data)
    return function(done)
        LifeRP.Admin.Check(ply, LifeRP.Enums.Privilege.PANEL_VIEW, function(allowed)
            if not allowed then return done({ ok = false, error = { code = "not_authorized", message = "Denied." } }) end
            done({ ok = true, data = true })
        end)
    end
end)
```

## LifeRP.Config

| Function | Realm | Notes |
| --- | --- | --- |
| `Get(key)` | server | Reads the active configuration by dotted key. Tables are copied. |
| `GetAll()` | server | Full active payload copy. Trusted server code only. |
| `GetPublic()` | server | Public subset sent to clients. |
| `GetRevision()` | server | Active revision number. |
| `Validate(payload)` | server | Schema and domain validation; no persistence. |
| `SaveDraft(actor, payload, baseRevision)` | server | Requires `liferp.config.edit`. |
| `Publish(actor, draftId, expectedRevision)` | server | Requires `liferp.config.publish`. |
| `Revert(actor, revisionId, expectedRevision)` | server | Creates a new revision from an old payload. |
| `History(actor, limit)` | server | Requires `liferp.config.view`. |
| `GetDraft(actor)` | server | Own draft. |
| `OnChange(ownerId, fn)` | server | Trusted module listener; replaces/removes by owner. |
| Client cache: `Get`, `GetPublic`, `GetRevision`, `OnChange` | client | Read-only public values. |

Network actions used by the panel: `config.public`, `config.panel`, `config.saveDraft`, `config.importDraft`, `config.publish`, `config.discardDraft`, `config.history`, `config.revert`.

## LifeRP.Admin

The permission backend is CAMI. `Can` is synchronous and is intended for hooks where an immediate decision is required. `Check` is asynchronous and is required for admin network actions.

| Function | Realm | Notes |
| --- | --- | --- |
| `Can(actor, privilege)` | server | Immediate boolean; if CAMI cannot answer synchronously, returns `false`. |
| `Check(actor, privilege, callback)` | server | Async-capable CAMI query. |
| `CheckSet(actor, callback)` | server | Map of every registered privilege. |
| `Audit(actor, action, target, details)` | server | Writes `liferp_audit`. |
| `RecentAudit(actor, limit)` | server | Requires `liferp.audit.view` (sync). |

Privileges are listed in [CONFIGURATION.md](CONFIGURATION.md#privileges).

## LifeRP.Players

| Function | Realm | Notes |
| --- | --- | --- |
| `ListCharacters(actor)` | server | Own characters. |
| `CreateCharacter(actor, name)` | server | Character slots; starting account and containers are created atomically. |
| `SelectCharacter(actor, characterId)` | server | Ownership, cooldown, arrest and death checks; spawns. |
| `GetActiveCharacter(actor)` | server | Character id or `nil`. |
| `HasCapability(actor, capability)` | server | Job capability plus CAMI where applicable. |
| `Heal(actor, target)` | server | Medical job, range and cooldown checks. |
| `GetMapPosition(key)` | server | `spawn`, `jail` or `release` for the current map. |
| `SendState(actor)` | server | Pushes character state. |

Network: `players.characters`, `players.create`, `players.select`.

## LifeRP.Inventory

| Function | Realm | Notes |
| --- | --- | --- |
| `Move(actor, request)` | server | Grid move/split. `{requestId,itemId,x?,y?,quantity?,rotate?}`. |
| `Stack(actor, itemId, requestId)` | server | Merge compatible stacks. |
| `Equip(actor, itemId, requestId)` | server | Weapon class and adapter checks; no fixed equipment slots. |
| `Unequip(actor, itemId, requestId)` | server | Returns to the bag when there is space. |
| `Use(actor, itemId, requestId)` | server | Currently `heal` items. |
| `Drop(actor, itemId, quantity, requestId)` | server | Durable world drop. |
| `Snapshot(actor)` | server | Owner-only bag, equipment, confiscated and recovery view. |
| `GetDefinition(itemTypeId)` | server | Definition copy or `nil`. |
| `RegisterWeaponAdapter(adapterId, contract)` | server | Trusted code only; requires `Equip` and `Unequip`. |
| `ValidateConfig(payload)` | server | Installed weapon class and adapter checks. |
| `Inspect(actor, instanceId)` | server | Requires `liferp.inventory.inspect`. |
| `Recover(actor, instanceId)` | server | Requires `liferp.inventory.repair`. |
| `SyncEquipment(actor)` | server | Reconciles equipped items with SWEP entities. |

Network: `inventory.snapshot`, `inventory.move`, `inventory.stack`, `inventory.equip`, `inventory.unequip`, `inventory.use`, `inventory.drop`; admin actions `admin.inspectItem`, `admin.returnItem`, `admin.reconcile`.

Weapon adapter contract:

```lua
LifeRP.Inventory.RegisterWeaponAdapter("swep", {
    Equip = function(ply, item, definition) return weaponEntity end,
    Unequip = function(ply, item, weaponEntity) end,
})
```

The returned entity must be valid. The adapter is trusted server code, never a client-supplied script.

## LifeRP.Economy

| Function | Realm | Notes |
| --- | --- | --- |
| `GetBalance(actor)` | server | Own account balance and currency. |
| `Transfer(actor, request)` | server | `{requestId,toCharacterId,amount,reason}`; atomic. |
| `Purchase(actor, offerId, requestId)` | server | Validates current offer, debits and delivers in one transaction. |
| `Sell(actor, itemId, quantity, requestId)` | server | Bag item, current sell value. |
| `AdminAdjust(actor, characterId, delta, reason, requestId)` | server | Requires `liferp.economy.adjust`. |
| `ValidateConfig(payload)` | server | Domain checks. |
| `SendState(actor)` | server | Pushes balance. |

Network: `economy.balance`, `economy.purchase`, `economy.sell`, `admin.economyAdjust`.

Internal service methods used by other domains: `CreateCharacterAccount`, `DeliverPurchase`, `TakeFromBag`, `PaySalary`, `Debit`, `AdminAdjust`. They are not network endpoints.

## LifeRP.Jobs

| Function | Realm | Notes |
| --- | --- | --- |
| `Assign(actor, playerId, jobId)` | server | Self-service; assigning another player requires `liferp.jobs.assign`. |
| `ValidateConfig(payload)` | server | Rejects removing occupied jobs. |
| `GetJob(jobId)` / `GetJobs()` | server | Definitions from the active revision. |
| `SendState(actor)` | server | Pushes current job. |

Network: `jobs.assign`.

## LifeRP.Properties

| Function | Realm | Notes |
| --- | --- | --- |
| `Purchase(actor, requestId)` | server | Buys the looked-at door, paid by the active character, owned by the account. |
| `ToggleLock(actor, requestId)` | server | Owner only. |
| `GrantAccess(actor, targetPly, requestId)` | server | Account access list, owner only. |
| `RevokeAccess(actor, targetPly, requestId)` | server | Owner only. |
| `List(actor)` | server | Doors owned by the account. |
| `GetDoorInfo(actor)` | server | Door key, price, owner state. |
| `Release(actor, propertyId)` | server | Requires `liferp.properties.manage`. |
| `SendState(actor)` | server | Pushes the owned-door list. |

Network: `properties.list`, `properties.door`, `properties.buy`, `properties.toggleLock`, `admin.releaseProperty`.

## LifeRP.Protection

| Function | Realm | Notes |
| --- | --- | --- |
| `CanInteract(actor, ent)` | server | Runtime ownership check. |
| `GetOwner(ent)` | server | Runtime owner record. |
| `Cleanup(actor, targetSteamID)` | server | Requires `liferp.protection.bypass`; removes tracked props. |
| `SendState(actor)` | server | Props and limit for the HUD. |

Prop ownership is runtime-only; it is not persisted across restarts. Building requires `sandbox.build` from the job or `liferp.sandbox.build` through CAMI.

## LifeRP.Police

| Function | Realm | Notes |
| --- | --- | --- |
| `Arrest(actor, targetPly, reason, requestId)` | server | Police capability, range and jail position checks. |
| `Release(actor, targetPly, reason, requestId)` | server | Police capability. |
| `ReleaseCharacter(actor, characterId, reason, requestId)` | server | Offline/admin release path. |
| `GetActiveRecord(characterId)` | server | Sanitized active record. |
| `SendState(actor)` | server | Arrested flag, reason and expiry. |

Network: `police.state`, `admin.policeRelease`.

## LifeRP.Chat

| Function | Realm | Notes |
| --- | --- | --- |
| `Send(actor, channel, text)` | server | `ic`, `ooc` or `me`; channel enabled; IC/emotes require a character and use `chat.local_radius`, OOC is global. |
| `SendSystem(actor, text)` | server | Notification helper. |

Network: `chat.commands` for the help panel. Command handlers are registered by modules through `ctx.Command`.

## LifeRP.UI

Client-only presentation API: `Open(menu, data)`, `Notify(message, kind)`, `Refresh()`. UI has no authority over money, permissions or items.

Public extension registries:

| Function | Realm | Notes |
| --- | --- | --- |
| `RegisterWorkPanel(kind, spec)` | client | `spec = { title = "...", build = function(scroll, data) end }` (or pass the builder function directly). Registers a panel opened by `Core.OpenMenu(ply, kind, data)`. Returns `true` or `false, error`. |
| `IsWorkPanel(kind)` | client | Raw boolean check used by the `ui.open` dispatcher. |
| `RegisterMenu(id, openFn)` | client | Registers a custom full-screen menu opened by `Core.OpenMenu(ply, id, data)` or `UI.Open(id, data)`. `openFn(data)` runs only on the client. |

## LifeRP.Extensions

Addon-facing helpers, loaded before `Core.Boot()`. Addon scripts live in any normal Garry's Mod addon under `lua/liferp_addons/<extension>/{shared,server,client}/` (or flat `shared.lua`, `server.lua`, `client.lua`).

| Function | Realm | Notes |
| --- | --- | --- |
| `Module(id, spec)` | both | Same contract as `Core.Module`; modules registered before `Core.Boot()` start with the normal dependency order. |
| `Action(name, handler, options)` | server | Registers a persistent network action callable with `Core.Request`. Returns the action entry or raises on duplicate/invalid name. |
| `Command(name, help, handler, options)` | server | Registers a chat command handler. |
| `Ready(fn)` / `OnReady(fn)` | both | Runs `fn` immediately if the core already booted, otherwise after all modules start. |

## Enumerations

`LifeRP.Enums` centralizes realm, module, inventory location, container kind, item use, operation status, police status, chat channel and privilege identifiers. Prefer these values over literal strings.
