# Changelog

## 0.2.0 (Barotrauma 1.15.38.1)

Slice 3a: in-game singleplayer picker panel.

- Added LuaCs packaging (`TurretAmmoOrders/ModConfig.xml`, `TurretAmmoOrders/Config/Settings.xml`, `TurretAmmoOrders/Texts/English.xml`, `<Text>` entry in `TurretAmmoOrders/filelist.xml`) with Mod Settings page `"Turret Ammo Orders"` and client-only rebindable `"Open the ammo panel"` (`PanelKey`, default `F6`, with Apply/Reset tooltip). Bumped `TurretAmmoOrders/filelist.xml` to `0.2.0`.
- Added pure row and footer model `TurretAmmoOrders/Lua/TurretAmmoOrders/panel_model.lua` (loader state, real prefab display names, manned state, swap/back-off state, single-slot ammo buttons with `* ` chosen mark and `x0` out-of-stock retention, Send visibility disabled while swapping/backed off, bot sorting by name and ID with `"Name (2)"` duplicate disambiguation, footer result + disabled-round notice + last 5 events).
- Refactored `TurretAmmoOrders/Lua/Autorun/turretammo.lua` to expose one shared `TurretAmmoOrders` API table (`set`, `clear`, `send` accepting character ID or console bot name, `list_data` with single-pass bucketed free-box scan and `Turret.User` gunner detection, `status_data`) returning `(ok, message_or_data)` so the panel and `turretammo` console commands run the exact same code path without changing Slice 1 / P1–P13 swap behaviour.
- Added client-only singleplayer picker panel `TurretAmmoOrders/Lua/Autorun/turretammo_panel.lua` (rebindable key with visible F6 fallback title / `Esc` with previous-frame input-blocked guard / Close button, does not pause the game, zero work while closed, at-most-1 Hz status-before-list refresh while open + immediate refresh on click, non-closing API-throw error display, rate-limited GUI error logging carrying the last panel error to the next open, clean `stop` hook teardown on reload).
- Expanded `tests/run_tests.lua` and `tests/.luacheckrc` for `panel_model.lua`, shared `TurretAmmoOrders` API parity, `turretammo_panel.lua` integration, and Q1–Q12 coverage; updated `README.md` and `TESTING.md` (including spawn steps, empty/edge states, and runtime checks).

## 0.1.0 (Barotrauma 1.15.38.1)

Slice 1: console-driven bot ammo swap for single-slot turret loaders.

- Added Rule R1 persistent wanted-ammo tag (`ammowant:<ammo prefab identifier>`) on turret items.
- Added pure decision module `TurretAmmoOrders/Lua/TurretAmmoOrders/logic.lua` (tag read/write, needs-swap check, `StoreRemovedItems` check for `Condition > 0`, candidate selection excluding other living characters' inventories, pending-swap reservations and 180 s abandoned-box exclusions by highest Condition then nearest to loader, 1 s / 5 s no-candidate cache keyed by turret and bot, pending-swap classification for completion / completed-then-lost / externally satisfied / interrupted / abandon / 60 s timeout -> 30 s back-off, command parsing, ammo-aboard counting).
- Added `TurretAmmoOrders/Lua/Autorun/turretammo.lua` (unpaused mod clock skipping polls while `Game.Paused`, `Hook.Patch` Before on `Turret.CrewAIOperate` injecting `AIObjectiveMoveItem` with `pcall`-guarded construction, `think` pending-swap polling with detached-objective and live-bot checks, `roundEnd` and LuaCs `stop` hooks, unified release-and-log path on every drop including round-disable, vanilla `IsInteractable` / `IgnoredItems` loader filters, `turretammo` console command with `list`, `set` with shared-loader conflict check, `clear` / `clear all` scoped to cleared and removed turrets, `send` at priority 75 with per-bot any-path and foreign-`AIObjectiveMoveItem` guards, `status`, MP-client no-op, and round-disabling error guard).
- Added offline test suite (`tests/run_tests.lua`, `tests/.luacheckrc`, `tools/run_moonsharp.ps1`) and in-game test script (`TESTING.md`).
