-- luacheck config for Turret Ammo Orders. Run from the repo root:
--   luacheck --config tests/.luacheckrc TurretAmmoOrders/Lua tests/run_tests.lua tests/bench.lua
-- MoonSharp (the LuaCs interpreter) is close to Lua 5.2.
std = "lua52"
max_line_length = 120

-- Engine globals provided by LuaCs, read-only for the mod.
local luacs_globals = {
    "CLIENT",
    "SERVER",
    "Game",
    "Hook",
    "Timer",
    "LuaUserData",
    "Submarine",
    "Character",
    "ItemPrefab",
    "Identifier",
    "TextManager",
    -- Client GUI, input, and Mod Settings globals (LuaCs LibClient / LibShared / ConfigService).
    "GUI",
    "Vector2",
    "Color",
    "PlayerInput",
    "Keys",
    "ConfigService",
    "SettingControl",
    "SettingBase",
    "ContentPackageManager",
}

-- require: on MoonSharp the test runner supplies its own (top of tests/run_tests.lua).
-- print: swapped in tests to capture [TurretAmmoOrders] log lines.
-- TurretAmmoOrders: single shared API table exported by turretammo.lua and read by turretammo_panel.lua.
local test_globals = { "print", "require", "TurretAmmoOrders" }
for _, name in ipairs(luacs_globals) do
    test_globals[#test_globals + 1] = name
end

files["TurretAmmoOrders/Lua"] = {
    read_globals = luacs_globals,
}

-- Single mod API table (STANDARDS.md): defined by turretammo.lua, read by turretammo_panel.lua.
files["TurretAmmoOrders/Lua/Autorun/turretammo.lua"] = {
    globals = { "TurretAmmoOrders" },
}
files["TurretAmmoOrders/Lua/Autorun/turretammo_panel.lua"] = {
    read_globals = { "TurretAmmoOrders" },
}

-- The test runner and benchmark define stubs for the same globals and swap print/require.
files["tests/run_tests.lua"] = {
    globals = test_globals,
}
files["tests/bench.lua"] = {
    globals = test_globals,
}
