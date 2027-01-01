# Public API and configuration

Single reference for the public Lua API, the client→server actions, and the
operational configuration schema. Counted against the tree on 2026-12-18:
154 facade names, 125 actions, 27 chat commands. `AGENTS.md` governs how
code is written; `ROADMAP.md` governs product state and evidence. This file
only describes contracts as implemented.

The public namespace is `LifeRP.<Module>.<Function>`. Server functions are
called by trusted server Lua, never directly by clients; clients request
explicit network actions through `LifeRP.Core.Request`.
Facade exceptions (hand-built tables, not `Api` delegates): `LifeRP.UI`
(client presentation table in `client/ui.lua`; the generated facade is
`LifeRP.Ui`), `LifeRP.HUDStyles` (`client/hud_styles.lua`), `LifeRP.Enums`,
`LifeRP.Privileges`, `LifeRP.ConfigSchema`.

## Results

Business operations return:

```lua
{ ok = true, data = ... }
{ ok = false, error = { code = "machine_code", message = "Human text", fields = { ... } } }
```

Do not mix a raw return and a result in the same function. Functions marked
**Raw** below were declared with `RawApi` and intentionally return raw values
(`Get`, `Can`, `GetDefinition`, ...). If the module is down, raw functions
return `nil` and operation functions return `module_unavailable`.

Mutating client-facing operations accept a `requestId` matching
`^[%w%-%_%.]+$` (8–64 characters). Repeating the same request id returns the
stored result and does not repeat effects.

## LifeRP.Core

Shared infrastructure. `LifeRP.Core.Console` is the server-console actor
sentinel used by admin APIs. Constants: `VERSION`, `API_VERSION`, `PROTOCOL`.

| Function | Realm | Notes |
| --- | --- | --- |
| `Extend(name)` / `Module(id, spec)` / `RegisterModule` | both | Declares handles/modules (see ARCHITECTURE). `Module` is the legacy single-file contract, kept for addons. |
| `Boot()` | both | Starts registered modules. Called by the gamemode bootstrap. |
| `StopAll()` | server | Stops every running module. |
| `IsGameplayReady()` | server | Raw boolean: required Storage/Config/Players/Inventory/Economy modules are running and Storage is ready. |
| `GetHealth(actor)` | server | Requires CAMI `liferp.panel.view`. |
| `PrintHealth()` | server | Console version of the health report. |
| `GetRecord(moduleId)` | both | Module diagnostics. |
| `ReloadModule(actor, moduleId)` | server | Requires `liferp.module.reload`. |
| `Request(action, payload, callback)` | client | Correlated request; callback receives a result. |
| `On(action, callback)` | client | Subscribe to a server push; returns an unsubscribe function. |
| `RegisterAction` / `RegisterPushHandler` | both | Low-level registration used by handles. |
| `GetCommands()` / `GetCommand(name)` | server | Registered chat-command catalog. |
| `Notify(ply, message, kind)` | server | Raw. Targeted toast. |
| `Push(ply, action, data)` / `PushAll(action, data, predicate)` | server | Targeted pushes only for private state. |
| `OpenMenu(ply, menu, data)` | server | Requests a client UI view. |
| `Service(moduleId)` | server | Trusted in-process service table; not exposed to clients. |
| `Log(...)` | server | Tagged module log line. |

### Adding actions and commands

Inside a module lifecycle:

```lua
ctx.Action("example.do", function(ply, data)
    -- Return a result synchronously, or return a function(done) for deferred work.
    return { ok = true, data = true }
end, { rate = { max = 4, window = 10 } })

ctx.Command("example", "Help text.", function(ply, args, raw) ... end)
```

Requests are rejected with `server_unavailable` while required persistence
gameplay services are unavailable. Health data includes `gameplayReady`;
console health/reload commands remain available for maintenance. A
confirmation dialog is only a UI safeguard, never authorization.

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

## LifeRP.Storage

Server-only SQLite access. Trusted server code only; never exposed to
clients. Raw: `Ready`, `SchemaVersion`, `Now`, `Escape`, `JsonEncode`,
`JsonDecode`, `GenerateId`.

| Function | Notes |
| --- | --- |
| `Query(sql, params)` / `Execute(sql, params)` | Checked queries; `false` result means SQL failure. |
| `Row(sql, params)` / `Scalar(sql, params)` | First-row / first-column helpers. |
| `Transaction(fn)` | Checked `BEGIN IMMEDIATE`/`COMMIT`/`ROLLBACK` around `fn`. |

## LifeRP.Config

| Function | Realm | Notes |
| --- | --- | --- |
| `Get(key)` | server | Raw. Reads the active configuration by dotted key. Tables are copied. |
| `GetAll()` | server | Raw. Full active payload copy. Trusted server code only. |
| `GetPublic()` | server | Raw. Public subset sent to clients. |
| `GetRevision()` | server | Raw. Active revision number. |
| `Sync(actor)` | server | Raw. Re-pushes public config to the client. |
| `Validate(payload)` | server | Schema and domain validation; no persistence. |
| `SaveDraft(actor, payload, baseRevision)` | server | Requires `liferp.config.edit`. |
| `Publish(actor, draftId, expectedRevision)` | server | Requires `liferp.config.publish`. |
| `Revert(actor, revisionId, expectedRevision)` | server | Creates a new revision from an old payload. |
| `History(actor, limit)` | server | Requires `liferp.config.view`. Includes per-field changes. |
| `GetDraft(actor)` | server | Own draft. |
| `OnChange(ownerId, fn)` | server | Raw. Trusted module listener; replaces/removes by owner. |
| Client cache: `Get`, `GetPublic`, `GetRevision`, `OnChange` | client | Raw. Read-only public values. |

