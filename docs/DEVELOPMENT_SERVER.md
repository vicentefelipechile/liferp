# Local development server

The `tools/dev_server.ps1`, `tools/dev_rcon.py`, `tools/dev_addon` and `liferp_pilot_check.lua` referenced below are **not present in this checkout**. `tools/package.ps1` excludes development files by allowlisting only the gamemode sources. Verified 2026-12-16: `tools/dev_rcon.py`, `tools/dev_server.ps1`, `tools/dev_addon`, `tools/LorettaCheck`, `tools/liferp_pilot_check.lua` and `garrysmod/addons/liferp_dev` all returned absent. Do not treat them as install prerequisites. Use the MCP equivalents below; the RCON/console instructions are kept as the historical procedure for when those tools are restored.

## MCP equivalents available in this revision

Two MCP servers were connected for the live pass: `gmod-server` (dedicated server Lua) and `gmod-client` (the connected game client). Each exposes `lua_call`, `lua_eval`, `lua_inspect` and `lua_release`; there are no named `liferp_health`, `liferp_modules`, `liferp_privileges` or reload/console tools. Use these equivalents:

| Historical tool operation | MCP equivalent (2026-12-16) |
| --- | --- |
| Health/version/revision | `gmod-server.lua_eval`: `LifeRP.Core.GetHealth(player.GetByID(1))` returns `version`, `apiVersion`, `configRevision`, `booted`, `cami`, `gameplayReady`, module status/generation and diagnostics. |
| Module state | `LifeRP.Core.GetRecord("Storage")` or iterate `LifeRP.Core.GetHealth(...).data.modules` (`status`, `generation`, `protected`, `version`). |
| Privileges | `LifeRP.Admin.Can(player.GetByID(1), LifeRP.Enums.Privilege.X)` or `LifeRP.Admin.CheckSet(ply, callback)` for the full map. |
| Module reload | `gmod-server.lua_call`/`lua_eval`: `LifeRP.Core.ReloadModule(LifeRP.Core.Console, "Jobs")` (or an admin actor with `liferp.module.reload`); console command equivalent is `liferp_reload Jobs`. |
| Console tail | No `garrysmod/console.log` existed in this revision's game directory. Inspect live diagnostics through `GetHealth`/`GetRecord`; start the server with `-condebug` if a file tail is required. |
| Client input/UI | `gmod-client.client_state`, `screenshot`, `ui_tree`, `ui_click`, `ui_key`, `ui_type`, `movement_start/stop`, `player_input`, `look`; real OS input via `os_mouse_move/click/drag`, `os_key/type`, `os_key_down/up`. Check `os_input_status` first. |
| Screenshots | `gmod-client.screenshot` captures the rendered frame; no Workshop or external log is needed. |

Notes from the live pass: screenshots are 1280×600; `os_mouse_*` coordinates are absolute OS screen coordinates while `ui_*` coordinates are client game coordinates (the window offset was +43,+95 in that session). Real OS clicks needed the cursor to hover the control first; `os_key` opened F1/F2/F4 but sending `y` did not open the chat entry, so `/inventory` was sent with `RunConsoleCommand("say", "/inventory")`. Treat physical keyboard chat as unverified. Do not use this page to claim `dev_rcon.py`, Loretta or the dev addon works here.

This project includes tools for an agent or developer to control a **local** Garry's Mod dedicated server without copying console output by hand.

The channel is:

- **RCON** for commands and responses.
- **`console.log`** for the raw server console (`-condebug`).
- **A development addon** that writes structured state to `garrysmod/data/liferp_dev/state.json`.

None of these tools are part of the production gamemode package. The dev addon is excluded from `tools/package.ps1`.

## Security

- Bind the server to localhost or keep the game/RCON port behind a firewall.
- Use a generated RCON password, stored only in `tools/dev.local.json` (gitignored).
- Do not expose this server to the internet.
- The state file includes SteamIDs and player names. Keep it local.
- The dev addon does not accept remote code; RCON is the command channel.

## Configure

1. Create the local config:

```powershell
powershell -ExecutionPolicy Bypass -File tools/dev_server.ps1 init
```

2. Edit `tools/dev.local.json`:

