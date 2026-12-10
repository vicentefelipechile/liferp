# Scope decisions

This file records product and architecture decisions so they are not hidden as accidental implementation choices.

## Confirmed product choices

| Decision | Choice |
| --- | --- |
| Base | Sandbox-derived gamemode, explicitly restricted |
| Inventory capacity | Grid with width/height, optional stacking and recovery overflow |
| Death | Drop carried and equipped items into the world; money stays |
| Arrest | Confiscate inventory; release returns it when space exists |
| Characters | Multiple characters per Steam account; money/items per character |
| Permissions | CAMI and a CAMI-compatible admin mod; no LifeRP permission backend |
| Language | English for gameplay, commands, UI and administration |
| License | MIT for LifeRP; third-party dependencies keep their licenses |
| Property ownership | Door owned by Steam account, paid by active character |
| Documentation/UI | In-game configuration panel, revision history, JSON import/export |

## Implemented pilot domains

- Core lifecycle, declarations, diagnostics, network, commands.
- SQLite storage, migrations, transactions, idempotency, ledger.
- Configuration drafts/publication/revisions/audit.
- CAMI privilege registration and async-capable checks.
- Characters, selection, spawn, death, disconnect, idle, healing.
- Grid inventory, equipment, world drops/pickups, confiscation, recovery.
- Accounts, transfers, purchases, sales, salaries.
- Jobs, slots, assignments, salaries.
- Doors, locks, access lists.
- Runtime prop protection, tools, physgun, damage.
- Arrests, release, expiry, jail confinement.
- IC/OOC/me chat, commands, rate limits.
- HUD, main menu, inventory, character and admin panel.
- Non-engine tests and packaging scripts.

## Explicitly deferred or not adopted in 0.1.0

These are not accidental omissions:

- Police searches, wanted orders, licences, fines and full authority state machines.
- Property sale/rent/mortgage and shared police lockers.
- Player-to-player item trading UI; money transfers exist via API but have no bank menu.
- Hunger, thirst, sleep, stamina, temperature, disease.
- Vehicles, vehicle keys, passenger compatibility adapters.
- Crafting, printers, production chains, advanced commerce.
- Hit/contract system, tip jars, hobo sounds, job-specific props.
- Chat sounds, chat typing indicator.
- F1/F4 visual parity with any other gamemode.
- Multi-character deletion UI. Characters can be created and selected; administrators can repair data. Add deletion only with a safe item/money migration policy.
- MySQL/MariaDB adapter; Storage contracts are isolated but only SQLite is implemented.
- Dynamic Workshop mounting and arbitrary runtime content delivery.
- Installing an automatic backup schedule and choosing retention; a verified SQLite snapshot/offline restore tool is provided.
- Client Lua hot reload.
- Ammunition/attachment persistence.
- Persistent prop ownership; props are runtime-only.

## Security and independence

- No DarkRP source, assets, UI or renamed implementation is used.
- LifeRP does not emulate the DarkRP API.
- Admin authority is delegated to CAMI; LifeRP does not create a second permission hierarchy.
- Configuration import is data-only.
- Clients never decide ownership, price, privilege, balance or item value.

## Pilot content baseline

- Use Garry's Mod/HL2 native `weapon_pistol` and `weapon_crowbar`; no external weapon framework is required.
- No free combat loadout: a new character receives the configured starting cash (500 by default) and can buy a Crowbar for 200. This avoids a respawn-based free-weapon source. A configurable item starter kit remains deferred.
- Sandbox tools are granted only by the existing build-capability/permission path. Sandbox's default loadout, free SWEP giving and spawning of NPCs, vehicles, effects and scripted entities are blocked.
- The medkit model is `models/items/healthkit.mdl`. Existing revisions are not silently rewritten when defaults change; replace the old invalid `medkit_small.mdl` through a new configuration revision.
- For a small local pilot without an admin mod, use explicit `superadmin` SteamID entries in the dedicated server's `cfg/users.cfg`; GMod loads persistent groups and CAMI can apply its default group policy. LifeRP does not grant staff access automatically. Review `liferp_privileges` after reconnecting. Production per-privilege delegation still requires a chosen CAMI admin mod.

## Failure safety defaults

- Unavailable required persistence/gameplay services block connections and actions rather than falling back to a temporary economy or unrestricted Sandbox.
- A newer or nonsequential database schema blocks startup; no automatic downgrade or destructive reseeding.
- World items have a configurable live-entity limit (256 by default). At capacity, voluntary drops leave inventory unchanged. Forced death-drop overflow goes to recovery and removes equipped weapons, preserving items without granting a retained respawn loadout.
- Pending world transitions retry when space becomes available; items are not deleted to enforce the cap.
