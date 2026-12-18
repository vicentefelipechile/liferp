# Configuration

Operational configuration is typed data stored in SQLite as revisions. The in-game panel edits drafts; publication validates and activates them without restarting the process. Game state (balances, items, arrests) is **not** configuration and is never edited as JSON.

## Panel access

The panel is CAMI-gated.

- Console command: `liferp_admin`.
- F4 → Admin.

Privileges are registered with CAMI:

| Privilege | Default CAMI minimum | Purpose |
| --- | --- | --- |
| `liferp.panel.view` | admin | Open the panel and read health. |
| `liferp.config.view` | admin | Read configuration and history. |
| `liferp.config.edit` | admin | Save drafts. |
| `liferp.config.publish` | superadmin | Publish, discard and revert revisions. |
| `liferp.config.import` | superadmin | Import a JSON payload. |
| `liferp.module.reload` | superadmin | Reload a reloadable module. |
| `liferp.inventory.inspect` | admin | Inspect an item instance. |
| `liferp.inventory.repair` | superadmin | Return items and reconcile operations. |
| `liferp.economy.adjust` | superadmin | Adjust a balance with an audit entry. |
| `liferp.audit.view` | admin | Read the audit log. |
| `liferp.properties.manage` | admin | Release a property. |
| `liferp.protection.bypass` | admin | Bypass prop protection. |
| `liferp.sandbox.build` | admin | Build without a builder job. |
| `liferp.jobs.assign` | admin | Assign a job to another player. |
| `liferp.police.manage` | admin | Police actions without a police job / offline release. |

CAMI and the chosen admin mod own assignment. LifeRP does not ship a separate grant screen. If CAMI is missing, the fallback uses GMod's admin groups (`IsAdmin`, `IsSuperAdmin`).

## Publication flow

1. Open the panel. The active revision and your saved draft are loaded.
2. Choose **Simple** for module-defined presets, or **Advanced** for precise controls and catalog forms.
3. **Save draft** validates types, ranges, references, installed native/scripted weapon classes and models.
4. **Publish** requires the draft's base revision to still be active. A stale draft is rejected with a conflict.
5. The server stores a pending revision, applies domain changes, then marks it active and supersedes the old one.
6. If application fails, the previous active revision remains and the failed revision is marked failed.
7. Clients receive only the public subset.

Revisions are immutable. **Revert** creates a new revision from an older payload; it does not undo money, salaries, purchases or arrests that already happened.

## Timing of changes

| Change | Applies |
| --- | --- |
| Server name, MOTD, currency, chat limits | Immediately on publish / next UI refresh |
| Prices, offers, door prices | Next purchase |
| Salaries, intervals | Next salary cycle |
| Job removal | Rejected while characters occupy the job |
| Job slot reductions | New joins blocked; current occupants remain |
| Item removal | New purchases blocked; existing instances are preserved |
| Bag/confiscated grid size | Immediately; overflow moves to recovery, never deleted |
| Permission changes | CAMI is authoritative; every admin action rechecks |
| Map positions | Immediately for the current map |

## Fields

The shared schema in `gamemodes/liferp/gamemode/shared/schema/` is the source of field descriptions, limits, defaults, public visibility and apply timing (`entries.lua`, `defaults.lua`, `validation.lua`, `catalog_validation.lua`, `public.lua`, initialized by `context.lua`). The main groups:

- `general`: name, MOTD, default job, character slots, starting money, death drop, arrest confiscation, character switch cooldown.
- `players`: respawn delay, idle threshold.
- `inventory`: bag grid, confiscated grid, pickup/drop range.
- `inventory.max_world_items`: global limit of live LifeRP world items, default 256 (16–1024). Manual drops reject before mutation at capacity; death overflow moves to recovery.
- `economy`: max balance, sell percentage, salary toggle/interval/AFK/arrest rules, currency.
- `properties`: enable, default door price, doors per account, access entries.
- `police`: enable, arrest duration, range.
- `protection`: enable, prop limit, damage, physgun, allowed tools.
- `chat`: rate window/count, max length, local IC/emote radius, channels.
- Composite catalogs: `jobs`, `items`, `offers`, `doors.overrides`, `positions.maps`.

Settings use compact label/control rows. Descriptions are tooltips; internal keys, type names and default-value paragraphs are not displayed. Settings and modules use collapsible categories, with expansion state saved on the client.

