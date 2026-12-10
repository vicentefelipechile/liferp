# Pilot acceptance — 2026-12-06

Code completion is not a live gameplay pass. Keep engine/client checks pending until a tester records the result.

## Live single-client check — 2026-12-09

On local `rp_chile` with one Steam client, character `SummerTYT` and configuration revision 3:

- After the inventory UI/equipment change, the F4 inventory tab rendered the bag directly. Moving bread to cell (5, 2) updated both the visible grid without reopening and the SQLite row. Crowbar and pistol were equipped together, both present as player weapons and persisted with distinct instance-id equipment keys. This checked click-to-move and the shared refresh path, not a physical drag gesture.
- After the layout correction, the client rendered a centered complete bag grid with the inspector/model to its right. Invoking an item's right-click handler opened the contextual actions beside the item. Selecting it and clicking an empty cell cleared the highlight without changing any item row in SQLite. Physical mouse drag and right-click still need a hands-on pass; the MCP panel-click action does not deliver these gestures.
- F4 and F1 opened and rendered; shop, jobs and help were visible at 1280×600. The admin panel opened and its Settings, History, Modules, Maintenance and Audit tabs rendered. The current server boot had no Lua errors in `console.log`; older boot entries still contain the previously reported `DScrollPanel` NULL Panel error.
- The Properties tab listed the existing owned `rp_chile` door; buying, locking and granting access to a door were not exercised.
- Bought bread ($25), crowbar ($200) and medkit ($120) through the actual Derma button callbacks. SQLite showed each debit and item. Moved bread to another bag cell and equipped the crowbar: SQLite recorded the new cell/`melee` slot and the player received `weapon_crowbar`.
- Used the medkit at 55 health: health became 95 and the item was consumed. Changed from Citizen to Police Officer and back through the jobs menu; the stored job changed accordingly.
- Killed and respawned with bread and an equipped crowbar: both became world items; the respawn did not retain the crowbar. Picked both back up using the entity's server-side `Use` handler near the items. Separately dropped the crowbar from the inventory and picked it back up. SQLite ended with both items in the bag, no world items and no pending operations.
- HUD replacement: the old floating identity box (drawn over the native health readout) was rebuilt as one compact bottom-left cluster (name, balance, job + salary, animated health/armor bars, voice indicator, low-health vignette), a bottom-right ammo cluster (localized weapon name, clip/reserve, blinking reload at zero), a minimal dynamic crosshair and top-center arrest pill; native `CHudHealth`/`CHudAmmo`/`CHudCrosshair`/`CHudSecondaryAmmo` are hidden. Verified live at 1280×600 after a same-map `changelevel` (client reloads gamemode Lua on reconnect): pistol showed the localized ammo cluster, toolgun/melee showed no ammo or crosshair, health at 18 drew the short red bar, and a test notification rendered compact top-right. A visibility pass then raised the minimum HUD scale/fonts and panel opacity after the first build read too small at 600p. Two defects found in passing: `math.Lerp` does not exist in GMod (replaced with inline interpolation) and the Jobs service table was empty, so `jobs.state` was never pushed on character select and the HUD salary stayed blank until reassignment (fixed by populating `SERVICE` in `Jobs.init`). The arrest pill and voice indicator were not exercised live (no second client acting as police). No commit was made for this pass.
- Follow-up: the tester saw three "Salary received" notices. The payment itself was single (ledger `request_id` is UNIQUE and the salary request id is deterministic per 250 s cycle; balance rose by exactly one salary), but the client had stacked push handlers: `Core.On` registers without an owner, so module hot-reloads never removed old `core.notify` handlers (live count was 4 per UI action after boot + three reloads). `client/ui.lua` and `client/config.lua` now subscribe via `ctx.OnPush`, which reload cleanup removes; live handlers were purged to one per action and two single server notifications confirmed one visible notice each, including after another reload. HUD fonts were raised again (name 21, small 16-18, ammo 36) after feedback they still read small at 1280×600. Ad-hoc Python mocks of GMod APIs are no longer used for verification after one masked a non-existent `math.Lerp`; checks are live-client captures plus `tools/test.ps1`. A later layout pass replaced fixed HUD row offsets with heights measured via `surface.GetTextSize` (cluster, ammo, notifications, arrest/no-character pills) after font-size increases left rows overlapping; live captures at 1280×600 with a multiline notification and 50 armor confirmed no overlap, and exposed the vanilla suit readout (`CHudBattery`, now hidden) duplicating the armor row. HUD styles were then extracted to a registrable client module (`HUDStyles`, `client/hud_styles.lua`): `ui.lua` only resolves the active style by key from the `liferp_hud_style` convar and dispatches its optional `drawBack`/`drawFront` decor behind the panel veil. Built-ins neutral/synthwave (sun + moving grid)/tactical (scrolling stripes, brackets, sweep)/arctic (aurora + snow) were each captured live at 1280×600 with the pistol equipped; text stayed readable in all four, a notification followed the active palette, and a hot reload of `HUDStyles` (gen 2) kept the catalog intact without restarting. Gotcha found the hard way: the server keeps its own `clientFiles` list for `AddCSLuaFile` in `gamemode/init.lua` — a client file missing there never reaches the client, fails to include silently at boot, and leaves dependents `dependency_down`. Both lists must stay in sync when adding client files. Fresh-boot checks also re-confirmed one `core.notify` handler and the `Citizen + $40` salary line after reconnect.

