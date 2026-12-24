# Architecture, operations and interface

LifeRP is a modular monolith running entirely inside Garry's Mod. There is
no external backend. Modules own their state, register resources and expose
stable public APIs under `LifeRP.<Module>.<Function>`.
`AGENTS.md` is the coding contract, `ROADMAP.md` the product state and
evidence summary, `docs/API.md` the API/configuration reference, and
`docs/PILOT.md` the detailed live-evidence log. This file is the single
architecture/operations document: runtime structure, persistence,
inventory model, interface rules, addon guide, operations and scope
decisions live here (merged 2026-12-18 from the former ARCHITECTURE, UI,
UI-STYLE, ADDONS, DEVELOPMENT_SERVER, OPERATIONS, INVENTORY, DECISIONS,
PROVENANCE and CONTRIBUTING documents).

## Domains

| API | Realm | State owner |
| --- | --- | --- |
| `LifeRP.Core` | shared | Module lifecycle, network, diagnostics, commands, notifications |
| `LifeRP.Storage` | server | SQLite, schema migrations, transactions |
| `LifeRP.Config` | server + client cache | Drafts, revisions, validation, public configuration |
| `LifeRP.Admin` | server | CAMI privilege checks, audit and admin actions |
| `LifeRP.Players` | server | Sessions, characters, spawn, death policy, idle state |
| `LifeRP.Inventory` | server | Item instances, containers, equipment, world items, recovery |
| `LifeRP.Economy` | server | Cash/bank balances, transfers, purchases, sales, salary, ledger, trade, contracts, crafting, shops, restricted goods |
| `LifeRP.Jobs` | server | Job records, slot limits, assignment, salary cycles |
| `LifeRP.Categories` | shared + server | Category catalog, access criteria, inherited prices and player-visible lists |
| `LifeRP.Properties` | server | Door ownership, locks, access lists, resale, prepaid rental, property storage, spatial zones |
| `LifeRP.Protection` | server | Runtime ownership of props, entities, vehicles and chairs; sharing, safety and DarkRP compatibility |
| `LifeRP.Dimensions` | server | Overlay dimension definitions (persisted) and runtime player/entity assignments |
| `LifeRP.Police` | server | Arrest records, jail state, confiscation restoration |
| `LifeRP.Chat` | server | IC/OOC/emote channels, commands, rate limits |
| `LifeRP.UI` | client | HUD, notifications, menus, inventory and admin views |
| `LifeRP.HudStyles` | client | Registrable HUD style catalog (`client/hud_styles.lua`) |

Infrastructure categories `base` (util, grid, enums, privileges) and
`schema` (configuration schema pieces) also exist on disk.

## Script layout and auto-discovery

`shared/loader.lua` discovers every Lua script at boot; there is no
hand-written script manifest for scripts or addons.

- `shared/<domain>/`, `server/<domain>/` and `client/<domain>/` are module folder trees. Hierarchy is expressed by dotted module names that mirror the path: `server/economy/bank/terminals.lua` defines `economy.bank.terminals`, enforced at load (exactly one declaration, name must match the path, otherwise boot fails). Each file is an independent chunk in the global environment (like `include()`): it declares its own imports (`local Core = LifeRP.Core`, …), keeps file-private helpers as plain `local function`, and shares only what it explicitly publishes — category-shared state/helpers live on the category root's `Shared` table, cross-module calls go through `ctx.Service("categoria.sub")` at call time. There are no `context.lua`/`api.lua` dump files and no bound order beyond parents-before-children at boot.
- Standalone files directly under `shared/`, `server/` and `client/` load the same way (single-file modules such as `server/storage.lua`, `server/jobs.lua`, `client/theme.lua`; category roots such as `server/economy.lua`).
- Shared boot order is fixed: `shared/core/modules.lua` first (`Core.Extend`), then `shared/base.lua` and `shared/base/*`, then the rest of `shared/core/*`, then the remaining shared files and folders. Alphabetical order alone would load `shared/base.lua` before `Extend` exists.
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
- `Init(fn)` / `Start(fn)` / `Stop(fn)` / `Health(fn)` / `RawApi(name)` / `Protected(bool)` — lifecycle and diagnostics. Note: `RawApi` must be called on the category-root handle; calling it on a submodule currently records on the child while the facade checks the root (known latent defect, see Known divergences).
- `OnCleanup(fn)` — register cleanup for the owned generation.
- `Api(name, fn)` — publishes `fn` on the category facade (`LifeRP.<Root>.<name>`), aggregating recursively from grandchildren.
- `Action/Hook/Timer/TimerSimple/Command/OnPush/OnCleanup/Log/Report` — delegate to the submodule `ctx` (same tracking as before).
- `Service` — the submodule's internal table for children and other modules (`ctx.Service("economy.bank")`); `Shared` exists only on category roots and holds category-wide helpers/state.
- `ctx` (passed to lifecycle callbacks) additionally offers `ctx.Category()` and `ctx.Parent()` returning handles, `ctx.IsCurrent()` (generation check), plus the classic `ctx.SetService`, `ctx.Service(id)`, `ctx.Api`, `ctx.Log`, `ctx.Report`.

Stopping or reloading a submodule removes only its hooks, timers, actions, commands and push handlers and its contributed API entries. A module that creates a resource outside its handle/`ctx` is not compliant.

Legacy single-file modules still declare with `LifeRP.Core.Module(id, spec)` (`version`, `realm`, `dependencies`, `api`, `rawApi`, `reload`, `init/start/...`): Core translates that spec onto a depth-1 handle internally. As of the 2026-12-18 audit **no gamemode file uses it** — every category is handle-based; the only caller left is the third-party addon shim in `shared/core/extensions.lua`. The legacy-only lifecycle fields (`quiesce`, `exportState`/`importState`, `canReload`) exist only on that spec path; handle modules cannot declare them (Inventory currently sets `record.desc.canReload` directly — see Known divergences).

