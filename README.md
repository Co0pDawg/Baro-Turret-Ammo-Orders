# Turret Ammo Orders

**Turret Ammo Orders** is a standalone MIT Barotrauma mod (Lua only, through LuaCsForBarotrauma; no C# required). Set a wanted ammo type on a turret and crew bots swap its loader's box straight away — pulling any part-used box, storing it, and loading the chosen type.

Drive choices, clears, and sends from the in-game **picker panel** (**F6** by default, singleplayer) or from the `turretammo` F3 console command.

## Requirements

- Barotrauma **1.15.38.1**
- **LuaCsForBarotrauma** (Workshop id 2559634234), enabled. No C# scripting is needed ("Enable CSharp" can stay off).
- Runs in **singleplayer** (swap logic + picker panel) and on a **server** (swap logic + console command). On a multiplayer client neither the swap logic nor the panel registers anything and nothing errors.

## Install

1. Copy (or link) the `TurretAmmoOrders` folder into `<Barotrauma install>\LocalMods\TurretAmmoOrders`.
2. In the main menu, go to **Settings -> Mods**, enable **LuaCsForBarotrauma** and **Turret Ammo Orders**.
3. Start or load a singleplayer round. The F3 console prints `[TurretAmmoOrders] loaded (v0.3.0)` and `[TurretAmmoOrders] panel ready`.

## In-game picker panel (singleplayer)

- **Open / close:** press **F6** (rebindable under **Settings -> Mod Settings -> Turret Ammo Orders -> Open the ammo panel** (`PanelKey`); press **Apply** for changes to take effect — note that LuaCs's Mod Settings **Reset** button sets control bindings to `NumLock`, not `F6`). **Esc** or the **X** button (`Close` tooltip) closes the panel. The header includes a legend for **Your choice** (orange outline) and **Loaded now** (green bar). The game keeps running unless **Pause the game while the panel is open** (`PauseOnOpen`, off by default) is ticked on the same settings page: then opening pauses and closing unpauses, and bots start on your choices once it closes. The game's free camera (pan and zoom) works while paused, and the panel does not pause when no character is controlled (`Character.Controlled` is `nil`). The key does nothing while typing in a text box, in a blocking menu, or outside a round. If the Mod Settings key is unavailable, the panel falls back to **F6** and shows `(key setting unavailable: using F6)` in its title; if the pause setting is unavailable or fails to pause, the title notes `(pause unavailable)` or `(pause failed)`.
- **Rows:** lists only turrets whose loader was found with an `ItemContainer` (thrusters without links and empty hardpoints with no container are hidden in the panel; if every turret is filtered out, it shows `No turrets with an ammo loader on the main submarine.`). Multi-slot loaders keep a row showing `Multi-slot loader: not supported yet` with no icons. Turrets sharing a display name are numbered `1`, `2`, ... over the shown rows, and hovering a turret name shows `console index <n>` (indexes sent to the API and shown by `turretammo list` are never renumbered). Every row has the same height: left = turret name over crew line (bot name, `You / a player`, or `Unmanned`); middle = square ammo icon tiles; right = colour-coded status line over the bot picker and **Send** when offered.
- **Ammo icon tiles:** single-slot loaders show one square button per ammo type (types aboard + chosen type + loaded type, even at `x0` spare, ordered by name). Icons use `ItemPrefab.InventoryIcon` (else `Sprite`) with the matching prefab colour, scale-to-fit; a texture not yet in memory loads in the background (`LoadAsynchronously`), one already loaded draws at once (resolved once per identifier per round; missing sprites or errors fall back to the display name as text and log once). Count (`x3`) appears at the bottom right; a tile is dimmed when it has `x0` spare and is not the loaded type. Up to 7 tiles draw at full size; more shrink to fit. The chosen tile has an orange border and adds `Click again to clear` to its tooltip — clicking the chosen tile clears the choice (no separate Clear button), and clicking another sets it. The loaded type's tile has a green bar along its bottom edge sized to its condition percent.
- **Status line & Send:** status shows, in priority order: `No choice: bots reload as usual` (grey), `<bot> is swapping to <ammo>` (orange), `Retrying in <n> s` (orange; after a failed swap, for at least 30 s, and for as long as every spare box of that type is being skipped, up to 180 s), `Ready: <ammo>` (green), `None left: <ammo>` (red), `Waiting for <bot>` (orange), or `Send a bot: <ammo>` (orange). When a single-slot turret has no bot gunner, its loader does not hold the chosen type, and at least one spare box is aboard, a dropdown of living player-team bots (selected by character ID, duplicate names labelled `Name`, `Name (2)`, ...) and a **Send** button appear (disabled while swapping, retrying, or when no living bots exist).
- **Footer & refresh:** a single-line footer shows the last action result, or the newest swap event when it is newer (plus ` | swap logic disabled this round` when swap logic is disabled); the full event log stays in the F3 console and `turretammo status`. First open shows `Reading turrets...` until the first budgeted scan completes; initial draws, full rebuilds (only when turret IDs or their order change), and reopening in the same round with cached data build at most 2 rows per think (`ROWS_PER_BUILD = 2`), and only 1 when that row already took 6 ms (`ROW_BUILD_BUDGET`), starting in the opening think, laying out each built row top-down via `Recalculate()` in the think that builds it so already-built rows work immediately. While open, scans are spread across thinks (aiming for ~2 ms steady / ~6 ms first scan, identifier-first box filtering, turrets cached up to 30 s); a finished scan is then drawn in separate thinks, updating counts, dimming, border, bar width, tooltip, crew, and status in place (up to 4 rows per think) without rebuilding. When the turret list is unchanged but some rows change structure (tiles, Send shown, bot list, or multi-slot), only those rows rebuild inside their existing row frames (at most 2 per think, the clicked row first and in the click's own think), keeping other rows and scroll position intact; an open bot dropdown defers only its own row's rebuild (except after a click) without blocking other rows, and rebuilt rows drop their old dropdown widgets. Panel clicks resolve the turret from cache with no item scan and update or rebuild that row in the same tick. Closing the panel stops its own unfinished pass; with no gunner waiting on a count there is no work while closed. Closing logs `[TurretAmmoOrders] panel closed: worst step <ms> ms, <n> steps, <m> items, <k> rebuild(s)`. An API error on a click stays visible in the footer without closing the panel; a GUI build/refresh error closes the panel, logs one rate-limited `[TurretAmmoOrders]` line, carries the error's first line to the next open (it stays in the footer until your next click), and leaves console commands and bot swaps working.

## Console commands (`turretammo`)

Console commands run the same checks and swap logic as the picker panel and remain available as a fallback (and on servers); the panel uses its last completed scan count, while the console scans fresh:

| Command | What it does |
|---|---|
| `turretammo list` | Lists each turret on the main submarine with its index, name, loader (`multi-slot: not yet` for capacity > 1), loaded identifier and condition, wanted identifier, and usable ammo aboard outside turret loaders (`identifier x count`). |
| `turretammo set <index> <identifier>` | Validates that `<identifier>` is accepted by that turret's loader, refuses if another turret sharing the same loader wants a different type, and writes tag `ammowant:<identifier>` (Rule R1) onto the turret item (replaces any previous `ammowant:` tag; on a multi-slot loader this stores a choice that stays inactive until slice 2). |
| `turretammo clear <index\|all>` | Removes the `ammowant:` tag from one turret or all turrets on the main sub (`clear all` releases pending swaps only for turrets whose tag it cleared plus removed turrets). |
| `turretammo send <bot name> <turret index>` | Test aid for unmanned turrets: matches living player-team bots by exact case-insensitive name, then unique prefix, builds the same `AIObjectiveMoveItem` swap objective at `BasePriority = 75`, adds it to the bot's `ObjectiveManager.Objectives`, and prints `sent <bot name> to [<index>] <turret> (<identifier>)` on success (or the refusal reason). |
| `turretammo status` | Prints registered patches/hooks, pending swaps, active back-offs, and the last 10 events. |

## Shared Lua API (`TurretAmmoOrders`, unstable)

In singleplayer and on servers, `turretammo.lua` publishes one global table `TurretAmmoOrders` (not exposed on multiplayer clients) shared by the console commands and the picker panel. **This table is internal and unstable for other mods** — its shape may change between versions. Other mods that only need a turret's chosen ammo should read the persistent Rule R1 item tag `ammowant:<identifier>` directly.

- `TurretAmmoOrders.version` — mod version string (`"0.3.0"`).
- `TurretAmmoOrders.clock` — real intra-frame clock function (defaults to `os.clock`).
- `TurretAmmoOrders.set(index, identifier[, opts])` -> `(ok, message)` (optional `{ turret_id }` uses cached turret with no full scan)
- `TurretAmmoOrders.clear(index_or_all[, opts])` -> `(ok, message)`
- `TurretAmmoOrders.send(bot_id_or_name, index[, opts])` -> `(ok, message)` (accepts an exact living player-team character ID or a console bot name query)
- `TurretAmmoOrders.list_data()` -> `(ok, data_or_message)`
- `TurretAmmoOrders.status_data()` -> `(ok, data)`
- `TurretAmmoOrders.panel_step([on_before_build_entries])`, `panel_snapshot()`, `panel_pause()`, `panel_refresh_row(turret_id)` — internal resumable scan and cached-row helpers used by the picker panel.

## How it works

- **Rule R1 (wanted tag):** stored on the turret item as a single item tag `ammowant:<ammo prefab identifier>`. Setting replaces; clearing removes. Saved with the submarine and campaign; any mod can read it.
- **Single-slot loaders only (slice 1):** coilgun, chaingun, flak cannon, pulse laser, depth charge (`depthchargeloader`) and legacy single-slot railgun loaders (`Forward` / `Rear Railgun Loader`) are capacity 1 and are acted on. Loader selection picks the turret itself when tagged `turretammosource` with an `ItemContainer`, else the first linked `ItemContainer`; for bots (gunner and `send`), it skips loaders failing `IsInteractable(character)` or in `AIController.IgnoredItems` (matching `Turret.CrewAIOperate`), while `list` and `set` use the unfiltered pick. Multi-slot loaders (e.g. modern railgun `railgunloadersmall`, capacity 6) are marked `multi-slot: not yet` in `turretammo list`, and `set` stores a choice that stays inactive until slice 2. `set` refuses conflicting wanted types on two turrets sharing one loader.
- **Candidate box selection:** matches the wanted prefab identifier, `Condition > 0`, on the turret's submarine, accepted by the loader (`CanBeContained`), not ignored by AI for that bot, not inside any turret loader (including untagged legacy loaders), not in a living character's inventory other than the bot's, not reserved by another turret's pending swap, and not excluded on that turret by a recent abandon/timeout (180 s unpaused, cleared on `set`/`clear`). Picks highest `Condition`, then nearest to the loader.
- **Gunner swap:** `Hook.Patch` Before on `Turret.CrewAIOperate` injects an `AIObjectiveMoveItem` sub-objective (`Equip = true`, `RemoveExistingWhenNecessary = true`, `RemoveExistingMax = 1`, and `StoreRemovedItems = true` only when the replaced box has `Condition > 0`; empty boxes are dropped as vanilla does) when a player-team bot mans a turret that needs a swap and `objective.SubObjectives` is empty. Objective construction is wrapped in `pcall` (logs once and backs off 30 s without disabling the mod).
- **Guards & failure safety:** timeout, back-off, caches and box exclusions run on an unpaused mod clock (the clock stands still while the game is paused). Needs-swap decisions are cached per turret and bot (1 s normally; 5 s when no candidate exists); on the main submarine, a gunner reads candidate boxes from the shared budgeted scan (fresh within 2 s, stepped across core `think` ticks while the panel is closed) so `CrewAIOperate` never runs a whole-sub scan in one frame, while turrets off the main submarine keep direct search comparing prefab identifier before any component or tag lookup. If a core shared-scan step throws, it logs a rate-limited line, drops the failing pass, and falls back to direct gunner search for 30 s without disabling the mod. Calls of 15 ms or more in `send`, gunner `CrewAIOperate`, or core `think` log a rate-limited `[TurretAmmoOrders] slow <send|gunner|think>: <ms> ms` line. One swap objective per turret at a time across gunner and `send` paths, and `send` refuses while that bot has any pending swap (gunner or `send`) or another active top-level `AIObjectiveMoveItem`. Every drop path (timeout, `set` to another type, `clear`, `clear all`, `roundEnd`, LuaCs `stop`, round-disable, detached objective, dead/removed bot, externally satisfied loader) goes through one release path that sets `Abandon = true` unless already completed, clears pending state, and logs `[TurretAmmoOrders] swap abandoned (<reason>)`. Detached objectives, dead/removed bots, externally satisfied loaders, and completed-then-lost deliveries do not back off; objective abandon or 60 s timeout triggers a 30 s back-off and 180 s box exclusion. Every patch and hook body is wrapped in `pcall`; a registration or non-constructor runtime failure logs a rate-limited `[TurretAmmoOrders]` line, disables the mod for the round, releases pending swaps, and leaves vanilla behaviour untouched.

## Known conflicts

- **KAIO (Advanced AI - Smarter Bots):** its setting **"Bots load nuclear ammo"** is off by default and blocks nuclear picks even on player orders, so selecting `nuclearshell` or `nucleardepthcharge` will be refused or undone while that setting is off.
- **KAIO loader task:** if a swap leaves a loader empty briefly, KAIO's automated loader task may refill it with the old ammo type (tracked in [TESTING.md](TESTING.md)).

## Development

- Packaging & settings: `TurretAmmoOrders/ModConfig.xml`, `TurretAmmoOrders/Config/Settings.xml`, `TurretAmmoOrders/Texts/English.xml`, `TurretAmmoOrders/filelist.xml`.
- Pure logic: `TurretAmmoOrders/Lua/TurretAmmoOrders/logic.lua`, `TurretAmmoOrders/Lua/TurretAmmoOrders/panel_model.lua`, and `TurretAmmoOrders/Lua/TurretAmmoOrders/scan.lua` (no game globals, Lua 5.2 / MoonSharp).
- Game glue: `TurretAmmoOrders/Lua/Autorun/turretammo.lua` (swap logic, console command, shared `TurretAmmoOrders` API) and `TurretAmmoOrders/Lua/Autorun/turretammo_panel.lua` (client-only singleplayer GUI).
- Offline tests (PUC-Rio Lua 5.4): `lua tests/run_tests.lua`
- Offline tests (MoonSharp): `pwsh -NoProfile -File tools/run_moonsharp.ps1`
- Offline benchmark (3,800 items, 15 turrets): `lua tests/bench.lua` or `pwsh -NoProfile -File tools/run_moonsharp.ps1 tests/bench.lua`
- Lint: `luacheck --config tests/.luacheckrc TurretAmmoOrders/Lua tests/run_tests.lua tests/bench.lua`
- Coding standards: [STANDARDS.md](STANDARDS.md). In-game test script: [TESTING.md](TESTING.md).

## License

MIT. See [LICENSE](LICENSE).