## LifeRP.Admin

The permission backend is CAMI. `Can` is synchronous and is intended for
hooks where an immediate decision is required. `Check` is asynchronous and
is required for admin network actions. Raw: `Can`, `Check`, `CheckSet`.

| Function | Notes |
| --- | --- |
| `Can(actor, privilege)` | Immediate boolean; if CAMI cannot answer synchronously, returns `false`. |
| `Check(actor, privilege, callback)` | Async-capable CAMI query. |
| `CheckSet(actor, callback)` | Map of every registered privilege. |
| `Audit(actor, action, target, details)` | Writes `liferp_audit`. |
| `RecentAudit(actor, limit)` | Requires `liferp.audit.view` (sync). |

Privileges are listed under [Configuration](#privileges) below.

## LifeRP.Players

| Function | Notes |
| --- | --- |
| `ListCharacters(actor)` | Own characters. |
| `CreateCharacter(actor, name)` | Character slots; starting account and containers are created atomically. |
| `SelectCharacter(actor, characterId)` | Ownership, cooldown, arrest and death checks; spawns. |
| `GetActiveCharacter(actor)` | Raw. Character id or `nil`. |
| `HasCapability(actor, capability)` | Raw. Job capability; `sandbox.build` resolves through the common construction rule (active, living, non-arrested character), not a job capability. |
| `Heal(actor, target)` | Medical job, range and cooldown checks. |
| `GetMapPosition(key)` | Raw. `spawn`, `jail` or `release` for the current map. |
| `SendState(actor)` | Raw. Pushes character state. |

## LifeRP.Inventory

| Function | Notes |
| --- | --- |
| `Move(actor, request)` | Grid move/split. `{requestId,itemId,x?,y?,quantity?,rotate?}`. |
| `Stack(actor, itemId, requestId)` | Merge compatible stacks. |
| `Equip(actor, itemId, requestId)` | Weapon class and adapter checks; no fixed equipment slots. |
| `Unequip(actor, itemId, requestId)` | Returns to the bag when there is space. |
| `Use(actor, itemId, requestId)` | Currently `heal` items. Restricted goods are rejected. |
| `Drop(actor, itemId, quantity, requestId)` | Durable world drop. |
| `Snapshot(actor)` | Owner-only bag, pocket, worn-holder, equipment, confiscated and recovery view. |
| `GetDefinition(itemTypeId)` | Raw. Definition copy or `nil`. |
| `RegisterWeaponAdapter(adapterId, contract)` | Trusted code only; requires `Equip` and `Unequip`. |
| `ValidateConfig(payload)` | Installed weapon class and adapter checks. |
| `Inspect(actor, instanceId)` | Requires `liferp.inventory.inspect`. |
| `Recover(actor, instanceId)` | Requires `liferp.inventory.repair`. |
| `SyncEquipment(actor)` | Reconciles equipped items with SWEP entities. |

Weapon adapter contract:

```lua
LifeRP.Inventory.RegisterWeaponAdapter("swep", {
    Equip = function(ply, item, definition) return weaponEntity end,
    Unequip = function(ply, item, weaponEntity) end,
})
```

The returned entity must be valid. The adapter is trusted server code, never a client-supplied script.

Pocketed world entities keep `NetworkVar` and `SetNW*` values on the item and get them back when placed again. `SetNW2` is ignored.

Internal services other domains use (via `ctx.Service("inventory")`):
`CreateCharacterContainer`, `DeliverPurchase`, `TakeFromBag`, `HoldItem`,
`DeliverHeldItem`, `TradeItemSnapshot`, `CountItem`, `ConsumeItem`,
`HasItems`, `CanDeliver`, `ReturnToRecovery`. Not network endpoints.

## LifeRP.Economy

Money is integer currency in two per-character balances: `balance` (cash)
and `bank`. Every movement writes a `liferp_ledger` row and is idempotent
per `requestId`. Raw: `SendState` only.

Core:

| Function | Notes |
| --- | --- |
| `GetBalance(actor)` | Own cash/bank balances and currency. |
| `GetBalances(characterId)` | Both balances for any character (trusted server code). |
| `Transfer(actor, request)` | `{requestId,toCharacterId,amount,reason}`; atomic cash transfer. |
| `Purchase(actor, offerId, requestId, categoryId?)` | Validates current offer and category, debits the inherited price and delivers in one transaction. Restricted goods rejected. Price changes apply to later purchases only. |
| `Sell(actor, itemId, quantity, requestId)` | Bag item, current sell value. Restricted goods rejected. |
| `AdminAdjust(actor, characterId, delta, reason, requestId)` | Requires `liferp.economy.adjust`. |
| `Reconcile(characterId)` | Recomputes balances from the ledger; returns `balanced`. |
| `ValidateConfig(payload)` | Domain checks. |
| `SendState(actor)` | Raw. Pushes balances. |

Bank (headless server API; no world terminal, entity or chat command):

| Function | Notes |
| --- | --- |
| `Deposit(actor, amount, requestId)` | Cash → bank; callable by server addons or the `economy.deposit` request. |
| `Withdraw(actor, amount, requestId)` | Bank → cash; callable by server addons or the `economy.withdraw` request. |
| `BankTransfer(actor, request)` | `{requestId,toCharacterId,amount,reason}`; atomic bank-to-bank transfer with ledger and idempotent receipt. |
| `BankCredit(actor, characterId, amount, reason, requestId)` | Server addon/system credit into a character's bank balance; writes ledger and request receipt. |
| `BankDebit(actor, characterId, amount, reason, requestId)` | Server addon/system debit from a character's bank balance; fails on insufficient bank funds. |
| `BankHistory(actor, limit)` | Signed bank entries (deposit, withdraw, transfer, credit, debit) with counterparty, resulting cash/bank and ledger id. |

Death penalty (cash only, never bank; arrest alone never charges):

| Function | Notes |
| --- | --- |
| `ComputeDeathPenalty(cash)` | Pure quote from `economy.death_penalty_*` config. |
| `DeathPenaltyQuote(actor)` | Quote for the active character. |
| `ApplyDeathPenalty(actor, eventId)` | Idempotent per death event; returns the stored receipt on replay. |

Direct payments (quote → confirm, 30 s expiry, `economy.direct_pay_range`):

| Function | Notes |
| --- | --- |
| `DirectPayment(actor, request)` | One-shot nearby transfer. |
| `PayTargets(actor)` | Nearby payable characters. |
| `PayQuote(actor, targetId, amount, source)` / `PayConfirm(actor, quoteId, requestId)` / `PayCancel(actor, quoteId)` | Two-step flow; revalidates distance, identity and funds. |

Secure trade (sessions in memory, atomic settlement; `economy.trade_range`):

| Function | Notes |
| --- | --- |
| `TradeCreate(actor, targetId, requestId)` | Opens a session between two nearby characters. |
| `TradeGet(actor, tradeId)` | Session view for one participant. |
| `TradeOffer(actor, tradeId, offer, requestId)` | Cash/items offer; any change resets both acceptances. |
| `TradeAccept(actor, tradeId, requestId)` | Accepts the current offer revision. |
| `TradeConfirm(actor, tradeId, requestId)` | Revalidates both sides, then settles items + net cash in one transaction. |
| `TradeCancel(actor, tradeId, requestId)` | Closes the session without effects. |

Contracts (persisted escrow in `liferp_meta`; conditions `collect`,
`sell`, `deliver`; deadline expiry refunds the creator, never pays the executor):

| Function | Notes |
| --- | --- |
| `ContractCreate(actor, spec, requestId)` | Reserves the reward from the creator's cash into escrow. |
| `ContractList(actor)` | Visible contracts and states. |
| `ContractAccept(actor, contractId, requestId)` | Single acceptor; a second accept returns `contract_taken`. |
| `ContractCancel(actor, contractId, requestId)` | Creator only, before acceptance. |
| `ContractDeliver(actor, contractId, itemId, requestId)` | `deliver` condition: verified handover near the creator. |

Crafting (stations, recipes and sessions persisted per map):

| Function | Notes |
| --- | --- |
| `RecipeList(actor)` / `SaveRecipe(actor, recipe, requestId)` / `RemoveRecipe(actor, recipeId, requestId)` | Recipe catalog; references validated. |
| `PlaceCraftStation(actor, spec, requestId)` / `RemoveCraftStation(actor, stationId, requestId)` | Admin placement (audited). |
| `CraftStart(actor, recipeId, stationId, requestId)` | Consumes ingredients, snapshots the recipe into a persisted session. |
| `CraftStatus(actor)` | Active session state (pauses out of range). |
| `CraftClaim(actor, requestId)` | Claims a finished output once; `inventory_full` keeps it claimable. |

Player shops (persisted per map; managing requires the `trader` job):

| Function | Notes |
| --- | --- |
| `ShopList(actor)` | Open shops and own stock. |
| `ShopDeposit(actor, itemId, quantity, price, requestId)` | Moves bag stock into the shop. Restricted goods rejected. |
| `ShopSetPrice(actor, itemId, price, requestId)` | Unit price. |
| `ShopOpen(actor, requestId)` / `ShopClose(actor, requestId)` | Opening state; disconnect and module restart close shops, stock preserved. |
| `ShopWithdraw(actor, itemId, quantity, requestId)` | Returns remaining stock to the bag. |
| `ShopBuy(actor, sellerId, itemId, quantity, requestId)` | Atomic debit/credit/delivery with receipt. |

Collection nodes and buyers (persisted per map, admin-placed, audited):

| Function | Notes |
| --- | --- |
| `SellToBuyer(actor, buyerId, itemId, quantity, requestId)` | Sells accepted goods at a buyer point in range. |
| Collection: list/start/finish/cancel via actions below | Timed gathering with stock, duration and refill; finish is idempotent per request. |

Restricted goods and clandestine points:

| Function | Notes |
| --- | --- |
| `SaveRestrictedGood(actor, spec, requestId)` / `RemoveRestrictedGood(actor, itemId, requestId)` | Configures price and job requirements. |
| `PlaceClandestinePoint(actor, name, requestId)` / `RemoveClandestinePoint(actor, pointId, requestId)` | World sale point (audited). |
| `ClandestineInfo(actor)` | Goods, prices and requirements at nearby points. |
| `ClandestineSell(actor, pointId, itemId, quantity, requestId)` | Sells restricted stock for cash with ledger, receipt and audit. Custody-held items are rejected everywhere (`item_in_custody` / `item_unavailable`). |

Service terminals (world entities opening work panels: pay, trade,
contracts, market):

| Function | Notes |
| --- | --- |
| `PlaceServiceTerminal(actor, kind, name, requestId)` / `RemoveServiceTerminal(actor, terminalId, requestId)` | Admin placement (audited). |

Internal services other domains use (via `ctx.Service("economy")`):
`CreateCharacterAccount`, `PaySalary`, `Debit`, `Credit`, `AdminAdjust`,
`GetBalance`. Not network endpoints.

## LifeRP.Catalog

Catalog framework with one module per category: `catalog.entity`, `catalog.shipment`, `catalog.ammo`, `catalog.vehicle`. Each category owns its config list under `catalog.<id>.items`, item schema, validation, normalization, purchase delivery and F4/admin presentation. Adding a category requires only a new module under `shared/catalog/`; the base, admin, F4, purchase flow and validation discover it automatically.

Raw functions: `Categories`, `Category`, `CategoryEnabled`, `Items`, `ItemIndex`, `FindItem`, `ItemsFromPayload`, `ItemsForCategory`, `NewItem`, `DefaultItems`, `DefaultItem`, `NeedsBagSpace`, `WeaponClass`, `Adapter`, `IsWeaponBatch`, `CanUseItem`, `CanStorePlacedEntity`, `ArmorValue`.

| Function | Notes |
| --- | --- |
| `RegisterItem(actor, categoryId, definition)` | Adds one item to a category by publishing a new config revision. Requires `liferp.config.publish`; returns `{ item, categoryId, registered, revision }` (`registered=false` when the id already exists). |
| `RegisterItems(actor, categoryId, definitions)` | Adds a batch of items in one published revision. Returns `{ items, categoryId, registered, count, revision }`. |
| `ValidateConfig(payload)` | Server checks for models, adapters and weapon classes through the category validators. |

Network action: `catalog.items` (`{ categoryId }`) returns the shop rows for an enabled category. Donation jar direct placement is registered as a purchase interceptor by its owning feature, not by the catalog base.

## LifeRP.Categories

Job categories only: grouping, visibility and access criteria for jobs. Configured in `categories` and edited from Admin → Catalog → Job Categories. Empty job, rank or playtime lists mean no restriction.

| Function | Notes |
| --- | --- |
| `List()` / `Get(categoryId)` | Raw copies of configured job categories. |
| `CanAccess(category, context)` | Raw. `context` is `{ jobId, rank, playtimeMinutes }`. |
| `IsVisible(kind, memberId, context)` | Raw. `kind` is `job`; uncategorized jobs stay visible; categorized jobs need one accessible category. |
| `CanTakeJob(actor, jobId)` | Raw. Self-service job assignment uses this; staff assignment of another player does not. |
| `JobsCatalog(actor)` | Player-visible grouped job list. Hidden categories are omitted. |

Network action: `categories.jobs`. Playtime is stored per Steam account.

## LifeRP.Jobs

| Function | Notes |
| --- | --- |
| `Assign(actor, playerId, jobId)` | Self-service; assigning another player requires `liferp.jobs.assign`. Validates requirements, slots (inside a transaction) and swaps job tools/accesses on both entry and exit. |
| `ValidateConfig(payload)` | Rejects removing occupied jobs. |
| `GetJob(jobId)` / `GetJobs()` | Raw. Definitions from the active revision. |
| `RegisterJob(actor, definition)` | Creates a job by publishing a new config revision. Requires `liferp.config.publish`; returns `{ job, registered, revision }` (`registered=false` when the id already exists). |
| `SendState(actor)` | Raw. Pushes current job. |

## LifeRP.Properties

| Function | Notes |
| --- | --- |
| `Quote(actor)` | Price, resale value, rental quote and recipient for the looked-at door group. |
| `Purchase(actor, requestId)` | Buys the looked-at door group: paid by the active character, owned by the account, one charge per group. |
| `Sell(actor, requestId)` | Sells the group at the resale percent; clears locks and prior access. |
| `Rent(actor, duration, requestId)` | Prepaid rental without automatic debt; expiry clears rows, access and storage. |
| `StorageList(actor)` / `StorageDeposit(actor, itemId, requestId)` / `StorageWithdraw(actor, itemId, requestId)` | Per-instance property storage with depositor tracking; expiry/release returns items to each depositor's recovery exactly once. |
| `ToggleLock(actor, requestId)` | Owner only. |
| `GrantAccess(actor, targetPly, requestId)` / `RevokeAccess(actor, targetPly, requestId)` | Account access list, owner only. |
| `List(actor)` | Raw. Doors owned by the account. |
| `GetDoorInfo(actor)` | Door key, price, owner state. |
| `Release(actor, propertyId)` | Requires `liferp.properties.manage`. |
| `SendState(actor)` | Raw. Pushes the owned-door list. |

Spatial zones are edited through the `zones.*` actions (draft per map,
publish replaces the active set atomically); internally the category
`Shared` exposes `ZonesActive(map)` to Protection. Property zones link to
door groups; exclusion zones (`spawn`, `jail`) deny construction.

## LifeRP.Protection

| Function | Notes |
| --- | --- |
| `CanInteract(actor, ent)` | Raw. Runtime move/physgun ownership check. |
| `CanUse(actor, ent)` | Raw. Use (`+use`) check. Open by default; chairs and vehicles are never blocked. |
| `GetOwner(ent)` | Raw. Runtime owner record. |
| `KindOf(ent)` | Raw. `prop`, `entity`, `vehicle` or `chair`. |
| `Cleanup(actor, targetSteamID)` | Requires `liferp.protection.bypass`; removes tracked props. |
| `SendState(actor)` | Raw. Props and limit for the HUD. |

Moderation inspection and the construction verdict (exterior / exclusion /
property / owner / authorized / arrested) are internal `Shared` services,
exposed to staff through the `admin.protectionInspect` /
`admin.protectionCleanup` actions below.

Prop ownership is runtime-only; it is not persisted across restarts.
Construction is a common rule, not a job capability: any active, living,
non-arrested character may build in the exterior and in properties they own
or are authorized for; protected exclusions deny everyone. Staff bypass is
the separate `liferp.protection.bypass` privilege.

Ownership covers props, entities, vehicles (including LVS, simfphys and
similar) and chairs. Each kind, sharing mode, freeze-on-drop, prop-kill
guard and vehicle run-over rule is a separate `protection.*` config flag.
World objects default to superadmin groups; other-owner access can use
CAMI privileges and ULX/ULib groups. Players share with `/shareprops` and
`/shareprop`. Disconnect cleanup grace is capped at 300 seconds.
DarkRP addons can call `ent:Getowning_ent()` and the CPPI owner helpers.

## LifeRP.Dimensions

Server-only overlay worlds on the same map. Dimension `0` is the main
dimension and cannot be destroyed. Only definitions (id and label) persist
in Storage; player and entity assignments are runtime-only and reset to the
main dimension on restart. Unassigned players and entities belong to the
main dimension.

| Function | Notes |
| --- | --- |
| `Create(label)` | Allocates the next integer id, persists the definition and returns `{ ok = true, data = id }`. Label is optional (max 48 visible characters). |
| `Destroy(id)` | Removes the definition. Players and registered entities inside are moved back to the main dimension, never deleted. |
| `SetPlayer(ply, id)` | Moves a player; reapplies per-player transmit state for everyone. This is the only way anyone changes dimension — there is no client action. |
| `SetEntity(ent, id)` | Assigns an entity (players route to `SetPlayer`). The world entity cannot be assigned. |
| `GetPlayer(ply)` / `GetEntity(ent)` | Raw dimension id (`0` when unassigned, `nil` for invalid entities). |
| `SameDimension(a, b)` | Raw boolean; `true` while dimensions are disabled. |
| `PlayersIn(id)` / `EntitiesIn(id)` | Raw lists. `EntitiesIn` only returns explicitly assigned entities. |
| `List()` | Raw sorted definitions including the main dimension. |

Props spawned through Protection inherit the creator's dimension
automatically. Entities created directly by trusted server code default to
the main dimension unless `SetEntity` is called.

Isolation covers transmit visibility, collision, damage through
`EntityTakeDamage`, physgun/gravgun/tools/use gates, local chat and voice.
It does not cover third-party code that does not cooperate: weapon traces,
NPC senses (targets are cleared periodically, best effort only), sound
propagation, and LifeRP systems outside Protection/Chat (world items,
economy terminals, police, properties) are not dimension-aware in this
version.

Configuration: `dimensions.enabled` (kill switch; assignments are kept but
ignored while off) and `dimensions.max_dimensions` (`0` means unlimited;
default 64).

## LifeRP.Police

| Function | Notes |
| --- | --- |
| `Arrest(actor, targetPly, reason, requestId)` | Police capability, range and jail position checks. |
| `Release(actor, targetPly, reason, requestId)` | Police capability. |
| `ReleaseCharacter(actor, characterId, reason, requestId)` | Offline/admin release path. |
| `GetActiveRecord(characterId)` | Raw. Sanitized active record. |
| `SendState(actor)` | Raw. Arrested flag, reason and expiry. |

## LifeRP.Chat

| Function | Notes |
| --- | --- |
| `Send(actor, channel, text)` | `ic`, `ooc`, `me` or `ano`; channel enabled; IC/emotes require a character and use `chat.local_radius`; OOC and anonymous chat are global. Anonymous messages show the name Anonymous to clients; the server log records the sender. |
| `SendSystem(actor, text)` | Raw. Notification helper. |

## LifeRP.Weapons

Live weapon balance: per-class multiplier tweaks applied immediately (separate from published
config revisions) plus hourly usage tracking. Admins manage both from the spawnmenu LifeRP tab
(Admin → Weapon balance); every action requires the
`liferp.weapons.manage` privilege and writes are audited. Turning the module off restores every
weapon to its original captured values and stops tracking; tweaks are always derived from the
captured originals, so repeated applies never compound. Fields the weapon class does not expose
(TFA `RPM`/`KickUp`…, standard SWEP `Delay`/`Cone`…) are reported as unsupported instead of being
silently ignored; damage scaling is universal. The editor also sets the primary and secondary
ammo types per weapon class (validated against the server ammo list), and every weapon icon in
the spawnmenu offers an "Editar arma" entry that opens the panel with that weapon selected.

| Function | Notes |
| --- | --- |
| `GetTweak(weaponClass)` | Raw. Storage-shaped tweak table for the class, or `nil` when untouched. |
| `ApplyToWeapon(weaponEntity)` | Raw. Reapplies the class tweak (or originals while disabled) to one live weapon instance. Returns whether the instance was updated. |
| `IsEnabled()` | Raw. Whether tweaks and tracking are active. |

Network actions: `weapons.snapshot`, `weapons.apply`, `weapons.reset`, `weapons.recapture`,
`weapons.settings`, `weapons.usage` (`days` 1/7/30/0), `weapons.resetUsage`.

## LifeRP.UI

Client-only presentation API: `Open(menu, data)`, `Notify(message, kind)`,
`Refresh()` — all Raw. UI has no authority over money, permissions or items.

Public extension registries:

| Function | Notes |
| --- | --- |
| `RegisterWorkPanel(kind, spec)` | `spec = { title = "...", build = function(scroll, data) end }` (or pass the builder function directly). Registers a panel opened by `Core.OpenMenu(ply, kind, data)`. `scroll` is a `LifeRP.Scroll`; fill it with Dock children or `UI.FillScroll(scroll)`. Returns `true` or `false, error`. |
| `IsWorkPanel(kind)` | Raw boolean check used by the `ui.open` dispatcher. |
| `RegisterMenu(id, openFn)` | Registers a custom full-screen menu opened by `Core.OpenMenu(ply, id, data)` or `UI.Open(id, data)`. `openFn(data)` runs only on the client. |

Client layout helpers (same dark theme): `UI.Frame`, `UI.Button`,
`UI.Label`, `UI.TextEntry`, `UI.Scroll`, `UI.Tabs`, `UI.Card`,
`UI.FillScroll`, `UI.Toolbar`, `UI.Heading`, `UI.Empty`, `UI.ItemRow`,
`UI.Spacing`. Addons may `vgui.Create("LifeRP.Card")` and the other
registered classes. F4 tabs stay Jobs/Shop/Properties/Character/Help/Admin.

## LifeRP.HudStyles

Client-only HUD style registry (`client/hud_styles.lua`, hand-built table
`LifeRP.HUDStyles` plus facade). All Raw: `Register(id, spec)`, `Get(id)`,
`List()`. Built-ins: neutral, synthwave, tactical, arctic; selected per
client with `liferp_hud_style <id>`, unknown ids fall back to neutral.

## LifeRP.Extensions

Addon-facing helpers, loaded before `Core.Boot()`. Addon scripts live in any
normal Garry's Mod addon under
`lua/liferp_addons/<extension>/{shared,server,client}/` (or flat
`shared.lua`, `server.lua`, `client.lua`).

| Function | Notes |
| --- | --- |
| `Module(id, spec)` / `RegisterModule(id, spec)` | Same contract as `Core.Module`; modules registered before `Core.Boot()` start with the normal dependency order. |
| `Action(name, handler, options)` / `RegisterAction(...)` | Registers a persistent network action callable with `Core.Request`. Returns the action entry or raises on duplicate/invalid name. |
| `Command(name, help, handler, options)` / `RegisterCommand(...)` | Registers a chat command handler. |
| `Ready(fn)` / `OnReady(fn)` | Runs `fn` immediately if the core already booted, otherwise after all modules start. |

## Enumerations

`LifeRP.Enums.Define(name, values)` is the shared registry mechanism; each
domain defines its own enumerations in its owner file (Core: module status,
resource kind, network message, notify kind; payments: payment status and
money source; terminals: terminal kind; inventory world/repair: operation
kind and repair target; schema validation: field kinds; admin panel: admin
mode). Cross-realm enumerations used by both client and server (realm,
inventory location, container kind, item use, operation/police status, chat
channel, config revision status, shop/contract/trade/craft status, zone
kind/role, position kind, privileges) stay in `shared/base/enums.lua`, since
the client never loads server files. Addons register their own enumerations
with `LifeRP.Enums.Define` at runtime — no gamemode edit needed. Prefer these
values over literal strings; enum values are the same strings already
persisted, so existing data needs no migration.

## Network actions

122 client→server actions are registered (updated 2026-12-31). Grouped
complete list; payloads and rejections are defined by the owning module.

- `admin.*` (31): audit, buyerPlace,
  buyerRemove, clandestinePointPlace, clandestinePointRemove,
  collectionPlace, collectionRemove, craftStationPlace, craftStationRemove,
  economyAdjust, entityClasses, health, inspectItem, open, policeRelease,
  protectionCleanup, protectionInspect, recipeRemove, recipeSave, reconcile,
  releaseProperty, reload, repairCommit, repairPreview, repairSearch,
  report, restrictedGoodRemove, restrictedGoodSave, returnItem,
  serviceTerminalPlace, serviceTerminalRemove.
- `chat.commands` (1): help catalog for the panel.
- `collection.*` (4): cancel, finish, list, start.
- `config.*` (9): capturePosition, discardDraft, history, importDraft,
  panel, public, publish, revert, saveDraft.
- `economy.*` (41): balance, balances, bankHistory, buyers,
  clandestineInfo, clandestineSell, computeDeathPenalty, contractAccept,
  contractCancel, contractCreate, contractDeliver, contractList, craftClaim,
  craftStart, craftStatus, deathPenaltyQuote, deposit, firstIncome,
  payCancel, payConfirm, payQuote, payTargets, purchase, recipes, reconcile,
  sell, sellToBuyer, shopBuy, shopClose, shopDeposit, shopList, shopOpen,
  shopSetPrice, shopWithdraw, tradeAccept, tradeCancel, tradeConfirm,
  tradeCreate, tradeGet, tradeOffer, withdraw.
- `inventory.*` (7): drop, equip, move, snapshot, stack, unequip, use.
- `jobs.*` (4): assign, reassignRetired, retireBuilderDraft, retirePreview.
- `players.*` (3): characters, create, select.
- `police.state` (1); `protection.state` (1).
- `properties.*` (12): buy, door, grantAccess, list, quote, rent,
  revokeAccess, sell, storageDeposit, storageList, storageWithdraw,
  toggleLock.
- `zones.*` (8): draftAdd, draftDiscard, draftRemove, draftUpdate, list,
  preview, publish, setPreview.

Chat commands (27): `/help`, `/ooc`, `/me`, `/ano`, `/character`, `/inventory`,
`/job`, `/police`, `/buy`, `/door`, `/access`, `/revokeaccess`,
`/properties`, `/doorinfo`, `/arrest`, `/release`, `/heal`, `/cleanupprops`,
`/shareprops`, `/unshareprops`, `/propfriends`, `/shareprop`, `/unshareprop`,
`/propowner`,
plus the proximity work-panel commands `/pay`, `/trade`,
`/contracts`, `/market`, `/craft`, `/clandestine`, `/collect`, `/sell`.
Console commands: `liferp_health`, `liferp_modules`, `liferp_reload`,
`liferp_privileges`, `liferp_admin`; client-side `liferp_menu`,
`liferp_character`, `liferp_inventory`, `liferp_hud_style`.

# Configuration

Operational configuration is typed data stored in SQLite as revisions. The
in-game panel edits drafts; publication validates and activates them
without restarting the process. Game state (balances, items, arrests) is
**not** configuration and is never edited as JSON.

## Panel access

The panel is CAMI-gated.

- Console command: `liferp_admin`.
- F4 → Admin.

<a id="privileges"></a>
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
| `liferp.protection.bypass` | admin | Bypass prop protection and place scripted entities. |
| `liferp.sandbox.build` | admin | Legacy metadata only: construction is a common rule for active characters and needs no job capability or privilege. |
| `liferp.jobs.assign` | admin | Assign a job to another player. |
| `liferp.police.manage` | admin | Police actions without a police job / offline release. |

CAMI and the chosen admin mod own assignment. LifeRP does not ship a
separate grant screen. If CAMI is missing, the fallback uses GMod's admin
groups (`IsAdmin`, `IsSuperAdmin`).

## Publication flow

1. Open the panel. The active revision and your saved draft are loaded.
2. Browse the Configuration tab categories in the left rail, or search by setting name, key or description. Every setting has a typed control, with quick-value chips where presets exist.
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
| Prices, offers, door prices, category price percent | Next purchase |
| Category access, color and membership | Immediately on the next shop or job list refresh |
| Salaries, intervals | Next salary cycle |
| Job removal | Rejected while characters occupy the job |
| Job slot reductions | New joins blocked; current occupants remain |
| Item removal | New purchases blocked; existing instances are preserved |
| Item left in no category | Existing instances stay until an administrator confirms removal from every inventory |
| Bag/confiscated grid size | Immediately; overflow moves to recovery, never deleted |
| Permission changes | CAMI is authoritative; every admin action rechecks |
| Map positions | Immediately for the current map |

## Fields

The shared schema in `gamemodes/liferp/gamemode/shared/schema/` is the
source of field descriptions, limits, defaults, public visibility and apply
timing (`entries.lua`, `defaults.lua`, `validation.lua`,
`catalog_validation.lua`, `public.lua`, initialized by `shared/schema.lua`).
The main groups:

- `general`: name, MOTD, default job, character slots, starting money, death drop, arrest confiscation, character switch cooldown.
- `players`: respawn delay, idle threshold.
- `inventory`: bag grid, confiscated grid, pocket grid, pocketable entities, pickup/drop range.
- `inventory.max_world_items`: global limit of live LifeRP world items, default 256 (16–1024). Manual drops reject before mutation at capacity; death overflow moves to recovery.
- `economy`: max balance, sell percentage, salary toggle/interval/AFK/arrest rules, currency, death-penalty percent/rounding/min/max, and the proximity ranges (`direct_pay_range` 160, `trade_range` 180, `contract_range` 200, `craft_range` 180, `service_range` 180, `clandestine_range` 180).
- `properties`: enable, default door price, doors per account, access entries, resale percent (default 60), rental price/duration.
- `police`: enable, arrest duration, range.
- `protection`: enable, prop limit per player, global prop limit (default 200), disconnect grace seconds (default 120), damage, physgun, allowed tools.
- `dimensions`: enable kill switch, max dimensions (default 64, `0` = unlimited).
- `chat`: rate window/count, max length, local IC/emote radius, channels.
- Composite catalogs: `jobs`, `items`, `offers`, `categories`, `doors.overrides`, `positions.maps`.

Settings use label/control rows with the description visible under the label,
the allowed range and default value as a hint under numeric controls, and
preset chips showing the exact value they set. The rail badge counts changed
and invalid fields per category; the **Changes** drawer lists every difference
from the published revision and jumps to the field. Editor controls, units and
presets are declared per entry in `entries.lua`; a defaults leaf without an
entry (or an entry without a leaf) fails schema load.

Catalog rail sections (jobs, items, offers, categories, door prices, map
positions, credit shop and pocket & entities) provide typed add/edit/remove
forms. Identifiers of existing records are fixed. Forms validate references
before changing the draft, and removal requires confirmation. Category forms
set color, allowed jobs, ranks, minimum playtime, price percent and the items,
jobs and entities that inherit those rules.

For map locations, select spawn/jail/release and choose **Use my position**.
`config.capturePosition` requires `liferp.config.edit` and a living player;
the server supplies coordinates and direction. Door prices can use **Use
looked-at door**, backed by the existing server door-info action. Both
workflows only edit the draft: save and publish afterward.

Old revisions retain their model paths when defaults change. Replace
invalid paths before saving/publishing (the default medkit is
`models/items/healthkit.mdl`). Existing items with missing models use a
visible cardboard-box fallback instead of being deleted.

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
    "enabled": true,
    "requirements": [{ "item_id": "bread", "quantity": 1 }],
    "reward_items": [{ "item_id": "bread", "quantity": 1 }],
    "map_points": [{ "kind": "spawn", "position_id": "spawn" }],
    "tools": ["spawner", "physgun"],
    "accesses": ["door_key_..."],
    "sort": 20
  }
]
```

Known job capabilities: `police.arrest`, `players.heal`. `sandbox.build`
is **not** a job capability — the schema rejects it, because construction
is a common rule (see Protection above). `max = 0` means unlimited.
Removing a job that has characters assigned is rejected until those
characters are reassigned.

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
  "weapon_batch": true,
  "usable": "none",
  "use_health": 0,
  "sell_price": 400,
  "sellable": true,
  "container_cols": 0,
  "container_rows": 0,
  "enabled": true,
  "sort": 40
}
```

