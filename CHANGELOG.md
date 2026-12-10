# Changelog

All notable changes to LifeRP are documented here. The project uses semantic versioning for its public API and explicit schema versions for persistence.

## 0.1.0 — Pilot implementation

### Pilot stabilization

- Removed raw configuration editors and object dumps from administration: typed catalog forms, readable audit/inspection and saved-file import.
- Compact settings with Simple/Advanced editors, schema-defined presets and precise controls; customized values survive mode changes.
- Persisted collapsible settings/module groups and editor selection. Editing a saved draft now requires saving again before publication.

- Corrected the rejected dashboard redesign: restored native tabs/icons, compact rows, job swatches, category-colored inventory cells and the native health/armor HUD.
- Fixed menus in place; removed rounded drawing and tinted surfaces. Bounded labels no longer auto-grow across controls, and long text uses scrollable read-only fields.
- Regression checks now cover vertical containment, fixed menus, neutral surfaces and long unbroken notification text.
- Reworked native interface: shared dark/teal styling, sidebar workspaces, searchable profession/market cards, model thumbnails, character cards and themed dialogs.
- Inventory inspection, contextual actions, loading/retry state, narrow-screen stacking and preserved window/scroll position.
- New identity/health/armor HUD, severity-tagged notifications and responsive staff forms/status.
- UI regressions cover search/navigation, paint/HUD callbacks, UTF-8 text clipping and 800x600/720p/1080p layouts; live visual acceptance remains pending.
- Fixed character-list replies closing the picker for an already active character, and inventory replies reopening a closed window.

- Explicit Sandbox derivation, restricted free-spawn paths and idempotent bootstrap reinclusion.
- Fixed F4 binding, guarded scroll teardown, tracked inventory frames and corrected server reload paths.
- Native weapon recognition, valid medkit model and installed-model validation.
- Server-observed map-position capture into drafts.
- Consistent SQLite snapshots and guarded offline restoration with safety copies.
- Entrypoint/UI/reload/backup regression checks and an explicit empty-server GMod smoke check.
- Fail-closed startup and checked SQL transaction results, including failed-commit rollback and incompatible-schema rejection.
- Global world-item limit, death overflow recovery and pending-operation backpressure without item deletion.
- Native grid drag/drop and explicit, frozen-payload administration confirmations.

### Added

- Modular Core with declarative `LifeRP.Core.Module`, lifecycle, stable facades, diagnostics and controlled reload.
- Shared ENUM system for realms, modules, inventory, police, chat, privileges and operations.
- CAMI permission registration and async-capable checks; no internal admin backend.
- SQLite Storage with migrations, transactions, request idempotency and ledger.
- Typed configuration drafts, validation, publication, revision history, revert and JSON import/export.
- In-game administration panel with settings, catalog JSON editors, modules, audit, maintenance, economy, police and property tools.
- Multi-character accounts with selection, creation, spawn, death drop, idle detection and medical healing.
- Grid inventory with bag/confiscated/recovery, equipment slots, world item entities, durable transitions and reconciliation.
- Economy accounts, transfers, shop purchases, sales, salaries and economic ledger.
- Jobs, slots, assignment, capabilities and salary cycles.
- Persistent doors, locks and account access lists.
- Runtime prop ownership, tool, physgun and damage protection.
- Arrest, jail confinement, confiscation, release and expiry.
- English IC/OOC/emote chat and command dispatch with rate limits.
- Client HUD, notifications, main menu, inventory, character and admin UI.
- Pure logic tests, client boot harness and server init harness.
- Packaging and non-engine test scripts.

### Known limitations

See [docs/DECISIONS.md](docs/DECISIONS.md#explicitly-deferred-or-not-adopted-in-010).
