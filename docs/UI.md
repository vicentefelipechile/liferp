# Interface

LifeRP uses native Derma controls with fixed, centered game menus, square panels and neutral gray surfaces. No dashboard sidebar, rounded decoration, DHTML or external assets.

## Player workspace

- **F4:** original native horizontal tabs only: Jobs, Shop, Properties, Character, Help and Admin. Inventory is not an F4 tab; it opens full-screen from `/inventory` or the pocket weapon. **Hard rule: do not add gameplay features (banking, payments, trade, contracts, crafting, market, collection, selling or similar) as F4 tabs.** Those are accessed from world entities/work objects (crafting stations, bank/service terminals, buyer points, collection nodes, clandestine points, player shops) that open dedicated work panels, plus their proximity commands (`/bank`, `/craft`, `/pay`, `/trade`, `/contracts`, `/market`, `/collect`, `/sell`, `/clandestine`).
- **Jobs / shop:** compact searchable rows, job color swatches, salary/slots or prices, and explicit empty results. Purchases show an in-flight state to prevent repeated clicks.
- **Inventory:** full-screen panel opened by `/inventory` or the pocket weapon's toggle (the pocket weapon must be present). It shows all carried grids together: bag, pocket and worn holders. Header states "Drag to move · R rotates · drag out drops · right-click actions · WASD + voice still work · R (pocket) closes". Left-click selects/deselects an item; right-click opens its contextual actions; only drag/drop moves items, with server-authoritative validation and an immediate redraw. The item inspector shows the selected item and available actions, with equipped items listed separately. A closed inventory does not reopen for a late snapshot reply.
- **Characters:** compact selection rows, Continue for the current character, slot availability, name validation and creation progress.
- **HUD:** one compact cluster per corner. Bottom-left: name, balance, job and salary, animated health/armor bars with numbers, a voice indicator and a low-health vignette. Bottom-right: weapon name and clip/reserve, with a blinking reload notice when empty. Center: a small dynamic crosshair, hidden for tools, in vehicles and while a menu or chat has focus. The native health, suit/battery, ammo and crosshair HUD is hidden (job, balance and arrest state still come from server pushes, and being jailed replaces the footer with a top-center countdown pill). Row heights and gaps are measured from the actual HUD fonts at draw time, so changing font sizes does not leave overlapping rows or clipped panels. HUD styles are a registrable client module (`HUDStyles` in `client/hud_styles.lua`, service `Register(id, spec)` / `Get(id)` / `List()`), not constants in `ui.lua`. Built-ins — neutral, synthwave (animated sun/grid), tactical (scrolling stripes, corner brackets, sweep) and arctic (aurora bands, drifting snow) — are selected per client with `liferp_hud_style <id>`; unknown ids fall back to neutral. Animated decoration is always drawn behind the style's translucent panel color, so text and bars stay on a flat, high-contrast veil in every style. Neutral is the static, decoration-free option. Reloading `HUDStyles` re-registers only the built-ins; styles registered by other files need those modules reloaded too. Static shortcut hints are no longer drawn permanently.
- **Notifications:** square bounded messages; long words wrap and the stack stays within the screen.
- **Dialogs:** themed confirmations and quantity prompts. Administrative confirmations retain frozen payloads and are invalidated when their owner closes.

## Staff workspace

The administration panel retains native tabs. Ordinary settings occupy one label/control row; descriptions are tooltips, not permanent paragraphs. Types, internal setting paths and default-value dumps are not shown.

- **Simple:** module-defined preset dropdowns. Fields requiring arbitrary text are available in Advanced instead.
- **Advanced:** module-defined numeric inputs/sliders, text fields, tool/channel lists and typed catalog forms.
- Switching modes preserves the draft. Non-preset values appear as **Personalizado** in Simple; choosing that entry does not replace the value.
- Settings and modules use native collapsible categories. Their open/closed state and the selected editor persist on the client.
- Catalog forms edit jobs, items, offers, map door prices and spawn/jail/release locations. Door and position capture use server-observed data.
- Audit entries are collapsed by default, with readable event names and optional details. Item inspection shows item, owner, location and quantity rather than an internal object.
- Import/export use saved files; no screen asks the administrator to edit JSON.

New edits invalidate the previously saved draft's publish button until saved again.

CAMI permissions and all server validation are unchanged. Hidden controls or disabled buttons are presentation, not authorization.

## Window behavior

Menus are centered, cannot be dragged or resized, and fit within the screen with a 16px outer margin. Lists scroll vertically; inventory equipment/actions move below the bag on narrower screens. Rebuilding inventory preserves its scroll offset. Closing it while a snapshot is pending does not reopen it when the reply arrives.

Labels never auto-grow over neighboring controls. Full label text is available in tooltips; long descriptions, rules, inspection results and audit details use bounded, scrollable read-only controls.

No user-selectable font scaling, alternative color themes or complete keyboard-navigation pass is included yet.

## Verification

The following UI mock checks were reported in the earlier pilot pass, but their harnesses are not present in this checkout. `tools/test.ps1` does **not** run them; it currently checks Lua 5.1 syntax, isolated chat transport and SQLite backup/restore only:

- Native-panel mocks for navigation, search filtering, paint callbacks and both HUD identity states.
- Horizontal/vertical child bounds and fixed menu sizes at 800x600, 1280x720 and 1920x1080.
- Non-draggable/non-resizable menus, native tabs, neutral surfaces and labels without automatic height growth.
- Long names/descriptions, multiline rules and unbroken 240-character notification strings.
- Minimum and maximum bag dimensions.
- Drag/drop authority, context-sensitive controls, confirmations and late inventory replies.
- Keeping the character picker open when F2 loads an already active character.
- Measured text clipping without splitting UTF-8 characters.
- Simple/Advanced switching, Custom preservation, preset application, compact row heights and category persistence.
- Catalog creation/edit/removal, reference validation, item/offer controls and repeated door/location capture.
- Readable audit/inspection output and invalidating publication after editing a saved draft.

These are **not screenshots or a live client pass**. The 2026-12-16 live pass (see [PILOT.md](PILOT.md#live-check--2026-12-16-h011)) confirmed F1/F2/F4 rendering, Shop bread purchase, full-screen `/inventory` with bag/pocket/equipped panes and reconnect persistence at 1280×600. It did not cover physical chat typing, drag/drop, rotation, context menus, scrolling, other resolutions, focus leaks or the 20-cycle pass; those remain pending and must be tested on a real client. Existing clients need fresh client Lua; do not restart an occupied development server without the tester's approval.