```json
{
  "serverRoot": "C:\\Program Files (x86)\\Steam\\steamapps\\common\\GarrysMod",
  "srcds": "srcds.exe",
  "gameDir": "garrysmod",
  "map": "rp_downtown_tits_v2",
  "port": 27015,
  "maxPlayers": 8,
  "rconHost": "127.0.0.1",
  "rconPassword": "<generated>",
  "extraArgs": [],
  "consoleLog": "garrysmod\\console.log",
  "linkRepoAddon": true,
  "repoAddonSource": "gamemodes\\liferp",
  "repoAddonTarget": "garrysmod\\gamemodes\\liferp",
  "devAddonSource": "tools\\dev_addon",
  "devAddonTarget": "garrysmod\\addons\\liferp_dev",
  "stateFile": "garrysmod\\data\\liferp_dev\\state.json"
}
```

`serverRoot` is the directory containing `srcds.exe` and `garrysmod/`. If your dedicated server is a separate install, point there; this repository must be available to it as `garrysmod/addons/liferp` or as a mounted gamemode addon.

## Control

```powershell
powershell -ExecutionPolicy Bypass -File tools/dev_server.ps1 start
powershell -ExecutionPolicy Bypass -File tools/dev_server.ps1 status
powershell -ExecutionPolicy Bypass -File tools/dev_server.ps1 stop
powershell -ExecutionPolicy Bypass -File tools/dev_server.ps1 restart
powershell -ExecutionPolicy Bypass -File tools/dev_server.ps1 install-addon
powershell -ExecutionPolicy Bypass -File tools/dev_server.ps1 tail
```

`start` links the gamemode into the dedicated server, installs the dev addon, launches `srcds.exe` **with a visible console** and `-condebug`, saves the PID in `tools/.dev-server.json`, and waits for RCON.

The console window must stay open. SRCDS's Windows text console fails if it is hidden or its standard streams are redirected (`CTextConsoleWin32::GetLine: !GetNumberOfConsoleInputEvents`). The raw log still goes to `garrysmod/console.log`.

## Agent workflow

Once the local config exists, the agent can use:

```powershell
python tools/dev_rcon.py --wait
python tools/dev_rcon.py status
python tools/dev_rcon.py --health
python tools/dev_rcon.py --state
python tools/dev_rcon.py --tail --lines 120 --grep "LifeRP|ERROR|Lua Error"
python tools/dev_rcon.py --tail --follow
python tools/dev_rcon.py "liferp_reload Inventory"
python tools/dev_rcon.py "lua_run print(LifeRP.Core.VERSION)"
```

One-shot commands print the RCON response. If the server binds to its LAN address instead of `127.0.0.1`, the RCON client automatically tries the configured host, loopback and local IPv4 addresses. Raw console output is read from `garrysmod/console.log`. Structured health, players, module states, diagnostics, item/world/operation counts and active arrests are in `data/liferp_dev/state.json`.

The dev addon also registers:

- `liferp_dev_state` — write state immediately.
- `liferp_dev_players` — print connected character state to the server console.

On an **empty staging server**, the explicitly invoked check `lua_run include("liferp_pilot_check.lua")` validates native content, a temporary world entity, 100 Jobs reloads, an injected rollback and bootstrap idempotence. Inspect `LifeRP.PilotCheck` afterward; it must report `passed = true` and `stage = complete`. This check never runs automatically and intentionally leaves rollback-test diagnostics. See [PILOT.md](PILOT.md).

## Code changes

- **Server Lua change**: restart the server or use a declared module reload (`liferp_reload <Module>`). A full restart is the safe default for changes that touch lifecycle, schema or several modules.
- **Client Lua/UI change**: clients must receive the new file and reconnect; server RCON cannot hot-reload client Lua.
- **Content/model/sound change**: clients may need the content and a reconnect.
- **Map change**: `python tools/dev_rcon.py "changelevel <map>"`.
- **Configuration change**: use the in-game panel, not direct SQL.

Do not use Auto Refresh as the primary validation path. It re-runs files without necessarily cleaning old hooks, timers, network receivers or Derma panels. Use the declared module reload path or restart.

## Notes

- `srcds.exe` must be available; a normal client install may only ship `gmod.exe`.
- If the server takes longer than the wait window to load the map, run `status` again.
- If RCON is unavailable, check the visible srcds console window and `garrysmod/console.log`.
- The dev addon is local telemetry only; it is not a production admin tool.
- The dedicated server's `data/` directory is separate from the client's `data/` directory.
