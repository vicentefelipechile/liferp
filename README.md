# LifeRP

LifeRP is a roleplay gamemode for Garry's Mod built for Mapping Latam. It is an independent implementation: no DarkRP source, renamed snippets or copied UI is part of this repository.

Version `0.1.0` is the first playable pilot. The core, persistence, configuration panel, inventory, economy, jobs, properties, protection, police, chat and UI are implemented. Some optional roleplay mechanics remain explicitly out of scope (see [docs/DECISIONS.md](docs/DECISIONS.md)).

## Required dependencies

- Garry's Mod (Sandbox base).
- CAMI (`glua/CAMI`) plus a CAMI-compatible admin mod for administration. CAMI is **not** bundled here.
- SQLite through the built-in GMod `sql` library.

If CAMI is missing, LifeRP falls back to Garry's Mod's `IsAdmin`/`IsSuperAdmin` groups so the server still boots. That fallback is not a replacement for CAMI delegation.

## Install

1. Place this repository at `garrysmod/addons/liferp` (or package it as a gamemode addon).
2. Install CAMI and your admin mod on the server and clients.
3. Start the server with `+gamemode liferp +map <map>`.
4. Connect, open the character menu (F2) and create/select a character.
5. Open the administration panel with the console command `liferp_admin` (or F4 → Admin). CAMI decides whether you can open it.
6. Configure `positions.maps` for the current map before using arrests: `spawn`, `jail` and `release`.
7. Configure jobs, items, offers and door overrides as needed and publish a revision.

See [docs/OPERATIONS.md](docs/OPERATIONS.md) for the full procedure.

## Interface in this pilot

- **F1** opens Help, **F2** opens Characters, and **F4** opens the main menu with Jobs, Shop, Properties, Character, Help and Admin tabs. F4 is not a toggle in the current build; close the window with its X.
- **Inventory** is not an F4 tab. The full-screen inventory opens from chat `/inventory` or with the equipped pocket weapon; it requires the pocket weapon to be present.
- The client commands `liferp_menu`, `liferp_character`, `liferp_inventory` and `liferp_admin` exist as console equivalents.

The local-development tools (`tools/dev_rcon.py`, `tools/dev_server.ps1`, `tools/dev_addon`, `LorettaCheck` and the dev addon) are not shipped in this checkout; [docs/DEVELOPMENT_SERVER.md](docs/DEVELOPMENT_SERVER.md) documents the historical procedure and the MCP equivalents actually available.

## First-run defaults

- Characters: 3 per Steam account.
- Starting money: 500.
- Bag: 6 × 4 grid; confiscated container: 8 × 8.
- Jobs: Citizen, Police Officer, Paramedic, Builder, Trader.
- Items: Bread, Water Bottle, Medkit, Pistol, Crowbar.
- Shop offers for each item.
- Default door price: 300.
- Arrest duration: 300 seconds.
- Salaries every 250 seconds (`economy.salary_interval`; adjustable in configuration).

All of these are operational configuration and can be edited in-game, validated and published without restarting the process.

## Character and gameplay rules

- One Steam account can own several characters. Money and items belong to a character.
- Properties belong to the Steam account and are paid from the active character.
- On death, carried and equipped items are dropped into the world; excess items go to recovery if the world-item limit is full. Money is not dropped.
- On arrest, inventory is confiscated into the character's confiscated container and returned on release when there is space.
- On disconnect, inventory is preserved.
- On map change, world items from the previous map are moved to the character's recovery state instead of being deleted.
- The inventory is a server-authoritative grid. `/inventory` or the pocket weapon opens it full-screen with bag, pocket and worn-holder grids; it requires the pocket weapon. Equipped weapons are listed separately, without fixed primary/secondary/melee slots; the engine still allows only one instance of each weapon class.
- Bag moves use drag-and-drop or the right-click context menu; clicking selects/deselects without moving, and an empty-cell click clears the selection. `R` rotates while dragging or through the context menu; dragging an item out drops it into the world.
- Weapon ammo and attachments are not persisted in this pilot; weapon ownership and equip state are.
- IC and `/me` chat reach characters within 500 game units by default; `/ooc` remains global. The radius is configurable in the Chat settings.

## Commands

| Command | Purpose |
| --- | --- |
| `/help` | List commands. |
| `/ooc <text>` | Out-of-character chat. |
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
| `liferp_admin` | Console command: open the admin panel if CAMI allows it. |

## Tests and packaging

Non-engine Lua syntax, isolated chat and SQLite backup/restore checks (Python 3 + `pip install lupa`; no Garry's Mod process required):

```powershell
powershell -ExecutionPolicy Bypass -File tools/test.ps1
```

Package a clean addon folder and, when available, a `.gma`:

```powershell
powershell -ExecutionPolicy Bypass -File tools/package.ps1
```

The package script builds an allowlisted folder and, if `gmad.exe` is installed, a `.gma` under `build/`. It does not publish to Steam Workshop. These checks do not replace the live pilot checklist in [docs/PILOT.md](docs/PILOT.md).

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Configuration](docs/CONFIGURATION.md)
- [API contracts](docs/API.md)
- [Inventory](docs/INVENTORY.md)
- [Operations](docs/OPERATIONS.md)
- [Local development server](docs/DEVELOPMENT_SERVER.md)
- [Pilot acceptance checklist and remaining blockers](docs/PILOT.md)
- [Loretta validation](docs/LORETTA.md)
- [Scope decisions](docs/DECISIONS.md)
- [Provenance](docs/PROVENANCE.md)

## License

MIT. Third-party dependencies keep their own licenses; CAMI is not redistributed here.
