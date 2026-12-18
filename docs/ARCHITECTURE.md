# Architecture

LifeRP is a modular monolith running entirely inside Garry's Mod. There is no external backend in the pilot. Modules own their state, register resources and expose stable public APIs under `LifeRP.<Module>.<Function>`.

## Domains

| API | Realm | State owner |
| --- | --- | --- |
| `LifeRP.Core` | shared | Module lifecycle, network, diagnostics, commands, notifications |
| `LifeRP.Storage` | server | SQLite, schema migrations, transactions |
| `LifeRP.Config` | server + client cache | Drafts, revisions, validation, public configuration |
| `LifeRP.Admin` | server | CAMI privilege checks, audit and admin actions |
| `LifeRP.Players` | server | Sessions, characters, spawn, death policy, idle state |
| `LifeRP.Inventory` | server | Item instances, containers, equipment, world items, recovery |
| `LifeRP.Economy` | server | Accounts, balances, transfers, purchases, sales, salary, ledger |
| `LifeRP.Jobs` | server | Job records, slot limits, assignment, salary cycles |
| `LifeRP.Properties` | server | Door ownership, locks, access lists |
| `LifeRP.Protection` | server | Runtime prop ownership, tool and damage policy |
| `LifeRP.Dimensions` | server | Overlay dimension definitions (persisted) and runtime player/entity assignments |
| `LifeRP.Police` | server | Arrest records, jail state, confiscation restoration |
| `LifeRP.Chat` | server | IC/OOC/emote channels, commands, rate limits |
| `LifeRP.UI` | client | HUD, notifications, menus, inventory and admin views |

## Script layout and auto-discovery

`shared/loader.lua` discovers every Lua script at boot; there is no hand-written script manifest for scripts or addons.

- `shared/<domain>/`, `server/<domain>/` and `client/<domain>/` are module folder trees. Hierarchy is expressed by dotted module names that mirror the path: `server/economy/bank/terminals.lua` defines `economy.bank.terminals`. Each file is an independent chunk in the global environment (like `include()`): it declares its own imports (`local Core = LifeRP.Core`, …), keeps file-private helpers as plain `local function`, and shares only what it explicitly publishes — category-shared state/helpers live on the category root's `Shared` table, cross-file calls go through `Internal`/`Shared` fields at runtime. There are no `context.lua`/`api.lua` dump files and no bound order beyond parents-before-children at boot.
- Standalone files directly under `shared/`, `server/` and `client/` load the same way (single-file modules such as `server/storage.lua`, `server/jobs.lua`, `client/theme.lua`; category roots such as `server/economy.lua`).
- Reload is per defining file: the loader records which file defined each module, so reloading a submodule re-executes only its file. Legacy single-file modules keep their declared `reload` path.
- Server bootstrap queues every discovered shared/client gamemode file with `AddCSLuaFile` automatically.

### Module declaration

Every submodule is obtained by chaining from its category root — the handle **is** the submodule context:

```lua
local Bank = LifeRP.Core.Extend("economy").To("bank")

Bank.Requires("inventory")            -- boot-order guarantee (parent is implicit)
Bank.Api("Deposit", depositFn)        -- contributes to the category facade LifeRP.Economy.*

Bank.Init(function()                  -- runs once, parents first
    local Shared = Bank.Category().Shared
    -- local helpers/state of this file…
end)

Bank.Start(function()                 -- registers only this submodule's resources
    Bank.Action("economy.deposit", function(ply, data) ... end)
    Bank.Hook("PlayerDeath", function(ply) ... end)
end)
```

Handle API:

- `Extend(name)` / `To(child)` / `Parent()` / `Category()` — tree navigation; repeated calls return the same stable handle.
- `Requires(...)` — start-order edges (dotted submodule names or legacy module ids).
- `Init(fn)` / `Start(fn)` / `Stop(fn)` / `Health(fn)` / `RawApi(name)` — lifecycle and diagnostics.
- `Api(name, fn)` — publishes `fn` on the category facade (`LifeRP.<Root>.<name>`), aggregating recursively from grandchildren.
- `Action/Hook/Timer/TimerSimple/Command/OnPush/OnCleanup/Log/Report` — delegate to the submodule `ctx` (same tracking as before).
- `Service` — the submodule's internal table for children and other modules (`ctx.Service("economy.bank")`); `Shared` exists only on category roots and holds category-wide helpers/state.
- `ctx` (passed to lifecycle callbacks) additionally offers `ctx.Category()` and `ctx.Parent()` returning handles, plus the classic `ctx.SetService`, `ctx.Service(id)`, `ctx.Api`, `ctx.Log`, `ctx.Report`.

Stopping or reloading a submodule removes only its hooks, timers, actions, commands and push handlers and its contributed API entries. A module that creates a resource outside its handle/`ctx` is not compliant.