- Inventory overhaul: the panel was rebuilt around multiple containers (bag, pocket, worn holders, addon kinds) with a custom full-footprint drag (validity preview, `R` rotate, drag-out drops, optimistic moves) and a **slot-2 pocket SWEP** (`liferp_pocket`: LMB pockets the aimed ground item, RMB takes the last one out). Server inventory was generalized from the single bag to accessible containers; backpack-style holders (`container_cols`/`container_rows`, built-in `backpack` 8x6) grant an attached grid while worn and must be emptied into the bag before unequip/drop. Verified live at 1280×600 with the real OS mouse: 2x2 medkit dragged as one piece, click-select (after fixing press-bubbling destroying the pressed button — selection now resolves on release in `Think`), `R` rotated a pistol 2x1→1x2 in place, right-click menu opened with Equip/Rotate/Move-to/Drop/Sell, drag-out dropped an item to the world (picked back up), backpack equip/moves/unequip-with-contents behaved, and `+attack`/`+attack2` with the pocket out stored and retrieved a ground bread through the SWEP. Two real bugs found by the live pass: `ply:GetEyeTrace()` never collides with `liferp_item` entities (debris group) so the pocket traces `MASK_ALL` explicitly, and the frame background at alpha 250 let the world bleed through captures (now opaque). The live server needed the new `pocket`/`backpack` definitions published (draft + publish) and its in-memory `Enums`/`ConfigSchema` refreshed because it booted before those files existed; a normal restart loads everything fresh.

- Pocket/external-entity owner panel: added a dedicated admin **Pocket & Entities** tab (searchable installed-class list from a new `admin.entityClasses` action, pocketable toggle, full definition form with model preview — bag size, container size, stackable/max stack, usable/heal, weapon class/adapter, sellable/price, enabled, sort) writing to the same draft/publish flow, plus `inventory.pocketable_entities` (default empty) and spawn-menu SENT placement gated to the protection-bypass privilege. The first pass (a Settings text-input section) was replaced at owner request: exposed fields only there are not enough. Verified live at 1280×600: tab renders with consistent margins matching the inventory panel, class search filters, a temporary `kevlar_vest_vip` class was added pocketable from the panel (auto-definition created, edited, saved and published to revision 6), a spawned test entity converted into the pocket item on `PocketStore`, and a spawned `darkrp_money_bank` returned `entity_not_pocketable` untouched; test definition, item instance and entities were cleaned up and the clean config republished. A follow-up rework replaced the first Settings text-input pass after owner feedback: the tab now lists only relevant installed classes (`anim` types with a world model — map/logic entities such as spawnpoints are excluded server-side), display name first with classname as subtitle, state filter buttons with counts (Todas/Definidas/Pocket/Sin def.), category as a dropdown of predefined + existing categories, sliders for all numeric fields, the long intro text removed from the top (one-line search hint plus a `?` tooltip button), and margins aligned to the inventory panel standard (12px padding, search width = list width). Verified live at 1280×600: filtered list, Backpack form with Gear dropdown, suitcase preview, width slider and Sellable/Enabled/price/sort controls. Owner feedback round two replaced the model text field with a dedicated browser: it enumerates models using the same recursion the sandbox spawnmenu uses (`file.Find` folder wildcard returning files + subfolders, `IsUselessModel` filter — 22,233 models on the test client), shows a searchable SpawnIcon grid, and picking one fills the path and updates the header preview (verified by switching Backpack from suitcase to cardboard_box001a without saving). The inventory context menu was also aligned to the verified `DMenu` API from GMod's own `lua/vgui/dmenu.lua` source: `DermaMenu()` + `AddOption(...):SetIcon(...)` (icon via `DButton.SetImage`) and `Open(x,y)` letting the panel auto-clamp with its real size instead of a manual 220px guess. Live-server note: several hot refreshes (enums/schema/admin) were applied to the running test server, which now needs a restart to normalize captured locals; the shipped files boot consistently from scratch.

