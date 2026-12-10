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
| `LifeRP.Police` | server | Arrest records, jail state, confiscation restoration |
| `LifeRP.Chat` | server | IC/OOC/emote channels, commands, rate limits |
| `LifeRP.UI` | client | HUD, notifications, menus, inventory and admin views |

## Module declaration

Every module is declared with the constructor:

```lua
LifeRP.Core.Module("Example", {
    version = "1.0.0",
    realm = LifeRP.Enums.Realm.SERVER,
    dependencies = { "Storage", "Config" },
    api = { "DoThing" },
    rawApi = {}, -- functions that return a raw value instead of an operation result
    reload = "server/example.lua", -- optional controlled reload
    description = "One sentence.",

    init = function(ctx) ... end,
    start = function(ctx) ... end,
    quiesce = function(ctx) ... end,
    exportState = function(ctx) ... end,
    importState = function(ctx, state) ... end,
    stop = function(ctx) ... end,
    health = function(ctx) ... end,
})
```

`ctx` owns resource registration:

- `ctx.Hook(event, fn, priority)`
- `ctx.Timer(delay, repetitions, fn)`
- `ctx.TimerSimple(delay, fn)`
- `ctx.Action(name, fn, options)`
- `ctx.Command(name, help, fn, options)`
- `ctx.OnPush(name, fn)`
- `ctx.OnCleanup(fn)`
- `ctx.SetService(table)`, `ctx.Service(moduleId)`
- `ctx.Log`, `ctx.Report`
- `ctx.Api` for the module's public implementation table

Stopping or reloading a module removes its hooks, timers, actions, commands and push handlers. A module that creates a resource outside `ctx` is not compliant.

## Lifecycle and reload

`init` prepares state, `start` activates resources, `quiesce` refuses a reload while work is pending, `exportState`/`importState` preserve in-memory state across a controlled reload, and `stop` releases resources.

Protected infrastructure: `Storage` and `Config`. Not declared reloadable: `Players` and `UI`. Controlled reload is declared for `Admin`, `Inventory`, `Economy`, `Jobs`, `Properties`, `Protection`, `Police` and `Chat`.

The reload flow:

1. Check the CAMI `liferp.module.reload` privilege.
2. Call `canReload`/`quiesce`; Inventory refuses while operations are pending or items are in transit.
3. Export in-memory state.
4. Read and compile the new module file into a staging environment.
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

## Extensions

Extensions use the public API, declare API/schema versions, register resources through module contexts and avoid modifying internals. Compatibility with DarkRP internals or its Lua API is not a goal.
