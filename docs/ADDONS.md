# LifeRP addons

LifeRP addons are standard Garry's Mod addons. They extend LifeRP through public APIs and registries without editing any file inside `gamemodes/liferp/`.

## Folder layout

Put Lua files in the addon's `lua/liferp_addons/` folder:

```
garrysmod/addons/my_addon/
  lua/
    liferp_addons/
      bounty/
        shared/bounty.lua     -- loaded on server and client
        server/bounty.lua     -- loaded on server only
        client/panel.lua      -- loaded on client only
```

Flat files `<extension>/shared.lua`, `<extension>/server.lua` and `<extension>/client.lua` are also discovered. All three folders are optional. Files are loaded alphabetically, after the gamemode scripts for that realm and before `LifeRP.Core.Boot()`. The loader queues shared/client addon files with `AddCSLuaFile` on the server and scans mounted addon paths on both realms as a fallback. Addon script errors are isolated and recorded in `LifeRP.Core.Diagnostics`, so one broken addon does not stop the gamemode.

Addon scripts run in the normal Garry's Mod global environment. Keep your own state in local tables or a single uniquely named table; do not rely on module-folder short names.

## Example: server action + work panel

`lua/liferp_addons/bounty/server/bounty.lua`:

```lua
local Bounties = {
    { target = "Most Wanted", amount = 500 },
}

LifeRP.Extensions.Action("bounty.list", function(ply, data)
    return LifeRP.Internal.Util.Ok({ bounties = Bounties })
end)

LifeRP.Extensions.Command("bounty", "Open the bounty board.", function(ply)
    LifeRP.Core.OpenMenu(ply, "bounty_board", { source = "command" })
end)

LifeRP.Extensions.Ready(function()
    -- All LifeRP modules are running; safe to call public APIs here.
    LifeRP.Admin.Audit(LifeRP.Core.Console, "bounty.addon.loaded", "bounty", {})
end)
```

`lua/liferp_addons/bounty/client/panel.lua`:

```lua
LifeRP.UI.RegisterWorkPanel("bounty_board", {
    title = "Bounty Board",
    build = function(scroll, data)
        local content = vgui.Create("DPanel", scroll)
        content:SetSize(scroll.ContentWidth or 740, 420)
        content.Paint = function() end
        scroll:AddItem(content)

        local title = vgui.Create("DLabel", content)
        title:SetPos(12, 12)
        title:SetFont("LifeRP.Subtitle")
        title:SetText("Bounties")
        title:SetSize(400, 24)

        LifeRP.Core.Request("bounty.list", {}, function(result)
            if not IsValid(content) or not result.ok then return end
            local y = 48
            for _, bounty in ipairs(result.data.bounties or {}) do
                local row = vgui.Create("DLabel", content)
                row:SetPos(12, y)
                row:SetFont("DermaDefault")
                row:SetText(string.format("%s - $%d", tostring(bounty.target), tonumber(bounty.amount) or 0))
                row:SetSize(400, 20)
                y = y + 24
            end
        end)
    end,
})
```

Any server code can open that panel with `LifeRP.Core.OpenMenu(ply, "bounty_board", payload)`. The payload arrives as the second argument of `build`.

## Custom full menus

For a standalone frame (not a work panel), register a client menu and open it through the same `ui.open` channel:

```lua
LifeRP.UI.RegisterMenu("bounty_stats", function(data)
    local frame = LifeRP.UI.CreateFrame("Bounty Stats", 520, 360)
    -- build and populate frame
    frame:MakePopup()
end)
```

Server: `LifeRP.Core.OpenMenu(ply, "bounty_stats", { total = 3 })`.

## Extension API reference

| API | Realm | Purpose |
| --- | --- | --- |
| `LifeRP.Extensions.Module(id, spec)` | both | Register a module with the standard `Core.Module` contract before `Core.Boot()`. |
| `LifeRP.Extensions.Action(name, handler, options)` | server | Register a network action callable from clients with `Core.Request(name, payload, callback)`. Handlers return `U.Ok(data)`, `U.Err(code, message)`, or a deferred `function(done)`. |
| `LifeRP.Extensions.Command(name, help, handler, options)` | server | Register a chat command. |
| `LifeRP.Extensions.Ready(fn)` / `OnReady(fn)` | both | Run `fn` once all modules are running (immediately if already booted). Use this before calling module APIs that require a running service. |
| `LifeRP.UI.RegisterWorkPanel(kind, spec)` | client | Register `{ title, build = function(scroll, data) }` (or a builder function directly) opened by `Core.OpenMenu`. |
| `LifeRP.UI.RegisterMenu(id, openFn)` | client | Register a custom menu opened by `Core.OpenMenu`/`UI.Open`. |

Existing public extension points such as inventory weapon adapters and HUD styles are documented in [API.md](API.md) and [UI.md](UI.md).

## Notes

- Addon modules and scripts are not hot-reloaded by `Core.ReloadModule`; restart/reconnect to reload addon code. Built-in gamemode modules stay reloadable through `Core.ReloadModuleInternal("Economy")` and friends.
- Built-in work panels (pay, trade, contracts, craft, market, clandestine, collect, sell) use the same `UI.RegisterWorkPanel` registry, so addons and core follow one mechanism.
- Keep the additive rule for the F4 menu: gameplay features belong in world objects / entities with their own work panels, not as new F4 tabs.
