# Operations

## Requirements

- Garry's Mod dedicated server or listen server, current stable branch.
- Sandbox base gamemode. LifeRP derives from it in `gamemode/shared.lua` on both realms.
- CAMI and a CAMI-compatible admin mod for delegated permissions.
- GMod SQLite (`sql` library). No external database is required for the pilot.

## Installation

1. Put the repository at `garrysmod/addons/liferp`, or use the packaged gamemode addon.
2. Install CAMI and your admin mod on the server and clients.
3. Start with `+gamemode liferp +map <map>`.
4. Check the server console for `[LifeRP]` boot messages and `liferp_health`.
5. Open `liferp_admin` and publish a first revision only after reviewing defaults.

No DarkRP installation, compatibility layer or content pack is required.

## First-run checklist

1. Set `general.default_job` to an unlimited job.
2. Review `jobs`, `items`, `offers` and `doors.overrides`.
3. Add current-map positions under `positions.maps`:
   - `spawn` (optional; engine spawn is used otherwise).
   - `jail` (required for arrests).
   - `release` (optional; falls back to `spawn`).
   In Admin → Advanced → Catalog → Positions, choose spawn/jail/release, stand at the intended location and click **Use my position**. Review/apply the form, then save and publish the draft. Walk-test the locations; no `rp_chile` coordinates are assumed.
4. Review `properties.default_price` and protection limits.
5. Verify CAMI grants the intended staff the panel and publish privileges.
6. Test character creation, purchase, equip, drop, pickup, death and arrest on a staging server.

## Daily administration

- Use the F4 menu for jobs, shop, inventory, properties and character actions.
- Use `liferp_admin` for configuration, revisions, modules, audit and maintenance.
- Use campaign-specific roleplay rules in the MOTD field; LifeRP does not implement a rule-enforcement system.
- All admin actions recheck CAMI at the time of the action; an open panel does not preserve authority after a privilege change.
- Publishing, reverting, discarding/importing drafts, module reloads, inventory repairs/reconciliation, economy adjustments and police/property releases require explicit confirmation. Closing the original panel invalidates an unconfirmed action.

## Module reloads

Reloadable modules: `Admin`, `Inventory`, `Economy`, `Jobs`, `Properties`, `Protection`, `Police`, `Chat`.

Protected: `Storage`, `Config`.

Not reloadable: `Players`, `UI`.

Commands:

```text
liferp_health
liferp_modules
liferp_reload <ModuleId>
liferp_privileges
```

Reloads require CAMI `liferp.module.reload`. Inventory refuses while operations are pending or items are in transit. A failed reload attempts to restore the previous in-memory implementation; if that fails the module stays down with its data intact.

Client Lua cannot be hot-reloaded by this mechanism. A change to client files needs the normal addon delivery and reconnect path.

Reincluding `init.lua` or `cl_init.lua` preserves the running registry instead of registering everything again. This is an idempotence guard, **not** a full reload. Changes to bootstraps, shared helpers or protected modules still require a process restart (and client reconnect).

## Database

Default GMod SQLite database: `garrysmod/sv.db` (verify the file your server process actually uses). Tables use the `liferp_` prefix.

Important tables:

- `liferp_characters`, `liferp_accounts`
- `liferp_containers`, `liferp_items`
- `liferp_requests`, `liferp_operations`
- `liferp_ledger`, `liferp_police`
- `liferp_properties`
- `liferp_config_revisions`, `liferp_config_drafts`
- `liferp_audit`, `liferp_meta`, `liferp_schema`

### Fail-closed startup

LifeRP does not start a temporary economy when persistence fails. Failed Storage/Config/Players/Inventory/Economy startup blocks connections, network actions and Sandbox fallback spawning. Clients already connecting are removed. `liferp_health` reports `ready=false`; the server process remains available for console diagnosis.

Fix the database/deployment and restart the process. Do not delete schema rows to force an older version to boot: newer or nonsequential migration histories are rejected without seeding replacement data.

Transactions use checked SQL `BEGIN IMMEDIATE`, `COMMIT` and `ROLLBACK` statements. GMod's convenience `sql.Begin`/`sql.Commit` functions discard query failure results. A failed BEGIN never executes the operation or adopts another addon's transaction; failed commits attempt rollback. Failed rollback disables Storage readiness and requires a restart.

Successful GMod queries without rows return `nil`; only `false` is the SQL failure result. A stale `sql.LastError()` must not turn a subsequent successful DDL statement into an error. Startup/transaction failure injection is covered by `tests/storage_failure_spec.py`; a real engine SQL rollback/commit check uses only a temporary table in the development smoke check.

### Backup

Do not treat copying an open SQLite file as a complete backup strategy.