Grid dimensions are snapshotted on each item instance, so later resizing a
definition does not invalidate existing placements. Removing a definition
preserves existing instances; they become “Unknown item” until restored by
an administrator.

`container_cols`/`container_rows` (both 0–12, both set or both 0) turn the
item into a worn holder with its own grid while equipped; the built-in
backpack is 8×6. Contents must move to the bag before unequip or drop.

Weapon classes must be installed and registered through a weapon adapter.
The built-in `swep` adapter is registered by Inventory. Ammo and
attachments are not persisted in this pilot.

## Offers format

```json
{ "id": "offer_pistol", "item_id": "pistol", "price": 850, "quantity": 1, "enabled": true, "sort": 40 }
```

Enabled offers cannot reference disabled items. Prices are revalidated on
every purchase.

## Positions format

`positions.maps` is keyed by map name, with keyed (non-array) tables:

```json
{
  "rp_downtown_tits_v2": {
    "spawn":   { "pos": { "x": -1200, "y": 400, "z": 60 }, "ang": { "p": 0, "y": 90, "r": 0 } },
    "jail":    { "pos": { "x": 800, "y": -200, "z": 60 }, "ang": { "p": 0, "y": 180, "r": 0 } },
    "release": { "pos": { "x": 780, "y": -260, "z": 60 }, "ang": { "p": 0, "y": 180, "r": 0 } }
  }
}
```

Each entry requires finite `pos.x`, `pos.y`, `pos.z`; `ang` is optional
with `p`, `y`, `r`. A map with no jail position rejects arrests; configure
it before police gameplay.

## Door overrides

`doors.overrides` maps a map name to stable door keys:

```json
{
  "rp_downtown_tits_v2": {
    "a1b2c3d4e5f60718293a4b5c": 750
  }
}
```

Use `/doorinfo` while looking at a door to obtain its key. Doors without an
override use `properties.default_price`.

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