## Lifecycle and reload

`Init` prepares state and obtains foreign services, `Start` registers every
resource (actions, hooks, commands, timers), `Stop` releases what `Start`
created (Core also cleans by tracking on stop/reload). File anatomy,
sharing rules and the three channels (public API / network / internal
service) are defined in `AGENTS.md` §§2–5 and are not repeated here.

Protected infrastructure: `Storage` and `Config` (`Protected(true)` on
their handles; reloads are refused while running). Every other category is
handle-based and reloads per defining file, with category state kept in the
root `Shared` holder so it survives submodule reloads; `Inventory`
additionally refuses a reload while operations are pending or items are in
transit.

The handle reload flow (current gamemode modules):

1. Check the CAMI `liferp.module.reload` privilege.
2. Refuse protected modules; Inventory refuses while operations are pending or items are in transit.
3. Re-execute the defining file on its stable handle.
4. Clean the old generation's resources, initialize the new generation and start it.
5. On execution failure the module stays down with its persisted data intact (no in-memory restore on the handle path; the legacy path additionally compares protocol/schema and attempts restore).
6. Notify clients that presentation may refresh.

Client Lua is not hot-reloaded by this mechanism. Changes that require new
client files still need the normal delivery/reconnect path. Addon scripts
are not reloaded by `ReloadModule` either; restart/reconnect to pick up
addon changes.

## Persistence

SQLite is accessed synchronously through the GMod `sql` library. Storage
opens short checked transactions (`BEGIN IMMEDIATE`/`COMMIT`/`ROLLBACK`);
async work must never be simulated by pretending a write succeeded. A
failed `BEGIN` never executes the operation; failed commits attempt
rollback; failed rollback disables Storage readiness and requires a
restart. Domain tables are prefixed `liferp_`: `liferp_characters`,
`liferp_accounts`, `liferp_containers`, `liferp_items`, `liferp_requests`,
`liferp_operations`, `liferp_ledger`, `liferp_police`,
`liferp_properties`, `liferp_config_revisions`, `liferp_config_drafts`,
`liferp_audit`, `liferp_meta`, `liferp_schema`. Requests are idempotent
through `liferp_requests`; world transitions additionally use
`liferp_operations`; economic movements are recorded in `liferp_ledger`
(cash and bank accounts per character).

Fail-closed startup: LifeRP does not start a temporary economy when
persistence fails. Failed Storage/Config/Players/Inventory/Economy startup
blocks connections, network actions and Sandbox fallback spawning.
`liferp_health` reports `ready=false`; the process stays available for
console diagnosis. A newer or nonsequential schema is rejected without
seeding replacement data — never delete schema rows to force an older
version to boot. Successful GMod queries without rows return `nil`; only
`false` is the SQL failure result, and a stale `sql.LastError()` must not
turn a subsequent successful statement into an error.

Required services unavailable ⇒ gameplay actions are rejected with
`server_unavailable`; there is no unrestricted-Sandbox fallback. Sandbox's
default loadout, free SWEP giving and spawning of NPCs, vehicles, effects
and scripted entities are blocked; tools come only from the
build-capability path.

### Inventory model

The inventory is a server-authoritative ownership and movement system, not
a menu. Every item has exactly one authoritative location; every mutation
is validated on the server inside a transaction.

| Record | Storage |
| --- | --- |
| Definition | Published configuration (`items`) |
| Instance | `liferp_items` row with stable id and definition id |
| Container | `liferp_containers` row with grid size and revision. Kinds: `bag`, `pocket`, `attached:<holderInstanceId>`, `confiscated`, plus addon kinds |
| Equipment | implicit container `equip_<characterId>`; each equipped item uses its instance id as its unique storage key |
| World representation | `liferp_item` entity linked to one instance id |
| Operation | `liferp_operations` for world/pickup transitions |
| Request | `liferp_requests` for idempotency |

Character ids and SteamID64 values are strings, never floating-point
numbers. Money is stored as integers and is not part of the inventory.

Locations: `grid` (inside a carried or confiscated container, with
`grid_x/grid_y` and snapshotted effective size), `equipment` (no fixed
slots; one instance per weapon class, as imposed by the engine), `world`
(`liferp_item` entity on the current map), `transit` (during a durable
world transition) and `recovery` (preserved outside a grid after capacity
overflow or map change). A row is never usable in two locations. Stacks
merge only when definition and footprint match; later definition edits do
not reshape existing instances; removing a definition preserves instances
(they read as “Unknown item” until restored).

Operations coordinate as: move/stack = one transaction + request row;
equip = SQL move then weapon adapter, reverting on adapter failure;
unequip = strip weapon then SQL move to a free cell; use = consume in SQL
then apply the effect; purchase/sell = Economy and Inventory in one
transaction (placement spills bag → worn containers → pocket, a full
character aborts without debit); drop/pickup = durable intent first, then
entity create/remove, then finalize — a crash leaves a `pending`
operation that startup reconciliation completes exactly once.

Death: bag, pocket, worn-container contents and equipped items drop to
the world; money stays with the character (the configured death penalty
may charge a percent of cash — see API.md), the intrinsic pocket tool
survives, confiscated items stay confiscated. Arrest: everything carried
or equipped moves to the character's confiscated container and returns on
release only where it fits. Disconnect: rows persist, weapon entities are
rebuilt on next spawn. Map change: world items from the previous map move
to recovery, never deleted. At the `inventory.max_world_items` cap
(default 256) manual drops reject before mutation and death overflow goes
to recovery with equipped weapons removed; lowering the cap never deletes
instances. The pocket SWEP (slot 2) traces with `MASK_ALL` because
`GetEyeTrace()` ignores the debris collision group world items use;
pocketing is allowlist-only (`inventory.pocketable_entities`, admin-managed
in the Pocket & Entities tab).