Legacy single-file modules still declare with `LifeRP.Core.Module(id, spec)` (`version`, `realm`, `dependencies`, `api`, `rawApi`, `reload`, `init/start/...`): Core translates that spec onto a depth-1 handle internally, so unmigrated categories keep working untouched until they are split the same way.

## Lifecycle and reload

`init` prepares state, `start` activates resources, `quiesce` refuses a reload while work is pending, `exportState`/`importState` preserve in-memory state across a controlled reload, and `stop` releases resources.

Protected infrastructure: `Storage` and `Config` (`Protected(true)` on their handles; reloads are refused while running). Not declared reloadable: `UI`. Every other category is handle-based and reloads per defining file, with category state kept in the root `Shared` holder so it survives submodule reloads; `Inventory` additionally refuses a root reload while operations are pending or items are in transit.

The reload flow:

1. Check the CAMI `liferp.module.reload` privilege.
2. Call `canReload`/`quiesce`; Inventory refuses while operations are pending or items are in transit.
3. Export in-memory state.
4. Re-execute the defining file (new-style submodules run directly on their stable handle; legacy modules are staged and compared as before).
5. Reject protocol or schema changes.
6. Clean the old generation's resources.
7. Initialize the new generation, import state, start it.
8. On failure, restore the previous in-memory implementation when possible; otherwise leave the module down with its persisted data intact.
9. Notify clients that presentation may refresh.

Client Lua is not hot-reloaded by this mechanism. Changes that require new client files still need the normal delivery/reconnect path.

## Persistence

SQLite is accessed synchronously through the GMod `sql` library. Storage opens short transactions; async work must never be simulated by pretending a write succeeded.

Domain tables are prefixed `liferp_`. Requests are idempotent through `liferp_requests`; world transitions additionally use `liferp_operations`. Economic movements are recorded in `liferp_ledger`.

See [INVENTORY.md](INVENTORY.md) and [OPERATIONS.md](OPERATIONS.md).

## Network

The client only asks for actions. The server reconstructs the actor from the connection and checks character ownership, privilege, payload shape, rate limits and current state.

- One stable client-to-server channel and one server-to-client channel.
- Compressed JSON envelopes versioned by `Core.PROTOCOL`.
- Chunked transfers with bounded chunk count/time/size.
- Request/response correlation; deferred responses are supported so CAMI can answer asynchronously.
- Per-player rate buckets.
- Private inventory snapshots are only sent to their owner; admin inspection is separately privileged.

## Configuration

Operational configuration is typed data. Drafts, validation, publication, checksum and revision history live in the database. Published modules apply a revision before it is marked active; if application fails, the previous active revision is kept.

Configuration fields and publication rules are documented in [CONFIGURATION.md](CONFIGURATION.md).

## Permissions

LifeRP registers CAMI privileges and delegates assignment to CAMI and the installed admin mod. There is no LifeRP-owned admin grant table. The only fallback, when CAMI is absent, is Garry's Mod's built-in admin groups, so a server can still boot and be repaired.

See [CONFIGURATION.md](CONFIGURATION.md#privileges) and [PROVENANCE.md](PROVENANCE.md).

## Extensions and third-party addons

Third-party addons are regular Garry's Mod addons and never edit LifeRP source. The loader auto-discovers scripts under:

```
garrysmod/addons/<addon>/lua/liferp_addons/<extension>/shared/*.lua
garrysmod/addons/<addon>/lua/liferp_addons/<extension>/server/*.lua
garrysmod/addons/<addon>/lua/liferp_addons/<extension>/client/*.lua
```

(flat `<extension>/shared.lua`, `server.lua`, `client.lua` also work). Server and client load the matching realms after gamemode scripts and before `Core.Boot()`. Server queues shared/client addon files for transfer with `AddCSLuaFile`; discovery also scans mounted addon paths as a fallback. Addon errors are isolated and reported through `Core.Diagnostics`, so a broken addon does not stop LifeRP.

Extension API (`LifeRP.Extensions`): `Module(id, spec)` (same contract as `Core.Module`), `Action(name, handler, options)`, `Command(name, help, handler, options)`, `Ready(fn)` (runs after `Core.Boot()` when all modules are running). Client UI registries: `LifeRP.UI.RegisterWorkPanel(kind, { title = "...", build = function(scroll, data) end })`, `LifeRP.UI.IsWorkPanel(kind)` and `LifeRP.UI.RegisterMenu(id, openFn)`; server opens them with `LifeRP.Core.OpenMenu(ply, kind, data)`. Built-in world panels (pay, trade, contracts, craft, market, clandestine, collect, sell) register through the same registry.

Detailed guide and template: [ADDONS.md](ADDONS.md). Compatibility with DarkRP internals or its Lua API is not a goal.
