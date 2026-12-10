# Inventory

The inventory is a server-authoritative ownership and movement system, not a menu. A grid interface shows that state. Every item has one authoritative location; every mutation is validated on the server.

## Data model

| Record | Storage |
| --- | --- |
| Definition | Published configuration (`items`) |
| Instance | `liferp_items` row with stable id and definition id |
| Container | `liferp_containers` row with grid size and revision. Kinds: `bag`, `pocket`, `attached:<holderInstanceId>`, `confiscated`, plus any addon kind (see below) |
| Equipment | implicit container `equip_<characterId>`; each equipped item uses its instance id as its unique storage key |
| World representation | `liferp_item` entity linked to one instance id |
| Operation | `liferp_operations` for world/pickup transitions |
| Request | `liferp_requests` for idempotency |

Character ids and SteamID64 values are strings, never floating-point numbers. Money is stored as integers and is not part of the inventory.

## Locations

- `grid`: inside a carried container (bag, pocket, a worn holder's attached grid, an addon container) or the confiscated container, with `grid_x`, `grid_y`, effective `grid_w`, `grid_h`.
- `equipment`: equipped weapon instances, with no fixed category slots.
- `world`: represented by a `liferp_item` entity on the current map.
- `transit`: temporary state during a durable world transition.
- `recovery`: preserved but outside a grid after capacity overflow or a map change.

A row is never usable in two locations. The grid unique index prevents two items sharing a top-left cell; overlap is checked inside the transaction.

## Grid rules

- Each definition has `width`, `height`, `stackable` and `max_stack`.
- Effective instance size is snapshotted on creation; later definition edits do not reshape existing instances.
- Stacks merge only when definition and footprint match and the destination limit is not exceeded.
- `Move` supports full move, split (quantity), explicit coordinates or automatic placement, and optional rotation.
- Inventory capacity comes from the container rows. A capacity reduction moves overflowing items to recovery.
- Items move by dragging the whole footprint (a 2x2 medkit drags as one 2x2 ghost, anchored at the grabbed cell). The client shows a red/green validity preview over the full rectangle, moves optimistically, and resyncs from the server push (or a fresh snapshot on rejection). `R` rotates while dragging or in place. Releasing outside the inventory window drops the full stack in the world. Clicking empty space only deselects. Moves can cross containers (`containerId` in `inventory.move`); the server validates bounds and overlap in the target container.

## Operations

| Operation | Coordination |
| --- | --- |
| Move/stack | One SQL transaction + request row |
| Equip | SQL move to equipment, then the weapon adapter; on adapter failure the item returns to its original bag coordinates |
| Unequip | Strip the weapon, then SQL move to a free bag cell; no duplicate weapon can remain |
| Use | Consume quantity in SQL, then apply health |
| Sell | Economy validates value, takes the item and credits the account in one transaction |
| Purchase | Economy debits and Inventory delivers in one transaction; placement spills bag → worn containers → pocket, and only a full character aborts without debit |
| Pocket store | SWEP attack traces the aim vector with `MASK_ALL` (the player eye trace skips the debris collision group world items use) and picks the world item up into the pocket grid |
| Pocket take-out | SWEP secondary attack drops the most recently pocketed stack in front of the player |
| Confiscate (arrest) | Move bag and equipment items to the confiscated grid; overflow to recovery |
| Release | Move confiscated items back to the bag when space exists; otherwise remain confiscated |
| Drop | Durable intent → world entity → finalize; inventory row is in transit until finalization |
| Pickup | Durable intent → remove entity → place in bag or recovery → finalize |

World transitions write the target position and operation id before creating or removing an entity. A crash leaves an operation in `pending`; startup reconciliation re-creates the entity or completes the move. `liferp_requests` stores the final result so retrying the same request does not repeat effects.

## Death, arrest, disconnect and map changes

The current pilot policy:

- **Death**: bag, pocket, worn-container contents and equipped items are dropped into the world. Money and job stay. The pocket tool itself is intrinsic (it cannot be dropped and survives death and arrest; its contents do not). Confiscated items stay confiscated. If the global world-item capacity is full, excess items go to recovery and equipped weapons are removed; they are not kept as a free respawn loadout. Other failures leave the item stored/pending and notify its owner.
- **Arrest**: all carried (bag, pocket, worn containers) and equipped items are moved to the character's confiscated container. Weapons are stripped. Items are returned on release if the bag has space; overflow stays confiscated.
- **Disconnect**: bag/equipment rows persist. Weapon entities are removed on disconnect and re-created on the next character spawn.
- **Map change**: world items from the previous map move to recovery. They are not deleted. Recovery items require an administrator return.
- **Cleanup**: entities are rebuilt from authoritative world rows; stale entities are removed.
- **Reload**: Inventory refuses to reload while operations are pending or items are in transit.

`inventory.max_world_items` defaults to **256** live `liferp_item` entities (configurable from 16 to 1024). New manual drops at capacity return `world_limit` before writing an operation or removing inventory. Existing pending world operations wait for space and resume through reconciliation. Lowering the limit does not delete existing entities or instances. This limit does not replace prop limits or a hardware-specific capacity test.

## Containers, backpacks and the pocket

The bag is only one container. A snapshot carries a `containers` list (plus the legacy `bag`/`confiscated` fields) and the client renders one grid section per container: `Bag`, `Pocket`, each worn holder, and `Confiscated` (read-only) when it holds items.

- **Container items**: an item definition with `container_cols`/`container_rows` (both 0-12, both set or both 0) grants a grid while the item is equipped. The built-in `backpack` (2x2 worn, 8x6 grid) is the reference. Equipping a holder creates its `attached:<instanceId>` container (no weapon required); emptying is mandatory before unequip or drop — contents move to the bag first, or the operation refuses without moving anything. Death and confiscation take the contents along.
- **Pocket**: every character gets a pocket container (`inventory.pocket_cols`/`inventory.pocket_rows`, default 4x2) and the `pocket` item, a slot-2 SWEP (`liferp_pocket`, press `2`). With it out: left attack pockets the world item under the crosshair, right attack takes the most recently pocketed stack back out, `R` opens the inventory. The pocket item cannot be dropped, sold or confiscated; unequipping it does not hide the pocket grid in the inventory UI (a simplification: contents stay reachable from the panel).
- **External entities**: the pocket is allowlist-only. The admin panel's dedicated **Pocket & Entities** tab lists installed scripted-entity classes (server-provided) with search, shows which are pocketable/have definitions, and edits the full item definition for a class (name, category, description, model with live preview, bag width/height, container columns/rows, stackable + max stack, usable action + heal amount, weapon class/adapter, sellable + price, enabled, sort) into the config draft. Toggling a class pocketable writes `inventory.pocketable_entities` (default empty); pocketing a listed class converts that entity into the same-id item definition and consumes the entity, while unlisted classes (e.g. a bank) are never pocketed, moved or removed. Placing installed scripted entities through the spawn menu requires the `liferp.protection.bypass` privilege; regular players remain blocked from free SENT/SWEP spawning.
- **Addon containers**: trusted server modules can call `Core.Service("Inventory").CreateCharacterContainer(characterId, kind, cols, rows)` to give a character an extra grid (kind `^[a-z][a-z0-9_]*$`, one row per kind). It appears in snapshots and in the inventory UI automatically, and items move/use/drop/sell in it like in the bag.

## Equipment and weapons

The built-in adapter gives the SWEP, links `LifeRPInstanceId` to the instance and blocks common routes that would create a second usable copy (drop/pickup of linked weapons). The adapter contract is trusted server code:

Garry's Mod can hold only one weapon of a given class at a time. Different weapon classes can be equipped together without a fixed slot limit. Old saved `equip_slot` values remain readable but do not restrict equipment.

```lua
LifeRP.Inventory.RegisterWeaponAdapter("swep", {
    Equip = function(ply, item, definition) return weapon end,
    Unequip = function(ply, item, weapon) end,
})
```

Ammo, magazines and attachments are not persisted in this pilot. Job-granted tools are not inventory instances and are recomputed on spawn/job change.

## Security and failure boundaries

- Clients never choose item value, definition or owner.
- Item ids are validated and ownership is derived from the active character.
- The server rejects operations from dead, characterless or unauthorized players.
- Request ids are idempotent.
- Database failures abort and roll back; the server never reports a fake save.
- Missing definitions preserve instances instead of deleting them.
- Admin inspect/recover require CAMI privileges and are audited.

## Recovery tools

The administration panel can:

- Inspect an instance by id.
- Return an item to the owning character's bag (recovery/confiscated/world/equipment).
- Reconcile pending operations.
- View diagnostics and module health.

Repair/reconciliation actions require explicit confirmation. Confirmation freezes the reviewed request payload and is invalidated if its panel closes; server-side CAMI checks still run when the request arrives.

Run reconciliation after an induced failure, cleanup or abnormal restart before granting new items.

## Known pilot limitations

- Dragging with the real mouse, click-select, right-click menu, `R` rotate and drag-out-to-drop were verified live at 1280x600 in both the standalone window and the F4 tab; the mid-drag ghost itself was not captured in a still frame.
- Click selection is handled on mouse release: VGUI presses bubble to parent panels, and a press-time rebuild destroyed the pressed button before `DoClick` could fire (this broke click-select in the previous panel too).
- Selection/drag polling assumes normal human click durations; synthetic sub-frame clicks can be missed between `Think` polls.
- There is no player-to-player inventory trade UI; `Economy.Transfer` covers money only.
- Confiscation is per character, not a shared police locker.
- Recovery is manual.
- Weapon ammo is not persisted.
- No hunger, clothing, attachments or vehicle inventories.
- Prop protection ownership is runtime-only.