Simple mode only offers defined presets and choices. Advanced mode exposes integer inputs or sliders according to each definition's `editor.control`, plus text/list controls when needed. `editor.presets` contains label/value pairs owned by the schema definition. Switching modes preserves the draft; a value outside the presets displays **Personalizado** instead of being reset.

Advanced → Catalog provides typed add/edit/remove forms for jobs, items, offers, door prices and map locations. Identifiers of existing records are fixed. Forms validate references before changing the draft, and removal requires confirmation.

For map locations, select spawn/jail/release and choose **Use my position**. `config.capturePosition` requires `liferp.config.edit` and a living player; the server supplies coordinates and direction. Door prices can use **Use looked-at door**, backed by the existing server door-info action. Both workflows only edit the draft: save and publish afterward.

Old revisions retain their model paths when defaults change. Replace invalid paths before saving/publishing (the default medkit is `models/items/healthkit.mdl`). Existing items with missing models use a visible cardboard-box fallback instead of being deleted.

## Jobs format

```json
[
  {
    "id": "police",
    "name": "Police Officer",
    "description": "Keeps the peace and can arrest.",
    "salary": 65,
    "max": 4,
    "color": [70, 110, 220],
    "capabilities": ["police.arrest"],
    "sort": 20
  }
]
```

Known job capabilities: `police.arrest`, `players.heal`, `sandbox.build`. `max = 0` means unlimited. Removing a job that has characters assigned is rejected until those characters are reassigned.

## Items format

```json
{
  "id": "pistol",
  "name": "Pistol",
  "category": "Weapons",
  "description": "A licensed sidearm.",
  "model": "models/weapons/w_pistol.mdl",
  "width": 2,
  "height": 1,
  "stackable": false,
  "max_stack": 1,
  "weapon_class": "weapon_pistol",
  "adapter": "swep",
  "usable": "none",
  "use_health": 0,
  "sell_price": 400,
  "sellable": true,
  "enabled": true,
  "sort": 40
}
```

Grid dimensions are snapshotted on each item instance, so later resizing a definition does not invalidate existing placements. Removing a definition preserves existing instances; they become “Unknown item” until restored by an administrator.

Weapon classes must be installed and registered through a weapon adapter. The built-in `swep` adapter is registered by Inventory. Ammo and attachments are not persisted in the pilot.

## Offers format

```json
{ "id": "offer_pistol", "item_id": "pistol", "price": 850, "quantity": 1, "enabled": true, "sort": 40 }
```

Enabled offers cannot reference disabled items. Prices are revalidated on every purchase.

## Positions format

`positions.maps` is keyed by map name:

```json
{
  "rp_downtown_tits_v2": {
    "spawn":   { "pos": [ -1200, 400, 60 ], "ang": [ 0, 90, 0 ] },
    "jail":    { "pos": [ 800, -200, 60 ], "ang": [ 0, 180, 0 ] },
    "release": { "pos": [ 780, -260, 60 ], "ang": [ 0, 180, 0 ] }
  }
}
```

Each entry requires finite `pos.x`, `pos.y`, `pos.z`; `ang` is optional with `p`, `y`, `r`. A map with no jail position rejects arrests; configure it before police gameplay.

## Door overrides

`doors.overrides` maps a map name to stable door keys:

```json
{
  "rp_downtown_tits_v2": {
    "a1b2c3d4e5f60718293a4b5c": 750
  }
}
```

Use `/doorinfo` while looking at a door to obtain its key. Doors without an override use `properties.default_price`.

## Import and export

- **Export** writes `data/liferp/config_export_<revision>.json` on the client with `{ schemaVersion = <current schema version>, payload = <configuration> }`.
- **Import** selects a saved export from the client's `data/liferp` directory, rejects an unknown `schemaVersion` (and a missing/non-table payload), unwraps a valid envelope, sends the payload to the server, and saves it as a draft only after schema and domain validation. Raw legacy payload files without an envelope are still accepted. Administrators do not paste or edit serialized documents.
- Imported data never executes Lua, SQL, shell commands or file paths.

## Safety rules

- Never edit SQLite tables directly as a normal workflow; use the maintenance tools.
- A draft is not active until published.
- A revision that fails validation never replaces the active one.
- Reducing bag capacity moves overflow to recovery; reducing it never deletes items.
- Imported configuration is untrusted data.
