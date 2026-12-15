# Changelog

## 0.2.0 (Barotrauma 1.15.38.1)

Slice 3a: in-game singleplayer picker panel.

- Added LuaCs packaging (`TurretAmmoOrders/ModConfig.xml`, `TurretAmmoOrders/Config/Settings.xml`) with Mod Settings page `"Turret Ammo Orders"` and client-only rebindable `PanelKey` (default `F7`). Bumped `TurretAmmoOrders/filelist.xml` to `0.2.0`.
- Added pure row and footer model `TurretAmmoOrders/Lua/TurretAmmoOrders/panel_model.lua` (loader state, real prefab display names, manned state, swap/back-off state, single-slot ammo buttons with `* ` chosen mark and `x0` out-of-stock retention, Send visibility/bot sorting, footer result + last 5 events).
- Refactored `TurretAmmoOrders/Lua/Autorun/turretammo.lua` to expose one shared `TurretAmmoOrders` API table (`set`, `clear`, `send`, `list_data`, `status_data`) returning `(ok, message_or_data)` so the panel and `turretammo` console commands run the exact same code path without changing Slice 1 / P1–P13 swap behaviour.
- Added client-only singleplayer picker panel `TurretAmmoOrders/Lua/Autorun/turretammo_panel.lua` (rebindable key / `Esc` / Close button, does not pause the game, ignores key while a text box or blocking menu is open or outside a round, zero work while closed, at-most-1 Hz refresh while open + immediate refresh on click, `pcall`-guarded failure safety leaving console and swaps intact, clean `stop` hook teardown on reload).
- Expanded `tests/run_tests.lua` and `tests/.luacheckrc` for `panel_model.lua`, shared `TurretAmmoOrders` API parity, and `turretammo_panel.lua` integration; rewrote `TESTING.md` to drive every check from the picker panel with console fallbacks.

## 0.1.0 (Barotrauma 1.15.38.1)

Slice 1: console-driven bot ammo swap for single-slot turret loaders.

- Added Rule R1 persistent wanted-ammo tag (`ammowant:<ammo prefab identifier>`) on turret items.
- Added pure decision module `TurretAmmoOrders/Lua/TurretAmmoOrders/logic.lua` (tag read/write, needs-swap check, `StoreRemovedItems` check for `Condition > 0`, candidate selection excluding other living characters' inventories, pending-swap reservations and 180 s abandoned-box exclusions by highest Condition then nearest to loader, 1 s / 5 s no-candidate cache keyed by turret and bot, pending-swap classification for completion / completed-then-lost / externally satisfied / interrupted / abandon / 60 s timeout -> 30 s back-off, command parsing, ammo-aboard counting).
- Added `TurretAmmoOrders/Lua/Autorun/turretammo.lua` (unpaused mod clock skipping polls while `Game.Paused`, `Hook.Patch` Before on `Turret.CrewAIOperate` injecting `AIObjectiveMoveItem` with `pcall`-guarded construction, `think` pending-swap polling with detached-objective and live-bot checks, `roundEnd` and LuaCs `stop` hooks, unified release-and-log path on every drop including round-disable, vanilla `IsInteractable` / `IgnoredItems` loader filters, `turretammo` console command with `list`, `set` with shared-loader conflict check, `clear` / `clear all` scoped to cleared and removed turrets, `send` at priority 75 with per-bot any-path and foreign-`AIObjectiveMoveItem` guards, `status`, MP-client no-op, and round-disabling error guard).
- Added offline test suite (`tests/run_tests.lua`, `tests/.luacheckrc`, `tools/run_moonsharp.ps1`) and in-game test script (`TESTING.md`).
