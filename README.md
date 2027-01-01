# LifeRP

LifeRP is a roleplay gamemode for Garry's Mod built for Mapping Latam. It is an independent implementation: no DarkRP source, renamed snippets or copied UI is part of this repository.

Version `0.1.0` is the first playable pilot. The core, persistence, configuration panel, inventory, economy (cash/bank, trade, contracts, crafting, player shops, restricted goods), jobs, properties, protection, police, chat and UI are implemented. Some mechanics remain explicitly out of scope for the opening (see [Architecture — scope decisions](docs/ARCHITECTURE.md#scope-decisions-and-independence) and [ROADMAP](ROADMAP.md)).

Documentation map: [AGENTS.md](AGENTS.md) is the coding contract, [ROADMAP.md](ROADMAP.md) the product state and evidence summary. Everything else lives in three files: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (runtime, persistence, inventory, interface, addons, operations), [docs/API.md](docs/API.md) (public API, actions, configuration) and [docs/PILOT.md](docs/PILOT.md) (live-evidence log).

## Required dependencies

- Garry's Mod (Sandbox base).
- CAMI (`glua/CAMI`) plus a CAMI-compatible admin mod for administration. CAMI is **not** bundled here.
- SQLite through the built-in GMod `sql` library.

If CAMI is missing, LifeRP falls back to Garry's Mod's `IsAdmin`/`IsSuperAdmin` groups so the server still boots. That fallback is not a replacement for CAMI delegation.

## Install

1. Place this repository at `garrysmod/addons/liferp` (or package it as a gamemode addon).
2. Install CAMI and your admin mod on the server and clients.
3. Start the server with `+gamemode liferp +map <map>`.
4. Connect, open the character menu (F4 → Character) and create/select a character.
5. Open the administration panel with the console command `liferp_admin` (or F4 → Admin). CAMI decides whether you can open it.
6. Configure `positions.maps` for the current map before using arrests: `spawn`, `jail` and `release`.
7. Configure jobs, items, offers and door overrides as needed and publish a revision.

See [Architecture — operations](docs/ARCHITECTURE.md#operations) for the full procedure.

## Interface in this pilot

- **F1** opens Help, **F2** opens the aimed door menu, and **F4** toggles the main menu with Jobs, Shop, Properties, Character, Help and Admin tabs. No gameplay feature opens as an F4 tab: payments, trade, contracts, crafting, market, collection and clandestine sales open work panels from world entities (terminals, stations, points) or their proximity commands. Banking is headless and provided through the public `LifeRP.Economy` API for addons.
- **Inventory** is not an F4 tab. The full-screen inventory opens from chat `/inventory` or with the equipped pocket weapon; it requires the pocket weapon to be present.
- The client commands `liferp_menu`, `liferp_character`, `liferp_inventory` and `liferp_admin` exist as console equivalents.

The historical local-development tools (`tools/dev_rcon.py`, `tools/dev_server.ps1`, `tools/dev_addon`, `LorettaCheck` and the dev addon) are not shipped in this checkout; [Architecture — local development server](docs/ARCHITECTURE.md#local-development-server) documents the MCP equivalents actually available.

## First-run defaults

- Characters: 3 per Steam account.
- Starting money: 500.
- Bag: 6 × 4 grid; confiscated container: 8 × 8.
- Jobs: Citizen, Police Officer, Paramedic, Trader. (There is no Builder job; construction is a common rule for every active character.)
- Items: Bread, Water Bottle, Medkit, Pistol, Crowbar, Pocket, Backpack.
- Shop offers for every item except the Pocket (which is intrinsic equipment).
- Default door price: 300.
- Arrest duration: 300 seconds.
- Salaries every 600 seconds (`economy.salary_interval`; adjustable in configuration).
- Death penalty: 10% of cash by default (`economy.death_penalty_percent`, floor rounding, no min/max cap); bank balance is never charged.

All of these are operational configuration and can be edited in-game, validated and published without restarting the process.

## Character and gameplay rules

- One Steam account can own several characters. Money and items belong to a character.
- Properties belong to the Steam account and are paid from the active character.
- On death, carried and equipped items are dropped into the world; excess items go to recovery if the world-item limit is full. Money is not dropped as a world item, but the configured death penalty charges a percent of cash (see defaults above). Bank money is untouched.
- On arrest, inventory is confiscated into the character's confiscated container and returned on release when there is space.
- On disconnect, inventory is preserved.
- On map change, world items from the previous map are moved to the character's recovery state instead of being deleted.
- Every active character spawns with the Keys weapon: left-click locks an owned door (or knocks on a door you do not own), right-click unlocks an owned door (or knocks), and R opens the door menu on the aimed door. The gestures menu is available through `/gestures`.
- Aiming at a protected prop shows its ownership on the left edge of the HUD, vertically centered: the owner character name, `World` for unowned world props, or `Name (Disconnected)` while the owner is offline.
- Aiming at a door shows a HUD indicator: `Unowned` with the key prompt (`F2` or `R` with Keys) and door price, or `Owned by` with the owner character name (`(Disconnected)` while the owner is offline). `F2` or `R` with Keys opens the door menu: unowned doors can be bought; owners can lock/unlock, add or remove co-owners, set a door title and sell the door for the configured `doors.sell_percent` refund (`doors.max_access` limits co-owners).
- Sandbox constraint, physics, render and posing tools (Axis, Ball socket, Elastic, Hydraulic, Motor, Muscle, Pulley, Rope, Slider, Weld, Winch, Balloons, Dynamite, Emitter, Lamps, Lights, Thruster, Wheel, Eye Poser, Face Poser, Finger Poser, Inflator, Paint, Trails) are disabled by default through their `toolmode_allow_*` ConVars; add the tool mode id to `protection.allowed_tools` in Admin → Configuration → Protection to enable one.
- The inventory is a server-authoritative grid. `/inventory` or the pocket weapon opens it full-screen with bag, pocket and worn-holder grids; it requires the pocket weapon. Equipped weapons are listed separately, without fixed primary/secondary/melee slots; the engine still allows only one instance of each weapon class.
- Bag moves use drag-and-drop or the right-click context menu; clicking selects/deselects without moving, and an empty-cell click clears the selection. `R` rotates while dragging or through the context menu; dragging an item out drops it into the world.
- Weapon ammo and attachments are not persisted in this pilot; weapon ownership and equip state are.
- IC and `/me` chat reach characters within 500 game units by default; `/ooc` and `/ano` remain global. The radius is configurable in the Chat settings.

## Commands

| Command | Purpose |
| --- | --- |
| `/help` | List commands. |
| `/ooc <text>` | Out-of-character chat. |
| `/ano <text>` | Global anonymous chat. Players see the name Anonymous. |
| `/me <action>` | Emote. |
| `/character` | Open character selection. |
| `/inventory` | Open inventory. |
| `/job` | Show the current job. |
| `/police` | Show arrest status. |
| `/buy` | Buy the door you are looking at. |
| `/door` | Lock or unlock your door. |
| `/access <player>` | Grant door access. |
| `/revokeaccess <player>` | Revoke door access. |
| `/properties` | List account-owned doors. |
| `/doorinfo` | Show the door's stable key. |
| `/arrest <player>` | Arrest (police job). |
| `/release <player>` | Release (police job). |
| `/heal <player>` | Heal (medical job). |
| `/cleanupprops` | Remove your props; administrators remove all. |
| `/pay` | Open the pay terminal you are near. |
| `/trade` | Open the trade terminal you are near. |
| `/contracts` | Open the contracts terminal you are near. |
| `/market` | Open the player-market terminal you are near. |
| `/craft` | Open crafting (hand recipes anywhere, station recipes at a station). |
| `/collect` | Open the collection node you are near. |
| `/sell` | Open the buyer point you are near. |
| `/clandestine` | Open the clandestine point you are near. |
| `liferp_admin` | Console command: open the admin panel if CAMI allows it. |
| `liferp_health` / `liferp_modules` / `liferp_privileges` | Server console: health, module list, CAMI privilege check. |
| `liferp_reload <module>` | Server console: reload a reloadable module (requires `liferp.module.reload`). |

## Packaging

Package a clean addon folder and, when available, a `.gma`:

```powershell
powershell -ExecutionPolicy Bypass -File tools/package.ps1
```

The package script builds an allowlisted folder (`gamemodes/liferp` sources only) and, if `gmad.exe` is installed, a `.gma` under `build/`. It does not publish to Steam Workshop. See the live pilot checklist in [docs/PILOT.md](docs/PILOT.md).

## Documentation

- [AGENTS.md](AGENTS.md) — coding contract (source of truth for how code is written).
- [ROADMAP.md](ROADMAP.md) — product milestones, resume point and continuity log (source of truth for state).
- [Architecture, operations and interface](docs/ARCHITECTURE.md)
- [Public API and configuration](docs/API.md)
- [Pilot evidence log](docs/PILOT.md)

## License

MIT. Third-party dependencies keep their own licenses; CAMI is not redistributed here.
