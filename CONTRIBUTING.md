# Contributing

LifeRP is maintained for Mapping Latam. External proposals are evaluated by usefulness, consistency, maintenance cost and compatibility with that direction.

## Hard rules

- No DarkRP code, renamed snippets, copied UI/assets or 1:1 implementation transplant.
- Public APIs use `LifeRP.<Module>.<Function>`.
- Clients request actions; the server decides identity, ownership, price, privilege and result.
- New persistent state needs a schema migration, transaction boundaries and recovery behavior.
- New admin actions need a CAMI privilege and an audit entry.
- Configuration is data. Never execute imported Lua, SQL or shell paths.
- Keep activation and client download requirements explicit.

## Code style

- Code, comments, identifiers and user-facing strings are English.
- Files start with a short header describing purpose.
- Order: header/imports → constants → types/enums → helpers → public functions → module declaration.
- Use section separators for substantial files.
- Prefer existing helpers, ENUMs and module patterns over new abstractions.
- Comments explain why, not what.
- Every fallible path logs or returns an explicit error; no silent success after a failed write.
- Use `LifeRP.Enums` values instead of loose strings.

## Module template

```lua
LifeRP = LifeRP or {}

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

local API = {}
local SERVICE = {}
local Storage

local function helper() end

function API.DoThing(actor, request)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    return U.Try(function()
        -- validate, authorize, transact, return U.Ok(data)
    end)
end

LifeRP.Core.Module("Example", {
    version = "0.1.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Storage", "Config" },
    api = { "DoThing" },
    reload = "server/example.lua", -- only if reload-safe
    description = "One sentence.",

    init = function(ctx)
        Storage = ctx.Service("Storage")
        ctx.Api.DoThing = API.DoThing
        ctx.SetService(SERVICE)
    end,

    start = function(ctx)
        ctx.Action("example.thing", function(ply, data)
            return API.DoThing(ply, data)
        end, { rate = { max = 4, window = 10 } })
    end,
})
```

## Tests before a change is accepted

- Run `powershell -ExecutionPolicy Bypass -File tools/test.ps1`.
- Add pure tests for grid, validation, money, parsing or state-machine logic.
- Add an in-engine reproduction for hooks, net, entities, Derma or SWEP behavior on a staging server.
- For inventory/economy changes, exercise retries, disconnects, death, arrest, full bags, missing definitions and interrupted world transitions.
- For admin changes, verify both allowed and denied CAMI cases and audit output.
- For reloadable modules, verify state preservation and no duplicated hooks/timers/actions after repeated reloads.

## Pull requests

Include:

- What player/admin problem is solved.
- API/schema changes and compatibility.
- Tests and reproduction steps.
- New dependencies with source, license and version.
- Data migration and recovery impact.
- Whether clients must reconnect or download content.

Do not publish a release or Workshop package from an untested working tree. Tag releases with API version, schema version, configuration revision compatibility, migrations and recovery instructions.
