# Changelog

## 0.1.0 (Barotrauma 1.15.38.1)

Slice 1: console-driven bot ammo swap for single-slot turret loaders.

- Added Rule R1 persistent wanted-ammo tag (`ammowant:<ammo prefab identifier>`) on turret items.
- Added pure decision module `TurretAmmoOrders/Lua/TurretAmmoOrders/logic.lua` (tag read/write, needs-swap check, `StoreRemovedItems` check for `Condition > 0`, candidate selection excluding other living characters' inventories, pending-swap reservations and 180 s abandoned-box exclusions by highest Condition then nearest to loader, 1 s / 5 s no-candidate cache keyed by turret and bot, pending-swap classification for completion / completed-then-lost / externally satisfied / interrupted / abandon / 60 s timeout -> 30 s back-off, command parsing, ammo-aboard counting).
- Added `TurretAmmoOrders/Lua/Autorun/turretammo.lua` (unpaused mod clock skipping polls while `Game.Paused`, `Hook.Patch` Before on `Turret.CrewAIOperate` injecting `AIObjectiveMoveItem` with `pcall`-guarded construction, `think` pending-swap polling with detached-objective and live-bot checks, `roundEnd` and LuaCs `stop` hooks, unified release-and-log path on every drop including round-disable, vanilla `IsInteractable` / `IgnoredItems` loader filters, `turretammo` console command with `list`, `set` with shared-loader conflict check, `clear` / `clear all` scoped to cleared and removed turrets, `send` at priority 75 with per-bot any-path and foreign-`AIObjectiveMoveItem` guards, `status`, MP-client no-op, and round-disabling error guard).
- Added offline test suite (`tests/run_tests.lua`, `tests/.luacheckrc`, `tools/run_moonsharp.ps1`) and in-game test script (`TESTING.md`).