These checks exercised client UI callbacks and server-side world `Use`, **not physical mouse drag/drop or a player's Use key**. The MCP coordinate-click action did not activate Derma controls, so button `DoClick` was invoked on the real panels. The client menu was not cycled 20 times. A second Steam client, arrests, permission revocation, restored-server boot and long-session/load checks remain untested. `positions.maps` was still empty; no spawn/jail/release positions were published. The pilot is not signed off.

## Implemented in this pass

- Explicit Sandbox derivation and restricted spawn/loadout paths.
- Idempotent full bootstrap reinclusion, without treating it as hot reload.
- Correct on-disk module reload path and handling of GMod's string compile errors.
- Recognition of native engine weapons separately from scripted weapons.
- F4 binding (`gm_showspare2`), parented scroll panels and a queued-layout guard after their children are removed.
- Inventory frame tracking and refresh after purchases/module reload.
- Valid default medkit model, publication-time model validation and a visible fallback model for old/missing definitions.
- Client delivery of `liferp_item` entity Lua.
- Server-observed position capture into the configuration draft.
- Consistent database snapshot, integrity verification and guarded offline restore with a pre-restore safety copy.
- Fail-closed required-service startup, sequential/future-schema rejection and checked SQL transaction boundaries.
- Global world-item capacity with non-mutating manual rejection, death overflow recovery and bounded reconciliation.
- Native Derma bag drag/drop through the existing server-authoritative move action.
- Frozen-payload confirmations for consequential administrative actions; cancel, duplicate acceptance and closed panels cannot send an unintended request.
- Native interface redesign across all existing menus, inventory, character selection, administration, HUD and dialogs; see `UI.md`. No live visual sign-off is implied.

## Automated checks

The current `tools/test.ps1` runs Lua 5.1 syntax checks, an isolated chat server/client transport check and disposable SQLite snapshot/restore safety checks (requires Python 3 and `lupa`). The other checks listed below document earlier pilot work; their original harnesses are not present in this checkout and **are not rerun** by this command. Do not treat them as fresh evidence.

- Actual server/client entrypoints, including bootstrap reinclusion.
- Pure grid/configuration/utility checks, including native weapons.
- In-memory SQLite migrations and inventory/economy flow.
- 100 simulated Jobs reloads with stable hook/timer/action/command counts, stale-generation checks and injected initialization failure/rollback.
- Position capture rejects non-admins and ignores client-supplied map/coordinates.
- Mocked panel construction (F4 sections, characters, inventory and administration), delayed replies after close and queued layouts with removed canvases.
- Snapshot verification, corrupt/future-schema rejection, offline-restore guards, restoration and preservation of a corrupt previous database.
- Loretta syntax validation.
- Database absence, query/migration failure, incompatible schema history, failed BEGIN/COMMIT/ROLLBACK and unrelated open transaction checks against SQLite.
- Network request dispatch rejects a failed Storage readiness state without executing its action.
- Drag/drop hover/foreign/multiple/outside sources do not send moves; actual drops preserve the full stack and server rejection does not move UI panels locally.
- Confirmation cancellation, captured payloads, duplicate acceptance and closed owners are checked in the UI mock.
- World capacity preserves manual drops, sends death bag/equipment overflow to recovery, strips equipped weapons and retries pending entity creation only when space is available.
- Search filtering, native tab continuity, paint callbacks/HUD, UTF-8 clipping and mock horizontal/vertical layout bounds at 800x600, 1280x720 and 1920x1080, including minimum/maximum bags.
- Fixed non-resizable menus, neutral square surfaces, bounded labels and long names/descriptions/notification strings; no live visual sign-off.
- Compact settings, Simple/Advanced preset preservation, category cookies, typed catalog CRUD, reference rejection and repeated map-position capture are tested with native-panel mocks.
- Audit/inspection use readable information; saved-file import replaces manual document editing. These workflows still need a live client pass.
- A closed inventory stays closed on a late snapshot reply; F2 remains open when its reply includes an active character.

