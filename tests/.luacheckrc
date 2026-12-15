-- luacheck config for Turret Ammo Orders. Run from the repo root:
--   luacheck --config tests/.luacheckrc TurretAmmoOrders/Lua tests/run_tests.lua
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
}

-- require: on MoonSharp the test runner supplies its own (top of tests/run_tests.lua).
-- print: swapped in tests to capture [TurretAmmoOrders] log lines.
local test_globals = { "print", "require" }
for _, name in ipairs(luacs_globals) do
    test_globals[#test_globals + 1] = name
end

files["TurretAmmoOrders/Lua"] = {
    read_globals = luacs_globals,
}

-- The test runner defines stubs for the same globals and swaps print/require.
files["tests/run_tests.lua"] = {
    globals = test_globals,
}