Admin recovery (all CAMI-gated, audited, confirmation-frozen): inspect an
instance, return it to its owner's bag, reconcile pending operations,
view diagnostics. Never regenerate an item before checking whether its
original instance exists in confiscated, recovery, world or transit.

## Network

The client only asks for actions. The server reconstructs the actor from
the connection and checks character ownership, privilege, payload shape,
rate limits and current state.

- One stable client-to-server channel and one server-to-client channel.
- Compressed JSON envelopes versioned by `Core.PROTOCOL`.
- Chunked transfers with bounded chunk count/time/size.
- Request/response correlation; deferred responses are supported so CAMI can answer asynchronously.
- Per-player rate buckets.
- Private inventory snapshots are only sent to their owner; admin inspection is separately privileged.
- Deletes, bulk actions and admin repairs require frozen-payload confirmation; closing the panel invalidates the pending confirmation, and the server rechecks authority when the request arrives.

## Configuration and permissions

Operational configuration is typed data. Drafts, validation, publication,
checksum and revision history live in the database. Published modules
apply a revision before it is marked active; if application fails, the
previous active revision is kept. Fields, publication flow, privileges
and timing rules are documented in [API.md](API.md#configuration).

LifeRP registers CAMI privileges and delegates assignment to CAMI and the
installed admin mod. There is no LifeRP-owned admin grant table. The only
fallback, when CAMI is absent, is Garry's Mod's built-in admin groups
(`IsAdmin`/`IsSuperAdmin`), so a server can still boot and be repaired.

## Interface

LifeRP uses native Derma controls with fixed, centered game menus, square
panels and neutral gray surfaces. Layout is Dock-first: `Dock`,
`DockMargin` and `DockPadding`, with spacing from `LifeRP.UI.Spacing`.
Registered panels live in `client/ui/components.lua` (`LifeRP.Frame`,
`LifeRP.TabSheet`, `LifeRP.Card`, `LifeRP.Scroll`, `LifeRP.List`,
`LifeRP.ItemRow` and the themed button/label/entry). Absolute coordinates
remain only for inventory item footprints, the pocket model grid and HUD
paint. No dashboard sidebar, rounded decoration, DHTML or external assets.

### Player workspace

- **F1** Help, **F2** Characters, **F4** main menu: Jobs, Shop, Properties, Character, Help and Admin tabs only (horizontal `LifeRP.TabSheet`). F4 toggles (`gm_showspare2`). **Hard rule (AGENTS.md §6): no gameplay feature may be added as an F4 tab.** Banking, payments, trade, contracts, crafting, market, collection, selling, clandestine sales and similar are opened from world entities/work objects (crafting stations, bank/service terminals, buyer points, collection nodes, clandestine points, player shops) via dedicated work panels (`UI.RegisterWorkPanel`), plus their proximity commands (`/bank`, `/craft`, `/pay`, `/trade`, `/contracts`, `/market`, `/collect`, `/sell`, `/clandestine`).
- **Jobs / shop:** compact searchable rows grouped by category, job color swatches, salary/slots or prices, explicit empty results. A category the player does not qualify for is omitted entirely. Purchases show an in-flight state to prevent repeated clicks.
- **Inventory:** full-screen panel opened by `/inventory` or the pocket weapon's toggle (the pocket item must be present in the loadout; it cannot be dropped, sold or confiscated). It shows all carried grids together: bag, pocket and worn holders. Left-click selects/deselects (resolved on release — presses bubble to parents); right-click opens contextual actions; only drag/drop moves items, with a full-footprint ghost, validity preview, `R` rotate while dragging or in place, and drag-out-to-drop. Moves are server-authoritative with optimistic redraw and server resync. A closed inventory does not reopen for a late snapshot reply.
- **Characters:** compact selection rows, Continue for the current character, slot availability, name validation and creation progress.
- **HUD:** one compact cluster per corner. Bottom-left: name, balance, job and salary, animated health/armor bars with numbers, a voice indicator and a low-health vignette. Bottom-right: weapon name and clip/reserve, blinking reload at zero. Center: small dynamic crosshair, hidden for tools, in vehicles and while a menu or chat has focus. Native health/suit/ammo/crosshair HUD is hidden (job, balance and arrest state still come from server pushes; being jailed replaces the footer with a top-center countdown pill). Row heights are measured at draw time from the actual fonts, so font changes do not overlap rows. HUD styles are a registrable client module (`LifeRP.HudStyles`: `Register(id, spec)` / `Get(id)` / `List()`), not constants in `ui.lua`. Built-ins — neutral, synthwave, tactical, arctic — are selected per client with `liferp_hud_style <id>`; unknown ids fall back to neutral. Animated decoration is drawn behind the style's translucent panel color; neutral is the static option. Reloading `HudStyles` re-registers only the built-ins.
- **Notifications:** square bounded messages; long words wrap and the stack stays within the screen.
- **Dialogs:** themed confirmations and quantity prompts. Administrative confirmations retain frozen payloads and are invalidated when their owner closes.

### Staff workspace

The administration panel (`liferp_admin` or F4 → Admin) retains native
tabs. Ordinary settings occupy one label/control row; descriptions are
tooltips, not permanent paragraphs. Types, internal setting paths and
default-value dumps are not shown.

- **Simple:** module-defined preset dropdowns. Fields requiring arbitrary text are available in Advanced instead.
- **Advanced:** module-defined numeric inputs/sliders, text fields, tool/channel lists and typed catalog forms.
- Switching modes preserves the draft. Non-preset values appear as **Custom** in Simple; choosing that entry does not replace the value.
- Settings and modules use native collapsible categories. Their open/closed state and the selected editor persist on the client.
- Catalog forms edit jobs, items, offers, map door prices and spawn/jail/release locations. Door and position capture use server-observed data.
- Audit entries are collapsed by default, with readable event names and optional details. Item inspection shows item, owner, location and quantity rather than an internal object.
- Import/export use saved files; no screen asks the administrator to edit JSON.

New edits invalidate the previously saved draft's publish button until
saved again. CAMI permissions and all server validation are unchanged.
Hidden controls or disabled buttons are presentation, not authorization.

### Window behavior

Menus are centered, cannot be dragged or resized, and fit within the screen
with a 16px outer margin. Lists scroll vertically; inventory
equipment/actions move below the bag on narrower screens. Rebuilding
inventory preserves its scroll offset. Labels never auto-grow over
neighboring controls; full label text is available in tooltips; long
descriptions, rules, inspection results and audit details use bounded,
scrollable read-only controls. No user-selectable font scaling, alternative
color themes or complete keyboard-navigation pass is included yet.

### Interface lessons (read before touching any UI)

Rule zero: look at the GMod API/source before inventing anything. GMod's
own source is on disk (`lua/includes/`, `lua/vgui/`, `gamemodes/sandbox/...`)
and the wiki is at wiki.facepunch.com. Almost every past UI mistake came
from programming from memory:

1. Never verify with Python mocks of GMod APIs — a mock once hid the
   non-existent `math.Lerp` and the code failed in the real client.
   Verification is the real client plus `tools/test.ps1`.
2. Enumerate with the real API: `file.Find(folder .. "*", path)` returns
   files **and** subfolders; sweep BFS-style and filter with
   `IsUselessModel()`, exactly like the Sandbox spawnmenu.
3. Use what the API already does: `DMenu:Open(x, y)` auto-clamps with the
   menu's real size; do not hand-clamp. Chain `SetIcon` on
   `AddOption(...)`'s return, as GMod's own source does.
4. Enumerations are dropdowns, ranged numbers are sliders
   (`DNumSlider` with schema min/max), classes/files are chosen through
   visual search with preview (SpawnIcon). Free-text entry is an advanced
   fallback, never the primary flow.
5. Show display names first (`PrintName` / definition name), classname as
   a secondary subtitle.
6. Filter noise on the server, not in the owner's view: pocketable
   candidates are `Type == "anim"` with a non-empty `WorldModel`; offer
   state filters (All / Defined / Pocketable / No definition) with
   counters.
7. One padding value (12px), aligned columns, uniform row heights, no
   full-width help text — help goes in its own panel behind a `?` tooltip
   or not at all. The inventory panel (`client/inventory_panel/`) is the
   layout reference.
8. Selection and destructive actions happen on **release**, never on
   press: VGUI presses bubble to parents and a press-time rebuild destroys
   the pressed button before `DoClick`.
9. `GetEyeTrace()` ignores `COLLISION_GROUP_DEBRIS` entities (all world
   items): trace explicitly with `util.TraceLine` + `MASK_ALL`.
10. Opaque by default (255 alpha). Anything below needs a documented
    reason (the HUD decor veil, never a data panel background).
11. There is no hand-written client file list anymore: the loader
    auto-discovers every file and queues delivery itself. If a module
    comes up `dependency_down`, check discovery first — the file must be
    under a realm folder and its `Extend(...)` chain must match its path.
12. Calibrate every test tool before trusting it (OS mouse vs game
    coordinates, window offset, whether the event reached the server).
    Confirm an unexpected negative through two paths before touching code.

Pre-delivery UI checklist: GMod source/wiki checked for every API used;
real enumeration APIs; enums as dropdowns / numbers as sliders / classes
and files through visual search; display names first and server-side
filtering; margins aligned with the inventory standard; tested in the real
client at 1280×600 with real input and captures of normal, empty, error
and edge states; `tools/test.ps1` green. Interface verification lives in
[PILOT.md](PILOT.md); `tools/test.ps1` does not exercise Derma.

## Extensions and third-party addons

Third-party addons are regular Garry's Mod addons and never edit LifeRP
source. Do not add them by editing files inside `gamemodes/liferp/`. The
loader auto-discovers scripts under:

```
garrysmod/addons/<addon>/lua/liferp_addons/<extension>/shared/*.lua
garrysmod/addons/<addon>/lua/liferp_addons/<extension>/server/*.lua
garrysmod/addons/<addon>/lua/liferp_addons/<extension>/client/*.lua
```

(flat `<extension>/shared.lua`, `server.lua`, `client.lua` also work). All
three folders are optional. Files load alphabetically, after the gamemode
scripts for that realm and before `Core.Boot()`. Server queues
shared/client addon files for transfer with `AddCSLuaFile`; discovery also
scans mounted addon paths as a fallback. Addon errors are isolated and
reported through `Core.Diagnostics`, so a broken addon does not stop
LifeRP. Addon scripts run in the normal Garry's Mod global environment;
keep addon state in local tables or a single uniquely named table.
Known trap: scripts outside `lua/liferp_addons/` (for example a
`lua/liferp_custom/` folder) are **not** discovered and must be included
explicitly or moved.

Example — server action plus work panel:

```lua
-- lua/liferp_addons/bounty/server/bounty.lua
local Bounties = { { target = "Most Wanted", amount = 500 } }

LifeRP.Extensions.Action("bounty.list", function(ply, data)
    return LifeRP.Internal.Util.Ok({ bounties = Bounties })
end)

LifeRP.Extensions.Command("bounty", "Open the bounty board.", function(ply)
    LifeRP.Core.OpenMenu(ply, "bounty_board", { source = "command" })
end)

LifeRP.Extensions.Ready(function()
    -- All LifeRP modules are running; safe to call public APIs here.
    LifeRP.Admin.Audit(LifeRP.Core.Console, "bounty.addon.loaded", "bounty", {})
end)
```

```lua
-- lua/liferp_addons/bounty/client/panel.lua
LifeRP.UI.RegisterWorkPanel("bounty_board", {
    title = "Bounty Board",
    build = function(scroll, data)
        local content = vgui.Create("DPanel", scroll)
        content:SetSize(scroll.ContentWidth or 740, 420)
        content.Paint = function() end
        scroll:AddItem(content)
        local title = vgui.Create("DLabel", content)
        title:SetPos(12, 12)
        title:SetFont("LifeRP.Subtitle")
        title:SetText("Bounties")
        title:SetSize(400, 24)
        LifeRP.Core.Request("bounty.list", {}, function(result)
            if not IsValid(content) or not result.ok then return end
            local y = 48
            for _, bounty in ipairs(result.data.bounties or {}) do
                local row = vgui.Create("DLabel", content)
                row:SetPos(12, y)
                row:SetFont("DermaDefault")
                row:SetText(string.format("%s - $%d", tostring(bounty.target), tonumber(bounty.amount) or 0))
                row:SetSize(400, 20)
                y = y + 24
            end
        end)
    end,
})
```

Any server code can open that panel with
`LifeRP.Core.OpenMenu(ply, "bounty_board", payload)`; the payload arrives
as the second argument of `build`. For a standalone frame (not a work
panel), register a client menu instead:
`LifeRP.UI.RegisterMenu("bounty_stats", function(data) ... end)` and open
it through the same `Core.OpenMenu` channel. The built-in world panels
(pay, trade, contracts, craft, market, clandestine, collect, sell) use
the same registry; the bank ATM panel is special-cased in `client/ui.lua`.
Keep the additive rule for the F4 menu: gameplay features belong in world
objects/entities with their own work panels, not as new F4 tabs.
Compatibility with DarkRP internals or its Lua API is not a goal.

## Operations

### Requirements and installation

- Garry's Mod dedicated or listen server, current stable branch, with the Sandbox base gamemode (LifeRP derives from it in `gamemode/shared.lua` on both realms).
- CAMI and a CAMI-compatible admin mod for delegated permissions (not bundled).
- GMod SQLite (`sql` library). No external database is required.

1. Put the repository at `garrysmod/addons/liferp`, or use the packaged gamemode addon.
2. Install CAMI and your admin mod on the server and clients.
3. Start with `+gamemode liferp +map <map>`.
4. Check the server console for `[LifeRP]` boot messages and run `liferp_health`.
5. Open `liferp_admin` and publish a first revision only after reviewing defaults.

No DarkRP installation, compatibility layer or content pack is required.

### First-run checklist

1. Set `general.default_job` to an unlimited job.
2. Review `jobs`, `items`, `offers` and `doors.overrides`.
3. Add current-map positions under `positions.maps`: `spawn` (optional; engine spawn otherwise), `jail` (required for arrests), `release` (optional; falls back to `spawn`). In Admin → Advanced → Catalog → Positions, choose spawn/jail/release, stand at the intended location and click **Use my position**. Review/apply the form, then save and publish the draft. Walk-test the locations; no `rp_chile` coordinates are assumed.
4. Review `properties.default_price` and protection limits.
5. Verify CAMI grants the intended staff the panel and publish privileges (`liferp_privileges`).
6. Test character creation, purchase, equip, drop, pickup, death and arrest on a staging server.

### Daily administration

- Use F4 for jobs, shop, properties and character actions; `/inventory` or the pocket weapon for the full-screen inventory.
- Use `liferp_admin` for configuration, revisions, modules, audit and maintenance.
- Use the MOTD field for campaign-specific roleplay rules; LifeRP does not implement a rule-enforcement system.
- All admin actions recheck CAMI at the time of the action; an open panel does not preserve authority after a privilege change.
- Publishing, reverting, discarding/importing drafts, module reloads, inventory repairs/reconciliation, economy adjustments and police/property releases require explicit confirmation. Closing the original panel invalidates an unconfirmed action.

### Console commands and reloads

```text
liferp_health
liferp_modules
liferp_reload <ModuleId>
liferp_privileges
```

Reloads require CAMI `liferp.module.reload`. Protected: `Storage`,
`Config`. Inventory refuses a reload while operations are pending or items
are in transit. Client Lua cannot be hot-reloaded; a client change needs
delivery plus reconnect, and changes to bootstraps, shared helpers or
protected modules need a process restart. Reincluding `init.lua` or
`cl_init.lua` preserves the running registry — an idempotence guard, not a
full reload. Do not use Auto Refresh as the primary validation path: it
re-runs files without necessarily cleaning old hooks, timers, network
receivers or Derma panels.

### Database backup and restore

Do not treat copying an open SQLite file as a complete backup strategy.
`tools/backup.py` (present in this checkout; its disposable-SQLite checks
run inside `tools/test.ps1`) creates a consistent snapshot through
Python 3's SQLite backup API even while SRCDS is running:

```powershell
python tools/backup.py backup --game-dir C:\steamcmd\gmodserver\garrysmod
python tools/backup.py verify --file C:\path\to\snapshot.db
```

Default destination: `garrysmod/data/liferp_backups/liferp-<UTC timestamp>.db`.
Existing snapshots are never overwritten; snapshots are verified before
publication (requires a filesystem supporting hard links, e.g. NTFS). For
hourly backups, create a Windows Task Scheduler task under a restricted
service account running `backup.py backup` hourly, non-overlapping, with
alerting on nonzero exit. The task is not installed automatically; set
retention and off-machine replication before production — the tool
deliberately never deletes recovery points.

Restoration is **offline and Windows-only**:

```powershell
python tools/backup.py restore --game-dir C:\path\to\isolated\garrysmod --file C:\path\to\snapshot.db --confirm-restore
```

1. Stop all SRCDS processes cleanly; never restore over a running server.
2. Verify the snapshot and restore into a separate test directory first.
3. The tool rejects leftover WAL/journal files and unknown schema versions. Do not delete journals to bypass this check: recover/close the original database first.
4. An existing database is preserved as `data/liferp_backups/pre-restore-<timestamp>.db`, even if corrupt; the verified replacement is staged on the same filesystem and atomically renamed.
5. Boot a separate test server and check characters, balances, items, properties, revisions and ledger before restoring production.

**This replaces the entire `sv.db`, including other addons' tables.**
Snapshots contain private player/addon data: restrict access, never publish
or commit them. They do not include `users.cfg`, CAMI/admin-mod files,
tokens, maps or content; back those up separately. A restored GMod server
has not yet been boot-tested end to end; verify that in staging before
relying on production recovery (ROADMAP H11.2).

### Recovery

- Read `liferp_health` first.
- Use the admin maintenance panel: inspect item, return item, reconcile operations.
- Never regenerate an item before checking whether its original instance exists in confiscated, recovery, world or transit.
- Do not edit `liferp_items`/`liferp_accounts` manually as a routine procedure.
- If a module is down, preserve its tables and diagnostics. A failed new code generation does not delete data.

### Audit, diagnostics and limits

- `liferp_audit` stores administrative actions with actor, target and details.
- `LifeRP.Core.GetHealth` / `liferp_health` reports module status, generation, configuration revision, CAMI availability and grouped diagnostics. Diagnostic output intentionally avoids passwords, tokens and full player histories; repeated errors are grouped and rate-limited.
- Server-authoritative gameplay; compressed, chunked, versioned envelopes with size/count/time/memory limits; per-player action and chat rate limits; private inventory state targeted only at its owner or a privileged inspector; admin inspection/recovery audited; configuration import accepts data only.

### Performance expectations

The pilot avoids per-tick global scans; counters and indexes serve
inventory/account lookups; inventories are small grids. The server is
synchronous on SQLite, so queries must remain small. Measure on the actual
Mapping Latam hardware and player count before setting capacity claims;
the project does not promise a player count without evidence (ROADMAP
H11.4/H11.5: 16 players × 4 hours is the acceptance target, not yet run).

### Common problems

| Symptom | Check |
| --- | --- |
| Admin panel does not open | CAMI installed? Privilege `liferp.panel.view`? `liferp_privileges` console output. |
| Arrest rejected | `positions.maps[map].jail` configured? Police enabled? Target in range/alive? |
| Character menu does not appear | Database ready? `liferp_health`; check server console. |
| Purchase rejected | Bag full, offer disabled, item disabled, insufficient funds, arrested. |
| Item in recovery | Capacity shrink/map change; use admin maintenance to return it. |
| Equipment missing after reconnect | Item row location/equipment; `Inventory.SyncEquipment` runs on spawn. |
| Reload rejected | Protected module, pending inventory operation, protocol/schema mismatch (legacy path). |
| Config publish conflict | Another revision became active; reload the panel and save a fresh draft. |
| Confiscated items stuck | Bag full on release; free space or admin-return them. |

### Distribution

`tools/package.ps1` creates a clean allowlisted staging folder
(`liferp.txt`, `gamemode/`, `entities/`, `addon.json`) under `build/` and a
`.gma` when `gmad.exe` is found. It never publishes. Build and test a clean
install before any Workshop update. Release tags should include API
version, schema version, migrations, dependency versions and recovery
notes.

### Local development server

The historical local tooling (`tools/dev_server.ps1`, `tools/dev_rcon.py`,
`tools/dev_addon`, `tools/liferp_pilot_check.lua`, the `liferp_dev` addon)
is **not present in this checkout** and is not shipped in packages; do not
treat it as an install prerequisite (verified absent 2026-12-16). What is
available in this revision are the MCP equivalents (`gmod-server` and
`gmod-client`, each exposing `lua_call`, `lua_eval`, `lua_inspect`,
`lua_release`; there are no named `liferp_*` MCP tools):

| Historical operation | MCP equivalent |
| --- | --- |
| Health/version/revision | `gmod-server.lua_eval`: `LifeRP.Core.GetHealth(player.GetByID(1))` |
| Module state | `LifeRP.Core.GetRecord("Storage")` or the health module map |
| Privileges | `LifeRP.Admin.Can(ply, LifeRP.Enums.Privilege.X)` / `CheckSet` |
| Module reload | `LifeRP.Core.ReloadModule(LifeRP.Core.Console, "Jobs")`; console equivalent `liferp_reload Jobs` |
| Console tail | No `console.log` by default; use diagnostics, or start the server with `-condebug` |
| Client input/UI | `gmod-client` state/screenshot/ui/movement tools; real OS input via `os_*` (check `os_input_status` first) |

Coordinates: `os_mouse_*` are absolute OS screen coordinates, `ui_*` are
client game coordinates (offset observed +43,+95 in the 2026-12-16
session). Real OS clicks need the cursor to hover the control first;
physical keyboard chat (`y`) was not verified — `/inventory` was sent via
console `say`. Screenshots in that pass were 1280×600.

Security for any local server: bind to localhost or keep game/RCON ports
behind a firewall, use a generated RCON password stored only in gitignored
local config, never expose the dev server to the internet, and keep the
dev state file (SteamIDs, player names) local. For code changes: server
Lua needs a restart or a declared module reload (restart is the safe
default for lifecycle/schema/multi-module changes); client Lua/UI and
content changes need delivery plus reconnect; configuration changes go
through the in-game panel, never direct SQL. `srcds.exe` must be
available; a normal client install may only ship `gmod.exe`. The dedicated
server's `data/` directory is separate from the client's.

## Scope decisions and independence

Confirmed product choices:

| Decision | Choice |
| --- | --- |
| Base | Sandbox-derived gamemode, explicitly restricted |
| Inventory capacity | Grid with width/height, optional stacking and recovery overflow |
| Death | Drop carried and equipped items into the world; money stays (subject to the configurable cash death penalty) |
| Arrest | Confiscate inventory; release returns it when space exists |
| Characters | Multiple characters per Steam account; money/items per character |
| Permissions | CAMI and a CAMI-compatible admin mod; no LifeRP permission backend |
| Language | English for gameplay, commands, UI and administration; ROADMAP in Spanish |
| License | MIT for LifeRP; third-party dependencies keep their licenses |
| Property ownership | Door owned by Steam account, paid by active character |
| Documentation/UI | In-game configuration panel, revision history, JSON import/export |

Explicitly **not** in scope for the opening (see ROADMAP "Alcance
posterior"): public publication/Workshop mounting, MariaDB, generated C#,
client-Lua hot reload, ammunition/attachment persistence, starter kits,
persistent props (prop ownership is runtime-only), mortgages, third-party
vehicles, migration of the old server, votes, chat sounds/typing
indicator, gestures, hobo, tips, sleep, death camera, shared police
lockers and ambient events. Police cases/fines/licences, hunger/thirst
and vehicles are ROADMAP milestones H08/H09, not shipped pilot features.
A missing feature on this list is a decision, not an oversight; a new
request enters with ID, dependency, rule and exit test (ROADMAP).

Pilot content baseline: native `weapon_pistol`/`weapon_crowbar`, no free
combat loadout (starting cash buys a Crowbar), the default medkit model is
`models/items/healthkit.mdl` (old revisions keep their paths — replace
invalid paths through a new revision). For a small local pilot without an
admin mod, use explicit `superadmin` SteamID entries in the dedicated
server's `cfg/users.cfg`; LifeRP does not grant staff access automatically,
and production per-privilege delegation still requires a chosen CAMI admin
mod (ROADMAP H03.1).

Security and independence:

- No DarkRP source, assets, UI or renamed implementation is used, and
  LifeRP does not emulate the DarkRP API. The former planning document
  (deleted; historical copy in git at `3a71f96`) referenced a fixed DarkRP
  revision as behavioral evidence only — its files are not vendored,
  required or called at runtime.
- Admin authority is delegated to CAMI; LifeRP does not create a second
  permission hierarchy.
- Configuration import is data-only.
- Clients never decide ownership, price, privilege, balance or item value.

Provenance: LifeRP is an independent implementation written for Mapping
Latam from requirements, invariants and use cases. CAMI (`glua/CAMI`, MIT)
is **not** included in this repository or in packages; operators install it
separately and own its version/license compliance. LifeRP uses standard
Garry's Mod engine APIs (hooks, entities, `sql`, `net`, Derma, `util`,
`file`, `timer`, `ents`, `weapons`, `player`, `chat`) — engine facilities,
not DarkRP code. Pilot item models are stock Garry's Mod/HL2 paths; no
third-party textures, icons, sounds or map assets are bundled. The former
Loretta validation tooling (`tools/LorettaCheck`) is not present in this
checkout; if restored, record its source, license and version here before
shipping. Do not add a dependency without documenting it here and
verifying license compatibility. Keep personal data, credentials and
operational profiles out of the repository.

## Verification

Hard rules live in `AGENTS.md` (anatomy, channels, invariants). Before a
change is accepted:

- Run `powershell -ExecutionPolicy Bypass -File tools/test.ps1`. It parses
  every Lua file (115 files on 2026-12-18), runs isolated chat transport,
  grid/capacity, dimensions and job-template checks, storage-failure
  checks and SQLite backup/restore checks. It does **not** certify Derma,
  netcode, permissions, physics or multiplayer; those need a live pass
  (see PILOT.md) and are reported as not verified until then.
- Add a reproducible pure test for new logic (grid, validation, money,
  parsing, state machines) and an in-engine reproduction for hooks, net,
  entities, Derma or SWEP behaviour on a staging server.
- For inventory/economy changes, exercise retries, disconnects, death,
  arrest, full bags, missing definitions and interrupted world transitions.
- For admin changes, verify allowed and denied CAMI cases and audit output.
- For reloadable modules, verify state preservation and no duplicated
  hooks/timers/actions after repeated reloads.
- No GMod-API mocks as verification (see Interface lessons).
- Do not publish a release or Workshop package from an untested working
  tree. Tag releases with API version, schema version, configuration
  revision compatibility, migrations and recovery instructions.

## Known divergences (2026-12-18 audit, docs-only pass)

These are recorded so the documentation does not claim a compliance the
code does not have yet. Fixing them is separate, category-by-category work
(AGENTS.md §8); they are not fixed by this documentation pass:

1. The bundled example addon `saltado` lives in `lua/liferp_custom/`,
   which the loader does not discover (it scans `lua/liferp_addons/`). Its
   own README documents the explicit-include workaround. It also ships
   inside the repo but outside `tools/package.ps1`'s allowlist, so
   packages never contain it.
2. `RawApi` called on a submodule handle records on the child while the
   facade delegate checks the category root, so a submodule-level `RawApi`
   would silently not apply. No current submodule uses it (all 48 call
   sites are root handles).
3. Hand-built facades bypass the `Api` delegate for `LifeRP.UI`
   (facade is `LifeRP.Ui`), `LifeRP.HUDStyles`, and direct tables
   `LifeRP.Enums` / `LifeRP.Privileges` / `LifeRP.ConfigSchema`, plus the
   undocumented dead shim `LifeRP.Modules.Folder/Table/Define`
   (`shared/core/modules.lua`).
4. Handle modules have no `CanReload`/`Quiesce`/state-export setters;
   Inventory's pending-operation reload guard sets `record.desc.canReload`
   directly, with an in-code comment acknowledging the gap.
5. `build/` staging folders and `.gma` files accumulate untracked under
   the repo (gitignored). Prune manually; they are never source.
6. Anatomy residuals (2026-12-18 audit): 18 cabeceras wrap their
   description over 2–16 lines instead of one; the 10 bootstrap files in
   `shared/core/` plus `shared/loader.lua` and the 3 entity/weapon files
   carry no section anatomy; 13 lines sit in Imports sections that are not
   `local X = LifeRP.…` (hand-built `LifeRP.UI` tables, load-time
   `Enums.Define` calls in client files).
7. One load-time cache of a parent service:
   `server/economy/crafting/sessions.lua` copies
   `Sessions.Parent().Service` into a local used ~30 times, instead of
   resolving through the holder at call time (AGENTS.md §3). The 86 files
   that cache their own category `Shared` holder follow the pattern §3/§4
   sanction (the holder is stable across reloads) but are still load-time
   caches worth knowing about.
8. Three bare globals: `sellLoadToken` (client/menus/sell.lua) and
   `SHADOW` / `shadowText` (client/ui/hud.lua). Engine-mandated `ENT` /
   `SWEP` globals in the entity/weapon files are exempt by platform.
9. `Health(fn)` is declared by only 12 submodules (66 of 79 Start-bearing
   files lack it) and `Stop(fn)` by exactly one (`server/storage.lua`);
   cleanup otherwise relies on Core tracking plus `OnCleanup` in 4 files.
   Two resources are registered outside `Start` with raw engine calls:
   `hook.Add("HUDPaint", …)` in `client/inventory_panel/drag.lua` (removed
   manually) and `timer.Create` in `server/protection/ownership.lua`
   (cancelled via `timer.Remove`). Four more tracked registrations happen
   inside callbacks rather than `Start`.
10. `RawApi` is missing for 9 raw-returning registrations: Storage
    `Query`/`Execute`/`Row`/`Scalar`/`Transaction`
    (`server/storage.lua:462-466`) and `CanInteract`/`GetOwner`/`SendState`
    in `protection/ownership.lua` plus `SendState` in
    `properties/doors.lua` (parents declare some of the same names).
11. 51 bare `pcall(...)` statements discard their result — 42 of them
    `pcall(LifeRP.Admin.Audit, …)` calls, so a failed audit write is
    silent. AGENTS.md §5 requires every `pcall` to report or convert.
12. `shared/core/api.lua` keeps the banned generic filename `api.lua`;
    it is Core bootstrap, not an Extend submodule, but the name invites
    the dump-file pattern AGENTS.md §8 forbids.

Behavioral defects found by the same audit (static reading, no runtime
reproduction; fix in separate category-by-category steps before relying
on them at 16 players):

1. **HIGH** An arrested police-job character can release himself:
   `release()` checks police power but not actor alive/arrested state,
   unlike `arrest()` (`server/police.lua`).
2. **HIGH** Handle-module reload has no rollback: cleanup and descriptor
   clearing happen before the file re-executes, so a load-time error downs
   the module (and, for required roots, blocks all gameplay actions and
   new joins) until fixed and retried. The legacy staging/rollback path
   is unreachable for handle modules (`shared/core/reload.lua`).
3. Any client can read any online character's cash/bank balances via
   `economy.reconcile` with a client-supplied character id (ids enumerable
   through `economy.payTargets`); `economy.firstIncome` has the same shape.
4. Contracts persist as one ever-growing JSON blob in `liferp_meta`,
   fully decoded/rewritten on every collect/sell event and every second
   by the expiry timer; terminal contracts are never deleted.
5. Trade sessions are never swept: an abandoned OPEN trade locks both
   players out of new trades indefinitely (`already_trading`).
6. `economy.craftClaim` has no alive/arrested check, so a claimable craft
   can be delivered into the bag during the death window, bypassing the
   death drop.
7. Shop management and inventory equip/use lack custody checks: an
   arrested trader can withdraw shop stock (which confiscation cannot
   touch) and use/equip it in jail.
8. Direct-payment quotes are never cleaned up (lazy expiry only).
9. Idempotency results are keyed by kind only, not bound to
   actor/character/payload; client request ids are predictable
   (`ui_<time>_<counter>_<random>`), so a collision returns another
   caller's stored receipt.
10. Shop payout, clandestine sale and contract settle/refund credit paths
    bypass `economy.max_balance` (direct `setBalance` instead of the
    capped path).
11. World items ignore dimensions: dropped items land in dimension 0 and
    can be pocketed/picked up cross-dimension (props do inherit).
12. The per-player prop budget counts only the current character, so
    switching characters (3 slots) multiplies it; the global cap holds.
13. An arrested medical character can still heal (no custody check).
14. An invalid split quantity in `inventory.move` silently moves the
    whole stack instead of rejecting.

Fully compliant areas (2026-12-18 audit, 108 Lua files): all 1,146 section
separators are exactly 105 `=`; section order never violated; cabecera
routes match disk 108/108; comments and strings are English-only with no
trailing comments; `Extend` chains match paths 95/95; no forward-declaration
blocks; no load-time `ctx.Service` caches; no resource registration at load
time; `RawApi` always precedes its `Api`; no numeric filename prefixes, no
`*_service`/`*_api` splits, no `context.lua`, no dead commented code, no
unused `LifeRP` imports (0/384); loader coverage is 105/105 with no
hardcoded manifests.
