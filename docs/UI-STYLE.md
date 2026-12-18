# UI-STYLE — Mistakes made and how not to repeat them

A process document, not a design doc. It collects the real mistakes made
during the HUD, inventory and admin-panel sessions, their root cause, and
the rule that would have prevented each one. **Read this file before
touching any interface.**

## Rule zero

Look at the GMod API/source before inventing anything. GMod's own source
is on disk (`lua/includes/`, `lua/vgui/`, `gamemodes/sandbox/...`) and the
wiki is at wiki.facepunch.com. Almost every mistake below came from
programming from memory or taking shortcuts without checking.

## Mistakes made

### 1. Python mocks of GMod APIs used to “verify” without a real client

Logic was verified with ad-hoc mocks of GMod APIs. The mock hid a real bug:
code used `math.Lerp`, which **does not exist** in GMod. The code failed in
the real client while the mock said everything was fine.

**Rule:** never use mocks of GMod APIs as verification. Verification is the
real client (captures, real OS input, `lua_eval` in the process) plus
`tools/test.ps1` (parsing + isolated checks that do not execute invented
GMod APIs).

### 2. Inventing file enumeration instead of reading the spawnmenu

For the model browser, `models/**/*.mdl` (returns 0) and hand-written
folder lists (`props_junk`, `props_c17`, …) were tried first. The real API
was in Sandbox's own code (`cl_search_models.lua`, `gameprops.lua`):
`file.Find(folder .. "*", path)` returns **two** values — files **and**
subfolders — and the recursive sweep is a BFS over folders, filtered with
`IsUselessModel()` (global, in `lua/includes/util.lua`).

Correct result: 22,233 models enumerated, including those from any mounted
addon, with no hand-maintained folder list.

**Rule:** for any enumeration (models, entities, materials), first find
how the spawnmenu/GMod base code does it on disk.

### 3. Hand-invented manual clamp over `DMenu:Open(x, y)`

The inventory context menu clamped its position with
`math.min(x, ScrW() - 220)` and an invented 260px height. The real API
(`lua/vgui/dmenu.lua`) already auto-clamps with the menu's real size and
handles modal parents. The manual clamp could misplace the menu as soon as
its contents changed size.

**Rule:** use what the API already does. Check the real signature
(`DermaMenu()` → `vgui.Create("DMenu")`, `AddOption(text, fn)`,
`Open(x, y, skipanimation, ownerpanel)`) and chain `SetIcon` on
`AddOption`'s return (it comes from `DButton.SetImage`), exactly like
GMod's own source does.

### 4. Free-text fields for enumerations and numbers

The entities panel asked the owner to type by hand: the classname, the
category and the model path; numbers were ranged-less text entries. That
pushes work onto the server owner and guarantees typos.

**Rule:** enum → dropdown with predefined options (known categories plus
ones already used in data). Ranged number → slider (`DNumSlider`) with the
schema's min/max. Class/file → visual search with preview (SpawnIcon),
never a bare `DTextEntry` as the only path. Manual entry is only an
advanced fallback, never the primary flow.

### 5. Showing only the classname, no display name

The class list showed the raw classname with no display name (`PrintName`,
the definition's name). For the owner, `kevlar_vest_vip` says nothing;
“Kevlar Vest VIP” does.

**Rule:** always display name first (`PrintName` / `definition.name`),
classname as a secondary subtitle. It is the pattern the spawnmenu search
already used.

### 6. Including everything unfiltered (noise like `edit_fog`)

The first version listed **every** registered class, including map/logic
entities (`edit_fog`, `aoc_spawnpoint`, `dys_spawn_point`) that are neither
placeable nor pocketable. The owner had to hand-search hundreds of rows.

**Rule:** filter by relevance on the server, not in the owner's view:
pocketable candidates = `Type == "anim"` with a non-empty `WorldModel`.
Also offer one-click state filters (All / Defined / Pocketable / No
definition) with counters: what already exists is visible without hunting.

### 7. Inconsistent margins and layout stealing space from the form

The new tab mixed paddings: a 300px search over a 330px list, a cramped
header, irregular field gaps, and a help paragraph across the full width
eating the first quarter of the screen.

**Rule (the inventory standard, which did turn out well):** one padding
value (12px), aligned columns (search width = list width), uniform row
heights and gaps, and no full-width help text: it goes in its own panel on
the right, behind a `?` tooltip button, or it does not go at all. The main
space belongs to the content being configured.

### 8. Click-select broken by VGUI event bubbling

Mouse presses bubble to parent panels; the grid handler cleared the
selection on **press**, rebuilt everything and destroyed the button before
release, so `DoClick` never arrived. The bug predated the rewrite (the
original panel had the same pattern and click-to-move was never tested with
a real mouse).

**Rule:** selection and destructive actions happen on **release**, never on
press. Always verify with real OS input, not only with code-invoked
callbacks.

### 9. Assuming `GetEyeTrace()` collides with everything

The pocket stored nothing: `ply:GetEyeTrace()` **ignores** entities in
`COLLISION_GROUP_DEBRIS`, and every world item (`liferp_item`) is in that
group. Same class of error as #2: not checking how GMod actually traces.

**Rule:** trace explicitly with `util.TraceLine` + `MASK_ALL` and verify
the real hit against the concrete entity in the live client.

### 10. Translucent frame background (alpha 250) bleeding the 3D world

`theme.background` at 250 let the world show through in captures and in
game. A window background needs no alpha: it was an “aesthetic” number with
no requirement behind it.

**Rule:** opaque by default (255). Anything below 255 alpha needs a
documented reason (HUD decor veil, never the background of a data panel).

### 11. Desynced `clientFiles` lists (the module that “would not load”)

`cl_init.lua` and `gamemode/init.lua` each keep their own client file list
(`AddCSLuaFile`). A new file missing from the server list never reaches the
client: the `include` fails silently and dependents stay
`dependency_down`. A whole session was lost debugging this.

**Rule:** every new client file goes into **both** lists in the same
change. If a module comes up `dependency_down`, first check whether its
file even reached the client.

### 12. Verifying with tools that do not exercise the real path

`os_mouse_click`/`player_input` proved unreliable for this (OS mouse
coordinates ≠ game coordinates due to window offset, sub-frame clicks the
polling misses, `+attack` does work). Several rounds were spent chasing
false code bugs that were actually test-method artifacts.

**Rule:** calibrate every test tool before trusting it (SO↔game mouse
offset, whether the event reached the server). An unexpected negative
result is confirmed through two paths (e.g. direct callback + real input)
before touching code.

## Pre-delivery checklist for any UI

1. Did I check the GMod source or wiki for every API I use
   (`PANEL:...`, globals, hooks)? Note what was read if there was doubt.
2. Do I enumerate with the real API (e.g. `file.Find` recursion including
   folders) instead of hand-written lists?
3. Is every enum a dropdown, every ranged number a slider, every
   class/file chosen through a visual search? No text input as the only
   path.
4. Are display names shown first and noise filtered on the server
   (relevance + state filters with counters)?
5. Are margins consistent with the inventory: padding 12, aligned
   columns, no full-width help text?
6. Tested in the real client at 1280×600 with real input (click, drag,
   keyboard), captures of every state (normal, empty, error, edge)?
7. Is `tools/test.ps1` green and free of GMod-API mocks?
8. Are new client files in an auto-discovered `client/<domain>/` folder (no manual `clientFiles` list)?

## Reference standard

The inventory panel (`client/inventory_panel/`) is the layout
reference: large centered window, cells with a 1px inset, full-footprint
drag with preview, inspector on the right. Every new interface is measured
against that panel, not against the generic admin panel.