`tools/backup.py` is present and its online backup and offline restore guards pass disposable SQLite tests. A restored **GMod server** has not yet been boot-tested; verify that in staging before relying on production recovery.

Python 3's SQLite backup API creates a consistent snapshot even while SRCDS is running:

```powershell
python tools/backup.py backup --game-dir C:\steamcmd\gmodserver\garrysmod
python tools/backup.py verify --file C:\path\to\snapshot.db
```

Default destination: `garrysmod/data/liferp_backups/liferp-<UTC timestamp>.db`. Existing snapshots are never overwritten. Snapshots are verified before publication; this requires a filesystem supporting hard links (NTFS on the pilot server).

For hourly backups, create a Windows Task Scheduler task under a restricted service account:

- Program: the absolute path to `python.exe`.
- Arguments: `"C:\path\to\liferp\tools\backup.py" backup --game-dir "C:\steamcmd\gmodserver\garrysmod"`.
- Trigger: hourly; do not overlap instances; alert on a nonzero exit code.

The task is not installed automatically. Set retention and off-machine replication before production; the tool deliberately never deletes recovery points.

Restoration is **offline and Windows-only**:

```powershell
python tools/backup.py restore --game-dir C:\path\to\isolated\garrysmod --file C:\path\to\snapshot.db --confirm-restore
```

1. Stop all SRCDS processes cleanly; never restore over a running server.
2. Verify the snapshot and restore into a separate test directory first.
3. The tool rejects leftover WAL/journal files and unknown schema versions. Do not delete journals to bypass this check: recover/close the original database first.
4. An existing database is preserved as `data/liferp_backups/pre-restore-<timestamp>.db`, even if corrupt. The verified replacement is staged on the same filesystem and atomically renamed.
5. Boot a separate test server and check characters, balances, items, properties, revisions and ledger before restoring production.

**This replaces the entire `sv.db`, including other addons' tables.** Snapshots contain private player/addon data: restrict access, do not publish or commit them. They do not include `users.cfg`, CAMI/admin-mod files, tokens, maps or content; back those up separately using your host's restricted backup system. Never distribute credentials with the gamemode.

### Recovery

- Read `liferp_health` first.
- Use the admin maintenance panel: inspect item, return item, reconcile operations.
- Never regenerate an item before checking whether its original instance exists in confiscated, recovery, world or transit.
- Do not edit `liferp_items`/`liferp_accounts` manually as a routine procedure.
- If a module is down, preserve its tables and diagnostics. A failed new code generation does not delete data.

## Network and security limits

- Server-authoritative gameplay; the client only requests actions.
- Compressed, chunked, versioned envelopes with size, count, time and memory limits.
- Per-player action and chat rate limits.
- Private inventory state is targeted only at its owner or a privileged inspector.
- Admin inspection/recovery is audited.
- Configuration import accepts data, not Lua, SQL or shell paths.

## Audit and diagnostics

- `liferp_audit` stores administrative actions with actor, target and details.
- `LifeRP.Core.GetHealth` / `liferp_health` reports module status, generation, configuration revision, CAMI availability and grouped diagnostics.
- Diagnostic output intentionally avoids passwords, tokens and full player histories.
- Repeated errors are grouped and rate-limited to avoid disk/log floods.

## Performance expectations

The pilot avoids per-tick global scans. Counters and indexes are used for inventory/account lookups; inventories are small grids. The server is synchronous on SQLite, so queries must remain small. Measure on the actual Mapping Latam hardware and player count before setting capacity claims; the project does not promise a player count without evidence.

## Common problems

| Symptom | Check |
| --- | --- |
| Admin panel does not open | CAMI installed? Privilege `liferp.panel.view`? `liferp_privileges` console output. |
| Arrest rejected | `positions.maps[map].jail` configured? Police enabled? Target in range/alive? |
| Character menu does not appear | Database ready? `liferp_health`; check server console. |
| Purchase rejected | Bag full, offer disabled, item disabled, insufficient funds, arrested. |
| Item in recovery | Capacity shrink/map change; use admin maintenance to return it. |
| Equipment missing after reconnect | Item row location/equipment; `Inventory.SyncEquipment` runs on spawn. |
| Reload rejected | Module not declared reloadable, protected, pending inventory operation, protocol/schema mismatch. |
| Config publish conflict | Another revision became active; reload the panel and save a fresh draft. |
| Confiscated items stuck | Bag full on release; free space or admin-return them. |

## Distribution

`tools/package.ps1` creates a clean staging folder and a GMA when `gmad.exe` is found. It never publishes. Build and test a clean install before any Workshop update. Release tags should include API version, schema version, migrations, dependency versions and recovery notes.