The UI mock does not simulate the renderer, input prediction or addon conflicts. The Lua reload harness does not replace real GMod reload/rollback checks.

## Checks performed on the dedicated server

Local `srcds`, `rp_chile`, no connected players:

- All 11 server modules running; Sandbox base and `gmod_tool` registered.
- Required-service readiness is true and the normalized world-item limit is 256; configuration revision remains 2.
- Active configuration revision 2 published through the console API; only the invalid medkit model was replaced.
- Native pistol/crowbar/physgun entities created and removed successfully; all active catalog models validated.
- `liferp_item` spawned with a valid physics object and was removed without creating a persistent item.
- 100 consecutive Jobs reloads per check retained resource counts and removed old timers.
- An injected candidate initialization failure rolled back to a running Jobs implementation with unchanged resource counts.
- Reincluding the server bootstrap preserved module records, configuration revision and resource counts.
- SQL error reporting, successful nil-returning DDL after a previous error, failed transaction rollback and successful commit passed inside GMod using a temporary probe table. No permanent probe table or character was created.
- A real database snapshot was taken while SRCDS was active. After a clean shutdown, it was restored through the offline tool into an isolated temporary directory; integrity and row counts for all 14 LifeRP tables matched the source.

Reproduce the engine checks only on an empty staging server with the development addon installed:

```text
lua_run include("liferp_pilot_check.lua")
lua_run PrintTable(LifeRP.PilotCheck)
```

Expected result: `passed = true`, `stage = complete`. The check deliberately adds `Jobs/init_failed` and `Jobs/reload_rolled_back` diagnostics. These are test evidence, not unexpected production failures. It does not test client UI or player loadouts.

The local server was stopped cleanly after validation; its database was not replaced.

## Manual acceptance sequence

Use a staging database and two real Steam clients. Do not test purchases/arrests on production characters without consent.

| Check | Expected result | Status |
| --- | --- | --- |
| F1/F4 | Open, switch all tabs, scroll, close/reopen 20 times; no NULL Panel or console errors | Pending |
| Shop/inventory | Buy bread and crowbar, verify one debit/delivery; move by click and drag, including rejected occupied/outside cells | Pending |
| Equip/use/drop | Equip crowbar, use bread while hurt, drop, press Use to pick up; no duplicate item | Pending |
| Death | Carry/equip several items, die, respawn; check world drops and recovery overflow at capacity, with no retained loadout | Pending |
| Arrest/release | Police arrests nearby character, inventory confiscates, jail restriction holds, release returns items when space exists | Pending |
| Reconnect | Character, balance, inventory and arrest state match the database | Pending |
| Doors/props | Buy and lock a door, grant/revoke access; another player cannot manipulate owned props | Pending |
| Admin | Open every tab, cancel/accept confirmations; denied privileges remain denied and revoked permission is rejected with panel open | Pending |
| Interface correction | Check native tabs, fixed square panels, item colors, long text containment/scrolling, native health HUD and focus on a real client | Pending |
| Configuration | Capture spawn/jail/release for `rp_chile`, save, publish, revert, reconnect and walk-test positions | Pending |
| Competing pickup | Two players pick up one world item; exactly one succeeds | Pending |
| Reload/rollback | Reload with active clients, verify UI rebuild, induce a failing candidate only on staging and confirm rollback | Pending |
| Restore boot | Restore snapshot into a separate server, boot it and check all domain data | Pending |

For map positions, stand on clear ground, not inside a prop or moving door. Choose a real jail and a release position outside its enforcement radius. Capturing a position does not publish it.

## Not closed by this pass

- No real client is controlled by the automated UI tests.
- No fabricated `rp_chile` coordinates, automatic staff grants, third-party admin-mod installation or Workshop publication.
- The backup scheduler and Windows server supervisor/service are not installed.
- No capacity/performance claims; no two-player duplication or long-session certification.
- Ammunition/attachments remain non-persistent. Do not assume equip/respawn conserves ammunition.
- Existing configuration revisions retain their values until an administrator publishes a replacement.
- Community rules, content licences and production permission policy still require an owner.

Record live test results with the configuration revision, map, client count and relevant console excerpt before marking the first playable milestone complete.
