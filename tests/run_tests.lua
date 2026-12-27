-- Unit tests for Turret Ammo Orders, run from the repo root on reference Lua or MoonSharp:
--   lua tests/run_tests.lua
--   pwsh -NoProfile -File tools/run_moonsharp.ps1
-- Part 1 tests the pure logic (Lua/TurretAmmoOrders/logic.lua).
-- Part 2 loads Lua/Autorun/turretammo.lua against stub game globals using real Barotrauma XML identifiers and tags.

local script_dir = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
local mod_lua_dir = script_dir .. "/../TurretAmmoOrders/Lua"
if package.path == nil then
    -- MoonSharp has no package.path or package.preload; supply a small require matching what tests need.
    package.path = mod_lua_dir .. "/?.lua"
    package.preload = {}
    require = function(name)
        if package.loaded[name] ~= nil then
            return package.loaded[name]
        end
        local loader = package.preload[name]
        if loader == nil then
            local file = package.path:gsub("%?", (name:gsub("%.", "/")))
            local chunk, err = loadfile(file)
            if chunk == nil then
                error("module '" .. name .. "' not found: " .. tostring(err), 2)
            end
            loader = chunk
        end
        local result = loader(name)
        if result == nil then
            result = true
        end
        package.loaded[name] = result
        return result
    end
else
    package.path = mod_lua_dir .. "/?.lua;" .. package.path
end

local passed, failed = 0, 0
local real_print = print

local function check(name, condition, detail)
    if condition then
        passed = passed + 1
    else
        failed = failed + 1
        real_print("FAIL " .. name .. (detail and (": " .. detail) or ""))
    end
end

local function eq(name, got, want)
    check(name, got == want, "got " .. tostring(got) .. ", want " .. tostring(want))
end

local function global_names()
    local names = {}
    for key in pairs(_G) do
        names[key] = true
    end
    return names
end

local function new_globals(before)
    local added = {}
    for key in pairs(_G) do
        if not before[key] then
            added[#added + 1] = tostring(key)
        end
    end
    -- Lower-cased keys: MoonSharp orders strings by culture, plain Lua by byte.
    table.sort(added, function(a, b) return a:lower() < b:lower() end)
    return table.concat(added, ",")
end

local function has_line(lines, needle)
    for _, line in ipairs(lines) do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

-- Real game XML data (Barotrauma 1.15.38.1, Content/Items/Weapons/*.xml and EnglishVanilla.xml).
local REAL_PREFABS = {
    -- Coilgun (coilgun.xml): coilgunloader cap=1, Containable items="coilgunammo"
    coilgunammobox = {
        id = "coilgunammobox", name = "Coilgun Ammunition Box",
        tags = { "coilgunequipment", "coilgunammo", "ammobox" },
    },
    physicoriumammobox = {
        id = "physicoriumammobox", name = "Physicorium Coilgun Ammunition Box",
        tags = { "coilgunequipment", "coilgunammo", "ammobox" },
    },
    coilgunammoboxexplosive = {
        id = "coilgunammoboxexplosive", name = "Explosive Coilgun Ammunition Box",
        tags = { "coilgunequipment", "coilgunammo", "ammobox" },
    },
    coilgunammoboxpiercing = {
        id = "coilgunammoboxpiercing", name = "Piercing Coilgun Ammunition Box",
        tags = { "coilgunequipment", "coilgunammo", "ammobox" },
    },
    coilgunharpoonbox = {
        id = "coilgunharpoonbox", name = "Coilgun Harpoon Box",
        tags = { "coilgunequipment", "coilgunammo", "ammobox", "noammobelt" },
    },
    -- Chaingun (chaingun.xml): chaingunloader cap=1, Containable items="chaingunammo"
    chaingunammobox = {
        id = "chaingunammobox", name = "Chaingun Ammunition Box",
        tags = { "chaingunequipment", "chaingunammo", "ammobox" },
    },
    chaingunammoboxphysicorium = {
        id = "chaingunammoboxphysicorium", name = "Physicorium Chaingun Ammunition Box",
        tags = { "chaingunequipment", "chaingunammo", "ammobox" },
    },
    chaingunammoboxshredder = {
        id = "chaingunammoboxshredder", name = "Shredder Chaingun Ammunition Box",
        tags = { "chaingunequipment", "chaingunammo", "ammobox" },
    },
    -- Flak (flakcannon.xml): flakcannonloader cap=1, Containable items="flakcannonammo"
    flakcannonammobox = {
        id = "flakcannonammobox", name = "Spreader Flak Shells Box",
        tags = { "flakcannonequipment", "flakcannonammo", "ammobox" },
    },
    flakcannondirectionalammobox = {
        id = "flakcannondirectionalammobox", name = "Focused Flak Shells Box",
        tags = { "flakcannonequipment", "flakcannonammo", "ammobox" },
    },
    flakcannonammoboxphysicorium = {
        id = "flakcannonammoboxphysicorium", name = "Physicorium Flak Shells Box",
        tags = { "flakcannonequipment", "flakcannonammo", "ammobox" },
    },
    flakcannonammoboxexplosive = {
        id = "flakcannonammoboxexplosive", name = "Explosive Flak Shells Box",
        tags = { "flakcannonequipment", "flakcannonammo", "ammobox" },
    },
    -- Pulse laser (pulselaser.xml): pulselaserloader cap=1, Containable items="pulselaserammo"
    pulselaserammobox = {
        id = "pulselaserammobox", name = "Pulse Laser Fuel Box",
        tags = { "pulselaserequipment", "pulselaserammo", "ammobox" },
    },
    pulselaserammoboxtrilaser = {
        id = "pulselaserammoboxtrilaser", name = "Pulse Tri-Laser Fuel Box",
        tags = { "pulselaserequipment", "pulselaserammo", "ammobox" },
    },
    pulselaserammobox_emp = {
        id = "pulselaserammobox_emp", name = "EMP Pulse Fuel Box",
        tags = { "pulselaserequipment", "pulselaserammo", "ammobox" },
    },
    pulselaserammobox_overcharge = {
        id = "pulselaserammobox_overcharge", name = "Overcharged Pulse Laser Fuel Box",
        tags = { "pulselaserequipment", "pulselaserammo", "ammobox" },
    },
    -- Railgun (railgun.xml): railgunloadersmall cap=6, Containable items="railgunammo"
    railgunshell = {
        id = "railgunshell", name = "Railgun Shell",
        tags = { "railgunequipment", "railgunammo" },
    },
    nuclearshell = {
        id = "nuclearshell", name = "Nuclear Railgun Shell",
        tags = { "railgunequipment", "railgunammo", "nuclearexplosive" },
    },
    alienshell = {
        id = "alienshell", name = "Physicorium Railgun Shell",
        tags = { "railgunequipment", "railgunammo" },
    },
    railguncanistershell = {
        id = "railguncanistershell", name = "Canister Railgun Shell",
        tags = { "railgunequipment", "railgunammo", "containershell" },
    },
    gravityshell = {
        id = "gravityshell", name = "Gravity Railgun Shell",
        tags = { "railgunequipment", "railgunammo" },
    },
}

-- Part 1: pure logic --------------------------------------------------------------------------

local globals_before_logic = global_names()
local logic = require("TurretAmmoOrders.logic")
eq("logic module leaks no globals", new_globals(globals_before_logic), "")

-- Rule R1: tag encoding, parsing, replacement, clearing.
eq("make_want_tag normalizes", logic.make_want_tag("  PhysicoriumAmmoBox "), "ammowant:physicoriumammobox")
eq("make_want_tag rejects empty", logic.make_want_tag("   "), nil)
eq("make_want_tag rejects comma", logic.make_want_tag("a,b"), nil)
eq("make_want_tag rejects space", logic.make_want_tag("a b"), nil)
eq("parse_want_tag extracts id", logic.parse_want_tag("ammowant:coilgunammoboxpiercing"), "coilgunammoboxpiercing")
eq("parse_want_tag is case-insensitive", logic.parse_want_tag("AmmoWant:ChaingunAmmoBoxShredder"),
    "chaingunammoboxshredder")
eq("parse_want_tag ignores other tags", logic.parse_want_tag("turret"), nil)
eq("parse_want_tag rejects empty suffix", logic.parse_want_tag("ammowant:"), nil)
eq("get_wanted_from_tags from string", logic.get_wanted_from_tags("turret,smallturret,ammowant:pulselaserammobox_emp"),
    "pulselaserammobox_emp")
eq("get_wanted_from_tags none", logic.get_wanted_from_tags("turret,smallturret"), nil)

local replaced, removed, added = logic.replace_wanted_in_tags(
    { "turret", "smallturret", "ammowant:coilgunammobox", "ammowant:coilgunammoboxpiercing" },
    "physicoriumammobox"
)
eq("replace removes all old ammowant tags", #removed, 2)
eq("replace adds exactly one tag", added, "ammowant:physicoriumammobox")
eq("replace preserves other tags and puts new one", table.concat(replaced, ","),
    "turret,smallturret,ammowant:physicoriumammobox")

local cleared, cleared_removed, cleared_added = logic.replace_wanted_in_tags(replaced, nil)
eq("clear removes ammowant tag", table.concat(cleared_removed, ","), "ammowant:physicoriumammobox")
eq("clear adds nothing", cleared_added, nil)
eq("clear keeps non-want tags", table.concat(cleared, ","), "turret,smallturret")

-- Needs swap (Behaviour 3) across real weapon capacities & identifiers.
local function box_desc(id, cond, opts)
    opts = opts or {}
    return {
        id = opts.id or 1,
        identifier = id,
        condition = cond,
        condition_pct = opts.condition_pct,
        removed = opts.removed == true,
        same_submarine = opts.same_submarine ~= false,
        can_be_contained = opts.can_be_contained ~= false,
        ignored_by_ai = opts.ignored_by_ai == true,
        in_turret_loader = opts.in_turret_loader == true,
        in_other_character_inventory = opts.in_other_character_inventory == true,
        reserved_by_other_turret = opts.reserved_by_other_turret == true,
        excluded_for_turret = opts.excluded_for_turret == true,
        x = opts.x or 0,
        y = opts.y or 0,
    }
end

local mismatched, reason = logic.is_loader_mismatched("physicoriumammobox", 1,
    { { identifier = "coilgunammobox", condition = 80 } })
eq("coilgun cap 1 mismatch: true", mismatched, true)
eq("coilgun cap 1 mismatch: reason", reason, "mismatch")

mismatched, reason = logic.is_loader_mismatched("physicoriumammobox", 1,
    { { identifier = "physicoriumammobox", condition = 50 } })
eq("coilgun already loaded: false", mismatched, false)
eq("coilgun already loaded: reason", reason, "already_loaded")

mismatched = logic.is_loader_mismatched("physicoriumammobox", 1,
    { { identifier = "physicoriumammobox", condition = 0 } })
eq("coilgun empty wanted box (Condition == 0): needs swap", mismatched, true)

mismatched = logic.is_loader_mismatched("chaingunammoboxshredder", 1, {})
eq("chaingun empty loader with want: needs swap", mismatched, true)

mismatched = logic.is_loader_mismatched("flakcannonammoboxexplosive", 1,
    { { identifier = "flakcannonammobox", condition = 100 } })
eq("flak cap 1 mismatch: true", mismatched, true)

mismatched = logic.is_loader_mismatched("pulselaserammobox_overcharge", 1,
    { { identifier = "pulselaserammobox", condition = 40 } })
eq("pulse laser cap 1 mismatch: true", mismatched, true)

-- S1: loader modes. A loader with one slot is "single"; with more it is "refill" when it is a railgun loader (the
-- caller reads the tag) and "multi" otherwise; a capacity that is not a number of slots has no mode.
eq("S1: cap 1 is single", logic.loader_mode(1, false), "single")
eq("S1: cap 1 stays single with the railgun tag (legacy single railgun loaders)", logic.loader_mode(1, true), "single")
eq("S1: cap 6 railgun loader is refill", logic.loader_mode(6, true), "refill")
eq("S1: legacy cap 5 railgun loader is refill", logic.loader_mode(5, true), "refill")
eq("S1: cap 6 loader without the railgun tag is multi", logic.loader_mode(6, false), "multi")
eq("S1: no tag information counts as multi", logic.loader_mode(2, nil), "multi")
eq("S1: capacity 0 has no mode", logic.loader_mode(0, true), nil)
eq("S1: capacity nil has no mode", logic.loader_mode(nil, true), nil)
eq("S1: only single and refill are acted on",
    tostring(logic.is_loader_mode_acted_on("single")) .. tostring(logic.is_loader_mode_acted_on("refill"))
        .. tostring(logic.is_loader_mode_acted_on("multi")) .. tostring(logic.is_loader_mode_acted_on(nil)),
    "truetruefalsefalse")

mismatched, reason = logic.is_loader_mismatched("nuclearshell", 6,
    { { identifier = "railgunshell", condition = 100 } })
eq("multi-slot loader without a mode: never acted on", mismatched, false)
eq("multi-slot loader without a mode: reason is multi_slot", reason, "multi_slot")
mismatched, reason = logic.is_loader_mismatched("nuclearshell", 6, {}, "multi")
eq("a multi loader is left alone even when empty", tostring(mismatched) .. " " .. reason, "false multi_slot")

-- R1 & R4: a refill loader needs a fetch whenever it holds no usable shell of the pick (even if other shells are in
-- it or it is full). If a usable shell of the pick is in the loader, no fetch is needed (R2 reorders it if behind).
mismatched, reason = logic.is_loader_mismatched("nuclearshell", 6,
    { { identifier = "railgunshell", condition = 100 } }, "refill")
eq("refill: other shells in the loader still trigger fetch", tostring(mismatched) .. " " .. reason, "true mismatch")
mismatched, reason = logic.is_loader_mismatched("nuclearshell", 6,
    { { identifier = "nuclearshell", condition = 100 }, { identifier = "railgunshell", condition = 100 } },
    "refill", "one")
eq("refill (Load one): pick already in loader needs no fetch", tostring(mismatched) .. " " .. reason,
    "false already_loaded")
mismatched, reason = logic.is_loader_mismatched("nuclearshell", 6,
    { { identifier = "railgunshell", condition = 100 }, { identifier = "nuclearshell", condition = 100 } },
    "refill", "one")
eq("refill (Load one): pick behind another shell needs no fetch (reordered in place)",
    tostring(mismatched) .. " " .. reason, "false already_loaded")
mismatched, reason = logic.is_loader_mismatched("nuclearshell", 6, {}, "refill")
eq("refill: an empty loader takes the choice", tostring(mismatched) .. " " .. reason, "true mismatch")
mismatched = logic.is_loader_mismatched("nuclearshell", 6,
    { { identifier = "railgunshell", condition = 0 }, { identifier = "railgunshell", condition = 0 } }, "refill")
eq("refill: shells with no condition left do not count", mismatched, true)
mismatched, reason = logic.is_loader_mismatched(nil, 6, {}, "refill")
eq("refill: no choice, nothing to do", tostring(mismatched) .. " " .. reason, "false no_want")
mismatched, reason = logic.is_loader_mismatched("nuclearshell", 0, {}, "refill")
eq("refill: a loader without slots is invalid", tostring(mismatched) .. " " .. reason, "false invalid_capacity")
mismatched = logic.is_loader_mismatched("physicoriumammobox", 1,
    { { identifier = "coilgunammobox", condition = 100 } }, "single")
eq("single: an explicit mode changes nothing", mismatched, true)

-- R1: next shell (lowest occupied slot, whatever its condition) determines satisfaction on a refill loader.
eq("R1: is_next_shell_wanted true when slot 0 is usable pick",
    logic.is_next_shell_wanted("nuclearshell", {
        { identifier = "nuclearshell", condition = 100 },
        { identifier = "railgunshell", condition = 100 },
    }), true)
eq("R1: is_next_shell_wanted false when pick is behind another shell",
    logic.is_next_shell_wanted("nuclearshell", {
        { identifier = "railgunshell", condition = 100 },
        { identifier = "nuclearshell", condition = 100 },
    }), false)
eq("R1: is_next_shell_wanted false when first slot is broken pick",
    logic.is_next_shell_wanted("nuclearshell", {
        { identifier = "nuclearshell", condition = 0 },
        { identifier = "nuclearshell", condition = 100 },
    }), false)
eq("R1: is_next_shell_wanted false when first slot is broken foreign shell",
    logic.is_next_shell_wanted("nuclearshell", {
        { identifier = "railgunshell", condition = 0 },
        { identifier = "nuclearshell", condition = 100 },
    }), false)
eq("R1: is_next_shell_wanted false on empty loader", logic.is_next_shell_wanted("nuclearshell", {}), false)
eq("R1: is_next_shell_wanted false without want", logic.is_next_shell_wanted(nil, {
    { identifier = "nuclearshell", condition = 100 },
}), false)

mismatched, reason = logic.is_loader_mismatched(nil, 1, { { identifier = "coilgunammobox", condition = 100 } })
eq("no want: false", mismatched, false)
eq("no want reason", reason, "no_want")

local need, need_reason = logic.is_swap_needed("physicoriumammobox", 1,
    { { identifier = "coilgunammobox", condition = 100 } }, nil)
eq("is_swap_needed with no candidate: false", need, false)
eq("is_swap_needed no_candidate reason", need_reason, "no_candidate")

need, need_reason = logic.is_swap_needed("physicoriumammobox", 1,
    { { identifier = "coilgunammobox", condition = 100 } }, box_desc("physicoriumammobox", 100))
eq("is_swap_needed with candidate: true", need, true)
eq("is_swap_needed reason", need_reason, "needs_swap")

need, need_reason = logic.is_swap_needed("nuclearshell", 6,
    { { identifier = "railgunshell", condition = 100 } }, box_desc("nuclearshell", 100))
eq("is_swap_needed multi-slot loader without a mode: false even with candidate", need, false)
eq("is_swap_needed multi-slot reason", need_reason, "multi_slot")

need, need_reason = logic.is_swap_needed("nuclearshell", 6,
    { { identifier = "railgunshell", condition = 100 } }, box_desc("nuclearshell", 100), "refill")
eq("R4: refill with other shells and a candidate: swap at once",
    tostring(need) .. " " .. need_reason, "true needs_swap")
need, need_reason = logic.is_swap_needed("nuclearshell", 6,
    { { identifier = "railgunshell", condition = 100 }, { identifier = "nuclearshell", condition = 100 } },
    box_desc("nuclearshell", 100), "refill", "one")
eq("R2/R4 (Load one): refill already holding pick shell: no swap",
    tostring(need) .. " " .. need_reason, "false already_loaded")
need, need_reason = logic.is_swap_needed("nuclearshell", 6, {}, box_desc("nuclearshell", 100), "refill")
eq("R4: refill with an empty loader and a candidate: swap", tostring(need) .. " " .. need_reason, "true needs_swap")
need, need_reason = logic.is_swap_needed("nuclearshell", 6, {}, nil, "refill")
eq("R5: refill with an empty loader and no candidate: no swap", tostring(need) .. " " .. need_reason,
    "false no_candidate")

-- S1: the usable items of a loader by type, first to fire first.
local groups = logic.group_loaded_items({
    { identifier = "railgunshell", name = "Railgun Shell", condition = 100, condition_pct = 100 },
    { identifier = "nuclearshell", name = "Nuclear Shell", condition = 100, condition_pct = 100 },
    { identifier = "railgunshell", name = "Railgun Shell", condition = 60, condition_pct = 60 },
    { identifier = "alienshell", condition = 0, condition_pct = 0 },
    { identifier = "RailgunShell", condition = 100 },
})
eq("S1: grouped by type in firing order", #groups .. " " .. groups[1].identifier .. " " .. groups[2].identifier,
    "2 railgunshell nuclearshell")
eq("S1: group counts", groups[1].count .. " " .. groups[2].count, "3 1")
eq("S1: group keeps the first name seen", groups[1].name, "Railgun Shell")
eq("S1: group condition is the best of the type", groups[1].condition_pct, 100)
eq("S1: empty items are left out", #logic.group_loaded_items({ { identifier = "a", condition = 0 } }), 0)
eq("S1: no contents, no groups", #logic.group_loaded_items(nil), 0)

-- StoreRemovedItems (Behaviour 7): true only when replaced box has Condition > 0.
eq("has_usable_item_to_store: part-used box -> true",
    logic.has_usable_item_to_store({ { identifier = "coilgunammobox", condition = 50 } }), true)
eq("has_usable_item_to_store: empty box (Condition == 0) -> false",
    logic.has_usable_item_to_store({ { identifier = "coilgunammobox", condition = 0 } }), false)
eq("has_usable_item_to_store: empty loader -> false",
    logic.has_usable_item_to_store({}), false)

-- Candidate choice (Behaviour 4 / E1): filter + lowest condition percentage above 0, then nearest, then lowest id.
local candidates = {
    box_desc("physicoriumammobox", 0, { id = 10, x = 0, y = 0 }),                                  -- empty
    box_desc("physicoriumammobox", 100, { id = 11, x = 0, y = 0, same_submarine = false }),        -- other sub
    box_desc("physicoriumammobox", 100, { id = 12, x = 0, y = 0, can_be_contained = false }),      -- rejected
    box_desc("physicoriumammobox", 100, { id = 13, x = 0, y = 0, ignored_by_ai = true }),          -- ignored
    box_desc("physicoriumammobox", 100, { id = 14, x = 0, y = 0, in_turret_loader = true }),       -- in loader
    box_desc("physicoriumammobox", 100, { id = 23, x = 0, y = 0, in_other_character_inventory = true }), -- held
    box_desc("physicoriumammobox", 100, { id = 24, x = 0, y = 0, reserved_by_other_turret = true }),     -- reserved
    box_desc("physicoriumammobox", 100, { id = 27, x = 0, y = 0, excluded_for_turret = true }),          -- excluded
    box_desc("coilgunammobox", 100, { id = 15, x = 0, y = 0 }),                                    -- wrong id
    box_desc("physicoriumammobox", 100, { id = 19, x = 5, y = 0 }),                                -- full, very close
    box_desc("physicoriumammobox", 60, { id = 17, x = 500, y = 0 }),                               -- lower cond, far
    box_desc("physicoriumammobox", 60, { id = 18, x = 100, y = 0 }),                               -- tied lower, nearer
    box_desc("physicoriumammobox", 60, { id = 16, x = 100, y = 0 }), -- tied dist, lower id
}
local picked = logic.choose_candidate(candidates, "physicoriumammobox", 0, 0)
eq("E1 choose_candidate: lowest Condition wins over nearer fuller box, then nearest, then lowest id",
    picked and picked.id, 16)
eq("E1 choose_candidate: 5% box wins over 60% box (no lower limit)",
    logic.choose_candidate({
        box_desc("physicoriumammobox", 60, { id = 30, x = 10, y = 0 }),
        box_desc("physicoriumammobox", 5, { id = 31, x = 500, y = 0 }),
    }, "physicoriumammobox", 0, 0).id, 31)
eq("E1 choose_candidate: lower condition_pct wins even when raw Condition is higher (better-quality box)",
    logic.choose_candidate({
        box_desc("physicoriumammobox", 55, { id = 32, condition_pct = 55, x = 10, y = 0 }),
        box_desc("physicoriumammobox", 60, { id = 33, condition_pct = 50, x = 500, y = 0 }),
    }, "physicoriumammobox", 0, 0).id, 33)
eq("E1 choose_candidate: condition_pct <= 0 is ineligible",
    logic.choose_candidate({
        box_desc("physicoriumammobox", 10, { id = 34, condition_pct = 0 }),
    }, "physicoriumammobox", 0, 0), nil)

local only_ineligible = {
    box_desc("physicoriumammobox", 0, { id = 20 }),
    box_desc("physicoriumammobox", 100, { id = 21, in_turret_loader = true }),
    box_desc("physicoriumammobox", 100, { id = 22, ignored_by_ai = true }),
    box_desc("physicoriumammobox", 100, { id = 25, in_other_character_inventory = true }),
    box_desc("physicoriumammobox", 100, { id = 26, reserved_by_other_turret = true }),
}
eq("choose_candidate returns nil when all filtered out",
    logic.choose_candidate(only_ineligible, "physicoriumammobox", 0, 0), nil)

-- Cache TTL (1 s normal, 5 s no_candidate, keyed by turret and bot), pending swap lifecycle,
-- reservations, exclusions, 60 s timeout, 30 s back-off.
local st = logic.new_state()
logic.set_cached_decision(st, 100, 7, 10.0, { needs = false, reason = "no_want" })
check("cache hit at +0.99 s", logic.get_cached_decision(st, 100, 7, 10.99) ~= nil)
eq("cache miss for different bot on same turret", logic.get_cached_decision(st, 100, 8, 10.5), nil)
eq("cache miss at +1.0 s", logic.get_cached_decision(st, 100, 7, 11.0), nil)

logic.set_cached_decision(st, 101, 7, 10.0, { needs = false, reason = "no_candidate" })
check("no_candidate cache hit at +1.5 s", logic.get_cached_decision(st, 101, 7, 11.5) ~= nil)
check("no_candidate cache hit at +4.99 s", logic.get_cached_decision(st, 101, 7, 14.99) ~= nil)
eq("no_candidate cache miss at +5.0 s", logic.get_cached_decision(st, 101, 7, 15.0), nil)

logic.start_pending_swap(st, 100, 20.0, {
    wanted = "physicoriumammobox", bot_id = 7, bot_name = "Bob", turret_name = "Coilgun", box_id = 403, via = "send",
})
eq("has_pending_swap true", logic.has_pending_swap(st, 100), true)
eq("is_box_reserved true for another turret", logic.is_box_reserved(st, 403, 102), true)
eq("is_box_reserved false for owning turret", logic.is_box_reserved(st, 403, 100), false)
eq("is_box_reserved false for unreserved box", logic.is_box_reserved(st, 404, 102), false)
eq("find_pending_for_bot finds same bot on other turret",
    logic.find_pending_for_bot(st, 7, "Bob", 102).turret_id, 100)
eq("find_pending_for_bot excludes own turret", logic.find_pending_for_bot(st, 7, "Bob", 100), nil)
eq("find_pending_for_bot ignores different bot", logic.find_pending_for_bot(st, 8, "Cara", 102), nil)
logic.start_pending_swap(st, 103, 21.0, {
    wanted = "chaingunammoboxshredder", bot_id = 8, bot_name = "Cara", turret_name = "Chaingun", via = "gunner",
})
eq("find_pending_for_bot also matches via='gunner'",
    logic.find_pending_for_bot(st, 8, "Cara", 104).turret_id, 103)
logic.clear_pending_swap(st, 103)
local outcome = logic.poll_pending_swap(st, 100, 50.0, false, false, false, true, true)
eq("pending at 30 s", outcome, "pending")
outcome = logic.poll_pending_swap(st, 100, 55.0, true, true, false, false, true)
eq("completed when loader has wanted and objective completed", outcome, "completed")
eq("pending cleared on completion", logic.has_pending_swap(st, 100), false)
eq("box no longer reserved after completion", logic.is_box_reserved(st, 403, 102), false)
eq("no back-off on completion", logic.is_backed_off(st, 100, 55.0), false)

-- Objective completed while loader lacks wanted ammo: completed_lost, no back-off, no exclusion.
logic.start_pending_swap(st, 100, 60.0, {
    wanted = "physicoriumammobox", bot_name = "Bob", turret_name = "Coilgun", box_id = 403,
})
eq("completed then lost outcome",
    logic.poll_pending_swap(st, 100, 65.0, false, true, false, false, true), "completed_lost")
eq("completed then lost sets no back-off", logic.is_backed_off(st, 100, 65.0), false)
eq("completed then lost does not exclude box", logic.is_box_excluded(st, 100, 403, 65.0), false)

-- Loader externally satisfied while objective still running: externally_satisfied, no back-off.
logic.start_pending_swap(st, 100, 70.0, {
    wanted = "physicoriumammobox", bot_name = "Bob", turret_name = "Coilgun", box_id = 403,
})
eq("externally satisfied outcome",
    logic.poll_pending_swap(st, 100, 75.0, true, false, false, true, true), "externally_satisfied")
eq("externally satisfied sets no back-off", logic.is_backed_off(st, 100, 75.0), false)

do
    -- R6: a pending fetch into a refill loader ends early ONLY when the loader gets a usable pick shell some other way
    -- (externally_satisfied). Foreign shells do not call the bot off.
    logic.start_pending_swap(st, 100, 76.0, {
        wanted = "nuclearshell", bot_name = "Bob", turret_name = "Railgun", box_id = 403, is_refill = true,
    })
    eq("a pending swap remembers a refill loader", st.pending[100].is_refill, true)
    local refill_entry_pending = st.pending[100]
    eq("R6: refill fetch stays pending when loader lacks pick",
        logic.classify_pending_swap(refill_entry_pending, 77.0, false, false, false, true, true), "pending")
    eq("R6: swap's own shell in loader, objective done: completed",
        logic.classify_pending_swap(refill_entry_pending, 77.0, true, true, false, true, true), "completed")
    eq("R6: wanted type in loader before bot is done: externally_satisfied",
        logic.classify_pending_swap(refill_entry_pending, 77.0, true, false, false, true, true),
        "externally_satisfied")
    eq("R6: old swap times out as before",
        logic.classify_pending_swap(refill_entry_pending, 140.0, false, false, false, true, true), "timeout")
    eq("R6: externally_satisfied ends the swap without back-off or exclusion",
        logic.poll_pending_swap(st, 100, 77.0, true, false, false, true, true), "externally_satisfied")
    eq("R6: externally_satisfied sets no back-off", logic.is_backed_off(st, 100, 77.0), false)
    eq("R6: externally_satisfied does not exclude box", logic.is_box_excluded(st, 100, 403, 77.0), false)
    eq("R6: externally_satisfied clears pending swap", logic.has_pending_swap(st, 100), false)
    logic.start_pending_swap(st, 100, 78.0, { wanted = "nuclearshell", bot_name = "Bob", turret_name = "Coilgun" })
    eq("a swap without the refill field is not a refill swap", st.pending[100].is_refill, false)
    logic.clear_pending_swap(st, 100)

    -- R4: a refill loader full of broken or foreign shells still triggers a fetch (RemoveExistingMax = 1 makes room).
    local dead_shell = { identifier = "railgunshell", condition = 0 }
    local live_shell = { identifier = "railgunshell", condition = 100 }
    local function dead_shells(count)
        local list = {}
        for i = 1, count do
            list[i] = dead_shell
        end
        return list
    end
    local function refill_mismatch(contained)
        local needs, why = logic.is_loader_mismatched("nuclearshell", 6, contained, logic.LOADER_REFILL)
        return tostring(needs) .. " " .. why
    end
    eq("is_loader_mismatched: an empty refill loader", refill_mismatch({}), "true mismatch")
    eq("is_loader_mismatched: ... with some broken shells and room", refill_mismatch(dead_shells(5)), "true mismatch")
    eq("R4: is_loader_mismatched: full of broken shells still triggers fetch", refill_mismatch(dead_shells(6)),
        "true mismatch")
    eq("R4: is_loader_mismatched: usable foreign shell among broken ones still triggers fetch",
        refill_mismatch({ dead_shell, live_shell, dead_shell, dead_shell, dead_shell, dead_shell }),
        "true mismatch")
    eq("is_loader_mismatched: ... an unreadable list counts as mismatch", refill_mismatch(nil), "true mismatch")
    eq("R4: is_swap_needed: a loader full of broken shells with candidate swaps",
        logic.is_swap_needed("nuclearshell", 6, dead_shells(6), { id = 1 }, logic.LOADER_REFILL), true)
    eq("is_loader_mismatched: a single-slot loader holding a broken box is swapped as before",
        logic.is_loader_mismatched("nuclearshell", 1, dead_shells(1), logic.LOADER_SINGLE), true)
end

-- Detached objective or dead bot: interrupted, no back-off, no box exclusion.
logic.start_pending_swap(st, 100, 80.0, {
    wanted = "physicoriumammobox", bot_name = "Bob", turret_name = "Coilgun", box_id = 403,
})
eq("detached objective outcome is interrupted",
    logic.poll_pending_swap(st, 100, 85.0, false, false, false, false, true), "interrupted")
eq("detached sets no back-off", logic.is_backed_off(st, 100, 85.0), false)
eq("detached does not exclude box", logic.is_box_excluded(st, 100, 403, 85.0), false)

logic.start_pending_swap(st, 100, 86.0, {
    wanted = "physicoriumammobox", bot_name = "Bob", turret_name = "Coilgun", box_id = 403,
})
eq("dead bot outcome is interrupted",
    logic.poll_pending_swap(st, 100, 87.0, false, false, false, true, false), "interrupted")
eq("dead bot sets no back-off", logic.is_backed_off(st, 100, 87.0), false)

-- Abandon triggers 30 s back-off and 180 s box exclusion.
logic.start_pending_swap(st, 100, 100.0, {
    wanted = "physicoriumammobox", bot_name = "Bob", turret_name = "Coilgun", box_id = 403,
})
outcome = logic.poll_pending_swap(st, 100, 105.0, false, false, true, false, true)
eq("abandoned outcome", outcome, "abandoned")
eq("backed off at +29.9 s", logic.is_backed_off(st, 100, 134.9), true)
eq("back-off expires at +30.0 s", logic.is_backed_off(st, 100, 135.0), false)
eq("abandoned box excluded at +179.9 s", logic.is_box_excluded(st, 100, 403, 284.9), true)
eq("abandoned box not excluded for another turret", logic.is_box_excluded(st, 102, 403, 200.0), false)
eq("abandoned box exclusion expires at +180.0 s", logic.is_box_excluded(st, 100, 403, 285.0), false)

-- 60 s timeout without loader holding wanted triggers 30 s back-off and 180 s box exclusion.
logic.start_pending_swap(st, 200, 200.0, {
    wanted = "chaingunammoboxshredder", bot_name = "Al", turret_name = "Chaingun", box_id = 407,
})
eq("still pending at 59.9 s", logic.poll_pending_swap(st, 200, 259.9, false, false, false, true, true), "pending")
eq("timeout at 60.0 s", logic.poll_pending_swap(st, 200, 260.0, false, false, false, true, true), "timeout")
eq("timeout sets 30 s back-off", logic.is_backed_off(st, 200, 289.9), true)
eq("timeout back-off ends at +30 s", logic.is_backed_off(st, 200, 290.0), false)
eq("timeout excludes box for 180 s", logic.is_box_excluded(st, 200, 407, 439.9), true)
logic.clear_box_exclusions(st, 200)
;(function()
    local function id_of(box) return box.ID end
    local rst = logic.new_state()
    eq("retry: 0 with no skipped boxes", logic.seconds_until_box_allowed(rst, 1, { { ID = 5 } }, id_of, 10), 0)
    logic.exclude_box(rst, 1, 5, 10, 180)
    logic.exclude_box(rst, 1, 6, 50, 180)
    eq("retry: counts down to the first skipped box",
        logic.seconds_until_box_allowed(rst, 1, { { ID = 6 }, { ID = 5 } }, id_of, 60), 130)
    eq("retry: 0 when another box may be tried",
        logic.seconds_until_box_allowed(rst, 1, { { ID = 5 }, { ID = 7 } }, id_of, 60), 0)
    eq("retry: 0 once the first skip ends",
        logic.seconds_until_box_allowed(rst, 1, { { ID = 5 }, { ID = 6 } }, id_of, 190), 0)
    eq("retry: 0 for another turret", logic.seconds_until_box_allowed(rst, 2, { { ID = 5 } }, id_of, 60), 0)
    eq("retry: 0 with no boxes", logic.seconds_until_box_allowed(rst, 1, {}, id_of, 60), 0)
end)()
eq("clear_box_exclusions clears turret exclusion", logic.is_box_excluded(st, 200, 407, 261.0), false)

-- Events capped at last 10.
for i = 1, 14 do
    logic.record_event(st, i, "start", "ev" .. tostring(i))
end
eq("events capped at 10", #st.events, 10)
eq("oldest kept event is #5", st.events[1].message, "ev5")
eq("newest kept event is #14", st.events[10].message, "ev14")

-- Error rate limiting.
local err_times = {}
eq("is_report_due first time", logic.is_report_due(err_times, "h", 0, 10), true)
eq("is_report_due throttled within 10 s", logic.is_report_due(err_times, "h", 9.9, 10), false)
eq("is_report_due fires again at 10 s", logic.is_report_due(err_times, "h", 10.0, 10), true)

-- Command parsing (Behaviours 6 & 9).
eq("empty args -> help", logic.parse_command({}).cmd, "help")
eq("list -> list", logic.parse_command({ "list" }).cmd, "list")
eq("status -> status", logic.parse_command({ "STATUS" }).cmd, "status")
local p_set = logic.parse_command({ "set", "2", "PhysicoriumAmmoBox" })
eq("set cmd", p_set.cmd, "set")
eq("set index", p_set.index, 2)
eq("set identifier normalized", p_set.identifier, "physicoriumammobox")
eq("set invalid index -> error", logic.parse_command({ "set", "0", "coilgunammobox" }).cmd, "error")
eq("set missing arg -> error", logic.parse_command({ "set", "1" }).cmd, "error")
local p_clear_i = logic.parse_command({ "clear", "3" })
eq("clear index", p_clear_i.cmd .. ":" .. tostring(p_clear_i.index) .. ":" .. tostring(p_clear_i.all), "clear:3:false")
local p_clear_all = logic.parse_command({ "clear", "ALL" })
eq("clear all", p_clear_all.cmd .. ":" .. tostring(p_clear_all.all), "clear:true")
local p_send = logic.parse_command({ "send", "Artie", "Dolittle", "1" })
eq("send multi-word bot name", p_send.cmd .. ":" .. p_send.bot_name .. ":" .. tostring(p_send.index),
    "send:Artie Dolittle:1")
eq("send bad index -> error", logic.parse_command({ "send", "Artie", "abc" }).cmd, "error")
eq("unknown subcommand -> error", logic.parse_command({ "bogus" }).cmd, "error")

-- Bot name resolution.
local bot_list = { { name = "Artie Dolittle" }, { name = "Arthur Dent" }, { name = "Bob" } }
local resolved, match_kind = logic.resolve_bot_name("bob", bot_list)
eq("resolve_bot_name exact", resolved and resolved.name .. ":" .. match_kind, "Bob:exact")
resolved, match_kind = logic.resolve_bot_name("artie", bot_list)
eq("resolve_bot_name unique prefix", resolved and resolved.name .. ":" .. match_kind, "Artie Dolittle:prefix")
resolved, match_kind = logic.resolve_bot_name("art", bot_list)
eq("resolve_bot_name ambiguous", tostring(resolved) .. ":" .. match_kind, "nil:ambiguous")
resolved, match_kind = logic.resolve_bot_name("nobody", bot_list)
eq("resolve_bot_name not_found", tostring(resolved) .. ":" .. match_kind, "nil:not_found")

-- Q8: resolve_bot_by_id matches exact character ID only (never prefix/name).
local bot_id_list = {
    { id = 101, name = "Bob" },
    { id = 102, name = "Bob" },
    { id = 103, name = "Alice" },
}
resolved, match_kind = logic.resolve_bot_by_id(102, bot_id_list)
eq("Q8: resolve_bot_by_id exact second Bob", resolved and resolved.id, 102)
eq("Q8: resolve_bot_by_id match kind", match_kind, "id")
resolved, match_kind = logic.resolve_bot_by_id(999, bot_id_list)
eq("Q8: resolve_bot_by_id missing returns nil", tostring(resolved) .. ":" .. match_kind, "nil:not_found")
resolved, match_kind = logic.resolve_bot_by_id("102", bot_id_list)
eq("Q8: resolve_bot_by_id rejects string", tostring(resolved) .. ":" .. match_kind, "nil:not_found")

-- Ammo aboard count & list formatting.
local aboard_str = logic.count_ammo_aboard({
    box_desc("physicoriumammobox", 100),
    box_desc("coilgunammobox", 50),
    box_desc("physicoriumammobox", 80),
    box_desc("physicoriumammobox", 100, { in_turret_loader = true }),
    box_desc("coilgunammoboxexplosive", 0),
})
eq("count_ammo_aboard excludes loader & empty, sorts alphabetically",
    aboard_str, "coilgunammobox x 1, physicoriumammobox x 2")

local rail_line = logic.format_list_entry({
    index = 5,
    turret_name = "Railgun",
    loader_name = "Railgun Loader",
    capacity = 6,
    loaded_id = "railgunshell",
    loaded_condition = 100,
    wanted = "nuclearshell",
    aboard_text = "nuclearshell x 2, railgunshell x 4",
})
check("a multi-slot loader without a mode is marked multi-slot: not yet",
    string.find(rail_line, "multi-slot: not yet", 1, true) ~= nil, rail_line)

-- S1: a refill loader is listed with every shell type it holds and says when the choice is used.
local refill_line = logic.format_list_entry({
    index = 5,
    turret_name = "Railgun",
    loader_name = "Railgun Loader",
    capacity = 6,
    loader_mode = "refill",
    loaded_id = "railgunshell",
    loaded_condition = 100,
    contained = {
        { identifier = "railgunshell", condition = 100 },
        { identifier = "railgunshell", condition = 100 },
        { identifier = "nuclearshell", condition = 100 },
    },
    wanted = "nuclearshell",
    aboard_text = "nuclearshell x 2",
})
eq("R9: refill list entry", refill_line,
    "[5] Railgun | loader: Railgun Loader (cap 6, mode: Fill) | "
    .. "loaded: railgunshell x2, nuclearshell x1 | wanted: nuclearshell | aboard: nuclearshell x 2")
check("S1: refill list entry is not marked multi-slot", string.find(refill_line, "multi-slot", 1, true) == nil)
eq("S1: an empty refill loader lists as empty",
    string.find(logic.format_list_entry({
        index = 1, turret_name = "Railgun", loader_name = "Railgun Loader", capacity = 6, loader_mode = "refill",
        contained = {}, wanted = "nuclearshell", aboard_text = "none",
    }), "loaded: empty", 1, true) ~= nil, true)

-- Part 2: Autorun glue against stub game globals ----------------------------------------------

local clock = 0
local patches = {}
local hook_adds = {}
local commands = {}
local removed_commands = {}
local registered_types = {}
local OBJECTIVE_LIST_TYPE = "System.Collections.Generic.List`1[[Barotrauma.AIObjective, Barotrauma]]"
local created_statics = {}
local constructed_moves = {}
local printed = {}
local registration_order = {}

local function make_prefab(id, tags, name, icon_opts)
    local tag_set = {}
    for _, t in ipairs(tags or {}) do
        tag_set[string.lower(t)] = true
    end
    icon_opts = icon_opts or {}
    local inv_icon = icon_opts.inventory_icon
    if inv_icon == nil and not icon_opts.no_inventory_icon and not icon_opts.no_sprite then
        inv_icon = { _sprite_id = id, _kind = "inventory" }
    end
    local spr = icon_opts.sprite
    if spr == nil and not icon_opts.no_sprite then
        spr = { _sprite_id = id, _kind = "sprite" }
    end
    return {
        Identifier = { Value = id },
        Name = name ~= nil and { Value = name } or nil,
        Tags = tags or {},
        InventoryIcon = inv_icon,
        InventoryIconColor = icon_opts.inventory_icon_color or { R = 255, G = 255, B = 255, A = 255 },
        Sprite = spr,
        SpriteColor = icon_opts.sprite_color or { R = 255, G = 255, B = 255, A = 255 },
        _tag_set = tag_set,
    }
end

local prefab_map = {}
for id, spec in pairs(REAL_PREFABS) do
    prefab_map[id] = make_prefab(spec.id, spec.tags, spec.name)
end

local function make_item(opts)
    local tag_list = {}
    for _, t in ipairs(opts.tags or {}) do
        tag_list[#tag_list + 1] = t
    end
    local item = {
        ID = opts.id,
        Name = opts.name or opts.prefab_id,
        Prefab = opts.prefab or make_prefab(opts.prefab_id, opts.tags),
        Submarine = opts.submarine,
        Condition = opts.condition ~= nil and opts.condition or 100,
        ConditionPercentage = opts.condition_pct,
        Removed = opts.removed == true,
        Container = opts.container,
        RootContainer = opts.root_container,
        ParentInventory = opts.parent_inventory,
        ContainedItems = opts.contained or {},
        linkedTo = opts.linked_to or {},
        WorldPosition = { X = opts.x or 0, Y = opts.y or 0 },
        _tags = tag_list,
        _components = opts.components or {},
        _ignored_by_ai = opts.ignored_by_ai == true,
        _interactable = opts.interactable == nil and true or opts.interactable,
    }
    if opts.current_hull == false then
        item.CurrentHull = nil
    else
        item.CurrentHull = opts.current_hull or { _hull = true }
    end
    local function sync_tags_string()
        item.Tags = table.concat(item._tags, ",")
    end
    sync_tags_string()
    function item.GetTags()
        local out = {}
        for i, t in ipairs(item._tags) do
            out[i] = { Value = t }
        end
        return out
    end
    function item.HasTag(tag)
        local target = string.lower(type(tag) == "table" and tag.Value or tostring(tag))
        for _, t in ipairs(item._tags) do
            if string.lower(t) == target then
                return true
            end
        end
        return false
    end
    function item.AddTag(tag)
        local s = type(tag) == "table" and tag.Value or tostring(tag)
        local low = string.lower(s)
        for _, t in ipairs(item._tags) do
            if string.lower(t) == low then
                return
            end
        end
        item._tags[#item._tags + 1] = s
        sync_tags_string()
    end
    function item.RemoveTag(tag)
        local target = string.lower(type(tag) == "table" and tag.Value or tostring(tag))
        local kept = {}
        for _, t in ipairs(item._tags) do
            if string.lower(t) ~= target then
                kept[#kept + 1] = t
            end
        end
        item._tags = kept
        sync_tags_string()
    end
    function item.GetComponentString(name)
        return item._components[name]
    end
    function item.IgnoreByAI()
        return item._ignored_by_ai
    end
    function item.IsInteractable(ch)
        if type(item._interactable) == "function" then
            return item._interactable(ch)
        end
        return item._interactable == true
    end
    return item
end

local function make_loader(id, name, prefab_id, tags, capacity, accept_tag, sub, x, y, contained)
    local container = {
        Capacity = capacity,
        ContainableItemIdentifiers = { { Value = accept_tag } },
    }
    function container.CanBeContained(item_or_prefab)
        if item_or_prefab == nil then
            return false
        end
        if item_or_prefab._tag_set ~= nil then
            return item_or_prefab._tag_set[accept_tag] == true
        end
        if item_or_prefab.HasTag ~= nil then
            return item_or_prefab.HasTag(accept_tag)
        end
        return false
    end
    local loader_item = make_item({
        id = id,
        name = name,
        prefab_id = prefab_id,
        tags = tags,
        submarine = sub,
        x = x,
        y = y,
        contained = contained or {},
        components = { ItemContainer = container },
    })
    -- Slot-based Inventory stub mirroring Inventory.cs (0-based slots, TryPutItem swaps inside one inventory).
    local slots = {}
    local inv = {
        AllowSwappingContainedItems = true,
        _slots = slots,
        _synced_contained = nil,
    }
    local function rebuild_contained()
        local list = {}
        local n = 0
        for i = 0, capacity - 1 do
            local it = slots[i]
            if it ~= nil then
                n = n + 1
                list[n] = it
            end
        end
        loader_item.ContainedItems = list
        inv._synced_contained = list
    end
    local function sync_if_overwritten()
        if loader_item.ContainedItems == inv._synced_contained then
            return
        end
        for i = 0, capacity - 1 do
            slots[i] = nil
        end
        for idx, it in ipairs(loader_item.ContainedItems or {}) do
            if idx - 1 < capacity then
                slots[idx - 1] = it
                it.Container = loader_item
                it.ParentInventory = inv
            end
        end
        inv._synced_contained = loader_item.ContainedItems
    end
    function inv.set_slots(slot_map)
        for i = 0, capacity - 1 do
            slots[i] = nil
        end
        for slot, it in pairs(slot_map or {}) do
            if type(slot) == "number" and slot >= 0 and slot < capacity and it ~= nil then
                slots[slot] = it
                it.Container = loader_item
                it.ParentInventory = inv
            end
        end
        rebuild_contained()
    end
    function inv.GetItemAt(slot)
        sync_if_overwritten()
        if type(slot) ~= "number" or slot < 0 or slot >= capacity then
            return nil
        end
        return slots[slot]
    end
    function inv.FindIndex(target)
        sync_if_overwritten()
        for i = 0, capacity - 1 do
            if slots[i] == target then
                return i
            end
        end
        return -1
    end
    function inv._remove_item(target)
        sync_if_overwritten()
        for i = 0, capacity - 1 do
            if slots[i] == target then
                slots[i] = nil
                rebuild_contained()
                return true
            end
        end
        return false
    end
    function inv._set_slot(slot, item)
        sync_if_overwritten()
        slots[slot] = item
        if item ~= nil then
            item.Container = loader_item
            item.ParentInventory = inv
        end
        rebuild_contained()
    end
    function inv.TryPutItem(item, slot, allow_swapping, _allow_combine, user)
        sync_if_overwritten()
        if type(slot) ~= "number" or slot < 0 or slot >= capacity or item == nil then
            return false
        end
        if not container.CanBeContained(item) then
            return false
        end
        local occupant = slots[slot]
        if occupant == nil then
            local prev_inv = item.ParentInventory
            if prev_inv == inv then
                for i = 0, capacity - 1 do
                    if slots[i] == item then
                        slots[i] = nil
                        break
                    end
                end
            elseif prev_inv ~= nil and prev_inv._remove_item ~= nil then
                prev_inv._remove_item(item)
            end
            slots[slot] = item
            item.Container = loader_item
            item.ParentInventory = inv
            rebuild_contained()
            return true
        end
        if occupant == item then
            return true
        end
        if allow_swapping ~= true or inv.AllowSwappingContainedItems == false or item.ParentInventory == nil then
            return false
        end
        if occupant.IsInteractable ~= nil and occupant.IsInteractable(user) ~= true then
            return false
        end
        local other_inv = item.ParentInventory
        local other_idx = other_inv.FindIndex(item)
        if other_idx < 0 then
            return false
        end
        if other_inv == inv then
            slots[slot] = item
            slots[other_idx] = occupant
            rebuild_contained()
            return true
        end
        slots[slot] = item
        item.Container = loader_item
        item.ParentInventory = inv
        other_inv._set_slot(other_idx, occupant)
        rebuild_contained()
        return true
    end
    container.Inventory = inv
    loader_item.OwnInventory = inv
    setmetatable(container, {
        __index = function(_, key)
            if key ~= "ContainedNonBrokenItemCount" then
                return nil
            end
            local usable = 0
            for _, held in ipairs(loader_item.ContainedItems or {}) do
                if held ~= nil and type(held.Condition) == "number" and held.Condition > 0 then
                    usable = usable + 1
                end
            end
            return usable
        end,
    })
    for idx, c in ipairs(loader_item.ContainedItems) do
        c.Container = loader_item
        c.ParentInventory = inv
        if idx - 1 < capacity then
            slots[idx - 1] = c
        end
    end
    inv._synced_contained = loader_item.ContainedItems
    return loader_item, container
end

local function make_turret(id, name, prefab_id, tags, sub, linked_to, self_container)
    local turret_comp = {}
    local comps = { Turret = turret_comp }
    if self_container ~= nil then
        comps.ItemContainer = self_container
    end
    local turret_item = make_item({
        id = id,
        name = name,
        prefab_id = prefab_id,
        tags = tags,
        submarine = sub,
        linked_to = linked_to or {},
        components = comps,
    })
    turret_comp.Item = turret_item
    return turret_item, turret_comp
end

local function make_ammo_box(id, prefab_id, cond, sub, x, y, opts)
    opts = opts or {}
    local p = prefab_map[prefab_id]
    return make_item({
        id = id,
        name = prefab_id,
        prefab_id = prefab_id,
        prefab = p,
        tags = p.Tags,
        condition = cond,
        condition_pct = opts.condition_pct,
        current_hull = opts.current_hull,
        interactable = opts.interactable,
        submarine = sub,
        x = x,
        y = y,
        container = opts.container,
        root_container = opts.root_container,
        parent_inventory = opts.parent_inventory,
        ignored_by_ai = opts.ignored_by_ai,
        removed = opts.removed,
    })
end

local next_bot_id = 1000
local function make_bot(name, is_bot, is_player_team, ignored_items, is_dead)
    next_bot_id = next_bot_id + 1
    local added_objectives = {}
    local active_objectives = {}
    -- Mirrors LuaCs: AddObjective<T> is generic, so MoonSharp passes it null and the game does nothing.
    -- Objectives reads as a table copy, or as the live list (with Add) while its list type is registered.
    local obj_mgr = setmetatable({
        added = added_objectives,
        AddObjective = function() end,
    }, {
        __index = function(_, key)
            if key ~= "Objectives" then
                return nil
            end
            local view = {}
            for i, existing in ipairs(active_objectives) do
                view[i] = existing
            end
            if registered_types[OBJECTIVE_LIST_TYPE] then
                view.Add = function(obj)
                    -- UpdateObjectives drops finished objectives every tick; the stub does it on the next add.
                    for i = #active_objectives, 1, -1 do
                        if active_objectives[i].IsCompleted or active_objectives[i].Abandon then
                            table.remove(active_objectives, i)
                        end
                    end
                    active_objectives[#active_objectives + 1] = obj
                    added_objectives[#added_objectives + 1] = obj
                end
            end
            return view
        end,
        __newindex = function(self, key, value)
            if key == "Objectives" then
                active_objectives = value or {}
            else
                rawset(self, key, value)
            end
        end,
    })
    return {
        ID = next_bot_id,
        Name = name,
        IsBot = is_bot ~= false,
        IsOnPlayerTeam = is_player_team ~= false,
        IsDead = is_dead == true,
        Removed = false,
        AIController = {
            ObjectiveManager = obj_mgr,
            IgnoredItems = ignored_items or {},
        },
    }
end

local function make_operate_objective(bot)
    local obj = {
        objectiveManager = bot.AIController.ObjectiveManager,
        SubObjectives = {},
        added_subs = {},
    }
    function obj.AddSubObjective(sub_obj, add_first)
        obj.added_subs[#obj.added_subs + 1] = sub_obj
        table.insert(obj.SubObjectives, add_first and 1 or #obj.SubObjectives + 1, sub_obj)
    end
    return obj
end

local function make_move_ctor(direct_call_only, fail_fn)
    local function create(via)
        return function(character, box, objective_manager, source_container, target_container)
            if constructed_moves.fail or fail_fn ~= nil and fail_fn(character, box, target_container) then
                error("move_item ctor boom")
            end
            local m = {
                character = character,
                box = box,
                objectiveManager = objective_manager,
                sourceContainer = source_container,
                targetContainer = target_container,
                IsCompleted = false,
                Abandon = false,
                Identifier = { Value = "move item" },
                _clr_type = "Barotrauma.AIObjectiveMoveItem",
                _ctor_via = via,
            }
            constructed_moves[#constructed_moves + 1] = m
            return m
        end
    end
    if direct_call_only then
        return create("call")
    end
    return { __new = create("__new") }
end

local function setup_stubs(opts)
    opts = opts or {}
    clock = 0
    patches = {}
    hook_adds = {}
    commands = {}
    removed_commands = {}
    registered_types = {}
    created_statics = {}
    constructed_moves = {}
    printed = {}
    registration_order = {}

    if opts.client == nil then
        CLIENT = true
    else
        CLIENT = opts.client
    end
    SERVER = opts.server == true
    TurretAmmoOrders = nil
    Game = {
        IsMultiplayer = opts.is_multiplayer == true,
        IsSingleplayer = opts.is_multiplayer ~= true,
        RoundStarted = opts.round_started ~= false,
        Paused = opts.paused == true,
        AddCommand = function(name, help, fn)
            registration_order[#registration_order + 1] = "cmd:" .. name
            commands[name] = { help = help, fn = fn }
        end,
        RemoveCommand = function(name)
            removed_commands[#removed_commands + 1] = name
            commands[name] = nil
        end,
    }
    Hook = {
        HookMethodType = { Before = "Before", After = "After" },
        Patch = function(identifier, class_name, method_name, parameter_types, callback, hook_type)
            registration_order[#registration_order + 1] = "patch:" .. identifier
            if opts.fail_patch or (opts.fail_load_item == "patch"
                and identifier == "turretammo.loaditem.isvalidcontainable.after") then
                error("patch boom")
            end
            patches[identifier] = {
                class_name = class_name,
                method_name = method_name,
                parameter_types = parameter_types,
                callback = callback,
                hook_type = hook_type,
            }
        end,
        Add = function(event_name, identifier, callback)
            registration_order[#registration_order + 1] = "hook:" .. event_name .. "/" .. identifier
            hook_adds[event_name .. "/" .. identifier] = callback
        end,
    }
    Timer = { GetTime = function() return clock end }
    LuaUserData = {
        RegisterType = function(type_name)
            registration_order[#registration_order + 1] = "reg:" .. type_name
            if opts.fail_load_item == "register" and type_name == "Barotrauma.AIObjectiveLoadItem" then
                error("register load_item boom")
            end
            registered_types[type_name] = true
            return { type_name = type_name }
        end,
        UnregisterType = function(type_name)
            registered_types[type_name] = nil
        end,
        MakePropertyAccessible = function(desc, member)
            if opts.fail_load_item == "member" then
                error("unlock property boom: " .. tostring(member))
            end
            if type(desc) == "table" then
                desc._props = desc._props or {}
                desc._props[member] = true
            end
        end,
        MakeMethodAccessible = function(desc, member)
            if type(desc) == "table" then
                desc._methods = desc._methods or {}
                desc._methods[member] = true
            end
        end,
        MakeFieldAccessible = function(desc, member)
            -- As LuaCs does (FindFieldRecursively looks with BindingFlags.NonPublic): public and unknown fields throw.
            -- The only non-public fields the mod unlocks are AIObjectiveLoadItem.targetItem and Turret.currentTarget.
            if (member ~= "targetItem" and member ~= "currentTarget")
                or (member == "targetItem" and opts.fail_load_item == "field")
                or (member == "currentTarget" and opts.fail_turret_target == true) then
                error("tried to make field '" .. tostring(member) .. "' accessible, but the field doesn't exist.")
            end
            if type(desc) == "table" then
                desc._fields = desc._fields or {}
                desc._fields[member] = true
            end
        end,
        CreateStatic = function(type_name)
            created_statics[type_name] = true
            if type_name == "Barotrauma.DebugConsole" then
                return opts.debug_console or error("no DebugConsole stub")
            end
            if type_name == "Barotrauma.AIObjectiveMoveItem" then
                return make_move_ctor(opts.direct_call_only, opts.fail_move_ctor)
            end
            return {}
        end,
        TypeOf = function(obj)
            if obj == nil then
                error("userdata is nil")
            end
            return obj._clr_type or "Barotrauma.AIObjectiveMoveItem"
        end,
    }
    Identifier = function(s) return { Value = tostring(s) } end
    ItemPrefab = { Prefabs = prefab_map }
    Submarine = { MainSub = opts.main_sub }
    local controlled_char = opts.controlled_character
    if controlled_char == nil then
        controlled_char = { ID = 1, Name = "Player" }
    elseif controlled_char == false then
        controlled_char = nil
    end
    if type(controlled_char) == "table" and rawget(controlled_char, "Speak") == nil then
        controlled_char.Speak = function() end
    end
    Character = { CharacterList = opts.characters or {}, Controlled = controlled_char }
end

local function load_autorun()
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    dofile(mod_lua_dir .. "/Autorun/turretammo.lua")
    -- A still clock by default: on the real one, a slow run spreads a scan over more thinks than a test allows.
    -- Tests of the time budget set their own clock.
    if TurretAmmoOrders ~= nil then
        TurretAmmoOrders.clock = function() return 0 end
    end
    print = real_print
end

-- Behaviour 1: MP client registers nothing and does not error.
local globals_before_autorun = global_names()
setup_stubs({ client = true, is_multiplayer = true })
load_autorun()
eq("autorun leaks no globals", new_globals(globals_before_autorun),
    "Character,CLIENT,Game,Hook,Identifier,ItemPrefab,LuaUserData,SERVER,Submarine,Timer")
eq("MP client registers nothing", #registration_order, 0)
eq("MP client prints nothing and does not error", #printed, 0)

-- Singleplayer load: registers everything in order with exact signatures.
local main_sub_items = {}
local get_items_calls = 0
local main_sub = {
    ID = 1,
    GetItems = function()
        get_items_calls = get_items_calls + 1
        return main_sub_items
    end,
}
local other_sub = {
    ID = 2,
    GetItems = function() return {} end,
}

setup_stubs({ client = true, is_multiplayer = false, main_sub = main_sub })
load_autorun()
eq("SP load line", table.concat(printed, "|"), "[TurretAmmoOrders] loaded (v0.6.0)")
eq("AIObjectiveMoveItem registered", registered_types["Barotrauma.AIObjectiveMoveItem"], true)
eq("AIObjectiveMoveItem static created", created_statics["Barotrauma.AIObjectiveMoveItem"], true)
eq("AIObjectiveManager registered", registered_types["Barotrauma.AIObjectiveManager"], true)
eq("AIObjectiveOperateItem registered", registered_types["Barotrauma.AIObjectiveOperateItem"], true)
local crew_patch = patches["turretammo.crewaioperate.before"]
check("CrewAIOperate patch registered", crew_patch ~= nil)
eq("CrewAIOperate class", crew_patch.class_name, "Barotrauma.Items.Components.Turret")
eq("CrewAIOperate method", crew_patch.method_name, "CrewAIOperate")
eq("CrewAIOperate param types", table.concat(crew_patch.parameter_types, ","),
    "System.Single,Barotrauma.Character,Barotrauma.AIObjectiveOperateItem")
eq("CrewAIOperate hook type", crew_patch.hook_type, "Before")
check("stop hook registered", hook_adds["stop/turretammo.stop"] ~= nil)
check("think hook registered", hook_adds["think/turretammo.think"] ~= nil)
check("roundEnd hook registered", hook_adds["roundEnd/turretammo.roundend"] ~= nil)
check("turretammo command registered", commands["turretammo"] ~= nil)

-- MP server also registers everything.
setup_stubs({ client = false, server = true, is_multiplayer = true, main_sub = main_sub })
load_autorun()
check("MP server registers patch", patches["turretammo.crewaioperate.before"] ~= nil)
check("MP server registers command", commands["turretammo"] ~= nil)

-- Build a realistic submarine with coilgun, chaingun, flak, pulse laser (cap 1), railgun (cap 6),
-- a self-loading turret (turretammosource + ItemContainer), and a turret hardpoint (no loader).
local coil_box_loaded = make_ammo_box(301, "coilgunammobox", 80, main_sub, 10, 0)
local coil_loader, coil_container = make_loader(
    201, "Coilgun Loader", "coilgunloader",
    { "coilgunequipment", "coilgunammosource", "turretammosource", "coilgunammoloader" },
    1, "coilgunammo", main_sub, 10, 0, { coil_box_loaded }
)
local coil_turret, coil_comp = make_turret(
    101, "Coilgun", "coilgun", { "turret", "smallturret" }, main_sub, { coil_loader }
)

local chain_box_loaded = make_ammo_box(302, "chaingunammobox", 60, main_sub, 20, 0)
local chain_loader, _ = make_loader(
    202, "Chaingun Loader", "chaingunloader",
    { "chaingunequipment", "chaingunammosource", "turretammosource" },
    1, "chaingunammo", main_sub, 20, 0, { chain_box_loaded }
)
local chain_turret, chain_comp = make_turret(
    102, "Chaingun", "chaingun", { "turret", "smallturret" }, main_sub, { chain_loader }
)

local flak_box_loaded = make_ammo_box(303, "flakcannonammobox", 90, main_sub, 30, 0)
local flak_loader, _ = make_loader(
    203, "Flak Cannon Loader", "flakcannonloader",
    { "flakcannonequipment", "flakcannonammosource", "turretammosource", "flakcannonammoloader" },
    1, "flakcannonammo", main_sub, 30, 0, { flak_box_loaded }
)
local flak_turret, flak_comp = make_turret(
    103, "Flak Cannon", "flakcannon", { "turret", "largeturret" }, main_sub, { flak_loader }
)

local laser_box_loaded = make_ammo_box(304, "pulselaserammobox", 75, main_sub, 40, 0)
local laser_loader, _ = make_loader(
    204, "Pulse Laser Loader", "pulselaserloader",
    { "pulselaserequipment", "pulselaserammosource", "turretammosource" },
    1, "pulselaserammo", main_sub, 40, 0, { laser_box_loaded }
)
local laser_turret, laser_comp = make_turret(
    104, "Pulse Laser", "pulselaser", { "turret", "smallturret" }, main_sub, { laser_loader }
)

local rail_shell_loaded = make_ammo_box(305, "railgunshell", 100, main_sub, 50, 0)
local rail_loader, _ = make_loader(
    205, "Railgun Loader", "railgunloadersmall",
    { "railgunequipment", "railgunammosource", "turretammosource", "railgunammoloader" },
    6, "railgunammo", main_sub, 50, 0, { rail_shell_loaded }
)
local rail_turret, rail_comp = make_turret(
    105, "Railgun", "railgun", { "turret", "slowturret", "largeturret" }, main_sub, { rail_loader }
)

-- Self-loading turret (Behaviour 2: carries tag turretammosource and has its own ItemContainer).
local self_box_loaded = make_ammo_box(306, "coilgunammobox", 50, main_sub, 60, 0)
local self_container = {
    Capacity = 1,
    ContainableItemIdentifiers = { { Value = "coilgunammo" } },
    CanBeContained = function(item_or_prefab)
        if item_or_prefab == nil then return false end
        if item_or_prefab._tag_set ~= nil then return item_or_prefab._tag_set["coilgunammo"] == true end
        return item_or_prefab.HasTag ~= nil and item_or_prefab.HasTag("coilgunammo")
    end,
}
local self_turret, self_comp = make_turret(
    106, "Self-Loader Turret", "coilgun", { "turret", "turretammosource" }, main_sub, {}, self_container
)
self_turret.ContainedItems = { self_box_loaded }
self_box_loaded.Container = self_turret
setmetatable(self_container, {
    __index = function(_, key)
        if key ~= "ContainedNonBrokenItemCount" then
            return nil
        end
        local usable = 0
        for _, held in ipairs(self_turret.ContainedItems or {}) do
            if held ~= nil and type(held.Condition) == "number" and held.Condition > 0 then
                usable = usable + 1
            end
        end
        return usable
    end,
})

-- Turret hardpoint with no loader (turrethardpoint.xml:5, linkedTo empty).
local hardpoint_turret, hardpoint_comp = make_turret(
    107, "Hardpoint", "turrethardpoint", { "turret", "hardpoint", "smallturret" }, main_sub, {}
)

-- Spare ammo boxes aboard the sub (and some ineligible boxes).
local phys_box_low = make_ammo_box(401, "physicoriumammobox", 50, main_sub, 15, 0)
local phys_box_far = make_ammo_box(402, "physicoriumammobox", 100, main_sub, 500, 0)
local phys_box_near = make_ammo_box(403, "physicoriumammobox", 100, main_sub, 30, 0)
local phys_box_ignored = make_ammo_box(404, "physicoriumammobox", 100, main_sub, 11, 0, { ignored_by_ai = true })
local phys_box_other_sub = make_ammo_box(405, "physicoriumammobox", 100, other_sub, 10, 0)
local phys_box_in_loader = make_ammo_box(406, "physicoriumammobox", 100, main_sub, 10, 0, { container = coil_loader })
local shred_box = make_ammo_box(407, "chaingunammoboxshredder", 100, main_sub, 25, 0)
local shred_box_2 = make_ammo_box(411, "chaingunammoboxshredder", 80, main_sub, 40, 0)
local flak_exp_box = make_ammo_box(408, "flakcannonammoboxexplosive", 100, main_sub, 35, 0)
local laser_emp_box = make_ammo_box(409, "pulselaserammobox_emp", 100, main_sub, 45, 0)
local nuke_shell = make_ammo_box(410, "nuclearshell", 100, main_sub, 55, 0)

main_sub_items = {
    coil_turret, coil_loader, coil_box_loaded,
    chain_turret, chain_loader, chain_box_loaded,
    flak_turret, flak_loader, flak_box_loaded,
    laser_turret, laser_loader, laser_box_loaded,
    rail_turret, rail_loader, rail_shell_loaded,
    self_turret, self_box_loaded,
    hardpoint_turret,
    phys_box_low, phys_box_far, phys_box_near, phys_box_ignored, phys_box_other_sub, phys_box_in_loader,
    shred_box, shred_box_2, flak_exp_box, laser_emp_box, nuke_shell,
}

local gunner = make_bot("Artie Dolittle", true, true)
-- Another bot that reads like this one, because one bot works one turret at a time.
gunner.clone = function(id) return setmetatable({ ID = id }, { __index = gunner }) end
local helper_bot = make_bot("Bob Security", true, true)
local human_player = make_bot("Captain", false, true)
local enemy_bot = make_bot("Pirate", true, false)

setup_stubs({
    client = true,
    is_multiplayer = false,
    main_sub = main_sub,
    characters = { gunner, helper_bot, human_player, enemy_bot },
})
load_autorun()

crew_patch = patches["turretammo.crewaioperate.before"]
local stop_hook = hook_adds["stop/turretammo.stop"]
local think_hook = hook_adds["think/turretammo.think"]
local raw_round_end_hook = hook_adds["roundEnd/turretammo.roundend"]
local function round_end_hook()
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    raw_round_end_hook()
    print = real_print
    return printed
end
local run_cmd = function(args)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    commands["turretammo"].fn(args)
    print = real_print
    return printed
end

local function prime_gunner_scan(comp, bot, think_fn)
    bot = bot or gunner.clone(9000)
    local op = make_operate_objective(bot)
    op.SubObjectives[1] = { dummy = true }
    local pt = {
        character = bot,
        objective = op,
        PreventExecution = false,
    }
    local before = get_items_calls
    crew_patch.callback(comp, pt)
    eq("H7: CrewAIOperate performs 0 GetItems calls on main sub", get_items_calls, before)
    local saved_print = print
    print = function() end
    local fn = think_fn or think_hook
    for _ = 1, 5 do
        fn()
    end
    print = saved_print
end

-- Command: list shows all turrets, says the railgun loader swaps the choice in as the next shot, shows hardpoint
-- loader: none.
local lines = run_cmd({ "list" })
eq("list prints 7 turrets", #lines, 7)
check("list [1] shows coilgun loaded and aboard counts (excluding loader & other sub)",
    has_line(lines, "[1] Coilgun | loader: Coilgun Loader | loaded: coilgunammobox (80) | wanted: none"),
    table.concat(lines, "\n"))
check("list [1] excludes box inside loader (4 non-loader physicorium boxes aboard on sub)",
    has_line(lines, "physicoriumammobox x 4"), lines[1])
check("list [5] says the railgun loader mode and lists its shells",
    has_line(lines, "[5] Railgun | loader: Railgun Loader (cap 6, mode: Fill) "
        .. "| loaded: railgunshell x1"), lines[5])
check("list [7] shows hardpoint with loader: none",
    has_line(lines, "[7] Hardpoint | loader: none | loaded: empty | wanted: none | aboard: none"), lines[7])

-- Turret with no loader: set, send and gunner path refuse.
lines = run_cmd({ "set", "7", "physicoriumammobox" })
check("set refuses turret with no loader", has_line(lines, "has no loader"), table.concat(lines, "|"))
hardpoint_turret.AddTag("ammowant:physicoriumammobox")
lines = run_cmd({ "send", "Bob", "Security", "7" })
check("send refuses turret with no loader", has_line(lines, "has no loader"), table.concat(lines, "|"))
do
    local pt_hp = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    eq("gunner path on no-loader turret returns 0 values", select("#", crew_patch.callback(hardpoint_comp, pt_hp)), 0)
    eq("gunner path on no-loader turret PreventExecution false", pt_hp.PreventExecution, false)
    eq("gunner path on no-loader turret builds no MoveItem", #constructed_moves, 0)
end
hardpoint_turret.RemoveTag("ammowant:physicoriumammobox")

-- Command: set validates identifier against loader and writes Rule R1 tag.
lines = run_cmd({ "set", "1", "chaingunammobox" })
check("set rejects wrong ammo type for coilgun",
    has_line(lines, "is not accepted by Coilgun Loader"), table.concat(lines, "|"))
eq("rejected set writes no tag", coil_turret.HasTag("ammowant:chaingunammobox"), false)

lines = run_cmd({ "set", "1", "doesnotexist" })
check("set rejects unknown identifier", has_line(lines, "unknown item identifier"), table.concat(lines, "|"))

lines = run_cmd({ "set", "1", "physicoriumammobox" })
check("set accepts physicoriumammobox on coilgun",
    has_line(lines, "set [1] Coilgun -> physicoriumammobox"), table.concat(lines, "|"))
eq("R1 tag written to turret item", coil_turret.HasTag("ammowant:physicoriumammobox"), true)

-- Setting a new wanted type replaces the old R1 tag (at most one per turret).
run_cmd({ "set", "1", "coilgunammoboxpiercing" })
eq("R1 old tag removed on replace", coil_turret.HasTag("ammowant:physicoriumammobox"), false)
eq("R1 new tag present after replace", coil_turret.HasTag("ammowant:coilgunammoboxpiercing"), true)
run_cmd({ "set", "1", "physicoriumammobox" })

-- Behaviour 7 budget: turret with NO wanted tag never calls Submarine.GetItems.
get_items_calls = 0
local chain_op = make_operate_objective(gunner)
local ptable = { character = gunner, objective = chain_op, PreventExecution = false }
local ret_count = select("#", crew_patch.callback(chain_comp, ptable))
eq("no wanted tag: returns nothing", ret_count, 0)
eq("no wanted tag: PreventExecution false", ptable.PreventExecution, false)
eq("no wanted tag: Submarine.GetItems never called", get_items_calls, 0)

-- Non-bot and non-player-team characters are ignored.
local player_op = make_operate_objective(human_player)
ptable = { character = human_player, objective = player_op, PreventExecution = false }
ret_count = select("#", crew_patch.callback(coil_comp, ptable))
eq("human player: returns nothing", ret_count, 0)
eq("human player: no move constructed", #constructed_moves, 0)

local enemy_op = make_operate_objective(enemy_bot)
ptable = { character = enemy_bot, objective = enemy_op, PreventExecution = false }
ret_count = select("#", crew_patch.callback(coil_comp, ptable))
eq("enemy bot: returns nothing", ret_count, 0)
eq("enemy bot: no move constructed", #constructed_moves, 0)

-- SubObjectives non-empty: does not add a second sub-objective (and caches the decision).
local busy_op = make_operate_objective(gunner)
busy_op.SubObjectives[1] = { dummy = true }
ptable = { character = gunner, objective = busy_op, PreventExecution = false }
clock = 10.0
get_items_calls = 0
ret_count = select("#", crew_patch.callback(coil_comp, ptable))
eq("H7: first gunner call with no scan returns nothing without GetItems", ret_count, 0)
eq("H7: first gunner call performs 0 GetItems calls", get_items_calls, 0)
think_hook()
think_hook()
eq("H7: core think completes scan once", get_items_calls, 1)
clock = 10.25
ret_count = select("#", crew_patch.callback(coil_comp, ptable))
eq("non-empty SubObjectives: returns nothing", ret_count, 0)
eq("non-empty SubObjectives: PreventExecution false", ptable.PreventExecution, false)
eq("non-empty SubObjectives: no MoveItem constructed", #constructed_moves, 0)
eq("decision evaluated without extra GetItems", get_items_calls, 1)

-- Cache holds within 1 s (no second Submarine.GetItems call at +0.5 s).
clock = 10.5
crew_patch.callback(coil_comp, ptable)
eq("cached within 1 s: Submarine.GetItems still 1", get_items_calls, 1)

-- Behaviour 5: gunner swap on coilgun when SubObjectives is empty.
local coil_op = make_operate_objective(gunner)
ptable = { character = gunner, objective = coil_op, PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
local res_count = select("#", crew_patch.callback(coil_comp, ptable))
-- Call on a fresh frame isn't possible because pending is now set; check return on the call above by capturing both:
print = real_print
eq("gunner swap: returns 1 value", res_count, 1)
eq("gunner swap: PreventExecution true", ptable.PreventExecution, true)
eq("gunner swap: one AIObjectiveMoveItem constructed", #constructed_moves, 1)
local mv = constructed_moves[1]
eq("MoveItem character", mv.character, gunner)
eq("MoveItem constructed via __new", mv._ctor_via, "__new")
eq("MoveItem chooses lowest-condition eligible box (#401)", mv.box, phys_box_low)
eq("MoveItem objectiveManager", mv.objectiveManager, gunner.AIController.ObjectiveManager)
eq("MoveItem sourceContainer nil", mv.sourceContainer, nil)
eq("MoveItem targetContainer", mv.targetContainer, coil_container)
eq("MoveItem Equip true", mv.Equip, true)
eq("MoveItem RemoveExistingWhenNecessary true", mv.RemoveExistingWhenNecessary, true)
eq("MoveItem RemoveExistingMax 1", mv.RemoveExistingMax, 1)
eq("MoveItem StoreRemovedItems true", mv.StoreRemovedItems, true)
eq("MoveItem no Func<> RemoveExistingPredicate assigned", mv.RemoveExistingPredicate, nil)
eq("MoveItem no Func<> GetItemPriority assigned", mv.GetItemPriority, nil)
eq("AddSubObjective called once", #coil_op.added_subs, 1)
check("swap start logged with [TurretAmmoOrders]", has_line(printed, "[TurretAmmoOrders] swap start:"),
    table.concat(printed, "|"))

-- Verify the exact return value is `false` on a second turret (chaingun).
run_cmd({ "set", "2", "chaingunammoboxshredder" })
local chain_op2 = make_operate_objective(gunner)
local ptable2 = { character = gunner.clone(9002), objective = chain_op2, PreventExecution = false }
clock = 12.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
local ret_val = crew_patch.callback(chain_comp, ptable2)
print = real_print
eq("chaingun gunner swap: returns false", ret_val, false)
eq("chaingun gunner swap: PreventExecution true", ptable2.PreventExecution, true)
eq("chaingun picked lowest-condition shredder box (#411)", constructed_moves[2].box, shred_box_2)

-- Flak and Pulse Laser (capacity 1) also trigger swaps cleanly.
run_cmd({ "set", "3", "flakcannonammoboxexplosive" })
local flak_op = make_operate_objective(gunner)
local flak_pt = { character = gunner.clone(9003), objective = flak_op, PreventExecution = false }
clock = 13.0
prime_gunner_scan(flak_comp)
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("flak gunner swap returns false", crew_patch.callback(flak_comp, flak_pt), false)
print = real_print
eq("flak picked explosive box", constructed_moves[3].box, flak_exp_box)

run_cmd({ "set", "4", "pulselaserammobox_emp" })
local laser_op = make_operate_objective(gunner)
local laser_pt = { character = gunner.clone(9004), objective = laser_op, PreventExecution = false }
clock = 14.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("pulse laser gunner swap returns false", crew_patch.callback(laser_comp, laser_pt), false)
print = real_print
eq("pulse laser picked EMP box", constructed_moves[4].box, laser_emp_box)

-- Railgun (capacity 6, refill loader): set writes the R1 tag and says the choice is swapped in as the next shot;
-- when the loader holds other shells and a spare of the pick is aboard, CrewAIOperate fetches one at once (R4).
lines = run_cmd({ "set", "5", "nuclearshell" })
check("railgun set says mode: Fill",
    has_line(lines, "set [5] Railgun -> nuclearshell (mode: Fill)"),
    table.concat(lines, "|"))
local rail_op = make_operate_objective(gunner)
local rail_pt = { character = gunner.clone(9005), objective = rail_op, PreventExecution = false }
clock = 15.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("R4: railgun holding other shell fetches pick at once", crew_patch.callback(rail_comp, rail_pt), false)
print = real_print
eq("R4: railgun PreventExecution true", rail_pt.PreventExecution, true)
eq("R4: railgun MoveItem built", #constructed_moves, 5)
eq("R4: railgun MoveItem RemoveExistingWhenNecessary true", constructed_moves[5].RemoveExistingWhenNecessary, true)
eq("R4: railgun MoveItem RemoveExistingMax 1", constructed_moves[5].RemoveExistingMax, 1)
eq("R4: railgun MoveItem StoreRemovedItems true", constructed_moves[5].StoreRemovedItems, true)
-- Release the railgun swap so later tests on turret 6 / coilgun / chaingun stay clean.
run_cmd({ "clear", "5" })

-- Self-loading turret (Behaviour 2: turretammosource + ItemContainer on turret itself).
run_cmd({ "set", "6", "physicoriumammobox" })
local self_op = make_operate_objective(gunner)
local self_pt = { character = gunner.clone(9006), objective = self_op, PreventExecution = false }
clock = 16.0
prime_gunner_scan(self_comp)
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("self-loading turret swaps", crew_patch.callback(self_comp, self_pt), false)
print = real_print
eq("self-loading turret targetContainer is self_container", constructed_moves[6].targetContainer, self_container)
eq("self-loading turret skips box #401 reserved by coilgun and picks nearest tied #403",
    constructed_moves[6].box, phys_box_near)

-- Behaviour 7: one swap objective per turret at a time.
local pt_dup = { character = gunner, objective = coil_op, PreventExecution = false }
clock = 16.5
eq("pending swap blocks second objective on coilgun",
    select("#", crew_patch.callback(coil_comp, pt_dup)), 0)
eq("still 6 total MoveItems", #constructed_moves, 6)

-- Completion logged via think when loader now holds wanted box (Condition > 0).
coil_loader.ContainedItems = { phys_box_low }
phys_box_low.Container = coil_loader
mv.IsCompleted = true
clock = 18.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
think_hook()
print = real_print
check("swap completion logged", has_line(printed, "[TurretAmmoOrders] swap completed: Coilgun"),
    table.concat(printed, "|"))

-- A2: wanted already loaded -> does nothing, no candidate search.
get_items_calls = 0
local pt_loaded = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
clock = 20.0
eq("wanted already loaded: returns 0 values", select("#", crew_patch.callback(coil_comp, pt_loaded)), 0)
eq("wanted already loaded: PreventExecution false", pt_loaded.PreventExecution, false)
eq("wanted already loaded: no candidate search", get_items_calls, 0)

-- Abandon on chaingun triggers abandon + back-off log, 30 s cooldown, and 180 s box exclusion.
constructed_moves[2].Abandon = true
clock = 21.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
think_hook()
print = real_print
check("abandon logged",
    has_line(printed, "[TurretAmmoOrders] swap abandoned (objective abandoned): Chaingun"), table.concat(printed, "|"))
check("back-off logged", has_line(printed, "[TurretAmmoOrders] back-off: Chaingun"), table.concat(printed, "|"))
check("nuclear hint: not logged for ordinary ammo", not has_line(printed, "Nuclear ammo not loaded"),
    table.concat(printed, "|"))
-- During 30 s back-off (21..51), chaingun gets no new objective.
clock = 40.0
local pt_bo = { character = gunner.clone(9002), objective = make_operate_objective(gunner), PreventExecution = false }
eq("during back-off: returns 0 values", select("#", crew_patch.callback(chain_comp, pt_bo)), 0)
eq("during back-off: still 6 MoveItems", #constructed_moves, 6)
-- After 30 s back-off expires (at 51.0), chaingun swaps again and skips excluded shred_box_2 (#411) for shred_box.
clock = 51.0
prime_gunner_scan(chain_comp)
local pt_after_bo = {
    character = gunner.clone(9002), objective = make_operate_objective(gunner), PreventExecution = false,
}
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("after back-off expires: swaps again", crew_patch.callback(chain_comp, pt_after_bo), false)
print = real_print
eq("7th MoveItem built after back-off", #constructed_moves, 7)
eq("after back-off, abandoned box #411 excluded and shred_box (#407) picked",
    constructed_moves[7].box, shred_box)

-- 60 s timeout on flak (started at 13.0 -> times out at 73.0) triggers abandon (Abandon = true) + back-off.
clock = 73.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
think_hook()
print = real_print
eq("60 s timeout sets objective.Abandon = true", constructed_moves[3].Abandon, true)
check("60 s timeout logs abandon", has_line(printed, "timeout 60 s"), table.concat(printed, "|"))
check("60 s timeout logs back-off", has_line(printed, "[TurretAmmoOrders] back-off: Flak Cannon"),
    table.concat(printed, "|"))

-- send refuses while turret is backed off (flak is backed off until 103.0).
lines = run_cmd({ "send", "Bob", "Security", "3" })
check("send refuses while turret is backed off", has_line(lines, "backed off"), table.concat(lines, "|"))
eq("backed-off send added no objective to Bob", #helper_bot.AIController.ObjectiveManager.added, 0)

-- Behaviour 6: turretammo send <bot name> <turret index> adds the objective to ObjectiveManager.Objectives.
coil_loader.ContainedItems = { coil_box_loaded }
coil_box_loaded.Container = coil_loader
phys_box_low.Container = nil
clock = 80.0
lines = run_cmd({ "send", "Bob", "Security", "1" })
check("send logs swap start via send", has_line(lines, "via send"), table.concat(lines, "|"))
eq("send added objective to Bob's ObjectiveManager", #helper_bot.AIController.ObjectiveManager.added, 1)
local sent_mv = helper_bot.AIController.ObjectiveManager.added[1]
eq("send objective Equip true", sent_mv.Equip, true)
eq("send objective RemoveExistingWhenNecessary true", sent_mv.RemoveExistingWhenNecessary, true)
eq("send objective RemoveExistingMax 1", sent_mv.RemoveExistingMax, 1)
eq("send objective StoreRemovedItems true", sent_mv.StoreRemovedItems, true)
eq("send objective BasePriority is 75", sent_mv.BasePriority, 75)

-- send refuses while a swap is already pending on that turret.
lines = run_cmd({ "send", "Bob", "Security", "1" })
check("send refuses while swap is pending", has_line(lines, "swap already pending"), table.concat(lines, "|"))
eq("pending send added no second objective to Bob", #helper_bot.AIController.ObjectiveManager.added, 1)

-- set with SAME wanted keeps pending objective running; set with DIFFERENT wanted abandons and logs it.
run_cmd({ "set", "1", "physicoriumammobox" })
eq("set with same wanted does not abandon pending objective", sent_mv.Abandon, false)
lines = run_cmd({ "set", "1", "coilgunammoboxpiercing" })
eq("set with different wanted abandons pending objective", sent_mv.Abandon, true)
check("set with different wanted logs swap abandoned (set)",
    has_line(lines, "swap abandoned (set): Coilgun"), table.concat(lines, "|"))
run_cmd({ "set", "1", "physicoriumammobox" })

-- clear <index> abandons pending objective and logs it.
run_cmd({ "send", "Bob", "Security", "1" })
eq("send started new objective after set abandoned old one", #helper_bot.AIController.ObjectiveManager.added, 2)
local sent_mv2 = helper_bot.AIController.ObjectiveManager.added[2]
eq("sent_mv2 starts not abandoned", sent_mv2.Abandon, false)

-- Command: status shows patches, actual pending entry, active back-off entry, and event lines.
lines = run_cmd({ "status" })
check("status shows patches", has_line(lines, "patches:") and has_line(lines, "stop=on"), table.concat(lines, "\n"))
check("status shows pending swaps entry for Coilgun",
    has_line(lines, "pending swaps:") and has_line(lines, "#101 Coilgun -> physicoriumammobox"),
    table.concat(lines, "\n"))
check("status shows active back-off entry for Flak Cannon (#103)",
    has_line(lines, "back-offs:") and has_line(lines, "#103 ("), table.concat(lines, "\n"))
check("status shows event lines",
    has_line(lines, "events (last") and has_line(lines, "swap start: Coilgun"), table.concat(lines, "\n"))

-- Command: clear <index> and clear all abandon pending objectives and log each abandon.
lines = run_cmd({ "clear", "1" })
check("clear [1] confirmed", has_line(lines, "cleared [1] Coilgun"), table.concat(lines, "|"))
check("clear [1] logs swap abandoned (clear)",
    has_line(lines, "swap abandoned (clear): Coilgun"), table.concat(lines, "|"))
eq("clear [1] abandons pending objective", sent_mv2.Abandon, true)
eq("coilgun R1 tag cleared", coil_turret.HasTag("ammowant:physicoriumammobox"), false)
-- chaingun still has pending move #7; clear all must abandon and log it too.
eq("chaingun move #7 not yet abandoned before clear all", constructed_moves[7].Abandon, false)
lines = run_cmd({ "clear", "all" })
check("clear all confirmed", has_line(lines, "cleared wanted ammo on"), table.concat(lines, "|"))
check("clear all logs swap abandoned (clear all)",
    has_line(lines, "swap abandoned (clear all): Chaingun"), table.concat(lines, "|"))
eq("clear all abandons pending chaingun objective", constructed_moves[7].Abandon, true)
eq("chaingun R1 tag cleared", chain_turret.HasTag("ammowant:chaingunammoboxshredder"), false)

-- Behaviour 8: runtime failure logs one rate-limited line, disables mod for the round, roundEnd re-enables.
run_cmd({ "set", "1", "physicoriumammobox" })
local broken_turret_comp = {
    Item = setmetatable({}, { __index = function() error("turret boom") end }),
}
clock = 100.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
local err_ret = select("#", crew_patch.callback(broken_turret_comp,
    { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }))
print = real_print
eq("runtime error: returns 0 values", err_ret, 0)
eq("runtime error: prints one line", #printed, 1)
check("runtime error: says disabled for this round",
    has_line(printed, "disabled for this round"), table.concat(printed, "|"))

-- While disabled for the round, a healthy turret is untouched (vanilla behaviour).
local before_moves = #constructed_moves
local pt_disabled = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
clock = 101.0
eq("disabled for round: returns 0 values", select("#", crew_patch.callback(coil_comp, pt_disabled)), 0)
eq("disabled for round: PreventExecution false", pt_disabled.PreventExecution, false)
eq("disabled for round: no new MoveItem", #constructed_moves, before_moves)

-- roundEnd resets state, abandons and logs any pending objective, and re-enables for the next round.
round_end_hook()
clock = 102.0
prime_gunner_scan(coil_comp)
local pt_next_round = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("next round after roundEnd: swaps again", crew_patch.callback(coil_comp, pt_next_round), false)
print = real_print
eq("next round built a new MoveItem", #constructed_moves, before_moves + 1)
local pending_before_round_end = constructed_moves[#constructed_moves]
eq("pending objective active before roundEnd", pending_before_round_end.Abandon, false)
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
round_end_hook()
print = real_print
eq("roundEnd abandons pending objective", pending_before_round_end.Abandon, true)
check("roundEnd logs swap abandoned (round end)",
    has_line(printed, "swap abandoned (round end): Coilgun"), table.concat(printed, "|"))

-- StoreRemovedItems is false when replacing an empty (Condition == 0) box.
local empty_box = make_ammo_box(399, "coilgunammobox", 0, main_sub, 10, 0)
coil_loader.ContainedItems = { empty_box }
empty_box.Container = coil_loader
clock = 110.0
prime_gunner_scan(coil_comp)
local pt_empty_replace = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("empty box replacement swaps", crew_patch.callback(coil_comp, pt_empty_replace), false)
print = real_print
eq("empty box replacement sets StoreRemovedItems false", constructed_moves[#constructed_moves].StoreRemovedItems, false)
round_end_hook()
clock = 112.0
run_cmd({ "send", "Bob", "Security", "1" })
eq("send empty box replacement sets StoreRemovedItems false",
    helper_bot.AIController.ObjectiveManager.added[#helper_bot.AIController.ObjectiveManager.added].StoreRemovedItems,
    false)
round_end_hook()
coil_loader.ContainedItems = { coil_box_loaded }
coil_box_loaded.Container = coil_loader

-- Think hook throttles active pending-swap polling to once per second, and settles ended swaps immediately (E3).
clock = 120.0
prime_gunner_scan(coil_comp)
local pt_think = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("start swap for think throttle test", crew_patch.callback(coil_comp, pt_think), false)
think_hook() -- polls at 120.0 (sets last_poll_time)
print = real_print
coil_loader.ContainedItems = { phys_box_low }
phys_box_low.Container = coil_loader
-- Still active (not completed/abandoned): externally_satisfied waits for the 1 s poll.
clock = 120.5
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
think_hook()
print = real_print
eq("think throttled at +0.5 s for active swap: no release logged yet", #printed, 0)
clock = 121.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
think_hook()
print = real_print
check("think polls at +1.0 s and logs external satisfaction",
    has_line(printed, "[TurretAmmoOrders] swap abandoned (loader already satisfied): Coilgun"),
    table.concat(printed, "|"))
coil_loader.ContainedItems = { coil_box_loaded }
coil_box_loaded.Container = coil_loader
phys_box_low.Container = nil
-- Ended single-slot swap (IsCompleted = true) settles on the next think without waiting 1 s (E3).
do
    clock = 122.0
    local pt_think_end = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("E3: start single-slot swap for immediate think settle", crew_patch.callback(coil_comp, pt_think_end), false)
    think_hook() -- polls at 122.0
    print = real_print
    coil_loader.ContainedItems = { phys_box_low }
    phys_box_low.Container = coil_loader
    constructed_moves[#constructed_moves].IsCompleted = true
    clock = 122.05
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    check("E3: think settles ended single-slot swap immediately at +0.05 s",
        has_line(printed, "[TurretAmmoOrders] swap completed: Coilgun"), table.concat(printed, "|"))
    coil_loader.ContainedItems = { coil_box_loaded }
    coil_box_loaded.Container = coil_loader
    phys_box_low.Container = nil
end

-- Cached-box recheck invalidates a cached box that becomes empty within 1 s.
clock = 130.0
prime_gunner_scan(coil_comp)
local busy_empty_recheck = make_operate_objective(gunner)
busy_empty_recheck.SubObjectives[1] = { dummy = true }
crew_patch.callback(coil_comp, { character = gunner, objective = busy_empty_recheck, PreventExecution = false })
-- Cache now holds phys_box_low (#401). Make #401 empty before 1 s passes.
phys_box_low.Condition = 0
clock = 130.3
local pt_empty_recheck = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("cached box re-check still swaps after invalidating empty cached box",
    crew_patch.callback(coil_comp, pt_empty_recheck), false)
print = real_print
eq("cached box re-check picked next eligible box (#403) instead of empty #401",
    constructed_moves[#constructed_moves].box, phys_box_near)
phys_box_low.Condition = 50
round_end_hook()

-- Living other character's inventory (direct and nested crate) excluded; own & dead char eligible.
local dead_crew = make_bot("Corpse", true, true, {}, true)
local cap_crate = make_item({
    id = 450, name = "Metal Crate", prefab_id = "metalcrate", tags = { "crate" },
    submarine = main_sub, parent_inventory = { Owner = human_player },
})
phys_box_low.ParentInventory = { Owner = human_player } -- living other character direct
phys_box_near.Container = cap_crate
phys_box_near.RootContainer = cap_crate
phys_box_near.ParentInventory = { Owner = cap_crate } -- nested in crate held by living other character
clock = 140.0
prime_gunner_scan(coil_comp)
local pt_char_excl = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("living-character exclusion swaps with remaining eligible box",
    crew_patch.callback(coil_comp, pt_char_excl), false)
print = real_print
eq("living-character direct & nested boxes excluded, picked #402",
    constructed_moves[#constructed_moves].box, phys_box_far)
round_end_hook()

-- Own inventory is eligible; dead character's inventory is eligible.
phys_box_low.ParentInventory = { Owner = gunner } -- bot's own inventory
clock = 145.0
prime_gunner_scan(coil_comp)
local pt_own_inv = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("box in bot's own inventory is eligible", crew_patch.callback(coil_comp, pt_own_inv), false)
print = real_print
eq("bot picked box in its own inventory (#401)", constructed_moves[#constructed_moves].box, phys_box_low)
round_end_hook()

phys_box_low.ParentInventory = { Owner = dead_crew } -- dead character's inventory
clock = 150.0
prime_gunner_scan(coil_comp)
local pt_dead_inv = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("box in dead character's inventory is eligible", crew_patch.callback(coil_comp, pt_dead_inv), false)
print = real_print
eq("bot picked box in dead character's inventory (#401)", constructed_moves[#constructed_moves].box, phys_box_low)
phys_box_low.ParentInventory = nil
phys_box_near.Container = nil
phys_box_near.RootContainer = nil
phys_box_near.ParentInventory = nil
round_end_hook()

-- Prefab identifier checked before GetComponentString/HasTag, and no_candidate cached 5 s
-- (refresh scan after 15 s, E3).
run_cmd({ "set", "1", "coilgunharpoonbox" }) -- no coilgunharpoonbox aboard
get_items_calls = 0
clock = 160.0
local pt_nocand = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
eq("no_candidate searching returns 0 values", select("#", crew_patch.callback(coil_comp, pt_nocand)), 0)
eq("no_candidate searching called GetItems 0 times in CrewAIOperate", get_items_calls, 0)
for _ = 1, 5 do think_hook() end
eq("no_candidate core scan called GetItems once", get_items_calls, 1)
local non_match_comp_calls = 0
local non_match_tag_calls = 0
local orig_chain_get_comp = chain_turret.GetComponentString
local orig_chain_has_tag = chain_turret.HasTag
chain_turret.GetComponentString = function(name)
    non_match_comp_calls = non_match_comp_calls + 1
    return orig_chain_get_comp(name)
end
chain_turret.HasTag = function(tag)
    non_match_tag_calls = non_match_tag_calls + 1
    return orig_chain_has_tag(tag)
end
clock = 160.25
eq("no_candidate returns 0 values", select("#", crew_patch.callback(coil_comp, pt_nocand)), 0)
eq("no_candidate called GetItems 0 extra times", get_items_calls, 1)
eq("no_candidate: zero GetComponentString calls on non-matching items", non_match_comp_calls, 0)
eq("no_candidate: zero HasTag calls on non-matching items", non_match_tag_calls, 0)

clock = 164.5
crew_patch.callback(coil_comp, pt_nocand)
think_hook()
eq("no_candidate still cached at +4.5 s (GetItems still 1)", get_items_calls, 1)
clock = 176.0
crew_patch.callback(coil_comp, pt_nocand)
for _ = 1, 5 do think_hook() end
eq("no_candidate cache and 15 s pool refresh trigger rescan (GetItems now 2)", get_items_calls, 2)
eq("no_candidate warm rescan: zero GetComponentString calls on non-matching items", non_match_comp_calls, 0)
chain_turret.GetComponentString = orig_chain_get_comp
chain_turret.HasTag = orig_chain_has_tag
run_cmd({ "set", "1", "physicoriumammobox" })
round_end_hook()

-- Untagged legacy loaders (legacyrailgun.xml:137,159: railgunammosource, no turretammosource) are excluded
-- both during candidate search and during the cached-box recheck within 1 s.
local legacy_nuke_loaded = make_ammo_box(501, "nuclearshell", 100, main_sub, 5, 0)
local legacy_fwd_loader, _ = make_loader(
    510, "Forward Railgun Loader", "railgunloadersinglehorizontal",
    { "railgunequipment", "railgunammosource" }, -- no turretammosource tag
    1, "railgunammo", main_sub, 5, 0, { legacy_nuke_loaded }
)
local legacy_turret_a, _ = make_turret(
    520, "Legacy Railgun A", "railgun", { "turret", "largeturret" }, main_sub, { legacy_fwd_loader }
)
local legacy_shell_loaded = make_ammo_box(502, "railgunshell", 100, main_sub, 6, 0)
local legacy_rear_loader, _ = make_loader(
    511, "Rear Railgun Loader", "railgunloadersinglehorizontal",
    { "railgunequipment", "railgunammosource" },
    1, "railgunammo", main_sub, 6, 0, { legacy_shell_loaded }
)
local legacy_turret_b, legacy_comp_b = make_turret(
    521, "Legacy Railgun B", "railgun", { "turret", "largeturret" }, main_sub, { legacy_rear_loader }
)
legacy_turret_b.AddTag("ammowant:nuclearshell")
local nuke_spare_low = make_ammo_box(503, "nuclearshell", 80, main_sub, 60, 0)
local orig_nuke_cond = nuke_shell.Condition
nuke_shell.Condition = 0 -- only spare usable nuclearshell is nuke_spare_low (cond 80) vs legacy_nuke_loaded (cond 100)
local saved_sub_items = main_sub_items
main_sub_items = {
    legacy_turret_a, legacy_fwd_loader, legacy_nuke_loaded,
    legacy_turret_b, legacy_rear_loader, legacy_shell_loaded,
    nuke_spare_low,
}
    clock = 170.0
    prime_gunner_scan(legacy_comp_b)
    local pt_legacy = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("legacy railgun (cap 1, no turretammosource) swaps", crew_patch.callback(legacy_comp_b, pt_legacy), false)
print = real_print
eq("loader_ids path excluded shell in legacy Forward Railgun Loader (#501) and picked spare #503",
    constructed_moves[#constructed_moves].box, nuke_spare_low)
round_end_hook()

-- Cached-box recheck uses stored loader_ids so moving a cached shell into an untagged legacy loader invalidates it.
do
    local floor_nuke = make_ammo_box(504, "nuclearshell", 100, main_sub, 12, 0)
    legacy_fwd_loader.ContainedItems = {}
    legacy_nuke_loaded.Container = nil
    main_sub_items = {
        legacy_turret_a, legacy_fwd_loader,
        legacy_turret_b, legacy_rear_loader, legacy_shell_loaded,
        floor_nuke, nuke_spare_low,
    }
    clock = 172.0
    prime_gunner_scan(legacy_comp_b)
    local busy_leg = make_operate_objective(gunner)
    busy_leg.SubObjectives[1] = { dummy = true }
    crew_patch.callback(legacy_comp_b, { character = gunner, objective = busy_leg, PreventExecution = false })
    -- Cache now holds floor_nuke (#504). Move floor_nuke into untagged legacy Forward Railgun Loader within 1 s.
    floor_nuke.Container = legacy_fwd_loader
    legacy_fwd_loader.ContainedItems = { floor_nuke }
    clock = 172.4
    local pt_leg_recheck = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("legacy-loader recheck swaps with spare after cached shell moved into untagged legacy loader",
        crew_patch.callback(legacy_comp_b, pt_leg_recheck), false)
    print = real_print
    eq("legacy-loader recheck skipped shell in legacy Forward Railgun Loader (#504) and picked spare #503",
        constructed_moves[#constructed_moves].box, nuke_spare_low)
    legacy_fwd_loader.ContainedItems = { legacy_nuke_loaded }
    legacy_nuke_loaded.Container = legacy_fwd_loader
end
main_sub_items = saved_sub_items
nuke_shell.Condition = orig_nuke_cond
round_end_hook()

-- send refuses when the same bot already has a pending swap (send or gunner) for another turret.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    run_cmd({ "set", "2", "chaingunammoboxshredder" })
    local bob_mgr = helper_bot.AIController.ObjectiveManager
    local bob_added_before = #bob_mgr.added
    clock = 180.0
    lines = run_cmd({ "send", "Bob", "Security", "1" })
    check("first send Bob 1 starts swap", has_line(lines, "via send"), table.concat(lines, "|"))
    eq("objective added once for turret 1", #bob_mgr.added, bob_added_before + 1)
    local bob_mv_t1 = bob_mgr.added[#bob_mgr.added]
    eq("Bob's active Objectives holds turret 1 swap", bob_mgr.Objectives[1], bob_mv_t1)

    clock = 181.0
    lines = run_cmd({ "send", "Bob", "Security", "2" })
    check("second send Bob 2 refused naming turret [1] Coilgun",
        has_line(lines, "Bob Security") and has_line(lines, "[1] Coilgun"), table.concat(lines, "|"))
    eq("no objective added on refused send", #bob_mgr.added, bob_added_before + 1)
    eq("turret 1 objective still intact in Bob's active Objectives", bob_mgr.Objectives[1], bob_mv_t1)
    eq("turret 1 objective not abandoned", bob_mv_t1.Abandon, false)
    lines = run_cmd({ "status" })
    check("turret 1 pending entry stays in status", has_line(lines, "#101 Coilgun"), table.concat(lines, "|"))
    check("turret 2 has no pending entry in status", not has_line(lines, "#102 Chaingun"), table.concat(lines, "|"))

    -- Another bot can still be sent to turret 2 while Bob is sent to turret 1.
    local artie_added_before = #gunner.AIController.ObjectiveManager.added
    lines = run_cmd({ "send", "Artie", "Dolittle", "2" })
    check("different bot Artie can be sent to turret 2", has_line(lines, "via send"), table.concat(lines, "|"))
    eq("Artie got one objective", #gunner.AIController.ObjectiveManager.added, artie_added_before + 1)
    round_end_hook()

    -- Once Bob's first send swap completes (even before think polls), send Bob 2 succeeds.
    clock = 185.0
    run_cmd({ "send", "Bob", "Security", "1" })
    local bob_added_after_t1 = #bob_mgr.added
    coil_loader.ContainedItems = { phys_box_near }
    phys_box_near.Container = coil_loader
    bob_mgr.added[#bob_mgr.added].IsCompleted = true
    clock = 186.0
    lines = run_cmd({ "send", "Bob", "Security", "2" })
    check("after turret 1 completes, send Bob 2 succeeds", has_line(lines, "via send"), table.concat(lines, "|"))
    eq("objective added for turret 2 after turret 1 completed", #bob_mgr.added, bob_added_after_t1 + 1)
    coil_loader.ContainedItems = { coil_box_loaded }
    coil_box_loaded.Container = coil_loader
    phys_box_near.Container = nil
    round_end_hook()

    -- send also refuses when the bot has a pending gunner swap on another turret.
    clock = 187.0
    prime_gunner_scan(coil_comp)
    local gunner_op = make_operate_objective(gunner)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("gunner starts swap on turret 1",
        crew_patch.callback(coil_comp, { character = gunner, objective = gunner_op, PreventExecution = false }), false)
    print = real_print
    local artie_before_refusal = #gunner.AIController.ObjectiveManager.added
    lines = run_cmd({ "send", "Artie", "Dolittle", "2" })
    check("send refuses bot with pending gunner swap",
        has_line(lines, "Artie Dolittle") and has_line(lines, "[1] Coilgun"), table.concat(lines, "|"))
    eq("send with pending gunner swap added no objective",
        #gunner.AIController.ObjectiveManager.added, artie_before_refusal)
    round_end_hook()
end

-- CrewAIOperate returns at once while an active swap is pending (without polling), and settles an ended swap
-- immediately so the dry-loader watch arms on that call (E3).
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 190.0
    prime_gunner_scan(coil_comp)
    local pt_pending_start = {
        character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
    }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local pending_start_ret = crew_patch.callback(coil_comp, pt_pending_start)
    print = real_print
    eq("start pending swap on coilgun", pending_start_ret, false)
    local mv_pending = constructed_moves[#constructed_moves]
    -- Loader externally satisfied while objective is still active: CrewAIOperate does not poll.
    coil_loader.ContainedItems = { phys_box_low }
    phys_box_low.Container = coil_loader
    clock = 190.25
    local pt_pending_frame = {
        character = gunner, objective = pt_pending_start.objective, PreventExecution = false,
    }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local pending_frame_n = select("#", crew_patch.callback(coil_comp, pt_pending_frame))
    print = real_print
    eq("CrewAIOperate while active swap pending returns 0 values", pending_frame_n, 0)
    eq("CrewAIOperate while active swap pending did not poll", #printed, 0)
    eq("CrewAIOperate while active swap pending PreventExecution false", pt_pending_frame.PreventExecution, false)
    -- Once objective completes (IsCompleted = true), CrewAIOperate settles it immediately (E3).
    mv_pending.IsCompleted = true
    clock = 190.3
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    crew_patch.callback(coil_comp, pt_pending_frame)
    print = real_print
    check("E3: CrewAIOperate settles ended single-slot swap immediately",
        has_line(printed, "[TurretAmmoOrders] swap completed: Coilgun"), table.concat(printed, "|"))
    coil_loader.ContainedItems = { coil_box_loaded }
    coil_box_loaded.Container = coil_loader
    phys_box_low.Container = nil
    round_end_hook()
end

-- cmd_set invalidates cached needs-swap decision within 1 s.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 200.0
    prime_gunner_scan(coil_comp)
    local busy_set = make_operate_objective(gunner)
    busy_set.SubObjectives[1] = { dummy = true }
    crew_patch.callback(coil_comp, { character = gunner, objective = busy_set, PreventExecution = false })
    -- Cache holds needs=true for physicoriumammobox until +1 s. Change wanted to coilgunammoboxpiercing (none aboard).
    clock = 200.2
    run_cmd({ "set", "1", "coilgunammoboxpiercing" })
    clock = 200.3
    local moves_before_set = #constructed_moves
    local pt_after_set = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    eq("after set to new ammo, CrewAIOperate within 1 s returns 0 values",
        select("#", crew_patch.callback(coil_comp, pt_after_set)), 0)
    eq("after set to new ammo, PreventExecution false", pt_after_set.PreventExecution, false)
    eq("after set to new ammo, no MoveItem built for old ammo", #constructed_moves, moves_before_set)
    round_end_hook()
end

-- cmd_clear <index> invalidates cached needs-swap decision within 1 s.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 210.0
    prime_gunner_scan(coil_comp)
    local busy_clear = make_operate_objective(gunner)
    busy_clear.SubObjectives[1] = { dummy = true }
    crew_patch.callback(coil_comp, { character = gunner, objective = busy_clear, PreventExecution = false })
    clock = 210.2
    run_cmd({ "clear", "1" })
    clock = 210.3
    local moves_before_clear = #constructed_moves
    local pt_after_clear = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    eq("after clear, CrewAIOperate within 1 s returns 0 values",
        select("#", crew_patch.callback(coil_comp, pt_after_clear)), 0)
    eq("after clear, PreventExecution false", pt_after_clear.PreventExecution, false)
    eq("after clear, no MoveItem built", #constructed_moves, moves_before_clear)
    round_end_hook()
end

-- cmd_set clears per-turret back-off immediately.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 220.0
    prime_gunner_scan(coil_comp)
    local pt_bo_start = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local bo_start_ret = crew_patch.callback(coil_comp, pt_bo_start)
    print = real_print
    eq("start swap to trigger back-off", bo_start_ret, false)
    constructed_moves[#constructed_moves].Abandon = true
    clock = 221.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    clock = 222.0
    local pt_while_bo = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    eq("coilgun is backed off before set", select("#", crew_patch.callback(coil_comp, pt_while_bo)), 0)
    clock = 223.0
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 223.5
    prime_gunner_scan(coil_comp)
    local moves_before_set_bo = #constructed_moves
    local pt_after_set_bo = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local after_set_bo_ret = crew_patch.callback(coil_comp, pt_after_set_bo)
    print = real_print
    eq("after set, back-off cleared and swap starts immediately", after_set_bo_ret, false)
    eq("MoveItem built after set cleared back-off", #constructed_moves, moves_before_set_bo + 1)
    round_end_hook()
end

-- Cached-box recheck invalidates a box newly reserved by another turret within 1 s.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    run_cmd({ "set", "6", "physicoriumammobox" })
    clock = 230.0
    prime_gunner_scan(coil_comp)
    local busy_res = make_operate_objective(gunner)
    busy_res.SubObjectives[1] = { dummy = true }
    crew_patch.callback(coil_comp, { character = gunner, objective = busy_res, PreventExecution = false })
    -- Cache for turret 1 now holds phys_box_low (#401). Turret 6 starts a swap and reserves #401.
    clock = 230.2
    local pt_res_other = {
        character = gunner.clone(9006), objective = make_operate_objective(gunner), PreventExecution = false,
    }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local res_other_ret = crew_patch.callback(self_comp, pt_res_other)
    print = real_print
    eq("turret 6 starts swap", res_other_ret, false)
    eq("turret 6 reserved #401 (phys_box_low)", constructed_moves[#constructed_moves].box, phys_box_low)
    -- Within 1 s, turret 1 must re-search instead of reusing reserved #401, and pick #403 (phys_box_near).
    clock = 230.4
    local pt_res_coil = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local res_coil_ret = crew_patch.callback(coil_comp, pt_res_coil)
    print = real_print
    eq("turret 1 swaps within 1 s", res_coil_ret, false)
    eq("turret 1 invalidated reserved cached #401 and picked #403",
        constructed_moves[#constructed_moves].box, phys_box_near)
    run_cmd({ "clear", "2" })
    run_cmd({ "clear", "6" })
    round_end_hook()
end

-- Mod clock does not advance while paused and think does no polling work while paused.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    Game.Paused = false
    clock = 300.0
    lines = run_cmd({ "send", "Bob", "Security", "1" })
    check("pause test: send starts swap", has_line(lines, "via send"), table.concat(lines, "|"))
    local mv_pause = helper_bot.AIController.ObjectiveManager.added[#helper_bot.AIController.ObjectiveManager.added]
    -- Pause game (F3 console open) for 90 s: swap must NOT time out or be abandoned.
    Game.Paused = true
    clock = 390.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    eq("think while paused prints nothing and does not time out swap", #printed, 0)
    eq("objective not abandoned after 90 s paused", mv_pause.Abandon, false)
    lines = run_cmd({ "status" })
    check("status while paused still shows swap pending at 0s",
        has_line(lines, "#101 Coilgun -> physicoriumammobox (bot Bob Security, 0s)"), table.concat(lines, "\n"))
    -- Even if loader holds wanted while paused, think performs no polling while paused.
    coil_loader.ContainedItems = { phys_box_near }
    phys_box_near.Container = coil_loader
    mv_pause.IsCompleted = true
    clock = 395.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    eq("think does no polling work while paused", #printed, 0)
    -- Restore loader & unpause: elapsed unpaused time is only 1 s, NOT 96 s -> still pending!
    coil_loader.ContainedItems = { coil_box_loaded }
    coil_box_loaded.Container = coil_loader
    phys_box_near.Container = nil
    mv_pause.IsCompleted = false
    Game.Paused = false
    clock = 396.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    eq("after unpausing +1 s, swap still not timed out", mv_pause.Abandon, false)
    -- After 60 s of unpaused time (395 + 60 = 455), swap times out normally.
    clock = 455.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    eq("swap times out after 60 s unpaused time", mv_pause.Abandon, true)
    check("unpaused timeout logged", has_line(printed, "timeout 60 s"), table.concat(printed, "|"))
    round_end_hook()
end

-- stop hook and disable-for-round path both abandon pending swaps via the single release path.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 500.0
    run_cmd({ "send", "Bob", "Security", "1" })
    local mv_stop = helper_bot.AIController.ObjectiveManager.added[#helper_bot.AIController.ObjectiveManager.added]
    eq("pending swap active before stop hook", mv_stop.Abandon, false)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    stop_hook()
    print = real_print
    eq("stop hook sets Abandon = true on pending objective", mv_stop.Abandon, true)
    check("stop hook logs swap abandoned (stop)",
        has_line(printed, "swap abandoned (stop): Coilgun"), table.concat(printed, "|"))
    lines = run_cmd({ "status" })
    check("after stop hook, status shows pending swaps: none",
        has_line(lines, "pending swaps: none"), table.concat(lines, "\n"))
    -- A second send works cleanly after stop cleared state.
    clock = 501.0
    lines = run_cmd({ "send", "Bob", "Security", "1" })
    check("second send succeeds after stop hook", has_line(lines, "via send"), table.concat(lines, "|"))
    local mv_disable = helper_bot.AIController.ObjectiveManager.added[#helper_bot.AIController.ObjectiveManager.added]
    -- Trigger a runtime error in CrewAIOperate to disable mod for the round; pending swap must be abandoned.
    clock = 502.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    crew_patch.callback(
        { Item = setmetatable({}, { __index = function() error("disable boom") end }) },
        { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    )
    print = real_print
    eq("disable path abandons pending objective", mv_disable.Abandon, true)
    check("disable path logs swap abandoned (disabled)",
        has_line(printed, "swap abandoned (disabled): Coilgun"), table.concat(printed, "|"))
    lines = run_cmd({ "status" })
    check("after disable, status shows pending swaps: none",
        has_line(lines, "pending swaps: none"), table.concat(lines, "\n"))
    round_end_hook()

    -- Releasing a pending entry whose objective already completed does NOT set Abandon = true.
    clock = 505.0
    run_cmd({ "send", "Bob", "Security", "1" })
    local mv_done = helper_bot.AIController.ObjectiveManager.added[#helper_bot.AIController.ObjectiveManager.added]
    mv_done.IsCompleted = true
    run_cmd({ "clear", "1" })
    eq("release does not set Abandon on already-completed objective", mv_done.Abandon, false)
    run_cmd({ "set", "1", "physicoriumammobox" })
    round_end_hook()
end

-- Detached objective (gunner SubObjectives cleared / send Objectives cleared) and dead/removed bot
-- release as "interrupted" without back-off; unreadable membership is treated as still attached.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 520.0
    prime_gunner_scan(coil_comp)
    local op_detach = make_operate_objective(gunner)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("detach test: gunner swap starts",
        crew_patch.callback(coil_comp, { character = gunner, objective = op_detach, PreventExecution = false }), false)
    print = real_print
    local mv_det = constructed_moves[#constructed_moves]
    -- Simulate AIObjective.Reset clearing subObjectives without abandoning.
    op_detach.SubObjectives = {}
    clock = 521.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    eq("detached gunner move gets Abandon = true", mv_det.Abandon, true)
    check("detached gunner logs swap abandoned (interrupted)",
        has_line(printed, "swap abandoned (interrupted): Coilgun"), table.concat(printed, "|"))
    check("detached gunner does NOT back off", not has_line(printed, "back-off:"), table.concat(printed, "|"))
    -- Immediately eligible to swap again with the same box (no back-off and no box exclusion).
    clock = 522.0
    local op_after_det = make_operate_objective(gunner)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("after interrupted release, gunner swaps immediately",
        crew_patch.callback(coil_comp, { character = gunner, objective = op_after_det, PreventExecution = false }),
        false)
    print = real_print
    eq("interrupted release did not exclude #401", constructed_moves[#constructed_moves].box, phys_box_low)
    round_end_hook()

    -- Orphaned parent: the order is dismissed, the old operate objective keeps our move in its
    -- SubObjectives but is no longer an order of its manager. Released as interrupted, no back-off.
    do
        local mgr = gunner.AIController.ObjectiveManager
        local order_live = true
        local saved_is_order, saved_objectives = mgr.IsOrder, mgr.Objectives
        mgr.IsOrder = function() return order_live end
        mgr.Objectives = mgr.Objectives or {}
        run_cmd({ "set", "1", "physicoriumammobox" })
        clock = 530.0
        prime_gunner_scan(coil_comp)
        local op_orphan = make_operate_objective(gunner)
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        eq("orphan test: gunner swap starts",
            crew_patch.callback(coil_comp, { character = gunner, objective = op_orphan, PreventExecution = false }),
            false)
        local mv_orphan = constructed_moves[#constructed_moves]
        clock = 531.5
        think_hook()
        eq("live order keeps the swap pending", mv_orphan.Abandon, false)
        order_live = false
        clock = 533.0
        printed = {}
        think_hook()
        print = real_print
        eq("orphaned parent: move gets Abandon = true", mv_orphan.Abandon, true)
        check("orphaned parent logs swap abandoned (interrupted)",
            has_line(printed, "swap abandoned (interrupted): Coilgun"), table.concat(printed, "|"))
        check("orphaned parent does NOT back off", not has_line(printed, "back-off:"), table.concat(printed, "|"))
        -- A parent that was never a live order (unknown manager shape) is not judged orphaned.
        mgr.IsOrder = function() return false end
        clock = 534.5
        prime_gunner_scan(coil_comp)
        local op_never = make_operate_objective(gunner)
        print = function(line) printed[#printed + 1] = tostring(line) end
        eq("never-live parent: gunner swap starts",
            crew_patch.callback(coil_comp, { character = gunner, objective = op_never, PreventExecution = false }),
            false)
        local mv_never = constructed_moves[#constructed_moves]
        clock = 536.0
        think_hook()
        print = real_print
        eq("never-live parent stays pending", mv_never.Abandon, false)
        round_end_hook()

        ;(function()
        -- N5: the order is given again while the swap runs (seen in game with KAIO on 2026-12-15). As in the game, a
        -- new order replaces the old one at once, but the bot runs the old objective until its next sort.
        local order = nil
        mgr.IsOrder = function(o) return o == order end
        local function operate(comp)
            local op = make_operate_objective(gunner)
            op.Component = comp
            return op
        end
        local function sort() rawset(mgr, "CurrentObjective", order) end
        local function quietly(fn, ...)
            printed = {}
            print = function(line) printed[#printed + 1] = tostring(line) end
            local ret = fn(...)
            print = real_print
            -- MoonSharp keeps "no value" apart from nil.
            if ret == nil then return nil end
            return ret
        end
        local function gunner_tick(comp, op)
            return quietly(crew_patch.callback, comp, { character = gunner, objective = op, PreventExecution = false })
        end
        local function poll(at)
            clock = at
            quietly(think_hook)
        end
        -- early: the order is already given again when the swap begins on the old objective.
        local function start_swap(at, early)
            clock = at
            prime_gunner_scan(coil_comp)
            local op = operate(coil_comp)
            order = op
            sort()
            if early then
                order = operate(coil_comp)
            end
            eq("N5: swap starts at " .. at, gunner_tick(coil_comp, op), false)
            return op, constructed_moves[#constructed_moves]
        end
        local function carried_over(label, mv_old, op_new)
            local mv_new = constructed_moves[#constructed_moves]
            check(label .. ": a new move is made", mv_new ~= mv_old)
            eq(label .. ": the old move is dead", mv_old.Abandon, true)
            eq(label .. ": the box in hand is not dropped", mv_old.DropIfFails, false)
            eq(label .. ": the same box goes on", mv_new.box, mv_old.box)
            eq(label .. ": it runs before the walk to the gun", op_new.SubObjectives[1], mv_new)
            check(label .. ": logged, and not as abandoned",
                has_line(printed, "swap goes on under a new order: Coilgun")
                and not has_line(printed, "abandoned") and not has_line(printed, "back-off:"),
                table.concat(printed, "|"))
            return mv_new
        end

        for _, early in ipairs({ true, false }) do
            local label = early and "N5 order replaced before the swap" or "N5 order replaced during the swap"
            local base = early and 540.0 or 570.0
            local op_old, mv_1 = start_swap(base, early)
            poll(base + 1.5)
            eq(label .. ": the swap runs", mv_1.Abandon, false)
            if not early then
                order = operate(coil_comp)
            end
            poll(base + 3.0)
            eq(label .. ": left alone until the bot has changed over", mv_1.Abandon, false)
            eq(label .. ": the old objective starts no second swap", gunner_tick(coil_comp, op_old), nil)
            sort()
            order.SubObjectives = { { Identifier = { Value = "go to" } } }
            poll(base + 4.5)
            local mv_2 = carried_over(label, mv_1, order)
            -- KAIO gives the order again and again: the swap goes on each time.
            order = operate(coil_comp)
            poll(base + 6.0)
            eq(label .. ": second new order, left alone at first", mv_2.Abandon, false)
            sort()
            poll(base + 7.5)
            local mv_3 = carried_over(label .. ", again", mv_2, order)
            poll(base + 9.0)
            eq(label .. ": then it stays with that order", constructed_moves[#constructed_moves], mv_3)
            eq(label .. ": one swap only", gunner_tick(coil_comp, order), nil)
            poll(base + 61.0)
            check(label .. ": the 60 s limit counts from the first start", has_line(printed, "timeout 60 s"),
                table.concat(printed, "|"))
            round_end_hook()
        end

        -- The bot is at the gun before the poll sees the new order.
        local _, mv_hook = start_swap(640.0)
        order = operate(coil_comp)
        sort()
        clock = 640.2
        eq("N5: the gun is not worked in the tick the swap moves over", gunner_tick(coil_comp, order), false)
        carried_over("N5 at the gun", mv_hook, order)
        round_end_hook()

        -- The same when the bot's current objective cannot be read.
        local _, mv_blind = start_swap(650.0)
        rawset(mgr, "IsOrder", function() return true end)
        rawset(mgr, "CurrentObjective", nil)
        local op_blind = operate(coil_comp)
        eq("N5: current objective unreadable, at the gun", gunner_tick(coil_comp, op_blind), false)
        carried_over("N5 unreadable", mv_blind, op_blind)
        mgr.IsOrder = function(o) return o == order end
        round_end_hook()

        -- The box is gone, empty, ignored or in someone else's hands: the swap starts over with another one.
        local cases = {
            { "empty", function() phys_box_low.Condition = 0 end, "box gone or empty" },
            { "removed", function() phys_box_low.Removed = true end, "box gone or empty" },
            { "ignored", function() phys_box_low._ignored_by_ai = true end, "box ignored by the bot" },
            { "no loader", function() coil_turret.linkedTo = {} end, "no usable loader" },
            { "taken", function() phys_box_low.ParentInventory = { Owner = gunner.clone(9012) } end,
                "box taken by someone else" },
            { "construct", function() constructed_moves.fail = true end, "could not build the move: " },
        }
        for i, case in ipairs(cases) do
            local at = 650.0 + i * 10
            local _, mv_bad = start_swap(at)
            local saved_condition, saved_parent = phys_box_low.Condition, phys_box_low.ParentInventory
            order = operate(coil_comp)
            sort()
            local saved_links = coil_turret.linkedTo
            case[2]()
            poll(at + 1.5)
            constructed_moves.fail = nil
            coil_turret.linkedTo = saved_links
            eq("N5 " .. case[1] .. ": the swap ends", mv_bad.Abandon, true)
            check("N5 " .. case[1] .. ": logged with the reason",
                has_line(printed, "swap abandoned (new order, " .. case[3])
                and not has_line(printed, "back-off:"), table.concat(printed, "|"))
            check("N5 " .. case[1] .. ": the box is let go", mv_bad.DropIfFails ~= false)
            phys_box_low.Condition, phys_box_low.Removed = saved_condition, false
            phys_box_low._ignored_by_ai, phys_box_low.ParentInventory = false, saved_parent
            round_end_hook()
        end

        -- The new order is for something else: the gun is free for another gunner, also when the swap began on an
        -- objective that was already replaced.
        for i, early in ipairs({ true, false }) do
            for j, new_order in ipairs({ operate(chain_comp), make_operate_objective(gunner) }) do
                local at = 700.0 + i * 20 + j * 5
                local _, mv_moved = start_swap(at, early)
                order = new_order
                sort()
                poll(at + 1.5)
                eq("N5: an order for something else ends the swap", mv_moved.Abandon, true)
                check("N5: and the box in hand is let go", mv_moved.DropIfFails ~= false)
                eq("N5: nothing is added to that order", #new_order.SubObjectives, 0)
                round_end_hook()
            end
        end
        local _, mv_chain = start_swap(760.0)
        order = operate(chain_comp)
        sort()
        gunner_tick(chain_comp, order)
        eq("N5: the same at the other gun", mv_chain.Abandon, true)
        check("N5: logged as interrupted", has_line(printed, "swap abandoned (interrupted): Coilgun"),
            table.concat(printed, "|"))
        eq("N5: another gunner can swap the first gun right away", crew_patch.callback(coil_comp, {
            character = gunner.clone(9011), objective = operate(coil_comp), PreventExecution = false,
        }), false)
        local mv_other = constructed_moves[#constructed_moves]
        gunner_tick(coil_comp, operate(coil_comp))
        eq("N5: another bot at the gun does not end a running swap", mv_other.Abandon, false)
        round_end_hook()

        -- Two standing orders, and the bot turns to the other gun.
        local op_first, mv_both = start_swap(761.0)
        order = operate(chain_comp)
        mgr.IsOrder = function(o) return o == order or o == op_first end
        sort()
        gunner_tick(chain_comp, order)
        eq("N5: the second order's gun ends the swap", mv_both.Abandon, true)
        check("N5: logged as another gun", has_line(printed, "swap abandoned (new order, another gun): Coilgun"),
            table.concat(printed, "|"))
        mgr.IsOrder = function(o) return o == order end
        round_end_hook()

        -- Choosing another type in the moment after a new order, before the bot has changed over: abandoning the move
        -- there would make the old objective dismiss the new order.
        local _, mv_set = start_swap(762.0)
        order = operate(coil_comp)
        quietly(run_cmd, { "set", "1", "coilgunammobox" })
        check("N5: the swap is off when the type changes", has_line(printed, "swap abandoned (set)"),
            table.concat(printed, "|"))
        eq("N5: the move of a replaced order that still runs is not abandoned", mv_set.Abandon, false)
        poll(762.2)
        eq("N5: not before the bot has changed over", mv_set.Abandon, false)
        sort()
        poll(762.3)
        eq("N5: but right after", mv_set.Abandon, true)
        check("N5: so the box is let go", mv_set.DropIfFails ~= false)
        quietly(run_cmd, { "set", "1", "physicoriumammobox" })
        round_end_hook()
        local _, mv_set_dead = start_swap(762.5)
        order = operate(coil_comp)
        quietly(run_cmd, { "set", "1", "coilgunammobox" })
        gunner.IsDead = true
        poll(762.6)
        gunner.IsDead = false
        eq("N5: a dead bot's move does not wait", mv_set_dead.Abandon, true)
        quietly(run_cmd, { "set", "1", "physicoriumammobox" })
        round_end_hook()

        -- The same box is claimed again before the old move is gone.
        local _, mv_claimed = start_swap(763.0)
        order = operate(coil_comp)
        quietly(run_cmd, { "set", "1", "coilgunammobox" })
        quietly(run_cmd, { "set", "1", "physicoriumammobox" })
        sort()
        eq("N5: the swap starts again", gunner_tick(coil_comp, order), false)
        eq("N5: for the same box", constructed_moves[#constructed_moves].box, mv_claimed.box)
        poll(763.2)
        eq("N5: the old move goes", mv_claimed.Abandon, true)
        eq("N5: and leaves the box to the new one", mv_claimed.DropIfFails, false)
        eq("N5: which goes on", constructed_moves[#constructed_moves].Abandon, false)
        round_end_hook()
        local _, mv_set_live = start_swap(765.0)
        quietly(run_cmd, { "set", "1", "coilgunammobox" })
        eq("N5: under a standing order it is", mv_set_live.Abandon, true)
        quietly(run_cmd, { "set", "1", "physicoriumammobox" })
        round_end_hook()

        -- A bot that died does not take the swap along, and the old box is stored only when it is usable.
        local _, mv_dead = start_swap(767.0)
        order = operate(coil_comp)
        sort()
        gunner.IsDead = true
        poll(768.5)
        gunner.IsDead = false
        check("N5: a dead bot's swap is not carried over", mv_dead.Abandon == true
            and constructed_moves[#constructed_moves] == mv_dead)
        round_end_hook()
        local contained_saved = coil_loader.ContainedItems
        for _, condition in ipairs({ 0, 60 }) do
            local _, mv_store = start_swap(768.0 + condition / 100)
            local old_box = make_ammo_box(398, "coilgunammobox", condition, main_sub, 10, 0)
            old_box.Container = coil_loader
            coil_loader.ContainedItems = { old_box }
            order = operate(coil_comp)
            sort()
            gunner_tick(coil_comp, order)
            check("N5: moved over", constructed_moves[#constructed_moves] ~= mv_store)
            eq("N5: old box stored at condition " .. condition,
                constructed_moves[#constructed_moves].StoreRemovedItems, condition > 0)
            coil_loader.ContainedItems = contained_saved
            round_end_hook()
        end

        -- An emergency (find safety) takes over for a while: the order still stands, so the swap waits.
        local _, mv_safety = start_swap(770.0)
        rawset(mgr, "CurrentObjective", make_operate_objective(gunner))
        poll(771.5)
        eq("N5: an emergency does not end the swap", mv_safety.Abandon, false)
        round_end_hook()

        -- A swap that lost its place in the objective the bot still runs is not carried over.
        local op_lost, mv_lost = start_swap(780.0)
        op_lost.SubObjectives = {}
        poll(781.5)
        check("N5: a move the game dropped is released", mv_lost.Abandon == true
            and has_line(printed, "swap abandoned (interrupted)"), table.concat(printed, "|"))
        round_end_hook()

        -- Send puts its swap beside the gunner's order, so the bot may work the gun once more before it goes.
        clock = 790.0
        run_cmd({ "send", "Bob", "Security", "1" })
        local bob_added = helper_bot.AIController.ObjectiveManager.added
        local mv_sent = bob_added[#bob_added]
        crew_patch.callback(coil_comp, {
            character = helper_bot, objective = make_operate_objective(helper_bot), PreventExecution = false,
        })
        eq("N5: a sent bot still at the gun keeps its swap", mv_sent.Abandon, false)
        round_end_hook()

        -- A swap that finished just before the new order counts as finished.
        local _, mv_done = start_swap(800.0)
        local contained_before = coil_loader.ContainedItems
        coil_loader.ContainedItems = { phys_box_near }
        mv_done.IsCompleted = true
        order = operate(coil_comp)
        sort()
        gunner_tick(coil_comp, order)
        check("N5: a finished swap is logged as completed", has_line(printed, "swap completed: Coilgun")
            and not has_line(printed, "abandoned") and not has_line(printed, "goes on"), table.concat(printed, "|"))
        coil_loader.ContainedItems = contained_before
        round_end_hook()

        -- The full check runs 4 times a second for each gun, not every frame. The first one here only asks for a
        -- count of the boxes, which is ready one think later.
        local function count_boxes()
            for _ = 1, 5 do quietly(think_hook) end
        end
        local function first_check(at)
            clock = at
            local op = operate(coil_comp)
            order = op
            sort()
            eq("rate: the boxes are counted first at " .. at, gunner_tick(coil_comp, op), nil)
            count_boxes()
            return op
        end
        local op_rate = first_check(820.0)
        clock = 820.2
        eq("rate: not looked at again after 0.2 s", gunner_tick(coil_comp, op_rate), nil)
        clock = 820.25
        eq("rate: but after 0.25 s", gunner_tick(coil_comp, op_rate), false)
        round_end_hook()

        first_check(825.0)
        clock = 825.1
        eq("rate: a new objective is looked at at once", gunner_tick(coil_comp, operate(coil_comp)), false)
        round_end_hook()

        op_rate = first_check(830.0)
        clock = 830.1
        run_cmd({ "set", "1", "physicoriumammobox" })
        eq("rate: and so is a new ammo choice", gunner_tick(coil_comp, op_rate), false)
        round_end_hook()

        op_rate = first_check(835.0)
        round_end_hook()
        clock = 835.1
        local counts_before = get_items_calls
        gunner_tick(coil_comp, op_rate)
        count_boxes()
        eq("rate: a new round starts clean, so the boxes are counted again", get_items_calls, counts_before + 1)
        round_end_hook()

        op_rate = first_check(840.0)
        clock = 839.9
        eq("rate: guards against a clock that goes back", select("#", crew_patch.callback(coil_comp,
            { character = gunner, objective = op_rate, PreventExecution = false })), 0)
        count_boxes()
        clock = 840.15
        eq("rate: the check was done at the earlier time", gunner_tick(coil_comp, op_rate), false)
        rawset(mgr, "CurrentObjective", nil)
        end)()
        mgr.IsOrder, mgr.Objectives = saved_is_order, saved_objectives
        round_end_hook()
    end

    -- Send detached from Objectives releases as interrupted without back-off.
    clock = 525.0
    run_cmd({ "send", "Bob", "Security", "1" })
    local bob_mgr = helper_bot.AIController.ObjectiveManager
    local mv_send_det = bob_mgr.added[#bob_mgr.added]
    bob_mgr.Objectives = {}
    clock = 526.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    eq("detached send move gets Abandon = true", mv_send_det.Abandon, true)
    check("detached send logs interrupted without back-off",
        has_line(printed, "swap abandoned (interrupted): Coilgun") and not has_line(printed, "back-off:"),
        table.concat(printed, "|"))

    -- Dead bot releases as interrupted without back-off.
    clock = 528.0
    run_cmd({ "send", "Bob", "Security", "1" })
    local mv_dead_bot = bob_mgr.added[#bob_mgr.added]
    helper_bot.IsDead = true
    clock = 529.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    helper_bot.IsDead = false
    eq("dead bot move gets Abandon = true", mv_dead_bot.Abandon, true)
    check("dead bot logs interrupted without back-off",
        has_line(printed, "swap abandoned (interrupted): Coilgun") and not has_line(printed, "back-off:"),
        table.concat(printed, "|"))

    -- Removed bot releases as interrupted without back-off.
    clock = 531.0
    run_cmd({ "send", "Bob", "Security", "1" })
    local mv_rem_bot = bob_mgr.added[#bob_mgr.added]
    helper_bot.Removed = true
    clock = 532.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    helper_bot.Removed = false
    eq("removed bot move gets Abandon = true", mv_rem_bot.Abandon, true)
    check("removed bot logs interrupted without back-off",
        has_line(printed, "swap abandoned (interrupted): Coilgun") and not has_line(printed, "back-off:"),
        table.concat(printed, "|"))

    -- Unreadable SubObjectives getter is treated as still attached.
    local unreadable_parent = setmetatable({
        objectiveManager = gunner.AIController.ObjectiveManager,
        AddSubObjective = function() end,
    }, {
        __index = function(self_t, key)
            if key == "SubObjectives" then
                if self_t._throw_sub then
                    error("cannot read SubObjectives")
                end
                return {}
            end
            return nil
        end,
    })
    clock = 535.0
    prime_gunner_scan(coil_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("unreadable SubObjectives test starts swap",
        crew_patch.callback(coil_comp, { character = gunner, objective = unreadable_parent, PreventExecution = false }),
        false)
    print = real_print
    local mv_unreadable = constructed_moves[#constructed_moves]
    unreadable_parent._throw_sub = true
    clock = 536.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    eq("unreadable SubObjectives treated as attached (not abandoned)", mv_unreadable.Abandon, false)
    eq("unreadable SubObjectives logs nothing", #printed, 0)
    round_end_hook()
end

-- Externally satisfied loader abandons the in-flight move with no back-off.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 550.0
    run_cmd({ "send", "Bob", "Security", "1" })
    local mv_ext = helper_bot.AIController.ObjectiveManager.added[#helper_bot.AIController.ObjectiveManager.added]
    -- Player manually loads a physicorium box while Bob's move is still running.
    coil_loader.ContainedItems = { phys_box_low }
    phys_box_low.Container = coil_loader
    clock = 551.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    eq("externally satisfied sets Abandon = true so bot stops", mv_ext.Abandon, true)
    check("externally satisfied logs reason and no back-off",
        has_line(printed, "swap abandoned (loader already satisfied): Coilgun")
        and not has_line(printed, "back-off:"),
        table.concat(printed, "|"))
    coil_loader.ContainedItems = { coil_box_loaded }
    coil_box_loaded.Container = coil_loader
    phys_box_low.Container = nil
    round_end_hook()
end

-- Completed-then-lost delivery logs "swap completed, box no longer loaded" with no back-off.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 560.0
    run_cmd({ "send", "Bob", "Security", "1" })
    local mv_lost = helper_bot.AIController.ObjectiveManager.added[#helper_bot.AIController.ObjectiveManager.added]
    mv_lost.IsCompleted = true
    -- Loader no longer holds the wanted box by the time the poll runs.
    clock = 561.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    eq("completed-then-lost does not set Abandon", mv_lost.Abandon, false)
    check("completed-then-lost logs expected message and no back-off",
        has_line(printed, "swap completed, box no longer loaded: Coilgun")
        and not has_line(printed, "back-off:"),
        table.concat(printed, "|"))
    lines = run_cmd({ "status" })
    check("completed-then-lost leaves no back-off in status",
        has_line(lines, "back-offs: none"), table.concat(lines, "\n"))
    round_end_hook()
end

-- clear all releases only main-sub turrets whose tags were cleared plus removed-turret entries,
-- leaving live turrets on another submarine untouched.
do
    local shuttle_box = make_ammo_box(601, "physicoriumammobox", 100, other_sub, 10, 0)
    local shuttle_loaded = make_ammo_box(602, "coilgunammobox", 80, other_sub, 10, 0)
    local shuttle_loader, _ = make_loader(
        610, "Shuttle Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", other_sub, 10, 0, { shuttle_loaded }
    )
    local shuttle_turret, shuttle_comp = make_turret(
        620, "Shuttle Coilgun", "coilgun", { "turret", "smallturret" }, other_sub, { shuttle_loader }
    )
    shuttle_turret.AddTag("ammowant:physicoriumammobox")
    local removed_loaded = make_ammo_box(603, "coilgunammobox", 80, other_sub, 20, 0)
    local removed_loader, _ = make_loader(
        611, "Removed Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", other_sub, 20, 0, { removed_loaded }
    )
    local removed_turret, removed_comp = make_turret(
        621, "Removed Coilgun", "coilgun", { "turret", "smallturret" }, other_sub, { removed_loader }
    )
    removed_turret.AddTag("ammowant:physicoriumammobox")
    local shuttle_box2 = make_ammo_box(604, "physicoriumammobox", 100, other_sub, 22, 0)
    other_sub.GetItems = function()
        return {
            shuttle_turret, shuttle_loader, shuttle_loaded, shuttle_box,
            removed_turret, removed_loader, removed_loaded, shuttle_box2,
        }
    end
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 570.0
    run_cmd({ "send", "Bob", "Security", "1" })
    local mv_main = helper_bot.AIController.ObjectiveManager.added[#helper_bot.AIController.ObjectiveManager.added]
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("shuttle turret starts swap",
        crew_patch.callback(shuttle_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    local mv_shuttle = constructed_moves[#constructed_moves]
    eq("removed-turret candidate starts swap before removal",
        crew_patch.callback(removed_comp, {
            character = gunner.clone(9021), objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    local mv_removed = constructed_moves[#constructed_moves]
    print = real_print
    removed_turret.Removed = true
    run_cmd({ "clear", "all" })
    eq("clear all abandons cleared main-sub turret", mv_main.Abandon, true)
    eq("clear all abandons removed-turret entry", mv_removed.Abandon, true)
    eq("clear all keeps live other-sub turret pending", mv_shuttle.Abandon, false)
    other_sub.GetItems = function() return {} end
    round_end_hook()
end

-- send refuses when the bot holds a foreign active top-level AIObjectiveMoveItem;
-- proceeds with non-MoveItem objectives, finished MoveItems, or unreadable Objectives.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    local bob_mgr = helper_bot.AIController.ObjectiveManager
    local foreign_move = {
        _clr_type = "Barotrauma.AIObjectiveMoveItem",
        Identifier = { Value = "move item" },
        IsCompleted = false,
        Abandon = false,
    }
    bob_mgr.Objectives = { foreign_move }
    local before_foreign = #bob_mgr.added
    clock = 580.0
    lines = run_cmd({ "send", "Bob", "Security", "1" })
    check("send refuses foreign top-level MoveItem",
        has_line(lines, "already has another MoveItem objective active"), table.concat(lines, "|"))
    eq("foreign MoveItem refused without adding an objective", #bob_mgr.added, before_foreign)

    -- Non-MoveItem objective and already-abandoned MoveItem do not block send.
    bob_mgr.Objectives = {
        {
            _clr_type = "Barotrauma.AIObjectiveIdle",
            Identifier = { Value = "idle" },
            IsCompleted = false,
            Abandon = false,
        },
        {
            _clr_type = "Barotrauma.AIObjectiveMoveItem",
            Identifier = { Value = "move item" },
            IsCompleted = false,
            Abandon = true,
        },
    }
    lines = run_cmd({ "send", "Bob", "Security", "1" })
    check("send proceeds when only non-MoveItem or abandoned MoveItem present",
        has_line(lines, "via send"), table.concat(lines, "|"))
    round_end_hook()

    -- J1: a bot whose Objectives cannot be read cannot be given the job: send says so and starts no swap.
    local saved_mgr = helper_bot.AIController.ObjectiveManager
    helper_bot.AIController.ObjectiveManager = setmetatable({
        AddObjective = function() end,
    }, {
        __index = function(_, key)
            if key == "Objectives" then
                error("Objectives unreadable")
            end
            return nil
        end,
    })
    clock = 582.0
    lines = run_cmd({ "send", "Bob", "Security", "1" })
    check("J1: unreadable Objectives refuses send", has_line(lines, "could not add objective to Bob"),
        table.concat(lines, "|"))
    check("J1: unreadable Objectives starts no swap", not has_line(lines, "swap start"), table.concat(lines, "|"))
    eq("J1: list type unregistered after a failed read", registered_types[OBJECTIVE_LIST_TYPE], nil)
    helper_bot.AIController.ObjectiveManager = saved_mgr
    bob_mgr.Objectives = {}
    round_end_hook()
end

-- Every cmd_send refusal and failure branch.
do
    local arthur_bot = make_bot("Arthur Dent", true, true)
    local dead_bot = make_bot("Dead Bot", true, true, {}, true)
    Character.CharacterList = { gunner, helper_bot, human_player, enemy_bot, arthur_bot, dead_bot }

    lines = run_cmd({ "send", "Nobody", "1" })
    check("send unknown bot refused", has_line(lines, "not_found"), table.concat(lines, "|"))
    lines = run_cmd({ "send", "Art", "1" })
    check("send ambiguous prefix refused", has_line(lines, "ambiguous"), table.concat(lines, "|"))
    lines = run_cmd({ "send", "Captain", "1" })
    check("send human player refused", has_line(lines, "not_found"), table.concat(lines, "|"))
    lines = run_cmd({ "send", "Dead", "Bot", "1" })
    check("send dead bot refused", has_line(lines, "not_found"), table.concat(lines, "|"))
    lines = run_cmd({ "send", "Pirate", "1" })
    check("send enemy-team bot refused", has_line(lines, "not_found"), table.concat(lines, "|"))
    lines = run_cmd({ "send", "Bob", "99" })
    check("send index out of range refused", has_line(lines, "no turret at index 99"), table.concat(lines, "|"))

    run_cmd({ "clear", "1" })
    lines = run_cmd({ "send", "Bob", "1" })
    check("send with no wanted tag refused", has_line(lines, "has no wanted ammo"), table.concat(lines, "|"))

    run_cmd({ "set", "1", "coilgunammobox" }) -- already loaded
    lines = run_cmd({ "send", "Bob", "1" })
    check("send when already loaded refused", has_line(lines, "already_loaded"), table.concat(lines, "|"))

    run_cmd({ "set", "1", "coilgunharpoonbox" }) -- no candidate aboard
    lines = run_cmd({ "send", "Bob", "1" })
    check("send with no candidate refused",
        has_line(lines, "no usable coilgunharpoonbox box"), table.concat(lines, "|"))

    run_cmd({ "set", "1", "physicoriumammobox" })
    local saved_ai = helper_bot.AIController
    helper_bot.AIController = { IgnoredItems = {} } -- missing ObjectiveManager
    lines = run_cmd({ "send", "Bob", "1" })
    check("send with missing ObjectiveManager refused",
        has_line(lines, "could not read ObjectiveManager"), table.concat(lines, "|"))
    helper_bot.AIController = saved_ai

    -- J1: a list that throws, or silently drops the objective, is reported and leaves no pending entry.
    local saved_j1_mgr = helper_bot.AIController.ObjectiveManager
    helper_bot.AIController.ObjectiveManager = { Objectives = { Add = function() error("add boom") end } }
    lines = run_cmd({ "send", "Bob", "1" })
    check("send add error reported",
        has_line(lines, "could not add objective to Bob Security: "), table.concat(lines, "|"))
    helper_bot.AIController.ObjectiveManager = { Objectives = { Add = function() end } }
    lines = run_cmd({ "send", "Bob", "1" })
    check("J1: a silently dropped objective is reported",
        has_line(lines, "the bot did not get the objective"), table.concat(lines, "|"))
    eq("J1: a dropped objective is abandoned", constructed_moves[#constructed_moves].Abandon, true)
    helper_bot.AIController.ObjectiveManager = saved_j1_mgr
    -- J1: a list type another mod already registered stays registered.
    registered_types[OBJECTIVE_LIST_TYPE] = true
    eq("J1: list type registered by another mod is kept", (function()
        local other = { Objectives = { Add = function() end } }
        helper_bot.AIController.ObjectiveManager = other
        run_cmd({ "send", "Bob", "1" })
        helper_bot.AIController.ObjectiveManager = saved_j1_mgr
        return registered_types[OBJECTIVE_LIST_TYPE]
    end)(), true)
    registered_types[OBJECTIVE_LIST_TYPE] = nil
    -- J1: the real path works with AddObjective ignored, and leaves the list type unregistered.
    lines = run_cmd({ "send", "Bob", "1" })
    check("J1: send gives the bot the objective", has_line(lines, "via send"), table.concat(lines, "|"))
    eq("J1: the objective is in the bot's list", saved_j1_mgr.Objectives[#saved_j1_mgr.Objectives],
        constructed_moves[#constructed_moves])
    eq("J1: list type is not left registered", registered_types[OBJECTIVE_LIST_TYPE], nil)
    lines = run_cmd({ "status" })
    check("J1: the sent swap is still pending on the next poll",
        not has_line(lines, "pending swaps: none"), table.concat(lines, "\n"))
    print = function() end
    round_end_hook()
    print = real_print
    saved_j1_mgr.Objectives = {}
    lines = run_cmd({ "status" })
    check("failed add leaves no pending entry",
        has_line(lines, "pending swaps: none"), table.concat(lines, "\n"))

    -- L8a: list that never gets Add -> exact message, no swap start, type unregistered.
    helper_bot.AIController.ObjectiveManager = { Objectives = {} }
    registered_types[OBJECTIVE_LIST_TYPE] = nil
    local ok_no_add, msg_no_add = TurretAmmoOrders.send("Bob", 1)
    eq("L8a: send with list without Add refused", ok_no_add, false)
    eq("L8a: exact message when list cannot be changed",
        msg_no_add, "could not add objective to Bob Security: the bot's objective list cannot be changed")
    eq("L8a: list type unregistered after no-Add failure", registered_types[OBJECTIVE_LIST_TYPE], nil)
    lines = run_cmd({ "status" })
    check("L8a: no-Add failure starts no swap",
        has_line(lines, "pending swaps: none"), table.concat(lines, "\n"))

    -- L3: Objectives unreadable after Add -> fail closed ("could not confirm the bot got the objective");
    -- is_pending_attached keeps its fail-open behaviour.
    local l3_added = false
    helper_bot.AIController.ObjectiveManager = setmetatable({}, {
        __index = function(_, key)
            if key == "Objectives" then
                if l3_added then
                    -- Non-iterable throwing function -> to_list_checked returns ok = false.
                    return function() error("post-add iter boom") end
                end
                return setmetatable({}, {
                    __index = {
                        Add = function() l3_added = true end,
                    },
                })
            end
            return nil
        end,
    })
    local ok_l3_iter, msg_l3_iter = TurretAmmoOrders.send("Bob", 1)
    eq("L3: non-iterable Objectives after Add refused", ok_l3_iter, false)
    eq("L3: exact message on non-iterable Objectives after Add",
        msg_l3_iter, "could not add objective to Bob Security: could not confirm the bot got the objective")
    eq("L3: the objective added before the failed check is abandoned",
        constructed_moves[#constructed_moves].Abandon, true)
    lines = run_cmd({ "status" })
    check("L3: unreadable post-add starts no swap",
        has_line(lines, "pending swaps: none"), table.concat(lines, "\n"))

    -- L3: Objectives property throwing on confirmation read after Add -> same fail-closed message.
    local l3_throw_added = false
    helper_bot.AIController.ObjectiveManager = setmetatable({}, {
        __index = function(_, key)
            if key == "Objectives" then
                if l3_throw_added then
                    error("post-add read boom")
                end
                return setmetatable({}, {
                    __index = {
                        Add = function() l3_throw_added = true end,
                    },
                })
            end
            return nil
        end,
    })
    local ok_l3_read, msg_l3_read = TurretAmmoOrders.send("Bob", 1)
    eq("L3: throwing Objectives read after Add refused", ok_l3_read, false)
    eq("L3: exact message on throwing Objectives read after Add",
        msg_l3_read, "could not add objective to Bob Security: could not confirm the bot got the objective")
    eq("L3: the objective added before the throwing read is abandoned",
        constructed_moves[#constructed_moves].Abandon, true)

    -- L3: is_pending_attached keeps its fail-open behaviour when Objectives becomes unreadable during poll.
    local l3_live_list = {}
    local l3_break_poll = false
    helper_bot.AIController.ObjectiveManager = setmetatable({}, {
        __index = function(_, key)
            if key == "Objectives" then
                if l3_break_poll then
                    return function() error("poll iter boom") end
                end
                return setmetatable(l3_live_list, {
                    __index = { Add = function(obj) l3_live_list[#l3_live_list + 1] = obj end },
                })
            end
            return nil
        end,
    })
    print = function() end
    local ok_l3_start = TurretAmmoOrders.send("Bob", 1)
    print = real_print
    eq("L3 setup: send started cleanly before breaking poll read", ok_l3_start, true)
    l3_break_poll = true
    clock = clock + 2.0
    lines = run_cmd({ "status" })
    check("L3: is_pending_attached stays fail-open on unreadable Objectives during poll",
        not has_line(lines, "pending swaps: none"), table.concat(lines, "\n"))
    print = function() end
    round_end_hook()
    print = real_print
    helper_bot.AIController.ObjectiveManager = saved_j1_mgr
    saved_j1_mgr.Objectives = {}

    -- Disabled for round refuses send.
    clock = 590.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    crew_patch.callback(
        { Item = setmetatable({}, { __index = function() error("boom for send disable") end }) },
        { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    )
    print = real_print
    lines = run_cmd({ "send", "Bob", "1" })
    check("send refused while disabled for round",
        has_line(lines, "disabled for this round"), table.concat(lines, "|"))
    Character.CharacterList = { gunner, helper_bot, human_player, enemy_bot }
    round_end_hook()
end

-- find_loader skip branches (real XML identifiers: periscope, blankloader, Removed linked loader)
-- and vanilla loader filters (IsInteractable and IgnoredItems; unfiltered for list/set).
do
    -- Non-container periscope (railgun.xml:50) first, Removed loader second, live loader third.
    local periscope = make_item({
        id = 701, name = "Periscope", prefab_id = "periscope", tags = { "periscope" },
        submarine = main_sub, components = { Controller = {} },
    })
    local removed_linked, _ = make_loader(
        702, "Removed Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", main_sub, 10, 0, {}
    )
    removed_linked.Removed = true
    local live_loaded = make_ammo_box(703, "coilgunammobox", 50, main_sub, 10, 0)
    local live_linked, live_container = make_loader(
        704, "Live Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", main_sub, 10, 0, { live_loaded }
    )
    -- Turret tagged turretammosource with NO ItemContainer (falls through to linkedTo).
    local skip_turret, skip_comp = make_turret(
        705, "Skip-Test Coilgun", "coilgun",
        { "turret", "smallturret", "turretammosource" },
        main_sub, { periscope, removed_linked, live_linked }
    )
    skip_turret.AddTag("ammowant:physicoriumammobox")
    local saved_items = main_sub_items
    main_sub_items = { skip_turret, periscope, removed_linked, live_linked, live_loaded, phys_box_near, phys_box_far }
    clock = 600.0
    prime_gunner_scan(skip_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("find_loader skips non-container periscope, Removed loader, and no-container self tag",
        crew_patch.callback(skip_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("find_loader resolved to live linked loader container",
        constructed_moves[#constructed_moves].targetContainer, live_container)
    round_end_hook()

    -- Vanilla loader filters: IsInteractable(character) and IgnoredItems.
    local backup_loaded = make_ammo_box(706, "coilgunammobox", 50, main_sub, 15, 0)
    local backup_loader, backup_container = make_loader(
        707, "Backup Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", main_sub, 15, 0, { backup_loaded }
    )
    live_linked._interactable = false
    skip_turret.linkedTo = { live_linked, backup_loader }
    main_sub_items = { skip_turret, live_linked, live_loaded, backup_loader, backup_loaded, phys_box_near }
    -- list and set (no character) still see unfiltered first loader (live_linked).
    lines = run_cmd({ "list" })
    check("list uses unfiltered loader pick (sees first non-interactable loader)",
        has_line(lines, "loader: Live Coilgun Loader"), table.concat(lines, "|"))
    -- Gunner skips non-interactable first loader and picks backup_loader.
    clock = 605.0
    prime_gunner_scan(skip_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("gunner skips non-interactable first loader and swaps backup loader",
        crew_patch.callback(skip_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("gunner targeted backup_container", constructed_moves[#constructed_moves].targetContainer, backup_container)
    round_end_hook()

    -- IgnoredItems loader filter: first loader in bot's IgnoredItems is skipped.
    live_linked._interactable = true
    gunner.AIController.IgnoredItems = { live_linked }
    clock = 608.0
    prime_gunner_scan(skip_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("gunner skips loader in IgnoredItems and swaps backup loader",
        crew_patch.callback(skip_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("IgnoredItems loader skipped, targeted backup_container",
        constructed_moves[#constructed_moves].targetContainer, backup_container)
    gunner.AIController.IgnoredItems = {}
    round_end_hook()

    -- Turret-as-loader failing IsInteractable falls through to linked backup_loader.
    local self_ni_container = {
        Capacity = 1,
        CanBeContained = function() return true end,
    }
    local self_ni_turret, self_ni_comp = make_turret(
        708, "Self Non-Interactable", "coilgun",
        { "turret", "turretammosource" }, main_sub, { backup_loader }, self_ni_container
    )
    self_ni_turret._interactable = false
    self_ni_turret.AddTag("ammowant:physicoriumammobox")
    main_sub_items = { self_ni_turret, backup_loader, backup_loaded, phys_box_near }
    clock = 610.0
    prime_gunner_scan(self_ni_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("non-interactable self-loader falls through to linked backup loader",
        crew_patch.callback(self_ni_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("fell through to backup_container", constructed_moves[#constructed_moves].targetContainer, backup_container)
    main_sub_items = saved_items
    round_end_hook()
end

-- Per-bot IgnoredItems fallback picks next eligible box when best box is in IgnoredItems.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    gunner.AIController.IgnoredItems = { phys_box_low }
    clock = 620.0
    prime_gunner_scan(coil_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("IgnoredItems fallback swaps",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("bot whose IgnoredItems holds #401 picked next box #403",
        constructed_moves[#constructed_moves].box, phys_box_near)
    gunner.AIController.IgnoredItems = {}
    round_end_hook()
end

-- Shared loader: set refuses a different wanted type naming the other turret; same type allowed.
do
    local shared_loaded = make_ammo_box(750, "coilgunammobox", 80, main_sub, 10, 0)
    local shared_loader, _ = make_loader(
        751, "Shared Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", main_sub, 10, 0, { shared_loaded }
    )
    local turret_a, _ = make_turret(
        752, "Top Coilgun", "coilgun", { "turret", "smallturret" }, main_sub, { shared_loader }
    )
    local turret_b, _ = make_turret(
        753, "Bottom Coilgun", "coilgun", { "turret", "smallturret" }, main_sub, { shared_loader }
    )
    local saved_items = main_sub_items
    main_sub_items = { turret_a, turret_b, shared_loader, shared_loaded }
    lines = run_cmd({ "set", "1", "physicoriumammobox" })
    check("shared loader: set turret 1 succeeds", has_line(lines, "set [1] Top Coilgun"), table.concat(lines, "|"))
    lines = run_cmd({ "set", "2", "coilgunammoboxpiercing" })
    check("shared loader: set turret 2 to different type refused naming [1] Top Coilgun",
        has_line(lines, "shared with [1] Top Coilgun") and has_line(lines, "physicoriumammobox"),
        table.concat(lines, "|"))
    eq("shared loader: refused set wrote no tag on turret 2",
        turret_b.HasTag("ammowant:coilgunammoboxpiercing"), false)
    lines = run_cmd({ "set", "2", "physicoriumammobox" })
    check("shared loader: set turret 2 to same type succeeds",
        has_line(lines, "set [2] Bottom Coilgun -> physicoriumammobox"), table.concat(lines, "|"))
    main_sub_items = saved_items
    round_end_hook()
end

-- 180 s abandoned-box exclusion (abandon & timeout), expiry after 180 s, and clearing on set/clear.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 640.0
    prime_gunner_scan(coil_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("exclusion test: swap 1 starts",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("exclusion test: swap 1 picked #401", constructed_moves[#constructed_moves].box, phys_box_low)
    -- Timeout at +60 s (700.0): backs off 30 s (until 730) and excludes #401 for 180 s (until 880).
    clock = 700.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    -- At 731.0 (back-off expired, #401 still excluded until 880): picks #403 instead.
    clock = 731.0
    prime_gunner_scan(coil_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("after timeout back-off, turret 1 swaps again",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("timed-out box #401 excluded for 180 s, picked #403", constructed_moves[#constructed_moves].box, phys_box_near)
    -- Meanwhile another turret (self_turret #6) can still pick #401.
    run_cmd({ "set", "6", "physicoriumammobox" })
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("other turret swaps while #401 excluded on turret 1",
        crew_patch.callback(self_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("other turret not affected by turret 1 exclusion, picked #401",
        constructed_moves[#constructed_moves].box, phys_box_low)
    run_cmd({ "clear", "6" })
    -- Release turret 1's swap via interrupted, then verify #401 is STILL excluded at 879.0 and eligible at 880.0.
    constructed_moves[#constructed_moves - 1].IsCompleted = true
    clock = 879.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    prime_gunner_scan(coil_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("at +179 s exclusion still active",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("at +179 s still skips #401 and picks #403", constructed_moves[#constructed_moves].box, phys_box_near)
    constructed_moves[#constructed_moves].IsCompleted = true
    clock = 880.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    eq("at +180 s exclusion expires",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("at +180 s #401 eligible again", constructed_moves[#constructed_moves].box, phys_box_low)
    -- Abandon #401 again, then clear exclusions immediately via set.
    constructed_moves[#constructed_moves].Abandon = true
    clock = 881.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 882.0
    prime_gunner_scan(coil_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("set clears box exclusion immediately",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("after set, #401 picked again immediately", constructed_moves[#constructed_moves].box, phys_box_low)
    -- Abandon #401 again, then clear exclusions via clear + set.
    constructed_moves[#constructed_moves].Abandon = true
    clock = 883.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    run_cmd({ "clear", "1" })
    coil_turret.AddTag("ammowant:physicoriumammobox") -- bypass set to prove clear itself cleared exclusions
    clock = 884.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("clear clears box exclusion immediately",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("after clear, #401 picked again immediately", constructed_moves[#constructed_moves].box, phys_box_low)
    round_end_hook()
end

-- Decision cache is keyed per bot: Bot A's no_candidate cache does not block Bot B on the same turret.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    gunner.AIController.IgnoredItems = { phys_box_near, phys_box_far, phys_box_low, phys_box_ignored }
    clock = 900.0
    prime_gunner_scan(coil_comp)
    local pt_bot_a = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    eq("Bot A with all boxes ignored gets no_candidate", select("#", crew_patch.callback(coil_comp, pt_bot_a)), 0)
    -- Within 5 s, Bot B (helper_bot) mans the same turret: must NOT reuse Bot A's no_candidate cache.
    clock = 900.5
    local pt_bot_b = {
        character = helper_bot, objective = make_operate_objective(helper_bot), PreventExecution = false,
    }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("Bot B does not reuse Bot A's no_candidate cache and swaps immediately",
        crew_patch.callback(coil_comp, pt_bot_b), false)
    print = real_print
    eq("Bot B picked #401", constructed_moves[#constructed_moves].box, phys_box_low)
    gunner.AIController.IgnoredItems = {}
    round_end_hook()
end

-- status with both an expired back-off and an active back-off clears expired without error and prints active.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    run_cmd({ "set", "2", "chaingunammoboxshredder" })
    clock = 920.0
    prime_gunner_scan(coil_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    crew_patch.callback(coil_comp, {
        character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
    })
    local mv_bo1 = constructed_moves[#constructed_moves]
    mv_bo1.Abandon = true
    clock = 921.0
    think_hook() -- turret #101 backed off until 951.0
    print = real_print
    clock = 940.0
    prime_gunner_scan(chain_comp)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    crew_patch.callback(chain_comp, {
        character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
    })
    local mv_bo2 = constructed_moves[#constructed_moves]
    mv_bo2.Abandon = true
    clock = 941.0
    think_hook() -- turret #102 backed off until 971.0
    print = real_print
    clock = 955.0 -- #101 expired, #102 still active (16 s left)
    lines = run_cmd({ "status" })
    check("status shows active back-off #102", has_line(lines, "#102 (16s left)"), table.concat(lines, "\n"))
    check("status omits expired back-off #101", not has_line(lines, "#101 ("), table.concat(lines, "\n"))
    round_end_hook()
end

-- Command guard, think hook, and roundEnd hook error handling (rate-limited; command/roundEnd do not disable,
-- think disables and abandons pending swaps).
do
    -- Command error: rate-limited, does NOT disable mod.
    local saved_sub_mt = getmetatable(Submarine)
    local boom_sub = setmetatable({}, { __index = function() error("sub boom") end })
    local saved_sub_global = Submarine
    Submarine = boom_sub
    -- Make get_main_sub fine? Wait: get_main_sub wraps Submarine.MainSub in pcall; trigger error via raw_args to_list?
    -- Better: give raw_args a metatable whose tostring throws inside logic.parse_command!
    Submarine = saved_sub_global
    local _ = saved_sub_mt
    local bad_arg = setmetatable({}, { __tostring = function() error("cmd arg boom") end })
    clock = 980.0
    lines = run_cmd({ bad_arg })
    eq("command error prints one line", #lines, 1)
    check("command error logs error in command without disabling",
        has_line(lines, "error in command:") and not has_line(lines, "disabled for this round"),
        table.concat(lines, "|"))
    clock = 981.0
    lines = run_cmd({ bad_arg })
    eq("command error rate-limited within 10 s", #lines, 0)
    -- Mod is still active after command error.
    lines = run_cmd({ "status" })
    check("command error did not disable mod", has_line(lines, "(active)"), table.concat(lines, "\n"))

    -- roundEnd error: rate-limited, does NOT disable mod.
    local throw_paused_once = false
    local orig_game = Game
    Game = setmetatable({
        IsMultiplayer = false,
        AddCommand = orig_game.AddCommand,
        RemoveCommand = orig_game.RemoveCommand,
    }, {
        __index = function(_, key)
            if key == "Paused" then
                if throw_paused_once then
                    throw_paused_once = false
                    error("roundEnd paused boom")
                end
                return false
            end
            return nil
        end,
    })
    clock = 995.0
    throw_paused_once = true
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    round_end_hook()
    print = real_print
    eq("roundEnd error prints one line", #printed, 1)
    check("roundEnd error logs without disabling",
        has_line(printed, "error in roundEnd:") and not has_line(printed, "disabled for this round"),
        table.concat(printed, "|"))
    clock = 996.0
    throw_paused_once = true
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    round_end_hook()
    print = real_print
    eq("roundEnd error rate-limited within 10 s", #printed, 0)
    Game = orig_game

    -- think error: logs one rate-limited line, disables mod for the round, and abandons pending swaps.
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 1010.0
    run_cmd({ "send", "Bob", "Security", "1" })
    local mv_think_err = helper_bot.AIController.ObjectiveManager.added[#helper_bot.AIController.ObjectiveManager.added]
    -- Trigger an error inside on_think via throwing Game.Paused on the first read (recovers on report_error's read).
    local think_boom = true
    Game = setmetatable({
        IsMultiplayer = false,
        AddCommand = orig_game.AddCommand,
        RemoveCommand = orig_game.RemoveCommand,
    }, {
        __index = function(_, key)
            if key == "Paused" then
                if think_boom then
                    think_boom = false
                    error("think boom")
                end
                return false
            end
            return nil
        end,
    })
    clock = 1012.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    Game = orig_game
    check("think error logs disabled for this round",
        has_line(printed, "error in think:") and has_line(printed, "disabled for this round"),
        table.concat(printed, "|"))
    eq("think error abandons pending swap", mv_think_err.Abandon, true)
    lines = run_cmd({ "status" })
    check("after think error, status shows disabled", has_line(lines, "(disabled)"), table.concat(lines, "\n"))
    round_end_hook()
end

-- Gunner path wraps objective construction in pcall: logs once, backs off 30 s, does not disable mod.
do
    local fail_for_coil = true
    setup_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = main_sub,
        characters = { gunner, helper_bot },
        fail_move_ctor = function(_, _, target_container)
            return fail_for_coil and target_container == coil_container
        end,
    })
    load_autorun()
    local g_patch = patches["turretammo.crewaioperate.before"]
    local g_think = hook_adds["think/turretammo.think"]
    local g_cmd = function(args)
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        commands["turretammo"].fn(args)
        print = real_print
        return printed
    end
    g_cmd({ "set", "1", "physicoriumammobox" })
    g_cmd({ "set", "2", "chaingunammoboxshredder" })
    clock = 10.0
    local pt_cf = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    g_patch.callback(coil_comp, pt_cf)
    for _ = 1, 5 do g_think() end
    clock = 10.25
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local cf_n = select("#", g_patch.callback(coil_comp, pt_cf))
    print = real_print
    eq("gunner ctor failure returns 0 values", cf_n, 0)
    eq("gunner ctor failure PreventExecution false", pt_cf.PreventExecution, false)
    eq("gunner ctor failure prints one line", #printed, 1)
    check("gunner ctor failure logs backing off 30 s and not disabled",
        has_line(printed, "could not build swap objective") and has_line(printed, "backing off 30 s")
        and not has_line(printed, "disabled for this round"),
        table.concat(printed, "|"))
    -- Coilgun is backed off for 30 s.
    clock = 15.0
    fail_for_coil = false
    eq("gunner ctor failure backed off turret 1 for 30 s",
        select("#", g_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        })), 0)
    -- Mod is NOT disabled: chaingun (turret 2) swaps cleanly right away (after scan refresh).
    g_patch.callback(chain_comp, {
        character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
    })
    for _ = 1, 5 do g_think() end
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("gunner ctor failure did not disable mod (turret 2 swaps)",
        g_patch.callback(chain_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    lines = g_cmd({ "status" })
    check("after gunner ctor failure, status still active", has_line(lines, "(active)"), table.concat(lines, "\n"))
end

-- Direct-call constructor fallback works when __new is absent.
setup_stubs({
    client = true,
    is_multiplayer = false,
    main_sub = main_sub,
    characters = { gunner },
    direct_call_only = true,
})
load_autorun()
local pt_call = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
clock = 1.0
patches["turretammo.crewaioperate.before"].callback(coil_comp, pt_call)
for _ = 1, 5 do hook_adds["think/turretammo.think"]() end
clock = 1.25
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("direct-call fallback constructs MoveItem",
    patches["turretammo.crewaioperate.before"].callback(coil_comp, pt_call), false)
print = real_print
eq("direct-call fallback constructed 1 MoveItem", #constructed_moves, 1)
eq("direct-call fallback used call path", constructed_moves[1]._ctor_via, "call")

-- Second load of autorun registers the same identifiers and starts with empty state.
local first_reg_order = table.concat(registration_order, ",")
registration_order = {}
load_autorun()
eq("reload calls RemoveCommand", removed_commands[#removed_commands], "turretammo")
eq("reload registers the exact same identifiers", table.concat(registration_order, ","), first_reg_order)
do
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    commands["turretammo"].fn({ "status" })
    print = real_print
    check("reload starts with empty pending swaps",
        has_line(printed, "pending swaps: none"), table.concat(printed, "\n"))
    check("reload starts with empty back-offs", has_line(printed, "back-offs: none"), table.concat(printed, "\n"))
    check("reload starts with empty events", has_line(printed, "events: none"), table.concat(printed, "\n"))
end

-- Registration failure: swaps stay off, but the command and the API work and say what failed.
setup_stubs({ client = true, is_multiplayer = false, main_sub = main_sub, fail_patch = true })
load_autorun()
eq("patch registration failure: prints the failure and the load line", #printed, 2)
check("patch registration failure: names crew_ai_operate and says swaps are off",
    has_line(printed, "could not register crew_ai_operate") and has_line(printed, "; bot swaps are off")
    and has_line(printed, "), bot swaps are off"),
    table.concat(printed, "|"))
eq("patch registration failure: think hook never registered", hook_adds["think/turretammo.think"], nil)
check("patch registration failure: clean-up hooks still registered",
    hook_adds["stop/turretammo.stop"] ~= nil and hook_adds["roundEnd/turretammo.roundend"] ~= nil)
;(function()
    local function status_text()
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        commands["turretammo"].fn({ "status" })
        print = real_print
        return table.concat(printed, "|")
    end
    local text = status_text()
    check("patch registration failure: status shows what failed", string.find(text, "(disabled)", 1, true) ~= nil
        and string.find(text, "crew_ai_operate=FAILED: ", 1, true) ~= nil, text)
    eq("patch registration failure: the API is there for the panel", type(TurretAmmoOrders), "table")
    local ok_send, msg_send = TurretAmmoOrders.send("Artie", 1)
    eq("patch registration failure: Send is refused", tostring(ok_send) .. " " .. tostring(msg_send),
        "false mod behaviour is disabled for this round")
    print = function() end
    hook_adds["roundEnd/turretammo.roundend"]()
    print = real_print
    check("patch registration failure: swaps stay off after a round end",
        string.find(status_text(), "(disabled)", 1, true) ~= nil)
end)()

-- require failure: logs one line and registers nothing.
setup_stubs({ client = true, is_multiplayer = false, main_sub = main_sub })
package.loaded["TurretAmmoOrders.logic"] = nil
package.preload["TurretAmmoOrders.logic"] = function() error("missing logic") end
load_autorun()
package.preload["TurretAmmoOrders.logic"] = nil
package.loaded["TurretAmmoOrders.logic"] = logic
eq("require failure: zero registrations", #registration_order, 0)
eq("require failure: one error line", #printed, 1)
check("require failure: prefixed with [TurretAmmoOrders]",
    has_line(printed, "[TurretAmmoOrders] could not load TurretAmmoOrders.logic"),
    table.concat(printed, "|"))

-- Part 3: pure panel row model (Lua/TurretAmmoOrders/panel_model.lua) -------------------------

;(function()
local globals_before_panel_model = global_names()
local panel_model = require("TurretAmmoOrders.panel_model")
eq("panel_model module leaks no globals", new_globals(globals_before_panel_model), "")

-- Real turret, loader, and ammo identifiers with real EnglishVanilla.xml display names.
    local sample_list_data = {
        bots = {
            { name = "Zara", id = 30 },
            { name = "  alice  ", id = 10 },
            { name = "Bob", id = 20 },
        },
        turrets = {
            -- [1] Coilgun: several types aboard, chosen type present, bot-manned, pending swap.
            {
                index = 1,
                turret_id = 101,
                turret_name = "Coilgun",
                loader_name = "Coilgun Loader",
                capacity = 1,
                contained = { { identifier = "coilgunammobox", condition = 80, condition_pct = 80 } },
                loaded_id = "coilgunammobox",
                loaded_name = "Coilgun Ammunition Box",
                loaded_condition = 80,
                loaded_condition_pct = 80,
                wanted = "physicoriumammobox",
                wanted_name = "Physicorium Coilgun Ammunition Box",
                aboard = {
                    { identifier = "coilgunammobox", name = "Coilgun Ammunition Box", count = 3 },
                    { identifier = "coilgunammoboxexplosive", name = "Explosive Coilgun Ammunition Box", count = 1 },
                    { identifier = "physicoriumammobox", name = "Physicorium Coilgun Ammunition Box", count = 2 },
                },
                manned_by = { kind = "bot", name = "Bob" },
                pending_bot = "Bob",
                backoff_seconds = 0,
            },
            -- [2] Chaingun: chosen type at x0 aboard, unmanned, back-off active.
            {
                index = 2,
                turret_id = 102,
                turret_name = "Chaingun",
                loader_name = "Chaingun Loader",
                capacity = 1,
                contained = { { identifier = "chaingunammobox", condition = 60, condition_pct = 60 } },
                loaded_id = "chaingunammobox",
                loaded_name = "Chaingun Ammunition Box",
                loaded_condition = 60,
                loaded_condition_pct = 60,
                wanted = "chaingunammoboxphysicorium",
                wanted_name = "Physicorium Chaingun Ammunition Box",
                aboard = {
                    { identifier = "chaingunammobox", name = "Chaingun Ammunition Box", count = 2 },
                    { identifier = "chaingunammoboxshredder", name = "Shredder Chaingun Ammunition Box", count = 1 },
                },
                manned_by = { kind = "unmanned" },
                pending_bot = nil,
                backoff_seconds = 24.2,
            },
            -- [3] Flak Cannon: player-manned, mismatched -> Send offered.
            {
                index = 3,
                turret_id = 103,
                turret_name = "Flak Cannon",
                loader_name = "Flak Cannon Loader",
                capacity = 1,
                contained = { { identifier = "flakcannonammobox", condition = 90, condition_pct = 90 } },
                loaded_id = "flakcannonammobox",
                loaded_name = "Spreader Flak Shells Box",
                loaded_condition = 90,
                loaded_condition_pct = 90,
                wanted = "flakcannonammoboxexplosive",
                wanted_name = "Explosive Flak Shells Box",
                aboard = {
                    { identifier = "flakcannonammoboxexplosive", name = "Explosive Flak Shells Box", count = 2 },
                    { identifier = "flakcannondirectionalammobox", name = "Focused Flak Shells Box", count = 1 },
                },
                manned_by = { kind = "player" },
                pending_bot = nil,
                backoff_seconds = 0,
            },
            -- [4] Pulse Laser: unmanned, empty loader, no wanted ammo -> Send NOT offered, Clear disabled.
            {
                index = 4,
                turret_id = 104,
                turret_name = "Pulse Laser",
                loader_name = "Pulse Laser Loader",
                capacity = 1,
                contained = {},
                loaded_id = nil,
                loaded_name = nil,
                loaded_condition = nil,
                loaded_condition_pct = nil,
                wanted = nil,
                wanted_name = nil,
                aboard = {
                    { identifier = "pulselaserammobox", name = "Pulse Laser Fuel Box", count = 2 },
                    { identifier = "pulselaserammoboxtrilaser", name = "Pulse Tri-Laser Fuel Box", count = 1 },
                },
                manned_by = { kind = "unmanned" },
                pending_bot = nil,
                backoff_seconds = 0,
            },
            -- [5] Railgun: multi-slot cap 6 -> "multi-slot: not yet", NO buttons, NO Clear, NO Send.
            {
                index = 5,
                turret_id = 105,
                turret_name = "Railgun",
                loader_name = "Railgun Loader",
                capacity = 6,
                contained = { { identifier = "railgunshell", condition = 100, condition_pct = 100 } },
                loaded_id = "railgunshell",
                loaded_name = "Railgun Shell",
                loaded_condition = 100,
                loaded_condition_pct = 100,
                wanted = "nuclearshell",
                wanted_name = "Nuclear Railgun Shell",
                aboard = {
                    { identifier = "nuclearshell", name = "Nuclear Railgun Shell", count = 2 },
                    { identifier = "railgunshell", name = "Railgun Shell", count = 4 },
                },
                manned_by = { kind = "unmanned" },
                pending_bot = nil,
                backoff_seconds = 0,
            },
            -- [6] Turret Hardpoint: no loader -> "no loader", NO buttons, NO Clear, NO Send.
            {
                index = 6,
                turret_id = 106,
                turret_name = "Turret Hardpoint",
                loader_name = nil,
                capacity = 0,
                contained = {},
                wanted = nil,
                wanted_name = nil,
                aboard = {},
                manned_by = { kind = "unmanned" },
                pending_bot = nil,
                backoff_seconds = 0,
            },
        },
    }

    local rows = panel_model.build_rows(sample_list_data)
    -- M1: Turret Hardpoint (no loader) is filtered out; 5 rows remain, preserving original console indexes.
    eq("M1: build_rows filters out no-loader hardpoint (5 of 6 shown)", #rows, 5)
    eq("M1/M2: row 1 display_name", rows[1].display_name, "Coilgun")
    eq("M2: row 1 name_tooltip carries console index", rows[1].name_tooltip, "console index 1")
    eq("M3: row 1 crew_text shows bot name", rows[1].crew_text, "Bob")
    eq("M8: row 1 status_text shows swap running",
        rows[1].status_text, "Bob is swapping to Physicorium Coilgun Ammunition Box")
    eq("M8: row 1 status_color is orange", rows[1].status_color, "orange")

    -- M4/M6/M7: Coilgun has 3 tiles; chosen tile marked is_chosen with Clear tooltip, loaded tile has 80% bar.
    eq("M4: coilgun show_tiles", rows[1].show_tiles, true)
    eq("M4: coilgun tile count", #rows[1].tiles, 3)
    eq("M4: coilgun tile 1 count_text", rows[1].tiles[1].count_text, "x3")
    eq("M4: coilgun tile 1 tooltip", rows[1].tiles[1].tooltip, "Coilgun Ammunition Box")
    eq("M4: coilgun tile 1 not chosen", rows[1].tiles[1].is_chosen, false)
    eq("M7: coilgun tile 1 is_loaded", rows[1].tiles[1].is_loaded, true)
    eq("M7: coilgun tile 1 loaded_pct", rows[1].tiles[1].loaded_pct, 80)
    eq("M4: coilgun tile 1 not dimmed", rows[1].tiles[1].is_dimmed, false)
    eq("M4: coilgun tile 2 count_text", rows[1].tiles[2].count_text, "x1")
    eq("M6: coilgun tile 3 is_chosen", rows[1].tiles[3].is_chosen, true)
    eq("M6: coilgun tile 3 chosen tooltip adds Click again to clear",
        rows[1].tiles[3].tooltip, "Physicorium Coilgun Ammunition Box\nClick again to clear")
    -- U4: bot-manned turret never offers Send.
    eq("U4: bot-manned coilgun does NOT offer Send", rows[1].show_send, false)

    -- [2] Chaingun: chosen type at x0 still shown and dimmed; back-off formatted; M8: x0 aboard hides Send.
    eq("M8: chaingun status shows Retrying in 25 s", rows[2].status_text, "Retrying in 25 s")
    eq("M8: chaingun status color orange", rows[2].status_color, "orange")
    eq("M3: chaingun crew_text Unmanned", rows[2].crew_text, "Unmanned")
    eq("M4: chaingun includes chosen x0 tile plus 2 aboard", #rows[2].tiles, 3)
    local found_x0 = false
    for _, b in ipairs(rows[2].tiles) do
        if b.identifier == "chaingunammoboxphysicorium" then
            found_x0 = true
            eq("M4: chosen x0 tile count_text", b.count_text, "x0")
            eq("M6: chosen x0 tile is_chosen", b.is_chosen, true)
            eq("M4: chosen x0 tile count", b.count, 0)
            eq("M4: chosen x0 non-loaded tile is dimmed", b.is_dimmed, true)
        end
    end
    check("M4: chosen x0 tile present", found_x0)
    eq("M8: unmanned chaingun with 0 spare aboard does NOT offer Send", rows[2].show_send, false)

    -- [3] Flak Cannon: player-manned mismatched with spare aboard offers Send; loaded type included even at x0 spare!
    eq("M3: flak crew_text You / a player", rows[3].crew_text, "You / a player")
    eq("M8: flak status Send a bot", rows[3].status_text, "Send a bot: Explosive Flak Shells Box")
    eq("M8: flak status color orange", rows[3].status_color, "orange")
    eq("M4: flak includes loaded type even at x0 spare (3 tiles)", #rows[3].tiles, 3)
    local found_loaded_x0 = false
    for _, b in ipairs(rows[3].tiles) do
        if b.identifier == "flakcannonammobox" then
            found_loaded_x0 = true
            eq("M4: loaded x0 tile count_text", b.count_text, "x0")
            eq("M7: loaded x0 tile is_loaded", b.is_loaded, true)
            eq("M7: loaded x0 tile loaded_pct", b.loaded_pct, 90)
            eq("M4: loaded x0 tile is NOT dimmed", b.is_dimmed, false)
        end
    end
    check("M4: loaded x0 tile present on Flak Cannon", found_loaded_x0)
    eq("U4/M8: player-manned mismatched flak with spare aboard offers Send", rows[3].show_send, true)
    local bot_labels = {}
    for i, b in ipairs(rows[3].send_bots) do
        bot_labels[i] = b.label
    end
    eq("U4/Q8: send bots trimmed and sorted case-insensitively", table.concat(bot_labels, ","), "alice,Bob,Zara")
    eq("Q8: send bot ids preserved",
        tostring(rows[3].send_bots[1].id) .. "," .. tostring(rows[3].send_bots[2].id)
        .. "," .. tostring(rows[3].send_bots[3].id),
        "10,20,30")
    eq("Q7: send enabled when bots exist and idle", rows[3].send_enabled, true)

    -- [4] Pulse Laser: empty loader, no wanted -> "No choice: bots reload as usual", Send NOT offered.
    eq("M8: pulse laser no choice status", rows[4].status_text, "No choice: bots reload as usual")
    eq("M8: pulse laser no choice color grey", rows[4].status_color, "grey")
    eq("M4: pulse laser show_tiles true", rows[4].show_tiles, true)
    eq("U4: unmanned pulse laser with no want does NOT offer Send", rows[4].show_send, false)

    -- [5] A multi-slot loader that is not a refill loader (this entry has no loader_mode, so it is read from its
    -- capacity): keeps its row with the M1 message and NO tiles, NO Send.
    eq("M1: multi-slot index preserved as 5", rows[5].index, 5)
    eq("M1: multi-slot is_multi_slot true", rows[5].is_multi_slot, true)
    eq("M1: multi-slot status text", rows[5].status_text, "Multi-slot loader: not supported yet")
    eq("M1: multi-slot show_tiles false", rows[5].show_tiles, false)
    eq("M1: multi-slot zero tiles", #rows[5].tiles, 0)
    eq("U4: multi-slot show_send false", rows[5].show_send, false)
    eq("S1: an entry without loader_mode is read from its capacity", rows[5].loader_mode, "multi")
    eq("S1: a one-slot entry without loader_mode is single", rows[1].loader_mode, "single")

    -- U4/M8 extra cases: already loaded (cond > 0) does NOT offer Send; loaded with cond == 0 DOES offer Send.
    local already_loaded_entry = {
        index = 3, turret_id = 103, turret_name = "Flak Cannon", loader_name = "Flak Cannon Loader",
        capacity = 1,
        contained = { { identifier = "flakcannonammoboxexplosive", condition = 40 } },
        loaded_id = "flakcannonammoboxexplosive", loaded_name = "Explosive Flak Shells Box",
        loaded_condition_pct = 40,
        wanted = "flakcannonammoboxexplosive", wanted_name = "Explosive Flak Shells Box",
        aboard = {}, manned_by = { kind = "player" },
    }
    local bob_list = { { id = 20, name = "Bob", label = "Bob" } }
    local already_row = panel_model.build_row(already_loaded_entry, bob_list)
    eq("U4: player-manned already-loaded turret does NOT offer Send", already_row.show_send, false)
    eq("M8: already-loaded status text Ready", already_row.status_text, "Ready: Explosive Flak Shells Box")
    eq("M8: already-loaded status color green", already_row.status_color, "green")

    local depleted_loaded_entry = {
        index = 4, turret_id = 104, turret_name = "Pulse Laser", loader_name = "Pulse Laser Loader",
        capacity = 1,
        contained = { { identifier = "pulselaserammobox", condition = 0 } },
        loaded_id = "pulselaserammobox", loaded_name = "Pulse Laser Fuel Box",
        loaded_condition = 0,
        loaded_condition_pct = 0,
        wanted = "pulselaserammobox", wanted_name = "Pulse Laser Fuel Box",
        aboard = { { identifier = "pulselaserammobox", name = "Pulse Laser Fuel Box", count = 1 } },
        manned_by = { kind = "unmanned" },
    }
    eq("U4: unmanned turret with 0-condition wanted box DOES offer Send",
        panel_model.build_row(depleted_loaded_entry, bob_list).show_send, true)
    eq("U4: unmanned turret with zero bots still shows Send row disabled",
        panel_model.build_row(depleted_loaded_entry, {}).send_enabled, false)

    -- Q7: unmanned mismatched row with spare aboard and an active pending swap disables Send.
    local swapping_unmanned = {
        index = 4, turret_id = 104, turret_name = "Pulse Laser", loader_name = "Pulse Laser Loader",
        capacity = 1,
        contained = {},
        wanted = "pulselaserammobox", wanted_name = "Pulse Laser Fuel Box",
        aboard = { { identifier = "pulselaserammobox", name = "Pulse Laser Fuel Box", count = 1 } },
        manned_by = { kind = "unmanned" },
        pending_bot = "Bob",
        backoff_seconds = 0,
    }
    local swapping_row = panel_model.build_row(swapping_unmanned, bob_list)
    eq("Q7: swapping unmanned row still shows Send", swapping_row.show_send, true)
    eq("Q7: swapping unmanned row disables Send", swapping_row.send_enabled, false)

    -- R1, R8 & R9: a refill loader (multi-slot railgun) uses the next-shot rule: Ready when next shell is the pick,
    -- <bot> is swapping to <ammo> while fetching, otherwise single-slot texts; Send offered when unmanned, no usable
    -- pick shell in loader, and spare aboard (whether or not other shells are in it). Per-type loader counts stay.
    local function refill_entry(changes)
        local entry = {
            index = 5, turret_id = 105, turret_name = "Railgun", loader_name = "Railgun Loader",
            capacity = 6, loader_mode = "refill",
            contained = {
                { identifier = "railgunshell", name = "Railgun Shell", condition = 100, condition_pct = 100 },
                { identifier = "railgunshell", name = "Railgun Shell", condition = 100, condition_pct = 100 },
            },
            loaded_id = "railgunshell", loaded_name = "Railgun Shell",
            loaded_condition = 100, loaded_condition_pct = 100,
            wanted = "nuclearshell", wanted_name = "Nuclear Railgun Shell",
            aboard = {
                { identifier = "nuclearshell", name = "Nuclear Railgun Shell", count = 2 },
                { identifier = "railgunshell", name = "Railgun Shell", count = 3 },
            },
            manned_by = { kind = "unmanned" },
            backoff_seconds = 0,
        }
        for key, value in pairs(changes or {}) do
            entry[key] = value
        end
        return entry
    end
    local function empty_refill_entry(changes)
        local entry = refill_entry({ contained = {} })
        entry.loaded_id, entry.loaded_name, entry.loaded_condition, entry.loaded_condition_pct = nil, nil, nil, nil
        for key, value in pairs(changes or {}) do
            entry[key] = value
        end
        return entry
    end
    local function status_of(entry)
        local row = panel_model.build_row(entry, bob_list)
        return row.status_text .. " | " .. row.status_color
    end

    local refill_row = panel_model.build_row(refill_entry(), bob_list)
    eq("R9: refill row mode", refill_row.loader_mode, "refill")
    eq("R9: refill row shows tiles and is not multi-slot",
        tostring(refill_row.show_tiles) .. " " .. tostring(refill_row.is_multi_slot), "true false")
    eq("R8/R9: refill row with other shells and spare aboard offers Send a bot",
        refill_row.status_text .. " | " .. refill_row.status_color, "Send a bot: Nuclear Railgun Shell | orange")
    eq("R9: refill row has a tile for the choice and one for the shells in the loader", #refill_row.tiles, 2)
    local nuke_tile, shell_tile = refill_row.tiles[1], refill_row.tiles[2]
    eq("R9: tiles are in name order", nuke_tile.identifier .. "," .. shell_tile.identifier, "nuclearshell,railgunshell")
    eq("R9: the choice tile is chosen, not loaded, and counts the spare boxes",
        tostring(nuke_tile.is_chosen) .. tostring(nuke_tile.is_loaded) .. nuke_tile.count_text, "truefalsex2")
    eq("R9: the choice tile has no Loaded at the next reload suffix",
        nuke_tile.tooltip, "Nuclear Railgun Shell\nClick again to clear")
    eq("R9: the shell tile is loaded and counts the spare shells",
        tostring(shell_tile.is_loaded) .. shell_tile.count_text .. shell_tile.loaded_pct, "truex3100")
    eq("R9: the shell tile keeps per-type count in the loader", shell_tile.tooltip, "Railgun Shell\n2 in the loader")
    eq("R9: the shell tile is not dimmed and not chosen",
        tostring(shell_tile.is_dimmed) .. tostring(shell_tile.is_chosen), "falsefalse")
    eq("R8: Send IS offered while loader holds other shells without pick", refill_row.show_send, true)

    local mixed_row = panel_model.build_row(refill_entry({
        load_mode = "one",
        contained = {
            { identifier = "railgunshell", name = "Railgun Shell", condition = 100, condition_pct = 100 },
            { identifier = "nuclearshell", name = "Nuclear Railgun Shell", condition = 100, condition_pct = 100 },
            { identifier = "nuclearshell", name = "Nuclear Railgun Shell", condition = 100, condition_pct = 100 },
        },
    }), bob_list)
    eq("R9: mixed loader keeps per-type count without next-reload suffix", mixed_row.tiles[1].tooltip,
        "Nuclear Railgun Shell\n2 in the loader\nClick again to clear")
    eq("R9: ... and then its tile is loaded", mixed_row.tiles[1].is_loaded, true)
    eq("R8 (Load one): Send is NOT offered when loader already holds a usable pick shell", mixed_row.show_send, false)
    eq("R1/R9: pick behind another shell is NOT Ready yet",
        mixed_row.status_text .. " | " .. mixed_row.status_color, "Moving to the front: Nuclear Railgun Shell | orange")

    eq("R9: other shells in loader and none of the choice aboard -> None left",
        status_of(refill_entry({ aboard = { { identifier = "railgunshell", name = "Railgun Shell", count = 3 } } })),
        "None left: Nuclear Railgun Shell | red")
    local no_spare_row = panel_model.build_row(
        refill_entry({ aboard = { { identifier = "railgunshell", name = "Railgun Shell", count = 3 } } }), bob_list)
    eq("R9: a choice with none aboard still has its tile, dimmed and at x0",
        no_spare_row.tiles[1].count_text .. tostring(no_spare_row.tiles[1].is_dimmed), "x0true")
    eq("R1/R9 (Load one): next shell is usable pick with none left aboard -> Ready",
        status_of(refill_entry({
            load_mode = "one",
            aboard = {},
            contained = { { identifier = "nuclearshell", name = "Nuclear Railgun Shell", condition = 100 } },
        })), "Ready: Nuclear Railgun Shell | green")
    eq("R1/R9 (Load one): next shell is usable pick with more aboard -> Ready",
        status_of(refill_entry({
            load_mode = "one",
            contained = {
                { identifier = "nuclearshell", name = "Nuclear Railgun Shell", condition = 100 },
                { identifier = "railgunshell", name = "Railgun Shell", condition = 100 },
            },
        })), "Ready: Nuclear Railgun Shell | green")
    eq("R1/R9: broken pick in slot 0 with usable pick behind -> NOT Ready",
        status_of(refill_entry({
            contained = {
                { identifier = "nuclearshell", name = "Nuclear Railgun Shell", condition = 0 },
                { identifier = "nuclearshell", name = "Nuclear Railgun Shell", condition = 100 },
            },
        })), "Moving to the front: Nuclear Railgun Shell | orange")
    local worn_row = panel_model.build_row(refill_entry({
        contained = {
            { identifier = "railgunshell", name = "Railgun Shell", condition = 60, condition_pct = 60 },
            { identifier = "railgunshell", name = "Railgun Shell", condition = 80, condition_pct = 80 },
        },
    }), bob_list)
    eq("R9: the bar on a shell tile is the best of its type in the loader",
        worn_row.tiles[2].identifier .. worn_row.tiles[2].loaded_pct, "railgunshell80")
    check("R9: ... and its tooltip says how many of the type are in the loader",
        string.find(worn_row.tiles[2].tooltip, "2 in the loader", 1, true) ~= nil, worn_row.tiles[2].tooltip)
    eq("R9: an empty loader and the choice aboard: send a bot", status_of(empty_refill_entry()),
        "Send a bot: Nuclear Railgun Shell | orange")
    local empty_row = panel_model.build_row(empty_refill_entry(), bob_list)
    eq("R8: an empty loader offers Send", tostring(empty_row.show_send) .. tostring(empty_row.send_enabled), "truetrue")
    eq("R8: an empty loader without bots offers Send, disabled",
        panel_model.build_row(empty_refill_entry(), {}).send_enabled, false)
    eq("R9: an empty loader with a bot gunner waits for it",
        status_of(empty_refill_entry({ manned_by = { kind = "bot", name = "Bob" } })), "Waiting for Bob | orange")
    eq("R8: ... and offers no Send",
        panel_model.build_row(empty_refill_entry({ manned_by = { kind = "bot", name = "Bob" } }), bob_list).show_send,
        false)
    eq("R9: an empty loader with none of the choice aboard",
        status_of(empty_refill_entry({ aboard = {} })), "None left: Nuclear Railgun Shell | red")
    eq("R9: a bot on its way with the shell uses is swapping to",
        status_of(empty_refill_entry({ pending_bot = "Bob" })),
        "Bob is swapping to Nuclear Railgun Shell | orange")
    eq("nuclear hint: the row says so while it waits",
        status_of(refill_entry({ backoff_seconds = 12.4, has_nuclear_failure = true })),
        "Nuclear ammo not loaded, retrying in 13 s | orange")
    check("nuclear hint: gone once the wait is over",
        string.find(status_of(refill_entry({ backoff_seconds = 0, has_nuclear_failure = true })), "Nuclear ammo not", 1,
            true) == nil)
    eq("R9: a back-off counts down", status_of(refill_entry({ backoff_seconds = 12.4 })), "Retrying in 13 s | orange")
    eq("R9: without a choice bots reload as usual", status_of(refill_entry({ wanted = false, wanted_name = false })),
        "No choice: bots reload as usual | grey")
    local no_choice_row = panel_model.build_row(refill_entry({ wanted = false, wanted_name = false }), bob_list)
    eq("S1: ... and the row still shows what the loader holds",
        #no_choice_row.tiles .. tostring(no_choice_row.tiles[1].is_loaded)
            .. tostring(no_choice_row.tiles[2].is_loaded), "2falsetrue")

    local multi_row = panel_model.build_row(refill_entry({ loader_mode = "multi" }), bob_list)
    eq("S1: a multi loader keeps the multi-slot row",
        multi_row.status_text .. tostring(multi_row.show_tiles) .. #multi_row.tiles .. tostring(multi_row.show_send),
        "Multi-slot loader: not supported yetfalse0false")
    eq("S1: get_loader_mode reads the entry's mode", panel_model.get_loader_mode(refill_entry()), "refill")
    eq("S1: get_loader_mode of an entry without a loader", panel_model.get_loader_mode({ capacity = 6 }), nil)
    eq("S1: get_loader_mode ignores an unknown mode name",
        panel_model.get_loader_mode(refill_entry({ loader_mode = "bogus" })), "multi")

    local row_a = panel_model.build_row(refill_entry(), bob_list)
    local row_retrying = panel_model.build_row(refill_entry({ backoff_seconds = 5 }), bob_list)
    check("S1: two refill rows of the same shells share one widget structure",
        panel_model.is_same_row_structure(row_a, row_retrying))
    check("S1: a new type of shell in the loader changes the structure",
        not panel_model.is_same_row_structure(row_a, panel_model.build_row(refill_entry({
            contained = { { identifier = "alienshell", name = "Physicorium Railgun Shell", condition = 100 } },
        }), bob_list)))

    -- Q8: duplicate bot names labelled "Name", "Name (2)", "Name (3)" in id order.
    local dup_bots = panel_model.sort_bots({
        { name = "Bob", id = 50 },
        { name = "Bob", id = 12 },
        { name = "Alice", id = 30 },
        { name = "Bob", id = 99 },
    })
    eq("Q8: duplicate sort count", #dup_bots, 4)
    eq("Q8: first entry Alice", dup_bots[1].label .. ":" .. tostring(dup_bots[1].id), "Alice:30")
    eq("Q8: first Bob lowest id", dup_bots[2].label .. ":" .. tostring(dup_bots[2].id), "Bob:12")
    eq("Q8: second Bob labelled (2)", dup_bots[3].label .. ":" .. tostring(dup_bots[3].id), "Bob (2):50")
    eq("Q8: third Bob labelled (3)", dup_bots[4].label .. ":" .. tostring(dup_bots[4].id), "Bob (3):99")

    -- Q8: bot dropdown selection persistence by exact character ID (never prefix match).
    local pick_list = {
        { id = 10, name = "Alice", label = "Alice" },
        { id = 20, name = "Bob", label = "Bob" },
        { id = 30, name = "Bob", label = "Bob (2)" },
    }
    local sel_i, sel_b = panel_model.pick_selected_bot(pick_list, 30)
    eq("Q8: pick_selected_bot keeps second Bob by ID index", sel_i, 3)
    eq("Q8: pick_selected_bot keeps second Bob by ID", sel_b and sel_b.id, 30)
    sel_i, sel_b = panel_model.pick_selected_bot(pick_list, 999)
    eq("Q8: pick_selected_bot falls back to first when preferred ID gone", sel_i, 1)
    eq("Q8: pick_selected_bot fallback bot id", sel_b and sel_b.id, 10)
    sel_i, sel_b = panel_model.pick_selected_bot({}, 20)
    eq("Q8: pick_selected_bot empty list returns nil", sel_i, nil)
    eq("Q8: pick_selected_bot empty list bot nil", sel_b, nil)

    -- M9 & Q6 one-line footer: last result or newest event when newer + disabled suffix.
    local empty_footer = panel_model.build_footer("", {}, false, -1, 0)
    eq("M9: empty footer text", empty_footer.text, "")
    local disabled_empty = panel_model.build_footer("", {}, true, -1, 0)
    eq("Q6/M9: disabled footer on empty result", disabled_empty.text, "swap logic disabled this round")
    local disabled_msg = panel_model.build_footer("set [1] Coilgun -> physicoriumammobox", {}, true, 0, 0)
    eq("Q6/M9: disabled footer appends suffix",
        disabled_msg.text, "set [1] Coilgun -> physicoriumammobox | swap logic disabled this round")

    local two_events = {
        { at = 1.0, kind = "start", message = "swap start: Coilgun" },
        { at = 5.0, kind = "completed", message = "swap completed: Coilgun loaded physicoriumammobox" },
    }
    local result_newer = panel_model.build_footer(
        "set [1] Coilgun -> physicoriumammobox", two_events, false, 2, 2
    )
    eq("M9: footer shows result when no newer event",
        result_newer.text, "set [1] Coilgun -> physicoriumammobox")
    local event_newer = panel_model.build_footer(
        "set [1] Coilgun -> physicoriumammobox", two_events, false, 1, 2
    )
    eq("M9: footer shows newest event when strictly newer than result",
        event_newer.text, "swap completed: Coilgun loaded physicoriumammobox")
    local event_only = panel_model.build_footer("", two_events, false, -1, 2)
    eq("M9: footer shows newest event when result is empty",
        event_only.text, "swap completed: Coilgun loaded physicoriumammobox")
end)()

-- Part 4: shared TurretAmmoOrders API parity with console commands (U6) -----------------------

;(function()
    -- MP client does not expose TurretAmmoOrders global.
    setup_stubs({ client = true, is_multiplayer = true, main_sub = main_sub })
    load_autorun()
    eq("U6: MP client does not expose TurretAmmoOrders", TurretAmmoOrders, nil)

    -- SP exposes single shared API table.
    local api_bot_a = make_bot("Alice", true, true)
    local api_bot_b = make_bot("Bob", true, true)
    local api_player = make_bot("Captain", false, true)
    local api_dead = make_bot("Ghost", true, true, nil, true)
    local api_coil_loaded = make_ammo_box(801, "coilgunammobox", 80, main_sub, 10, 0)
    api_coil_loaded.ConditionPercentage = 80
    local api_coil_rack = make_ammo_box(802, "physicoriumammobox", 100, main_sub, 12, 0)
    local api_coil_loader = make_loader(
        811, "Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", main_sub, 10, 0, { api_coil_loaded }
    )
    local api_coil_turret, api_coil_comp = make_turret(
        821, "Coilgun", "coilgun", { "turret", "smallturret" }, main_sub, { api_coil_loader }
    )
    api_coil_comp.User = api_bot_a

    local api_flak_loaded = make_ammo_box(803, "flakcannonammobox", 65, main_sub, 20, 0)
    local api_flak_rack = make_ammo_box(804, "flakcannonammoboxexplosive", 100, main_sub, 22, 0)
    local api_flak_loader = make_loader(
        812, "Flak Cannon Loader", "flakcannonloader",
        { "flakcannonequipment", "flakcannonammosource", "turretammosource" },
        1, "flakcannonammo", main_sub, 20, 0, { api_flak_loaded }
    )
    local api_flak_turret, api_flak_comp = make_turret(
        822, "Flak Cannon", "flakcannon", { "turret", "largeturret" }, main_sub, { api_flak_loader }
    )
    api_flak_comp.User = api_player

    local api_laser_loader = make_loader(
        813, "Pulse Laser Loader", "pulselaserloader",
        { "pulselaserequipment", "pulselaserammosource", "turretammosource" },
        1, "pulselaserammo", main_sub, 30, 0, {}
    )
    local api_laser_turret = make_turret(
        823, "Pulse Laser", "pulselaser", { "turret", "smallturret" }, main_sub, { api_laser_loader }
    )
    local api_laser_rack = make_ammo_box(805, "pulselaserammobox", 100, main_sub, 32, 0)

    local api_rail_shell = make_ammo_box(806, "railgunshell", 100, main_sub, 40, 0)
    local api_rail_loader = make_loader(
        814, "Railgun Loader", "railgunloadersmall",
        { "railgunequipment", "railgunammosource", "turretammosource" },
        6, "railgunammo", main_sub, 40, 0, { api_rail_shell }
    )
    local api_rail_turret = make_turret(
        824, "Railgun", "railgun", { "turret", "largeturret" }, main_sub, { api_rail_loader }
    )
    local api_hardpoint = make_turret(
        825, "Turret Hardpoint", "turrethardpoint", { "turret" }, main_sub, {}
    )

    -- Also test CurrentOrders fallback for bot gunner detection on an unmanned User turret.
    api_bot_b.AIController.ObjectiveManager.CurrentOrders = {
        { Identifier = { Value = "operateweapons" }, TargetEntity = api_laser_turret },
    }

    main_sub_items = {
        api_coil_turret, api_coil_loader, api_coil_loaded, api_coil_rack,
        api_flak_turret, api_flak_loader, api_flak_loaded, api_flak_rack,
        api_laser_turret, api_laser_loader, api_laser_rack,
        api_rail_turret, api_rail_loader, api_rail_shell,
        api_hardpoint,
    }
    setup_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = main_sub,
        characters = { api_bot_b, api_bot_a, api_player, api_dead },
    })
    load_autorun()

    check("U6: SP exposes TurretAmmoOrders table", type(TurretAmmoOrders) == "table")
    eq("U6: TurretAmmoOrders.version", TurretAmmoOrders.version, "0.6.0")

    -- list_data: same turret order, real prefab display names, manned detection, living player bots only.
    local ok_ld, ld = TurretAmmoOrders.list_data()
    eq("U6: list_data ok", ok_ld, true)
    eq("U6: list_data turret count", #ld.turrets, 5)
    eq("U6: list_data turret 1 name", ld.turrets[1].turret_name, "Coilgun")
    eq("U6: list_data turret 1 loaded display name", ld.turrets[1].loaded_name, "Coilgun Ammunition Box")
    eq("U6: list_data turret 1 aboard display name",
        ld.turrets[1].aboard[1].name, "Physicorium Coilgun Ammunition Box")
    eq("Q1: list_data turret 1 manned via User bot", ld.turrets[1].manned_by.kind, "bot")
    eq("Q1: list_data turret 1 manned bot name", ld.turrets[1].manned_by.name, "Alice")
    eq("Q1: list_data turret 2 manned via User player", ld.turrets[2].manned_by.kind, "player")
    eq("U6: list_data turret 3 manned via CurrentOrders bot", ld.turrets[3].manned_by.kind, "bot")
    eq("U6: list_data turret 3 CurrentOrders bot name", ld.turrets[3].manned_by.name, "Bob")
    eq("U6: list_data turret 4 unmanned", ld.turrets[4].manned_by.kind, "unmanned")
    eq("U6: list_data bots excludes player and dead", #ld.bots, 2)
    eq("Q8: list_data bots entries carry name and id",
        type(ld.bots[1]) == "table" and ld.bots[1].id == api_bot_b.ID and ld.bots[1].name == "Bob", true)

    -- Remove Bob's operateweapons order so turret 3 becomes unmanned.
    api_bot_b.AIController.ObjectiveManager.CurrentOrders = {}
    local _, ld2 = TurretAmmoOrders.list_data()
    eq("U6: turret 3 unmanned after order cleared", ld2.turrets[3].manned_by.kind, "unmanned")

    -- API set returns (ok, message) without printing; console prints exact same message.
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local ok_set, msg_set = TurretAmmoOrders.set(1, "physicoriumammobox")
    print = real_print
    eq("U6: api.set ok", ok_set, true)
    eq("U6: api.set message", msg_set, "set [1] Coilgun -> physicoriumammobox")
    eq("U6: api.set prints zero lines", #printed, 0)
    check("U6: api.set wrote ammowant tag", api_coil_turret.HasTag("ammowant:physicoriumammobox"))

    -- API set refusal vs console set refusal return exact same text.
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local ok_bad, msg_bad = TurretAmmoOrders.set(1, "railgunshell")
    print = real_print
    eq("U6: api.set refusal ok=false", ok_bad, false)
    eq("U6: api.set refusal prints nothing", #printed, 0)

    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    commands["turretammo"].fn({ "set", "1", "railgunshell" })
    print = real_print
    eq("U6: console set refusal prints exact api message",
        printed[1], "[TurretAmmoOrders] " .. msg_bad)

    -- API set unknown id refusal matches console.
    local ok_unk, msg_unk = TurretAmmoOrders.set(1, "doesnotexist")
    eq("U6: api.set unknown id ok=false", ok_unk, false)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    commands["turretammo"].fn({ "set", "1", "doesnotexist" })
    print = real_print
    eq("U6: console set unknown id matches api", printed[1], "[TurretAmmoOrders] " .. msg_unk)

    -- API clear returns (ok, message) without printing; console prints exact same message.
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local ok_clr, msg_clr = TurretAmmoOrders.clear(1)
    print = real_print
    eq("U6: api.clear ok", ok_clr, true)
    eq("U6: api.clear message", msg_clr, "cleared [1] Coilgun (was physicoriumammobox)")
    eq("U6: api.clear prints zero lines", #printed, 0)
    check("U6: api.clear removed tag", not api_coil_turret.HasTag("ammowant:physicoriumammobox"))

    -- Console clear prints the exact same message as api.clear on already-cleared turret.
    local _, msg_clr_none = TurretAmmoOrders.clear(1)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    commands["turretammo"].fn({ "clear", "1" })
    print = real_print
    eq("U6: console clear matches api", printed[1], "[TurretAmmoOrders] " .. msg_clr_none)

    -- API send starts swap, returns (true, message), and status_data reflects pending + event.
    TurretAmmoOrders.set(3, "pulselaserammobox")
    clock = 12.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local ok_send, msg_send = TurretAmmoOrders.send("Bob", 3)
    print = real_print
    eq("U6: api.send ok", ok_send, true)
    eq("U6: api.send message", msg_send, "sent Bob to [3] Pulse Laser (pulselaserammobox)")
    check("U6: api.send logs swap start event", has_line(printed, "swap start:"))
    check("U6: api.send does not print result line itself", not has_line(printed, "sent Bob to"))

    local ok_sd, sd = TurretAmmoOrders.status_data()
    eq("U6: status_data ok", ok_sd, true)
    eq("U6: status_data pending count", #sd.pending, 1)
    eq("U6: status_data events count", #sd.events, 1)
    local _, ld_pend = TurretAmmoOrders.list_data()
    eq("U6: list_data reports pending_bot", ld_pend.turrets[3].pending_bot, "Bob")

    -- Second send to same turret refused with exact same message via API and console.
    local ok_dup, msg_dup = TurretAmmoOrders.send("Alice", 3)
    eq("U6: api.send duplicate refusal ok=false", ok_dup, false)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    commands["turretammo"].fn({ "send", "Alice", "3" })
    print = real_print
    eq("U6: console send duplicate refusal matches api", printed[1], "[TurretAmmoOrders] " .. msg_dup)

    -- Q1: turret stub whose User member raises (simulating missing userdata field) logs rate-limited
    -- and falls back to the operateweapons order scan without disabling the mod.
    local throwing_comp = setmetatable({ Item = api_laser_turret }, {
        __index = function(_, key)
            if key == "User" then
                error("Cannot access field User")
            end
            return nil
        end,
    })
    api_laser_turret._components.Turret = throwing_comp
    api_bot_b.AIController.ObjectiveManager.CurrentOrders = {
        { Identifier = { Value = "operateweapons" }, TargetEntity = api_laser_turret },
    }
    clock = 30.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local ok_tu, ld_tu = TurretAmmoOrders.list_data()
    print = real_print
    eq("Q1: missing User list_data still succeeds", ok_tu, true)
    eq("Q1: missing User falls back to order scan bot", ld_tu.turrets[3].manned_by.kind, "bot")
    eq("Q1: missing User fallback bot name", ld_tu.turrets[3].manned_by.name, "Bob")
    check("Q1: missing User logs one error line",
        #printed == 1 and has_line(printed, "error in Turret.User"), table.concat(printed, "|"))
    local _, sd_tu = TurretAmmoOrders.status_data()
    eq("Q1: missing User does NOT disable mod", sd_tu.disabled, false)
    -- Rate-limited within 10 s, logs again after 10 s.
    clock = 35.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    TurretAmmoOrders.list_data()
    print = real_print
    eq("Q1: missing User error rate-limited within 10 s", #printed, 0)
    clock = 41.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    TurretAmmoOrders.list_data()
    print = real_print
    eq("Q1: missing User error logs again after 10 s", #printed, 1)

    -- Q8: api.send by exact character ID disambiguates duplicate names and never prefix-matches a dead bot.
    local dup_bob_1 = make_bot("Bob", true, true)
    local dup_bob_2 = make_bot("Bob", true, true)
    local dead_al = make_bot("Al", true, true, nil, true)
    local live_alice = make_bot("Alice", true, true)
    local q8_loaded = make_ammo_box(851, "coilgunammobox", 80, main_sub, 10, 0)
    local q8_rack = make_ammo_box(852, "physicoriumammobox", 100, main_sub, 12, 0)
    local q8_loader = make_loader(
        861, "Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", main_sub, 10, 0, { q8_loaded }
    )
    local q8_turret = make_turret(
        871, "Coilgun", "coilgun", { "turret", "smallturret" }, main_sub, { q8_loader }
    )
    main_sub_items = { q8_turret, q8_loader, q8_loaded, q8_rack }
    setup_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = main_sub,
        characters = { dup_bob_1, dup_bob_2, dead_al, live_alice, api_player },
    })
    load_autorun()
    TurretAmmoOrders.set(1, "physicoriumammobox")
    clock = 5.0
    local ok_dead_id, msg_dead_id = TurretAmmoOrders.send(dead_al.ID, 1)
    eq("Q8: send with dead Al ID fails (no prefix match to Alice)", ok_dead_id, false)
    check("Q8: dead ID message says not_found",
        string.find(msg_dead_id, "not_found", 1, true) ~= nil, msg_dead_id)
    local ok_player_id = TurretAmmoOrders.send(api_player.ID, 1)
    eq("Q8: send with human player ID refused", ok_player_id, false)
    constructed_moves = {}
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local ok_bob2, msg_bob2 = TurretAmmoOrders.send(dup_bob_2.ID, 1)
    print = real_print
    eq("Q8: send by exact ID selects second Bob", ok_bob2, true)
    eq("Q8: send by ID constructed move for second Bob (not first)",
        constructed_moves[#constructed_moves].character, dup_bob_2)
    check("Q8: send by ID returns success message",
        string.find(msg_bob2, "sent Bob to [1] Coilgun", 1, true) ~= nil, msg_bob2)

    -- Q9 & Q12: real list_data with two boxes of one real coilgun id, a Condition 0 box, a box inside another
    -- turret loader, an active back-off, loaded_condition_pct, and CanBeContained call count once per (loader, id).
    local q9_loaded_a = make_ammo_box(881, "coilgunammobox", 73, main_sub, 10, 0)
    q9_loaded_a.ConditionPercentage = 73
    local q9_in_other_loader = make_ammo_box(882, "physicoriumammobox", 100, main_sub, 20, 0)
    local q9_free_phys_1 = make_ammo_box(883, "physicoriumammobox", 100, main_sub, 12, 0)
    local q9_free_phys_2 = make_ammo_box(884, "physicoriumammobox", 60, main_sub, 14, 0)
    local q9_zero_piercing = make_ammo_box(885, "coilgunammoboxpiercing", 0, main_sub, 16, 0)
    local q9_loader_a, q9_cont_a = make_loader(
        891, "Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", main_sub, 10, 0, { q9_loaded_a }
    )
    local q9_loader_b, q9_cont_b = make_loader(
        892, "Coilgun Loader B", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", main_sub, 20, 0, { q9_in_other_loader }
    )
    local q9_turret_a = make_turret(
        895, "Coilgun A", "coilgun", { "turret", "smallturret" }, main_sub, { q9_loader_a }
    )
    local q9_turret_b = make_turret(
        896, "Coilgun B", "coilgun", { "turret", "smallturret" }, main_sub, { q9_loader_b }
    )
    local can_calls_a = {}
    local real_can_a = q9_cont_a.CanBeContained
    q9_cont_a.CanBeContained = function(item_or_prefab)
        local pid = item_or_prefab and item_or_prefab.Prefab and item_or_prefab.Prefab.Identifier.Value or "?"
        can_calls_a[pid] = (can_calls_a[pid] or 0) + 1
        return real_can_a(item_or_prefab)
    end
    local can_calls_b = {}
    local real_can_b = q9_cont_b.CanBeContained
    q9_cont_b.CanBeContained = function(item_or_prefab)
        local pid = item_or_prefab and item_or_prefab.Prefab and item_or_prefab.Prefab.Identifier.Value or "?"
        can_calls_b[pid] = (can_calls_b[pid] or 0) + 1
        return real_can_b(item_or_prefab)
    end
    local q9_bot = make_bot("Artie", true, true)
    main_sub_items = {
        q9_turret_a, q9_loader_a, q9_loaded_a,
        q9_turret_b, q9_loader_b, q9_in_other_loader,
        q9_free_phys_1, q9_free_phys_2, q9_zero_piercing,
    }
    setup_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = main_sub,
        characters = { q9_bot },
    })
    load_autorun()
    -- Trigger a real back-off on Coilgun A by starting a swap and abandoning the objective.
    TurretAmmoOrders.set(1, "physicoriumammobox")
    clock = 10.0
    print = function() end
    TurretAmmoOrders.send(q9_bot.ID, 1)
    constructed_moves[#constructed_moves].Abandon = true
    clock = 11.0
    TurretAmmoOrders.status_data()
    print = real_print

    can_calls_a = {}
    can_calls_b = {}
    clock = 15.0
    local ok_q9, ld_q9 = TurretAmmoOrders.list_data()
    eq("Q9/Q12: list_data ok", ok_q9, true)
    local t1 = ld_q9.turrets[1]
    eq("Q12: list_data loaded_condition_pct", t1.loaded_condition_pct, 73)
    check("Q12: list_data active backoff_seconds > 0",
        type(t1.backoff_seconds) == "number" and t1.backoff_seconds > 20 and t1.backoff_seconds <= 30,
        tostring(t1.backoff_seconds))
    eq("Q12: list_data aboard has 1 aggregated id (excludes Cond 0 and in-loader)", #t1.aboard, 1)
    eq("Q12: list_data aboard identifier", t1.aboard[1].identifier, "physicoriumammobox")
    eq("Q12: list_data aboard display name", t1.aboard[1].name, "Physicorium Coilgun Ammunition Box")
    eq("Q12: list_data aboard count aggregates 2 free boxes (excludes 3rd in loader B)", t1.aboard[1].count, 2)
    eq("Q9: console aboard_text unchanged", t1.aboard_text, "physicoriumammobox x 2")
    eq("Q9: CanBeContained on loader A called once for physicoriumammobox (2 boxes bucketed)",
        can_calls_a["physicoriumammobox"], 1)
    eq("Q9: CanBeContained on loader B called once for physicoriumammobox",
        can_calls_b["physicoriumammobox"], 1)
    eq("Q9: CanBeContained never called for Condition 0 box",
        can_calls_a["coilgunammoboxpiercing"], nil)
    eq("Q9: CanBeContained never called for loaded box in loader A",
        can_calls_a["coilgunammobox"], nil)
end)()

-- Strict GUI stub builder (verifies every member against baro-src; refuses unknown reads/writes).
local STRICT_GUI_MEMBERS = {
    Common = {
        _kind = true, _style = true, _color = true, _font = true, _align = true, _wrap = true,
        _horizontal = true, _child_anchor = true, _elem_count = true, _items = true, _scale_to_fit = true,
        _last_add_args = true, _last_child_seq = true, _recalc_count = true, _recalc_seq = true,
        RectTransform = true, Parent = true, Children = true,
        CanBeFocused = true, Visible = true, Enabled = true, Selected = true,
        Color = true, HoverColor = true, SelectedColor = true, PressedColor = true, DisabledColor = true,
        OutlineColor = true, OutlineThickness = true, ToolTip = true, Font = true,
        ClearChildren = true, RemoveChild = true, AddToGUIUpdateList = true,
    },
    Frame = {},
    ListBoxContent = {},
    LayoutGroup = {
        IsHorizontal = true, Stretch = true, RelativeSpacing = true, AbsoluteSpacing = true,
        ChildAnchor = true, NeedsToRecalculate = true, Recalculate = true,
    },
    TextBlock = {
        Text = true, TextColor = true, HoverTextColor = true, PressedTextColor = true,
        SelectedTextColor = true, HoverSelectedTextColor = true, DisabledTextColor = true,
        Wrap = true, OverflowClip = true, Shadow = true, TextScale = true, Padding = true,
        OverrideTextColor = true, SetTextPos = true, _laid_wrap = true, _laid_clip = true,
    },
    Button = {
        Text = true, TextBlock = true, Frame = true,
        TextColor = true, HoverTextColor = true, SelectedTextColor = true, DisabledTextColor = true,
        OnClicked = true, CanBeSelected = true, PlaySoundOnSelect = true,
    },
    Image = {
        Sprite = true, Scale = true, Rotation = true, SourceRect = true,
        LoadAsynchronously = true, OverrideState = true,
    },
    ListBox = {
        Content = true, ContentBackground = true, BarScroll = true, Spacing = true, Padding = true,
        RecalculateChildren = true, UpdateScrollBarSize = true,
    },
    DropDown = {
        Text = true, Button = true, ButtonEnabled = true, Dropped = true,
        SelectedData = true, SelectedIndex = true, OnSelected = true,
        AddItem = true, Select = true, SelectItem = true,
    },
}

local STRICT_RT_MEMBERS = {
    _owner = true, _rt = true, _size = true, _anchor = true,
    Parent = true, RelativeSize = true, RelativeOffset = true, NonScaledSize = true,
    MinSize = true, MaxSize = true, AbsoluteOffset = true, IsFixedSize = true,
    Resize = true, RecalculateChildren = true,
}

local function make_strict_color(r, g, b, a)
    local backing = { R = r, G = g, B = b, A = a ~= nil and a or 255 }
    return setmetatable({}, {
        __index = function(_, key)
            if backing[key] == nil then
                error("unknown Color member: " .. tostring(key), 2)
            end
            return backing[key]
        end,
        __newindex = function(_, key)
            error("Color member is read-only or unknown: " .. tostring(key), 2)
        end,
    })
end

local function make_strict_vector2(x, y)
    local backing = { X = x, Y = y }
    return setmetatable({}, {
        __index = function(_, key)
            if key ~= "X" and key ~= "Y" then
                error("unknown Vector2 member: " .. tostring(key), 2)
            end
            return backing[key]
        end,
        __newindex = function(_, key, val)
            if key ~= "X" and key ~= "Y" then
                error("unknown Vector2 member: " .. tostring(key), 2)
            end
            backing[key] = val
        end,
    })
end

local function make_strict_rt(size, parent_rt, anchor, on_write)
    local backing = {
        _size = size,
        _owner = parent_rt and parent_rt._owner or nil,
        _anchor = anchor,
        RelativeSize = size,
        RelativeOffset = make_strict_vector2(0, 0),
    }
    return setmetatable({}, {
        __index = function(_, key)
            if not STRICT_RT_MEMBERS[key] then
                error("unknown RectTransform member: " .. tostring(key), 2)
            end
            return backing[key]
        end,
        __newindex = function(_, key, val)
            if not STRICT_RT_MEMBERS[key] then
                error("unknown RectTransform member: " .. tostring(key), 2)
            end
            if on_write ~= nil then
                on_write(key, val)
            end
            backing[key] = val
        end,
    })
end

local function make_strict_widget(kind, rt, initial, hooks)
    local allowed_kind = STRICT_GUI_MEMBERS[kind]
    if allowed_kind == nil then
        error("unknown strict widget kind: " .. tostring(kind), 2)
    end
    local backing = initial or {}
    backing._kind = kind
    backing.Children = {}
    backing.Parent = rt and rt._owner or nil
    if backing.CanBeFocused == nil then
        backing.CanBeFocused = true
    end
    if backing.Visible == nil then
        backing.Visible = true
    end
    if backing.Enabled == nil then
        backing.Enabled = true
    end
    local on_write = hooks and hooks.on_write or nil
    local w
    w = setmetatable({}, {
        __index = function(_, key)
            if not STRICT_GUI_MEMBERS.Common[key] and not allowed_kind[key] then
                error("unknown member '" .. tostring(key) .. "' on GUI" .. kind, 2)
            end
            return backing[key]
        end,
        __newindex = function(_, key, val)
            if not STRICT_GUI_MEMBERS.Common[key] and not allowed_kind[key] then
                error("unknown member '" .. tostring(key) .. "' on GUI" .. kind, 2)
            end
            if on_write ~= nil then
                on_write(kind, key, val)
            end
            backing[key] = val
        end,
    })
    local rt_obj = make_strict_rt(rt and rt._size or nil, rt, rt and rt._anchor or nil, function(rk, rv)
        if on_write ~= nil then
            on_write("RectTransform", rk, rv)
        end
    end)
    rt_obj._owner = w
    rt_obj._rt = rt
    backing.RectTransform = rt_obj
    if backing.Parent ~= nil and backing.Parent.Children ~= nil then
        local p = backing.Parent
        p.Children[#p.Children + 1] = w
        if hooks and hooks.on_child_added then
            hooks.on_child_added(p, w)
        end
    end
    backing.ClearChildren = function()
        if hooks and hooks.on_clear_children then
            hooks.on_clear_children(w)
        end
        backing.Children = {}
    end
    backing.RemoveChild = function(child)
        local kept = {}
        for _, c in ipairs(backing.Children) do
            if c ~= child then
                kept[#kept + 1] = c
            end
        end
        backing.Children = kept
    end
    if kind == "TextBlock" then
        backing.SetTextPos = function()
            backing._laid_wrap = backing.Wrap == true
            backing._laid_clip = backing.OverflowClip == true
        end
    end
    if kind == "LayoutGroup" then
        backing.Recalculate = function()
            if hooks and hooks.on_recalculate then
                hooks.on_recalculate(backing)
            end
        end
    end
    backing.AddToGUIUpdateList = function(ignore_children, order)
        if hooks and hooks.on_add_to_update_list then
            hooks.on_add_to_update_list(w, ignore_children, order)
        end
    end
    if hooks and hooks.on_created then
        hooks.on_created(w, backing)
    end
    return w, backing
end

local function make_strict_enum(name, values)
    local map = {}
    for _, v in ipairs(values) do
        map[v] = v
    end
    return setmetatable({}, {
        __index = function(_, key)
            if map[key] == nil then
                error("unknown " .. name .. " enum value: " .. tostring(key), 2)
            end
            return map[key]
        end,
    })
end

-- Part 5: picker panel GUI glue (Lua/Autorun/turretammo_panel.lua, U1/U5/U7/U8) ---------------

;(function()
    local removed_patches = {}
    local recorded_patches = {}
    local gui_widgets = {}
    local key_hits = {}
    local setting_hit = false
    -- A finished pass is drawn in the thinks after the one that scanned (F3). Runs one think with the current input,
    -- then enough input-free thinks at the same clock for the rows to be drawn.
    local function drawn(think)
        return function()
            think()
            local saved_hit, saved_keys = setting_hit, key_hits
            setting_hit, key_hits = false, {}
            for _ = 1, 6 do
                think()
            end
            setting_hit, key_hits = saved_hit, saved_keys
        end
    end

    local throw_is_hit = false
    local fail_gui_button = false
    local screen_frame_children = {}
    local gui_update_calls = 0

    local function make_widget(kind, rt, extra)
        local w = make_strict_widget(kind, rt, extra, {
            on_add_to_update_list = function(widget, ignore_children, order)
                gui_update_calls = gui_update_calls + 1
                widget._last_add_args = { ignore_children, order }
            end,
            on_created = function(widget)
                gui_widgets[#gui_widgets + 1] = widget
            end,
        })
        return w
    end

    local function setup_panel_stubs(opts)
        opts = opts or {}
        removed_patches = {}
        recorded_patches = {}
        gui_widgets = {}
        key_hits = {}
        setting_hit = false
        throw_is_hit = false
        fail_gui_button = opts.fail_gui_button or false
        screen_frame_children = {}
        gui_update_calls = 0

        setup_stubs(opts)
        -- Support both 5-arg (no param types) and 6-arg Hook.Patch and 4/5-arg Hook.RemovePatch.
        Hook.Patch = function(identifier, class_name, method_name, a4, a5, a6)
            registration_order[#registration_order + 1] = "patch:" .. identifier
            if (type(opts.fail_patch) == "function" and opts.fail_patch(identifier))
                or opts.fail_patch == true then
                error("patch boom: " .. tostring(identifier))
            end
            local param_types, callback, hook_type
            if type(a4) == "function" then
                param_types, callback, hook_type = nil, a4, a5
            else
                param_types, callback, hook_type = a4, a5, a6
            end
            local rec = {
                identifier = identifier,
                class_name = class_name,
                method_name = method_name,
                parameter_types = param_types,
                callback = callback,
                hook_type = hook_type,
            }
            patches[identifier] = rec
            recorded_patches[identifier] = rec
        end
        Hook.RemovePatch = function(identifier, class_name, method_name, a4, a5)
            local param_types, hook_type
            if a5 ~= nil then
                param_types, hook_type = a4, a5
            else
                param_types, hook_type = nil, a4
            end
            removed_patches[#removed_patches + 1] = {
                identifier = identifier,
                class_name = class_name,
                method_name = method_name,
                parameter_types = param_types,
                hook_type = hook_type,
            }
            patches[identifier] = nil
            return hook_type
        end
        local base_hook_add = Hook.Add
        Hook.Add = function(event_name, identifier, callback)
            if type(opts.fail_hook) == "function" and opts.fail_hook(event_name, identifier) then
                error("hook boom: " .. tostring(event_name) .. "/" .. tostring(identifier))
            end
            return base_hook_add(event_name, identifier, callback)
        end

        Vector2 = make_strict_vector2
        Color = make_strict_color
        Keys = { F6 = "F6", Escape = "Escape" }
        PlayerInput = {
            KeyHit = function(key)
                return key_hits[key] == true
            end,
        }

        local screen_frame = {
            Children = screen_frame_children,
            RemoveChild = function(child)
                for i = #screen_frame_children, 1, -1 do
                    if screen_frame_children[i] == child then
                        table.remove(screen_frame_children, i)
                    end
                end
            end,
        }
        screen_frame.RectTransform = { _owner = screen_frame }

        GUI = {
            Anchor = make_strict_enum("Anchor", {
                "TopLeft", "TopCenter", "TopRight",
                "CenterLeft", "Center", "CenterRight",
                "BottomLeft", "BottomCenter", "BottomRight",
            }),
            Alignment = make_strict_enum("Alignment", {
                "TopLeft", "TopCenter", "TopRight",
                "CenterLeft", "Center", "CenterRight",
                "BottomLeft", "BottomCenter", "BottomRight",
            }),
            Style = { Font = "Font", SubHeadingFont = "SubHeadingFont", SmallFont = "SmallFont" },
            KeyboardDispatcher = { Subscriber = nil },
            InputBlockingMenuOpen = false,
            PauseMenuOpen = false,
            SettingsMenuOpen = false,
            Screen = { Selected = { Frame = screen_frame } },
            RectTransform = function(size, parent_rt, anchor)
                return make_strict_rt(size, parent_rt, anchor)
            end,
            Frame = function(rt, style, color)
                return make_widget("Frame", rt, { _style = style, Color = color })
            end,
            LayoutGroup = function(rt, is_horizontal, child_anchor)
                return make_widget("LayoutGroup", rt, {
                    _horizontal = is_horizontal, _child_anchor = child_anchor,
                })
            end,
            TextBlock = function(rt, text, color, font, align, wrap, style)
                local tb
                tb = make_widget("TextBlock", rt, {
                    Text = text, TextColor = color, HoverTextColor = color, SelectedTextColor = color,
                    DisabledTextColor = color, _color = color, _font = font, _align = align,
                    _wrap = wrap, _style = style, OverflowClip = false, Shadow = false,
                })
                tb.OverrideTextColor = function(c)
                    tb.TextColor = c
                    tb.HoverTextColor = c
                    tb.SelectedTextColor = c
                    tb.DisabledTextColor = c
                end
                return tb
            end,
            Image = function(rt, sprite, scale_to_fit)
                return make_widget("Image", rt, {
                    Sprite = sprite, _scale_to_fit = scale_to_fit, LoadAsynchronously = false,
                })
            end,
            Button = function(rt, text, align, style, color)
                if fail_gui_button then
                    local msg = type(fail_gui_button) == "string" and fail_gui_button or "simulated GUI.Button boom"
                    error(msg, 0)
                end
                local btn_frame = make_widget("Frame", nil, { _style = style, Color = color, CanBeFocused = false })
                local btn_tb
                btn_tb = make_widget("TextBlock", nil, {
                    Text = text, Wrap = false, OverflowClip = false, CanBeFocused = false,
                })
                btn_tb.OverrideTextColor = function(c)
                    btn_tb.TextColor = c
                    btn_tb.HoverTextColor = c
                    btn_tb.SelectedTextColor = c
                    btn_tb.DisabledTextColor = c
                end
                return make_widget("Button", rt, {
                    Text = text,
                    TextBlock = btn_tb,
                    Frame = btn_frame,
                    Color = color,
                    _align = align,
                    _style = style,
                    Selected = false,
                    Enabled = true,
                })
            end,
            ListBox = function(rt)
                local content = make_widget("ListBoxContent", nil, {})
                local lb = make_widget("ListBox", rt, {
                    Content = content,
                    BarScroll = 0,
                    Spacing = 0,
                    RecalculateChildren = function() end,
                    UpdateScrollBarSize = function() end,
                })
                return lb
            end,
            DropDown = function(rt, text, elem_count)
                local dd = make_widget("DropDown", rt, {
                    Text = text,
                    _elem_count = elem_count,
                    _items = {},
                    SelectedData = nil,
                    Dropped = false,
                    ButtonEnabled = true,
                })
                dd.AddItem = function(label, data)
                    dd._items[#dd._items + 1] = { label = label, data = data }
                end
                dd.Select = function(zero_idx)
                    local item = dd._items[zero_idx + 1]
                    if item ~= nil then
                        dd.SelectedData = item.data
                        dd.Text = item.label
                    end
                end
                return dd
            end,
        }

        if opts.no_config_service then
            ConfigService = nil
            SettingControl = nil
            ContentPackageManager = nil
        else
            SettingControl = { _type = "SettingControl" }
            SettingBase = { Boolean = { _type = "Boolean" } }
            local pkgs = {
                { Name = "Other Mod" },
                { Name = "Turret Ammo Orders" },
            }
            -- Provide an iterator function (not a table) to prove pairs() is never used on C# collections.
            local function pkg_iter()
                local idx = 0
                return function()
                    idx = idx + 1
                    return pkgs[idx]
                end
            end
            ContentPackageManager = {
                EnabledPackages = {
                    All = pkg_iter(),
                },
            }
            local key_obj = {
                IsHit = function()
                    if throw_is_hit then
                        error("simulated IsHit boom", 0)
                    end
                    return setting_hit == true
                end,
            }
            ConfigService = {
                TryGetConfig = function(setting_type, pkg, name)
                    if setting_type == SettingControl and pkg ~= nil and pkg.Name == "Turret Ammo Orders"
                        and name == "PanelKey" then
                        return true, key_obj
                    end
                    if SettingBase ~= nil and setting_type == SettingBase.Boolean and name == "PauseOnOpen"
                        and opts.pause_setting ~= false then
                        return true, opts.pause_setting or { Value = false }
                    end
                    return false, nil
                end,
            }
        end
    end

    local function load_panel()
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        dofile(mod_lua_dir .. "/Autorun/turretammo_panel.lua")
        print = real_print
    end

    local function find_in_tree(node, pred, out)
        if node == nil then
            return
        end
        if pred(node) then
            out[#out + 1] = node
        end
        if node._kind == "ListBox" and node.Content ~= nil then
            find_in_tree(node.Content, pred, out)
        end
        for _, child in ipairs(node.Children or {}) do
            find_in_tree(child, pred, out)
        end
    end

    local function find_buttons(label_exact)
        local out = {}
        for _, root in ipairs(screen_frame_children) do
            find_in_tree(root, function(w)
                return w._kind == "Button" and w.Text == label_exact
            end, out)
        end
        return out
    end

    local function find_tiles(tooltip_prefix)
        local out = {}
        for _, root in ipairs(screen_frame_children) do
            find_in_tree(root, function(w)
                return w._kind == "Button" and type(w.ToolTip) == "string"
                    and string.sub(w.ToolTip, 1, #tooltip_prefix) == tooltip_prefix
            end, out)
        end
        return out
    end

    local function find_dropdowns()
        local out = {}
        for _, root in ipairs(screen_frame_children) do
            find_in_tree(root, function(w)
                return w._kind == "DropDown"
            end, out)
        end
        return out
    end

    local function find_textblocks(predicate)
        local out = {}
        for _, root in ipairs(screen_frame_children) do
            find_in_tree(root, function(w)
                return w._kind == "TextBlock" and (predicate == nil or predicate(w))
            end, out)
        end
        return out
    end

    local function find_footer_text()
        local tbs = find_textblocks()
        return tbs[#tbs] and tbs[#tbs].Text or nil
    end

    local function find_title_text()
        local tbs = find_textblocks()
        return tbs[1] and tbs[1].Text or nil
    end

    -- U1: MP client registers nothing for panel.
    setup_panel_stubs({ client = true, is_multiplayer = true, main_sub = main_sub })
    load_autorun()
    load_panel()
    eq("U1: MP client panel registers zero hooks/patches", #registration_order, 0)

    -- U1: dedicated server registers nothing for panel.
    setup_panel_stubs({ client = false, server = true, is_multiplayer = true, main_sub = main_sub })
    load_autorun()
    local server_regs_before_panel = #registration_order
    load_panel()
    eq("U1: server panel registers zero hooks/patches", #registration_order, server_regs_before_panel)

    -- SP panel setup with real submarine fixtures.
    local p_bot_a = make_bot("Alice", true, true)
    local p_bot_b = make_bot("Bob", true, true)
    local p_coil_loaded = make_ammo_box(901, "coilgunammobox", 80, main_sub, 10, 0)
    local p_coil_phys = make_ammo_box(902, "physicoriumammobox", 100, main_sub, 12, 0)
    local p_coil_loader = make_loader(
        911, "Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", main_sub, 10, 0, { p_coil_loaded }
    )
    local p_coil_turret, p_coil_comp = make_turret(
        921, "Coilgun", "coilgun", { "turret", "smallturret" }, main_sub, { p_coil_loader }
    )
    local p_rail_shell = make_ammo_box(903, "railgunshell", 100, main_sub, 20, 0)
    local p_rail_loader = make_loader(
        912, "Railgun Loader", "railgunloadersmall",
        { "railgunequipment", "railgunammosource", "turretammosource" },
        6, "railgunammo", main_sub, 20, 0, { p_rail_shell }
    )
    local p_rail_turret = make_turret(
        922, "Railgun", "railgun", { "turret", "largeturret" }, main_sub, { p_rail_loader }
    )
    main_sub_items = {
        p_coil_turret, p_coil_loader, p_coil_loaded, p_coil_phys,
        p_rail_turret, p_rail_loader, p_rail_shell,
    }

    setup_panel_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = main_sub,
        characters = { p_bot_b, p_bot_a },
    })
    load_autorun()

    -- Track GetItems and panel_refresh_row calls (F3-F6 replace U5's full list_data rebuild per refresh).
    local refresh_row_calls = 0
    local real_refresh_row = TurretAmmoOrders.panel_refresh_row
    TurretAmmoOrders.panel_refresh_row = function(turret_id)
        refresh_row_calls = refresh_row_calls + 1
        return real_refresh_row(turret_id)
    end
    get_items_calls = 0

    load_panel()
    check("U1/U8: panel prints ready", has_line(printed, "panel ready"), table.concat(printed, "|"))
    check("U1: panel registers GameScreen.AddToGUIUpdateList After",
        patches["turretammo.panel.gamescreen"] ~= nil
        and patches["turretammo.panel.gamescreen"].hook_type == "After")
    check("U1: panel registers GUI.TogglePauseMenu Before with {}",
        patches["turretammo.panel.escape"] ~= nil
        and patches["turretammo.panel.escape"].hook_type == "Before"
        and type(patches["turretammo.panel.escape"].parameter_types) == "table"
        and #patches["turretammo.panel.escape"].parameter_types == 0)
    check("U1: panel registers think/roundEnd/stop hooks",
        hook_adds["think/turretammo.panel.think"] ~= nil
        and hook_adds["roundEnd/turretammo.panel.roundend"] ~= nil
        and hook_adds["stop/turretammo.panel.stop"] ~= nil)

    local p_think = drawn(hook_adds["think/turretammo.panel.think"])
    local p_gs = patches["turretammo.panel.gamescreen"].callback
    local p_esc = patches["turretammo.panel.escape"].callback
    local p_stop = hook_adds["stop/turretammo.panel.stop"]
    local p_roundend = hook_adds["roundEnd/turretammo.panel.roundend"]

    -- Zero work while closed.
    for i = 1, 20 do
        clock = i * 0.5
        p_think()
    end
    eq("U5/F6: zero GetItems calls while closed", get_items_calls, 0)
    p_gs()
    eq("U5: GameScreen AddToGUIUpdateList does nothing while closed", gui_update_calls, 0)

    -- Input blocking guards: Subscriber, InputBlockingMenuOpen, PauseMenuOpen, SettingsMenuOpen, RoundStarted=false.
    setting_hit = true
    GUI.KeyboardDispatcher.Subscriber = { _textbox = true }
    p_think()
    eq("U1: key ignored while typing in chat/console", #screen_frame_children, 0)
    GUI.KeyboardDispatcher.Subscriber = nil

    GUI.InputBlockingMenuOpen = true
    p_think()
    eq("U1: key ignored while InputBlockingMenuOpen", #screen_frame_children, 0)
    GUI.InputBlockingMenuOpen = false

    GUI.SettingsMenuOpen = true
    p_think()
    eq("U1: key ignored while SettingsMenuOpen", #screen_frame_children, 0)
    GUI.SettingsMenuOpen = false

    Game.RoundStarted = false
    p_think()
    eq("U1: key ignored when round not started", #screen_frame_children, 0)
    Game.RoundStarted = true

    -- Press key in round: opens panel without pausing.
    clock = 10.0
    p_think()
    setting_hit = false
    eq("U1: panel opens on key press", #screen_frame_children, 1)
    eq("U1: opening panel does NOT pause the game", Game.Paused, false)
    eq("U5/F3: opening panel runs one pass", get_items_calls, 1)
    p_gs()
    eq("U1: GameScreen hook calls panel_frame.AddToGUIUpdateList", gui_update_calls, 1)

    -- Periodic pass at most once a second.
    clock = 10.4
    p_think()
    eq("U5/F4: no new pass at +0.4s", get_items_calls, 1)
    clock = 11.0
    p_think()
    eq("U5/F4: new pass runs at +1.0s", get_items_calls, 2)

    -- Click ammo tile -> calls api.set, updates tag, refreshes row in same tick with zero item scan (F5/M6).
    local phys_btns = find_tiles("Physicorium Coilgun Ammunition Box")
    eq("M4: coilgun ammo tile rendered with real display name tooltip", #phys_btns, 1)
    gui_widgets = {}
    local items_before_click = get_items_calls
    local rows_refreshed_before = refresh_row_calls
    phys_btns[1].OnClicked()
    check("U3/U6: clicking ammo tile sets ammowant tag", p_coil_turret.HasTag("ammowant:physicoriumammobox"))
    eq("F5: clicking ammo tile runs zero item scans", get_items_calls, items_before_click)
    eq("U5/F5: clicking ammo tile refreshes row immediately", refresh_row_calls, rows_refreshed_before + 1)
    eq("Q12/M9: footer shows set result after ammo click",
        find_footer_text(), "set [1] Coilgun -> physicoriumammobox")
    local chosen_btns = find_tiles("Physicorium Coilgun Ammunition Box")
    eq("M6: chosen tile Selected=true", chosen_btns[1].Selected, true)
    check("M6: chosen tile tooltip adds Click again to clear",
        string.find(chosen_btns[1].ToolTip, "Click again to clear", 1, true) ~= nil, tostring(chosen_btns[1].ToolTip))

    -- Open dropdown survives periodic refresh without rebuild (F1/F2).
    local dds = find_dropdowns()
    eq("U4: unmanned mismatched coilgun shows Send dropdown", #dds, 1)
    dds[1].Dropped = true
    clock = 13.0
    p_think()
    eq("F1/F2: open dropdown survives periodic refresh", find_dropdowns()[1], dds[1])
    eq("F1/F2: dropdown stays dropped after periodic refresh", dds[1].Dropped, true)
    dds[1].Dropped = false

    -- Select Bob by ID in dropdown and click Send -> calls api.send(p_bot_b.ID, 1) and updates footer.
    dds[1].OnSelected(dds[1], p_bot_b.ID)
    local send_btns = find_buttons("Send")
    eq("U4: Send button rendered", #send_btns, 1)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    send_btns[1].OnClicked()
    print = real_print
    check("U4/U6: clicking Send starts swap via shared API", has_line(printed, "swap start:"))
    eq("U4/U6: Send constructed MoveItem for Bob", constructed_moves[#constructed_moves].character, p_bot_b)
    eq("Q12/M9: footer shows sent result after Send click",
        find_footer_text(), "sent Bob to [1] Coilgun (physicoriumammobox)")
    -- Q7: while swap is pending, Send is disabled in the UI.
    local send_btns_pending = find_buttons("Send")
    eq("Q7: Send button disabled in panel while swap pending", send_btns_pending[1].Enabled, false)

    -- M6: no Clear button; clicking the chosen tile again clears the choice (api.clear(1)) and abandons pending swap.
    eq("M6: no Clear button rendered", #find_buttons("Clear"), 0)
    local chosen_to_clear = find_tiles("Physicorium Coilgun Ammunition Box")
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    chosen_to_clear[1].OnClicked()
    print = real_print
    check("M6/U6: clicking chosen tile removes ammowant tag", not p_coil_turret.HasTag("ammowant:physicoriumammobox"))
    check("M6/U6: clicking chosen tile abandons pending swap", has_line(printed, "swap abandoned (clear)"))
    eq("Q12/M9: footer shows cleared result after second click",
        find_footer_text(), "cleared [1] Coilgun (was physicoriumammobox)")

    -- Q3 & Q12: a throwing API click logs one line, shows "<action> error: <first line>" in footer,
    -- keeps the panel open, and refreshes.
    local orig_api_set = TurretAmmoOrders.set
    TurretAmmoOrders.set = function()
        error("api boom\nstack detail line 2", 0)
    end
    local phys_btns_err = find_tiles("Physicorium Coilgun Ammunition Box")
    local calls_before_err = refresh_row_calls
    clock = 14.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    phys_btns_err[1].OnClicked()
    print = real_print
    TurretAmmoOrders.set = orig_api_set
    eq("Q3: throwing API click keeps panel open", #screen_frame_children, 1)
    eq("Q3: throwing API click logs one error line", #printed, 1)
    check("Q3: throwing API click logs panel error (set)",
        has_line(printed, "panel error (set): api boom"), table.concat(printed, "|"))
    eq("Q3/M9: throwing API click footer shows first line only",
        find_footer_text(), "set error: api boom")
    eq("Q3: throwing API click still refreshes panel", refresh_row_calls, calls_before_err + 1)

    -- Q12: refused click (e.g. api.set returns false, reason) keeps panel open and shows refusal in footer.
    local orig_api_set_2 = TurretAmmoOrders.set
    TurretAmmoOrders.set = function()
        return false, "loader Coilgun Loader is shared with [2] Other (wants coilgunammobox)"
    end
    local phys_btns_ref = find_tiles("Physicorium Coilgun Ammunition Box")
    phys_btns_ref[1].OnClicked()
    TurretAmmoOrders.set = orig_api_set_2
    eq("Q12: refused click keeps panel open", #screen_frame_children, 1)
    eq("Q12/M9: refused click footer shows refusal message",
        find_footer_text(), "loader Coilgun Loader is shared with [2] Other (wants coilgunammobox)")

    -- Escape closes panel and prevents pause menu from opening.
    key_hits[Keys.Escape] = true
    local esc_pt = { PreventExecution = false }
    p_esc(nil, esc_pt)
    key_hits[Keys.Escape] = false
    eq("U1: Escape closes panel", #screen_frame_children, 0)
    eq("U1: Escape prevents pause menu", esc_pt.PreventExecution, true)

    -- Escape while already closed leaves PreventExecution untouched.
    key_hits[Keys.Escape] = true
    local esc_pt2 = { PreventExecution = false }
    p_esc(nil, esc_pt2)
    key_hits[Keys.Escape] = false
    eq("U1: Escape while closed leaves PreventExecution false", esc_pt2.PreventExecution, false)

    -- Escape the game did not route to TogglePauseMenu (player on a periscope) closes the panel from think.
    setting_hit = true
    p_think()
    setting_hit = false
    eq("U1: panel re-opened for unrouted Escape", #screen_frame_children, 1)
    key_hits[Keys.Escape] = true
    GUI.PauseMenuOpen = true
    p_think()
    eq("U1: unrouted Escape with the pause menu open leaves the panel", #screen_frame_children, 1)
    GUI.PauseMenuOpen = false
    -- Escape that closed the pause menu: the patch saw it with the menu open, think sees the menu closed.
    GUI.PauseMenuOpen = true
    local esc_pt3 = { PreventExecution = false }
    p_esc(nil, esc_pt3)
    GUI.PauseMenuOpen = false
    p_think()
    eq("U1: Escape that closed the pause menu leaves the panel", #screen_frame_children, 1)
    eq("U1: Escape on the pause menu is not prevented", esc_pt3.PreventExecution, false)
    p_think()
    key_hits[Keys.Escape] = false
    eq("U1: unrouted Escape closes the panel", #screen_frame_children, 0)

    -- Q10: Esc that closed chat/a text box (input blocked at end of previous think) does NOT close the panel.
    setting_hit = true
    p_think()
    setting_hit = false
    eq("Q10: panel opened for chat-Escape test", #screen_frame_children, 1)
    GUI.KeyboardDispatcher.Subscriber = { _chatbox = true }
    p_think()
    -- Next frame: GameMain consumed Escape to close chat (Subscriber cleared, TogglePauseMenu not called).
    GUI.KeyboardDispatcher.Subscriber = nil
    key_hits[Keys.Escape] = true
    p_think()
    eq("Q10: Escape that closed chat leaves panel open", #screen_frame_children, 1)
    -- Next frame: input was clear at end of previous think and is clear now -> unrouted Escape closes panel.
    p_think()
    key_hits[Keys.Escape] = false
    eq("Q10: subsequent unrouted Escape closes panel", #screen_frame_children, 0)

    -- Re-open and close via Close ("X") button.
    setting_hit = true
    gui_widgets = {}
    p_think()
    setting_hit = false
    eq("U1: panel re-opened", #screen_frame_children, 1)
    local close_btns = find_buttons("X")
    eq("U1: Close (X) button rendered", #close_btns, 1)
    eq("U1: Close (X) button has Close tooltip", close_btns[1].ToolTip, "Close")
    close_btns[1].OnClicked()
    eq("U1: Close button closes panel", #screen_frame_children, 0)

    -- Re-open and close via toggle key.
    setting_hit = true
    p_think()
    eq("U1: panel opened before second toggle", #screen_frame_children, 1)
    p_think()
    setting_hit = false
    eq("U1: second toggle closes panel", #screen_frame_children, 0)

    -- Re-open and close on roundEnd.
    setting_hit = true
    p_think()
    setting_hit = false
    p_roundend()
    eq("U1: roundEnd closes panel", #screen_frame_children, 0)

    -- U7 & Q2 failure safety: GUI error logs rate-limited (once per 10 s, not session-deduplicated),
    -- closes panel, keeps first line for next open, and leaves console + gunner swap untouched.
    fail_gui_button = "simulated GUI.Button boom\nsecond line hidden"
    setting_hit = true
    clock = 30.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    p_think()
    print = real_print
    eq("U7: GUI error closes panel", #screen_frame_children, 0)
    check("U7: GUI error logs one [TurretAmmoOrders] panel error line",
        #printed == 1 and has_line(printed, "panel error (open_panel): simulated GUI.Button boom"),
        table.concat(printed, "|"))
    -- Repeat within 10 s: rate-limited (no log line).
    clock = 35.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    p_think()
    print = real_print
    eq("Q2: same panel error rate-limited within 10 s", #printed, 0)
    -- Repeat after 10 s: logs again (NOT session-deduplicated!).
    clock = 40.5
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    p_think()
    print = real_print
    eq("Q2: same panel error logs again after 10 s", #printed, 1)
    -- Fix error and open panel: footer result shows the first line of the last panel error (no second line).
    fail_gui_button = false
    clock = 41.0
    p_think()
    setting_hit = false
    eq("Q2: panel opens after error clears", #screen_frame_children, 1)
    eq("Q2/M9: footer shows first line of last panel error on next open",
        find_footer_text(), "panel error (open_panel): simulated GUI.Button boom")
    p_roundend()

    -- Console command and gunner CrewAIOperate still work normally after panel failure!
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    commands["turretammo"].fn({ "set", "1", "physicoriumammobox" })
    print = real_print
    check("U7: console set still works after GUI failure",
        has_line(printed, "set [1] Coilgun -> physicoriumammobox"), table.concat(printed, "|"))
    local g_pt = { character = p_bot_a, objective = make_operate_objective(p_bot_a), PreventExecution = false }
    clock = 50.0
    patches["turretammo.crewaioperate.before"].callback(p_coil_comp, g_pt)
    for _ = 1, 5 do hook_adds["think/turretammo.think"]() end
    clock = 50.25
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("U7: gunner CrewAIOperate swap still works after GUI failure",
        patches["turretammo.crewaioperate.before"].callback(p_coil_comp, g_pt), false)
    print = real_print

    -- U7 & Q12 reload safety: stop hook removes both patches with arguments matching Patch.
    p_stop()
    eq("U7: stop hook removes both panel patches", #removed_patches, 2)
    eq("U7: GameScreen patch removed on stop", patches["turretammo.panel.gamescreen"], nil)
    eq("U7: Escape patch removed on stop", patches["turretammo.panel.escape"], nil)
    for _, rem in ipairs(removed_patches) do
        local orig = recorded_patches[rem.identifier]
        check("Q12: RemovePatch matches Patch record for " .. tostring(rem.identifier), orig ~= nil)
        eq("Q12: RemovePatch class_name matches " .. tostring(rem.identifier), rem.class_name, orig.class_name)
        eq("Q12: RemovePatch method_name matches " .. tostring(rem.identifier), rem.method_name, orig.method_name)
        eq("Q12: RemovePatch hook_type matches " .. tostring(rem.identifier), rem.hook_type, orig.hook_type)
        local orig_pt = orig.parameter_types and table.concat(orig.parameter_types, ",") or "nil"
        local rem_pt = rem.parameter_types and table.concat(rem.parameter_types, ",") or "nil"
        eq("Q12: RemovePatch parameter_types matches " .. tostring(rem.identifier), rem_pt, orig_pt)
    end

    -- K1-K5: pause while the panel is open.
    do
        local console = { Paused = false }
        local pause_obj = { Value = true }
        local function start_pause_panel(extra)
            local stub_opts = {
                client = true, is_multiplayer = false, main_sub = main_sub, characters = { p_bot_a },
                pause_setting = pause_obj, debug_console = console,
            }
            for k, v in pairs(extra or {}) do
                stub_opts[k] = v
            end
            setup_panel_stubs(stub_opts)
            load_autorun()
            load_panel()
        end
        local function press_key()
            print = function(line) printed[#printed + 1] = tostring(line) end
            setting_hit = true
            hook_adds["think/turretammo.panel.think"]()
            setting_hit = false
        end
        local quiet_print = print
        print = function(line) printed[#printed + 1] = tostring(line) end

        start_pause_panel()
        eq("K2: nothing paused before the panel opens", console.Paused, false)
        press_key()
        eq("K2: opening the panel pauses the game", console.Paused, true)
        Game.Paused = true
        hook_adds["think/turretammo.panel.think"]()
        eq("K4: the panel stays open while paused", #screen_frame_children, 1)
        press_key()
        eq("K3: the key closes and unpauses", console.Paused, false)
        Game.Paused = false

        press_key()
        find_buttons("X")[1].OnClicked()
        eq("K3: Close unpauses", console.Paused, false)

        press_key()
        key_hits[Keys.Escape] = true
        patches["turretammo.panel.escape"].callback(nil, {})
        key_hits[Keys.Escape] = false
        eq("K3: Escape unpauses", console.Paused, false)

        press_key()
        eq("K3: paused again before round end", console.Paused, true)
        hook_adds["roundEnd/turretammo.panel.roundend"]()
        eq("K3: round end unpauses", console.Paused, false)

        press_key()
        hook_adds["stop/turretammo.panel.stop"]()
        eq("K3: Lua stop unpauses", console.Paused, false)

        start_pause_panel()
        press_key()
        TurretAmmoOrders.panel_step = function() error("scan boom") end
        for _ = 1, 10 do
            hook_adds["think/turretammo.panel.think"]()
        end
        eq("K3: a panel error closes it", #screen_frame_children, 0)
        eq("K3: a panel error unpauses", console.Paused, false)

        start_pause_panel()
        fail_gui_button = true
        press_key()
        fail_gui_button = false
        eq("K3: a failed open does not leave the game paused", console.Paused, false)

        start_pause_panel()
        console.Paused = true
        press_key()
        press_key()
        eq("K2: a pause that was already on survives the panel", console.Paused, true)
        console.Paused = false

        pause_obj.Value = false
        press_key()
        eq("K1: setting off does not pause", console.Paused, false)
        press_key()
        pause_obj.Value = true
        press_key()
        eq("K1: a changed setting counts from the next open", console.Paused, true)
        press_key()

        start_pause_panel({ debug_console = false })
        press_key()
        eq("K5: a failed pause leaves the panel open", #screen_frame_children, 1)
        check("K5: a failed pause is logged", has_line(printed, "panel error (pause)"), table.concat(printed, "|"))
        press_key()

        local throwing = setmetatable({}, { __index = function() error("value boom") end })
        start_pause_panel({ pause_setting = throwing })
        press_key()
        eq("K1: an unreadable setting leaves the panel open", #screen_frame_children, 1)
        eq("K1: an unreadable setting does not pause", console.Paused, false)
        check("K1: an unreadable setting is logged", has_line(printed, "panel error (PauseOnOpen)"),
            table.concat(printed, "|"))
        press_key()

        local stuck = setmetatable({}, {
            __index = function() return false end,
            __newindex = function(_, _, value)
                if value == false then
                    error("unpause boom")
                end
            end,
        })
        start_pause_panel({ debug_console = stuck })
        press_key()
        press_key()
        eq("K5: a failed unpause still closes the panel", #screen_frame_children, 0)
        check("K5: a failed unpause is logged", has_line(printed, "panel error (unpause)"), table.concat(printed, "|"))

        start_pause_panel()
        local saved_screen = GUI.Screen
        GUI.Screen = nil
        press_key()
        GUI.Screen = saved_screen
        eq("K2: no screen to open on, no pause", console.Paused, false)

        start_pause_panel({ pause_setting = false })
        print = function(line) printed[#printed + 1] = tostring(line) end
        check("K1: a missing setting is logged", has_line(printed, "the panel will not pause the game"),
            table.concat(printed, "|"))
        press_key()
        eq("K1: a missing setting does not pause", console.Paused, false)
        eq("L5: missing pause setting shows note in title",
            find_title_text(), "Turret Ammo Orders (no pause)")
        press_key()

        -- L4: pause_game does nothing when Character.Controlled is nil (not an error, no log line, no L5 note).
        console.Paused = false
        pause_obj.Value = true
        start_pause_panel({ controlled_character = false })
        printed = {}
        press_key()
        eq("L4: Character.Controlled nil does not pause", console.Paused, false)
        check("L4: Character.Controlled nil logs no error",
            not has_line(printed, "panel error"), table.concat(printed, "|"))
        eq("L4/L5: Character.Controlled nil shows plain title", find_title_text(), "Turret Ammo Orders")
        press_key()
        Character.Controlled = { ID = 42, Name = "Captain" }
        press_key()
        eq("L4: restoring Character.Controlled pauses on open", console.Paused, true)
        press_key()
        eq("L4: closing unpauses after controlled pause", console.Paused, false)

        -- L5: failed pause and unreadable setting show title note; loaded+off and successful pause show nothing.
        pause_obj.Value = false
        start_pause_panel()
        press_key()
        eq("L5: PauseOnOpen loaded and off shows plain title", find_title_text(), "Turret Ammo Orders")
        press_key()

        pause_obj.Value = true
        start_pause_panel()
        press_key()
        eq("L5: PauseOnOpen loaded and on (pause succeeds) shows plain title",
            find_title_text(), "Turret Ammo Orders")
        press_key()

        start_pause_panel({ debug_console = false })
        press_key()
        eq("L5: failed DebugConsole pause shows note in title",
            find_title_text(), "Turret Ammo Orders (pause failed)")
        press_key()

        local l5_throwing = setmetatable({}, { __index = function() error("l5 value boom") end })
        start_pause_panel({ pause_setting = l5_throwing })
        press_key()
        eq("L5: throwing PauseOnOpen.Value shows note in title",
            find_title_text(), "Turret Ammo Orders (pause failed)")
        press_key()

        print = quiet_print
    end

    -- Q4: Fallback to F6 when ConfigService is unavailable shows visible fallback title.
    setup_panel_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = main_sub,
        characters = { p_bot_a },
        no_config_service = true,
    })
    load_autorun()
    load_panel()
    check("U1: fallback logs F6 notice when ConfigService unavailable",
        has_line(printed, "falling back to F6"), table.concat(printed, "|"))
    key_hits[Keys.F6] = true
    drawn(hook_adds["think/turretammo.panel.think"])()
    key_hits[Keys.F6] = false
    eq("U1: fallback F6 key opens panel", #screen_frame_children, 1)
    eq("Q4/L5: fallback title shown when ConfigService unavailable",
        find_title_text(), "Turret Ammo Orders (using F6; no pause)")

    -- Q4: Runtime PanelKey.IsHit throw logs once, falls back to F6, and shows fallback title.
    setup_panel_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = main_sub,
        characters = { p_bot_a },
    })
    load_autorun()
    load_panel()
    local rt_think = drawn(hook_adds["think/turretammo.panel.think"])
    throw_is_hit = true
    key_hits[Keys.F6] = true
    clock = 10.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    rt_think()
    print = real_print
    key_hits[Keys.F6] = false
    check("Q4: throwing IsHit logs one PanelKey.IsHit error line",
        #printed == 1 and has_line(printed, "panel error (PanelKey.IsHit): simulated IsHit boom"),
        table.concat(printed, "|"))
    eq("Q4: throwing IsHit falls back to F6 and opens panel", #screen_frame_children, 1)
    eq("Q4: title shows key fallback after IsHit throws",
        find_title_text(), "Turret Ammo Orders (using F6)")
    eq("Q2/Q4/M9: footer shows PanelKey.IsHit error on open",
        find_footer_text(), "panel error (PanelKey.IsHit): simulated IsHit boom")

    -- Q6: status_data runs before list_data so a settling swap agrees between rows and footer;
    -- disabled round appends " | swap logic disabled this round" to footer result.
    local q6_loaded = make_ammo_box(941, "coilgunammobox", 80, main_sub, 10, 0)
    local q6_phys = make_ammo_box(942, "physicoriumammobox", 100, main_sub, 12, 0)
    local q6_loader = make_loader(
        943, "Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", main_sub, 10, 0, { q6_loaded }
    )
    local q6_turret = make_turret(
        944, "Coilgun", "coilgun", { "turret", "smallturret" }, main_sub, { q6_loader }
    )
    local q6_bot = make_bot("Alice", true, true)
    main_sub_items = { q6_turret, q6_loader, q6_loaded, q6_phys }
    setup_panel_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = main_sub,
        characters = { q6_bot },
    })
    load_autorun()
    local call_order = {}
    local real_q6_status = TurretAmmoOrders.status_data
    TurretAmmoOrders.status_data = function()
        call_order[#call_order + 1] = "status"
        return real_q6_status()
    end
    local orig_q6_get_tags = q6_turret.GetTags
    q6_turret.GetTags = function()
        call_order[#call_order + 1] = "read_entry"
        return orig_q6_get_tags()
    end
    load_panel()
    TurretAmmoOrders.set(1, "physicoriumammobox")
    clock = 5.0
    print = function() end
    TurretAmmoOrders.send(q6_bot.ID, 1)
    print = real_print
    -- Complete the swap right before opening the panel so status_data settles it.
    constructed_moves[#constructed_moves].IsCompleted = true
    q6_loader.ContainedItems = { q6_phys }
    q6_phys.Container = q6_loader
    call_order = {}
    setting_hit = true
    clock = 6.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    drawn(hook_adds["think/turretammo.panel.think"])()
    print = real_print
    setting_hit = false
    eq("Q6: refresh calls status_data before building turret entries",
        table.concat(call_order, ","), "status,read_entry")
    local q6_status = find_textblocks(function(w)
        return type(w.Text) == "string" and string.find(w.Text, "Ready: Physicorium", 1, true) ~= nil
    end)
    check("Q6/M8: settled swap row shows Ready instead of swapping", #q6_status == 1)
    check("Q6/M9: footer shows swap completed in same refresh",
        string.find(find_footer_text() or "", "swap completed:", 1, true) ~= nil,
        tostring(find_footer_text()))
    -- Disabled round suffix in footer.
    TurretAmmoOrders.status_data = function()
        return true, { version = "0.4.2", mode = "disabled", disabled = true,
            patches = {}, pending = {}, backoffs = {}, events = {}, event_seq = 0 }
    end
    clock = 8.0
    drawn(hook_adds["think/turretammo.panel.think"])()
    eq("Q6/M9: disabled swap logic shows footer suffix",
        find_footer_text(), "swap logic disabled this round")

    -- Q8 & Q12: duplicate bot names, selected bot surviving a 1 s rebuild, and dead selected bot fallback.
    local q8p_al = make_bot("Al", true, true)
    local q8p_alice = make_bot("Alice", true, true)
    local q8p_bob1 = make_bot("Bob", true, true)
    local q8p_bob2 = make_bot("Bob", true, true)
    local q8p_loaded = make_ammo_box(951, "coilgunammobox", 80, main_sub, 10, 0)
    local q8p_phys = make_ammo_box(952, "physicoriumammobox", 100, main_sub, 12, 0)
    local q8p_loader = make_loader(
        953, "Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", main_sub, 10, 0, { q8p_loaded }
    )
    local q8p_turret = make_turret(
        954, "Coilgun", "coilgun", { "turret", "smallturret" }, main_sub, { q8p_loader }
    )
    main_sub_items = { q8p_turret, q8p_loader, q8p_loaded, q8p_phys }
    setup_panel_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = main_sub,
        characters = { q8p_bob2, q8p_alice, q8p_bob1, q8p_al },
    })
    load_autorun()
    load_panel()
    TurretAmmoOrders.set(1, "physicoriumammobox")
    local q8_think = drawn(hook_adds["think/turretammo.panel.think"])
    setting_hit = true
    clock = 10.0
    q8_think()
    setting_hit = false
    local dds_q8 = find_dropdowns()
    eq("Q8: dropdown has 4 bots", #dds_q8[1]._items, 4)
    eq("Q8: dropdown item 3 is Bob with lower ID",
        dds_q8[1]._items[3].label .. ":" .. tostring(dds_q8[1]._items[3].data),
        "Bob:" .. tostring(q8p_bob1.ID))
    eq("Q8: dropdown item 4 is Bob (2) with higher ID",
        dds_q8[1]._items[4].label .. ":" .. tostring(dds_q8[1]._items[4].data),
        "Bob (2):" .. tostring(q8p_bob2.ID))
    -- Pick Bob (2), advance 1 s for periodic rebuild, assert selection survives and Send dispatches Bob (2).
    dds_q8[1].OnSelected(dds_q8[1], q8p_bob2.ID)
    clock = 11.5
    q8_think()
    local dds_after = find_dropdowns()
    eq("Q8/Q12: selected Bob (2) ID survives 1 s rebuild", dds_after[1].SelectedData, q8p_bob2.ID)
    eq("Q8/Q12: selected Bob (2) label survives 1 s rebuild", dds_after[1].Text, "Bob (2)")
    constructed_moves = {}
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    find_buttons("Send")[1].OnClicked()
    print = real_print
    eq("Q8: Send after 1 s rebuild dispatches second Bob",
        constructed_moves[#constructed_moves].character, q8p_bob2)
    -- Clear swap by clicking chosen tile again (M6), pick "Al", kill "Al", verify stale click refuses
    -- (never prefix-matches "Alice") and rebuild falls back to first living bot ("Alice").
    print = function() end
    find_tiles("Physicorium Coilgun Ammunition Box")[1].OnClicked()
    print = real_print
    TurretAmmoOrders.set(1, "physicoriumammobox")
    clock = 13.0
    q8_think()
    local dds_al = find_dropdowns()
    dds_al[1].OnSelected(dds_al[1], q8p_al.ID)
    q8p_al.IsDead = true
    constructed_moves = {}
    find_buttons("Send")[1].OnClicked()
    eq("Q8/Q12: clicking Send with dead Al ID creates zero moves (never prefix-matches Alice)",
        #constructed_moves, 0)
    check("Q8/Q12/M9: dead Al ID refusal shown in footer",
        string.find(find_footer_text() or "", "not_found", 1, true) ~= nil, tostring(find_footer_text()))
    local dds_dead = find_dropdowns()
    eq("Q8/Q12: dead selected bot falls back to first living bot (Alice)",
        dds_dead[1].SelectedData, q8p_alice.ID)
    eq("Q8/Q12: fallback dropdown text is Alice", dds_dead[1].Text, "Alice")

    -- Q12: empty/edge panel branches: "No ammo aboard", "No bots", and "No turrets found on main submarine."
    local empty_loader = make_loader(
        961, "Pulse Laser Loader", "pulselaserloader",
        { "pulselaserequipment", "pulselaserammosource", "turretammosource" },
        1, "pulselaserammo", main_sub, 10, 0, {}
    )
    local empty_turret = make_turret(
        962, "Pulse Laser", "pulselaser", { "turret", "smallturret" }, main_sub, { empty_loader }
    )
    main_sub_items = { empty_turret, empty_loader }
    setup_panel_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = main_sub,
        characters = {},
    })
    load_autorun()
    load_panel()
    local empty_think = drawn(hook_adds["think/turretammo.panel.think"])
    setting_hit = true
    clock = 1.0
    empty_think()
    setting_hit = false
    local no_ammo_tbs = find_textblocks(function(w) return w.Text == "No ammo aboard" end)
    eq("Q12: renders No ammo aboard when no free ammo exists", #no_ammo_tbs, 1)
    -- Give the empty turret a wanted ammo AND 1 spare box aboard (still 0 bots) so M8 offers Send with "No bots".
    local empty_pulse_box = make_ammo_box(963, "pulselaserammobox", 100, main_sub, 12, 0)
    main_sub_items = { empty_turret, empty_loader, empty_pulse_box }
    TurretAmmoOrders.set(1, "pulselaserammobox")
    clock = 3.0
    empty_think()
    local no_bot_dds = find_dropdowns()
    eq("Q12: renders No bots dropdown when zero living bots exist", no_bot_dds[1].Text, "No bots")
    eq("Q12: No bots dropdown disabled", no_bot_dds[1].ButtonEnabled, false)
    eq("Q12: No bots Send button disabled", find_buttons("Send")[1].Enabled, false)
    -- Empty submarine with zero turrets -> "No turrets found on main submarine."
    main_sub_items = {}
    clock = 5.0
    empty_think()
    local no_turrets_tbs = find_textblocks(function(w)
        return w.Text == "No turrets found on main submarine."
    end)
    eq("Q12: renders No turrets found on empty sub", #no_turrets_tbs, 1)

    -- Q12: panel registration-failure branches (stop hook, GameScreen patch, Escape patch, think/roundEnd hook).
    main_sub_items = { q8p_turret, q8p_loader, q8p_loaded, q8p_phys }
    -- Branch 1: stop hook fails.
    setup_panel_stubs({
        client = true, is_multiplayer = false, main_sub = main_sub, characters = { q8p_alice },
        fail_hook = function(ev, id) return ev == "stop" and id == "turretammo.panel.stop" end,
    })
    load_autorun()
    load_panel()
    check("Q12: stop hook failure logs panel off",
        has_line(printed, "panel off: could not register stop hook"), table.concat(printed, "|"))
    eq("Q12: stop hook failure registers no panel patches", patches["turretammo.panel.gamescreen"], nil)
    eq("Q12: stop hook failure leaves console command working", commands["turretammo"] ~= nil, true)

    -- Branch 2: GameScreen patch fails.
    setup_panel_stubs({
        client = true, is_multiplayer = false, main_sub = main_sub, characters = { q8p_alice },
        fail_patch = function(id) return id == "turretammo.panel.gamescreen" end,
    })
    load_autorun()
    load_panel()
    check("Q12: GameScreen patch failure logs panel off",
        has_line(printed, "panel off: could not patch GameScreen.AddToGUIUpdateList"),
        table.concat(printed, "|"))
    eq("Q12: GameScreen patch failure does not register panel think hook",
        hook_adds["think/turretammo.panel.think"], nil)
    eq("Q12: GameScreen patch failure leaves console command working", commands["turretammo"] ~= nil, true)

    -- Branch 3: Escape patch fails -> logs fallback notice, panel still ready and think Escape fallback works.
    setup_panel_stubs({
        client = true, is_multiplayer = false, main_sub = main_sub, characters = { q8p_alice },
        fail_patch = function(id) return id == "turretammo.panel.escape" end,
    })
    load_autorun()
    load_panel()
    check("Q12: Escape patch failure logs fallback",
        has_line(printed, "panel Escape patch unavailable"), table.concat(printed, "|"))
    check("Q12: Escape patch failure still reaches panel ready",
        has_line(printed, "panel ready"), table.concat(printed, "|"))
    setting_hit = true
    drawn(hook_adds["think/turretammo.panel.think"])()
    setting_hit = false
    eq("Q12: panel still opens without Escape patch", #screen_frame_children, 1)
    key_hits[Keys.Escape] = true
    drawn(hook_adds["think/turretammo.panel.think"])()
    key_hits[Keys.Escape] = false
    eq("Q12: think Escape fallback closes panel without Escape patch", #screen_frame_children, 0)
    check("Q12: the log says what Escape does without the patch",
        has_line(printed, "Escape closes the panel but also opens the pause menu"), table.concat(printed, "|"))
    local q12_think = hook_adds["think/turretammo.panel.think"]
    local function q12_press_escape()
        key_hits[Keys.Escape] = true
        drawn(q12_think)()
        key_hits[Keys.Escape] = false
    end
    setting_hit = true
    drawn(q12_think)()
    setting_hit = false
    GUI.PauseMenuOpen = true
    q12_press_escape()
    eq("Q12: without the patch Escape closes the panel under the pause menu it opened", #screen_frame_children, 0)
    GUI.PauseMenuOpen = false
    setting_hit = true
    drawn(q12_think)()
    setting_hit = false
    GUI.PauseMenuOpen = true
    drawn(q12_think)()
    q12_press_escape()
    eq("Q12: Escape on a pause menu that was already open leaves the panel", #screen_frame_children, 1)
    GUI.PauseMenuOpen = false

    -- A build error right after the frame is on screen, or a failing clean-up, leaves nothing behind.
    setup_panel_stubs({ client = true, is_multiplayer = false, main_sub = main_sub, characters = { q8p_alice } })
    load_autorun()
    load_panel()
    local q12_frame_ctor = GUI.Frame
    local q12_first
    GUI.Frame = function(...)
        if q12_first ~= nil then error("border boom") end
        q12_first = q12_frame_ctor(...)
        return q12_first
    end
    setting_hit = true
    q12_think = hook_adds["think/turretammo.panel.think"]
    print = function(line) printed[#printed + 1] = tostring(line) end
    q12_think()
    print = real_print
    setting_hit = false
    GUI.Frame = q12_frame_ctor
    check("Q12: the border error is logged", has_line(printed, "border boom"), table.concat(printed, "|"))
    eq("Q12: an early build error leaves no box on screen", #screen_frame_children, 0)
    setting_hit = true
    drawn(q12_think)()
    eq("Q12: the panel opens again after it", #screen_frame_children, 1)
    local q12_open = screen_frame_children[1]
    q12_open.ClearChildren = function() error("clear boom") end
    drawn(q12_think)()
    setting_hit = false
    eq("Q12: a failing clean-up still takes the panel off the screen", #screen_frame_children, 0)

    -- Branch 4: think/roundEnd hook registration fails -> calls on_stop and removes both panel patches.
    setup_panel_stubs({
        client = true, is_multiplayer = false, main_sub = main_sub, characters = { q8p_alice },
        fail_hook = function(ev, id) return ev == "think" and id == "turretammo.panel.think" end,
    })
    load_autorun()
    load_panel()
    check("Q12: hook failure logs panel off",
        has_line(printed, "panel off: could not register hooks"), table.concat(printed, "|"))
    eq("Q12: hook failure removes both panel patches via on_stop", #removed_patches, 2)
    eq("Q12: hook failure leaves console command working", commands["turretammo"] ~= nil, true)

    -- Q12: loading the panel script twice (simulating reload) replaces hooks cleanly with no duplicate frames.
    setup_panel_stubs({
        client = true, is_multiplayer = false, main_sub = main_sub, characters = { q8p_alice },
    })
    load_autorun()
    load_panel()
    setting_hit = true
    drawn(hook_adds["think/turretammo.panel.think"])()
    setting_hit = false
    eq("Q12: panel open before reload", #screen_frame_children, 1)
    hook_adds["stop/turretammo.panel.stop"]()
    eq("Q12: stop closes frame before second load", #screen_frame_children, 0)
    -- Re-provide the package iterator since the first load consumed the one-shot closure.
    local reload_pkgs = { { Name = "Turret Ammo Orders" } }
    local reload_idx = 0
    ContentPackageManager.EnabledPackages.All = function()
        reload_idx = reload_idx + 1
        return reload_pkgs[reload_idx]
    end
    load_panel()
    check("Q12: second panel load succeeds", has_line(printed, "panel ready"), table.concat(printed, "|"))
    setting_hit = true
    drawn(hook_adds["think/turretammo.panel.think"])()
    setting_hit = false
    eq("Q12: second panel load opens exactly one frame", #screen_frame_children, 1)

    -- Railgun mode button in panel GUI: Coilgun has none, Railguns toggle Fill <-> Load one in place with 0 GetItems,
    -- and header "Change: all of this type" updates every Railgun row in place.
    do
        local m_bot = make_bot("Mina", true, true)
        local m_coil_box = make_ammo_box(951, "coilgunammobox", 100, main_sub, 10, 0)
        local m_coil_loader = make_loader(
            952, "Coilgun Loader", "coilgunloader",
            { "coilgunequipment", "coilgunammosource", "turretammosource" },
            1, "coilgunammo", main_sub, 10, 0, { m_coil_box }
        )
        local m_coil_turret = make_turret(
            953, "Coilgun", "coilgun", { "turret", "smallturret" }, main_sub, { m_coil_loader }
        )
        local m_sh1 = make_ammo_box(954, "nuclearshell", 100, main_sub, 20, 0)
        local m_sh2 = make_ammo_box(955, "nuclearshell", 100, main_sub, 22, 0)
        local m_rg1_loader = make_loader(
            956, "Railgun Loader", "railgunloadersmall",
            { "railgunequipment", "railgunammosource", "turretammosource" },
            6, "railgunammo", main_sub, 20, 0, { m_sh1 }
        )
        local m_rg1_turret = make_turret(
            957, "Railgun", "railgun", { "turret", "largeturret" }, main_sub, { m_rg1_loader }
        )
        local m_rg2_loader = make_loader(
            958, "Railgun Loader", "railgunloadersmall",
            { "railgunequipment", "railgunammosource", "turretammosource" },
            6, "railgunammo", main_sub, 24, 0, {}
        )
        local m_rg2_turret = make_turret(
            959, "Railgun", "railgun", { "turret", "largeturret" }, main_sub, { m_rg2_loader }
        )
        main_sub_items = {
            m_coil_turret, m_coil_loader, m_coil_box,
            m_rg1_turret, m_rg1_loader, m_sh1, m_sh2,
            m_rg2_turret, m_rg2_loader,
        }
        setup_panel_stubs({ client = true, is_multiplayer = false, main_sub = main_sub, characters = { m_bot } })
        load_autorun()
        load_panel()
        TurretAmmoOrders.set(2, "nuclearshell")
        setting_hit = true
        drawn(hook_adds["think/turretammo.panel.think"])()
        setting_hit = false
        for _ = 1, 6 do
            clock = clock + 0.05
            hook_adds["think/turretammo.think"]()
            hook_adds["think/turretammo.panel.think"]()
        end
        local fill_btns = find_buttons("Mode: Fill")
        eq("panel mode: 2 Railgun rows have Mode: Fill (Coilgun has none)", #fill_btns, 2)
        check("panel mode: button tooltip explains Fill and Load one",
            type(fill_btns[1].ToolTip) == "string"
                and string.find(fill_btns[1].ToolTip, "Fill", 1, true) ~= nil
                and string.find(fill_btns[1].ToolTip, "Load one", 1, true) ~= nil)
        local scans = 0
        local real_get = main_sub.GetItems
        main_sub.GetItems = function(...) scans = scans + 1; return real_get(...) end
        -- Single-turret click toggles Railgun 1 to Load one in place with 0 GetItems.
        fill_btns[1].OnClicked()
        eq("panel mode: single click did 0 GetItems", scans, 0)
        eq("panel mode: Railgun 1 updated in place to Mode: Load one", #find_buttons("Mode: Load one"), 1)
        eq("panel mode: Railgun 2 stayed Mode: Fill", #find_buttons("Mode: Fill"), 1)
        eq("panel mode: Railgun 1 tag set, Railgun 2 untouched",
            tostring(m_rg1_turret.HasTag("ammoload:one")) .. tostring(m_rg2_turret.HasTag("ammoload:one")),
            "truefalse")
        -- Switch header scope to "Change: all of this type" and click Railgun 1 -> sets BOTH Railguns to Fill.
        local scope_btns = find_buttons("Change: this turret")
        eq("panel mode: scope button found", #scope_btns, 1)
        scope_btns[1].OnClicked()
        eq("panel mode: scope switched to all of this type", #find_buttons("Change: all of this type"), 1)
        find_buttons("Mode: Load one")[1].OnClicked()
        eq("panel mode: type-mode click did 0 GetItems", scans, 0)
        eq("panel mode: both Railgun rows updated in place to Mode: Fill", #find_buttons("Mode: Fill"), 2)
        eq("panel mode: ammoload:one cleared on both Railguns",
            tostring(m_rg1_turret.HasTag("ammoload:one")) .. tostring(m_rg2_turret.HasTag("ammoload:one")),
            "falsefalse")
        -- Click again in type-mode -> both Railguns become Load one (clicked row now, peer on next think, 0 GetItems).
        find_buttons("Mode: Fill")[1].OnClicked()
        hook_adds["think/turretammo.panel.think"]()
        eq("panel mode: second type-mode click did 0 GetItems", scans, 0)
        eq("panel mode: second type-mode click sets both to Mode: Load one", #find_buttons("Mode: Load one"), 2)
        eq("panel mode: ammoload:one set on both Railguns",
            tostring(m_rg1_turret.HasTag("ammoload:one")) .. tostring(m_rg2_turret.HasTag("ammoload:one")),
            "truetrue")
        main_sub.GetItems = real_get
        hook_adds["stop/turretammo.panel.stop"]()
    end
end)()

-- Part 6: Slice 3a flicker fix (rules F1-F7, 3,000-item / 15-turret sub) ----------------------

;(function()
    local globals_before_scan = global_names()
    local scan = require("TurretAmmoOrders.scan")
    local panel_model = require("TurretAmmoOrders.panel_model")
    eq("scan module leaks no globals", new_globals(globals_before_scan), "")

    -- 0-based C# List<Item> mock helper (errors on out-of-range read or pairs()).
    local function make_clr_list(lua_items, on_get)
        local n = #lua_items
        local store = {}
        for i = 1, n do
            store[i - 1] = lua_items[i]
        end
        return setmetatable({ Count = n }, {
            __index = function(_, key)
                if type(key) == "number" then
                    if key < 0 or key >= n then
                        error("C# List index out of range: " .. tostring(key), 2)
                    end
                    if on_get ~= nil then
                        on_get(key)
                    end
                    return store[key]
                end
                return nil
            end,
            __pairs = function()
                error("pairs() must never be called on a C# List", 2)
            end,
        })
    end

    -- Pure scan.wrap_snapshot / snapshot_get checks on 0-based C# list and 1-based Lua table.
    local snap0 = scan.wrap_snapshot(make_clr_list({ "a", "b", "c" }))
    eq("F3: wrap_snapshot 0-based count", snap0.count, 3)
    eq("F3: wrap_snapshot 0-based flag", snap0.zero_based, true)
    eq("F3: snapshot_get 0-based first", scan.snapshot_get(snap0, 1), "a")
    eq("F3: snapshot_get 0-based last", scan.snapshot_get(snap0, 3), "c")

    local snap1 = scan.wrap_snapshot({ "x", "y" })
    eq("F3: wrap_snapshot 1-based count", snap1.count, 2)
    eq("F3: wrap_snapshot 1-based flag", snap1.zero_based, false)
    eq("F3: snapshot_get 1-based first", scan.snapshot_get(snap1, 1), "x")

    -- Pure panel_model structure comparison (F1/M10).
    local base_row = {
        index = 1, turret_id = 101, show_tiles = true, is_multi_slot = false, show_send = true,
        display_name = "Coilgun",
        crew_text = "Unmanned",
        status_text = "No choice: bots reload as usual",
        status_color = "grey",
        tiles = {
            { identifier = "coilgunammobox", count_text = "x2", is_chosen = false },
            { identifier = "physicoriumammobox", count_text = "x1", is_chosen = false },
        },
        send_bots = { { id = 10, label = "Alice" }, { id = 20, label = "Bob" } },
    }
    local same_struct_row = {
        index = 1, turret_id = 101, show_tiles = true, is_multi_slot = false, show_send = true,
        display_name = "Coilgun",
        crew_text = "Alice",
        status_text = "Alice is swapping to Physicorium Coilgun Ammunition Box",
        status_color = "orange",
        tiles = {
            { identifier = "coilgunammobox", count_text = "x5", is_chosen = false },
            { identifier = "physicoriumammobox", count_text = "x3", is_chosen = true },
        },
        send_bots = { { id = 10, label = "Alice" }, { id = 20, label = "Bob" } },
    }
    eq("F1/M10: same structure ignores count/condition/choice/crew/status",
        panel_model.is_same_row_structure(base_row, same_struct_row), true)
    local diff_ammo_row = {
        index = 1, turret_id = 101, show_tiles = true, is_multi_slot = false, show_send = true,
        tiles = {
            { identifier = "coilgunammobox", count_text = "x2", is_chosen = false },
        },
        send_bots = base_row.send_bots,
    }
    eq("F1/M10: different tile identifiers changes structure",
        panel_model.is_same_row_structure(base_row, diff_ammo_row), false)
    local diff_bot_label_row = {
        index = 1, turret_id = 101, show_tiles = true, is_multi_slot = false, show_send = true,
        tiles = base_row.tiles,
        send_bots = { { id = 10, label = "Alice" }, { id = 20, label = "Bob (2)" } },
    }
    eq("F1/M10: different send-bot label changes structure",
        panel_model.is_same_row_structure(base_row, diff_bot_label_row), false)

    -- N2: is_same_turret_list checks count, turret IDs, and order only (ignoring tiles, Send, bots, multi-slot).
    do
        local row_a1 = {
            index = 1, turret_id = 101, show_tiles = true, is_multi_slot = false, show_send = false, tiles = {},
        }
        local row_a2 = {
            index = 2, turret_id = 102, show_tiles = true, is_multi_slot = false, show_send = true, tiles = {},
        }
        local row_a1_changed = {
            index = 3, turret_id = 101, show_tiles = false, is_multi_slot = true, show_send = true,
            tiles = { { identifier = "coilgunammobox" } },
        }
        eq("N2: is_same_turret_list true when ids and order match despite structural diffs",
            panel_model.is_same_turret_list({ row_a1, row_a2 }, { row_a1_changed, row_a2 }), true)
        eq("N2: is_same_turret_list false when order changes",
            panel_model.is_same_turret_list({ row_a1, row_a2 }, { row_a2, row_a1 }), false)
        eq("N2: is_same_turret_list false when count changes",
            panel_model.is_same_turret_list({ row_a1, row_a2 }, { row_a1 }), false)
        eq("N2: is_same_turret_list false when turret_id differs",
            panel_model.is_same_turret_list({ row_a1 }, { { index = 1, turret_id = 999 } }), false)
        eq("N2: is_same_turret_list nil turret_id compares index",
            panel_model.is_same_turret_list({ { index = 1 } }, { { index = 1 } }), true)
        eq("N2: is_same_turret_list nil turret_id rejects changed index",
            panel_model.is_same_turret_list({ { index = 1 } }, { { index = 2 } }), false)
        eq("N2: is_same_turret_list false on non-table",
            panel_model.is_same_turret_list(nil, { row_a1 }), false)
    end

    -- Real 3,000-item / 15-turret submarine fixture (Data Precondition):
    -- 15 turrets: two sharing one loader, one multi-slot (railgun cap 6), one without a loader (hardpoint),
    -- >= 5 real ammo types, and ~2,940 non-ammo items in a 0-based C# List<Item> snapshot.
    local fake_now = 0.0
    local step_clock_per_item = 0.00005 -- 50 us per item (3,000 items = 150 ms total without budgeting)
    local fake_clock_enabled = false
    local function fake_clock()
        return fake_now
    end

    -- 1-based tracked Lua table mock matching LuaCs Submarine.GetItems(false) (H6).
    local function make_tracked_lua_list(lua_items, on_get)
        local n = #lua_items
        return setmetatable({}, {
            __len = function()
                return n
            end,
            __index = function(_, key)
                if type(key) == "number" and key >= 1 and key <= n then
                    if on_get ~= nil then
                        on_get(key)
                    end
                    return lua_items[key]
                end
                return nil
            end,
            __ipairs = function()
                local i = 0
                return function()
                    i = i + 1
                    if i <= n then
                        if on_get ~= nil then
                            on_get(i)
                        end
                        return i, lua_items[i]
                    end
                    return nil
                end
            end,
            __pairs = function()
                error("pairs() must never be called on GetItems list", 2)
            end,
        })
    end

    local sub_3k_get_items_calls = 0
    local sub_3k_raw_items = {}
    local sub_3k = { ID = 3001 }
    sub_3k.GetItems = function()
        sub_3k_get_items_calls = sub_3k_get_items_calls + 1
        return make_tracked_lua_list(sub_3k_raw_items, function()
            if fake_clock_enabled then
                fake_now = fake_now + step_clock_per_item
            end
        end)
    end

    local sub_other_items = {}
    local sub_other = {
        ID = 3002,
        GetItems = function()
            return make_tracked_lua_list(sub_other_items)
        end,
    }

    local bot_alice = make_bot("Alice", true, true)
    local bot_bob = make_bot("Bob", true, true)
    local bot_carl = make_bot("Carl", true, true)

    local loader_can_calls = {}
    local function instrument_loader(loader_item, container)
        local lid = loader_item.ID
        local orig = container.CanBeContained
        container.CanBeContained = function(item_or_prefab)
            loader_can_calls[lid] = (loader_can_calls[lid] or 0) + 1
            return orig(item_or_prefab)
        end
    end

    local step_clock_find_loader = 0.0002 -- 200 us per HasTag in find_loader/collect_turret_loader_ids
    local step_clock_build_entry = 0.0004 -- 400 us per GetTags in build_turret_entry
    local turret_get_comp_calls = 0
    local function wrap_turret_comp_counter(item)
        local orig = item.GetComponentString
        item.GetComponentString = function(name)
            if name == "Turret" then
                turret_get_comp_calls = turret_get_comp_calls + 1
            end
            return orig(name)
        end
        local orig_has_tag = item.HasTag
        item.HasTag = function(tag)
            if fake_clock_enabled then
                fake_now = fake_now + step_clock_find_loader
            end
            return orig_has_tag(tag)
        end
        local orig_get_tags = item.GetTags
        item.GetTags = function()
            if fake_clock_enabled then
                fake_now = fake_now + step_clock_build_entry
            end
            return orig_get_tags()
        end
    end

    local item_seq = 5000
    local function next_id()
        item_seq = item_seq + 1
        return item_seq
    end

    local all_items = {}
    local all_count = 0
    local single_slot_loaded_boxes = {}
    local function push_item(it)
        all_count = all_count + 1
        all_items[all_count] = it
    end

    -- Turrets 1 & 2: two Coilguns sharing ONE Coilgun Loader (cap 1).
    local shared_loaded = make_ammo_box(next_id(), "coilgunammobox", 80, sub_3k, 10, 0)
    shared_loaded.ConditionPercentage = 80
    single_slot_loaded_boxes[#single_slot_loaded_boxes + 1] = shared_loaded
    local shared_loader, shared_cont = make_loader(
        next_id(), "Shared Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" },
        1, "coilgunammo", sub_3k, 10, 0, { shared_loaded }
    )
    instrument_loader(shared_loader, shared_cont)
    local t1_shared_a, t1_comp = make_turret(
        next_id(), "Coilgun Shared A", "coilgun", { "turret", "smallturret" }, sub_3k, { shared_loader }
    )
    t1_comp.User = bot_alice -- bot-manned so choice change keeps show_send=false (same structure!)
    wrap_turret_comp_counter(t1_shared_a)
    local t2_shared_b, _ = make_turret(
        next_id(), "Coilgun Shared B", "coilgun", { "turret", "smallturret" }, sub_3k, { shared_loader }
    )
    wrap_turret_comp_counter(t2_shared_b)
    push_item(shared_loader)
    push_item(shared_loaded)
    push_item(t1_shared_a)
    push_item(t2_shared_b)

    -- Turrets 3..6: four single-slot Coilguns (Turret 3 starts unmanned with a wanted tag -> Send visible).
    local t3_state = { loaded = nil, turret = nil, loader = nil }
    local t4_turret = nil
    local t4_loader = nil
    for i = 3, 6 do
        local loaded = make_ammo_box(next_id(), "coilgunammobox", 80, sub_3k, 10 * i, 0)
        loaded.ConditionPercentage = 80
        single_slot_loaded_boxes[#single_slot_loaded_boxes + 1] = loaded
        local ldr, cont = make_loader(
            next_id(), "Coilgun Loader " .. tostring(i), "coilgunloader",
            { "coilgunequipment", "coilgunammosource", "turretammosource" },
            1, "coilgunammo", sub_3k, 10 * i, 0, { loaded }
        )
        instrument_loader(ldr, cont)
        local tur = make_turret(
            next_id(), "Coilgun " .. tostring(i), "coilgun", { "turret", "smallturret" }, sub_3k, { ldr }
        )
        wrap_turret_comp_counter(tur)
        if i == 3 then
            t3_state.loaded = loaded
            t3_state.turret = tur
            t3_state.loader = ldr
            t3_state.turret.AddTag("ammowant:physicoriumammobox")
        elseif i == 4 then
            t4_turret = tur
            t4_loader = ldr
        end
        push_item(ldr)
        push_item(loaded)
        push_item(tur)
    end

    -- Turrets 7..9: three single-slot Chainguns.
    for i = 7, 9 do
        local loaded = make_ammo_box(next_id(), "chaingunammobox", 90, sub_3k, 10 * i, 0)
        loaded.ConditionPercentage = 90
        single_slot_loaded_boxes[#single_slot_loaded_boxes + 1] = loaded
        local ldr, cont = make_loader(
            next_id(), "Chaingun Loader " .. tostring(i), "chaingunloader",
            { "chaingunequipment", "chaingunammosource", "turretammosource" },
            1, "chaingunammo", sub_3k, 10 * i, 0, { loaded }
        )
        instrument_loader(ldr, cont)
        local tur = make_turret(
            next_id(), "Chaingun " .. tostring(i), "chaingun", { "turret", "smallturret" }, sub_3k, { ldr }
        )
        wrap_turret_comp_counter(tur)
        push_item(ldr)
        push_item(loaded)
        push_item(tur)
    end

    -- Turrets 10..11: two single-slot Flak Cannons.
    for i = 10, 11 do
        local loaded = make_ammo_box(next_id(), "flakcannonammobox", 75, sub_3k, 10 * i, 0)
        loaded.ConditionPercentage = 75
        single_slot_loaded_boxes[#single_slot_loaded_boxes + 1] = loaded
        local ldr, cont = make_loader(
            next_id(), "Flak Loader " .. tostring(i), "flakcannonloader",
            { "flakcannonequipment", "flakcannonammosource", "turretammosource" },
            1, "flakcannonammo", sub_3k, 10 * i, 0, { loaded }
        )
        instrument_loader(ldr, cont)
        local tur = make_turret(
            next_id(), "Flak Cannon " .. tostring(i), "flakcannon", { "turret", "largeturret" }, sub_3k, { ldr }
        )
        wrap_turret_comp_counter(tur)
        push_item(ldr)
        push_item(loaded)
        push_item(tur)
    end

    -- Turrets 12..13: two single-slot Pulse Lasers.
    for i = 12, 13 do
        local loaded = make_ammo_box(next_id(), "pulselaserammobox", 65, sub_3k, 10 * i, 0)
        loaded.ConditionPercentage = 65
        single_slot_loaded_boxes[#single_slot_loaded_boxes + 1] = loaded
        local ldr, cont = make_loader(
            next_id(), "Pulse Laser Loader " .. tostring(i), "pulselaserloader",
            { "pulselaserequipment", "pulselaserammosource", "turretammosource" },
            1, "pulselaserammo", sub_3k, 10 * i, 0, { loaded }
        )
        instrument_loader(ldr, cont)
        local tur = make_turret(
            next_id(), "Pulse Laser " .. tostring(i), "pulselaser", { "turret", "smallturret" }, sub_3k, { ldr }
        )
        wrap_turret_comp_counter(tur)
        push_item(ldr)
        push_item(loaded)
        push_item(tur)
    end

    -- Turret 14: multi-slot Railgun (cap 6).
    local rail_loaded = make_ammo_box(next_id(), "railgunshell", 100, sub_3k, 140, 0)
    local rail_ldr, rail_cont = make_loader(
        next_id(), "Railgun Loader", "railgunloadersmall",
        { "railgunequipment", "railgunammosource", "turretammosource" },
        6, "railgunammo", sub_3k, 140, 0, { rail_loaded }
    )
    instrument_loader(rail_ldr, rail_cont)
    local t14_rail = make_turret(
        next_id(), "Railgun", "railgun", { "turret", "largeturret" }, sub_3k, { rail_ldr }
    )
    wrap_turret_comp_counter(t14_rail)
    push_item(rail_ldr)
    push_item(rail_loaded)
    push_item(t14_rail)

    -- Turret 15: Hardpoint with NO loader.
    local t15_hardpoint = make_turret(
        next_id(), "Hardpoint", "turrethardpoint", { "turret", "hardpoint" }, sub_3k, {}
    )
    wrap_turret_comp_counter(t15_hardpoint)
    push_item(t15_hardpoint)

    -- Free ammo boxes aboard (>= 5 real ammo types: 7 distinct identifiers in 8 boxes).
    push_item(make_ammo_box(next_id(), "physicoriumammobox", 100, sub_3k, 15, 0))
    push_item(make_ammo_box(next_id(), "physicoriumammobox", 90, sub_3k, 25, 0))
    push_item(make_ammo_box(next_id(), "coilgunammoboxpiercing", 100, sub_3k, 20, 0))
    push_item(make_ammo_box(next_id(), "coilgunammobox", 0, sub_3k, 21, 0)) -- Condition 0, excluded
    push_item(make_ammo_box(next_id(), "chaingunammoboxshredder", 100, sub_3k, 30, 0))
    push_item(make_ammo_box(next_id(), "flakcannonammoboxexplosive", 100, sub_3k, 40, 0))
    push_item(make_ammo_box(next_id(), "pulselaserammobox_emp", 100, sub_3k, 50, 0))
    push_item(make_ammo_box(next_id(), "nuclearshell", 100, sub_3k, 60, 0))

    -- Instrumented non-ammo proxy items (F4: track every field read on non-ammo items).
    local non_ammo_reads = {}
    local non_ammo_prefabs = {}
    local non_ammo_names = {
        "wire", "steelcabinet", "lamp", "bandage", "wrench",
        "oxygentank", "divingmask", "junctionbox", "door", "pump",
    }
    for _, pid in ipairs(non_ammo_names) do
        non_ammo_prefabs[pid] = make_prefab(pid, { "smallitem" }, pid)
    end
    local function make_tracked_non_ammo(id_num, pid)
        local raw = make_item({
            id = id_num,
            name = pid,
            prefab_id = pid,
            prefab = non_ammo_prefabs[pid],
            tags = { "smallitem" },
            submarine = sub_3k,
        })
        return setmetatable({}, {
            __index = function(_, key)
                non_ammo_reads[key] = (non_ammo_reads[key] or 0) + 1
                return raw[key]
            end,
        })
    end

    -- Fill to exactly 3,000 items (first 20 non-ammo items are tracked proxies covering all 10 non-ammo types twice).
    local tracked_proxies = 0
    while all_count < 3000 do
        local pid = non_ammo_names[(all_count % #non_ammo_names) + 1]
        if tracked_proxies < 20 then
            tracked_proxies = tracked_proxies + 1
            push_item(make_tracked_non_ammo(next_id(), pid))
        else
            push_item(make_item({
                id = next_id(),
                name = pid,
                prefab_id = pid,
                prefab = non_ammo_prefabs[pid],
                tags = { "smallitem" },
                submarine = sub_3k,
            }))
        end
    end
    eq("Data precondition: 3,000 items on sub", all_count, 3000)
    sub_3k_raw_items = all_items

    -- Set up instrumented GUI stubs tracking widget creation, ClearChildren, property writes, and Recalculate order.
    local event_seq = 0
    local widgets_created = 0
    local clear_children_calls = 0
    local content_clear_calls = 0
    local cleared_widgets = {}
    local prop_writes = {}
    local created_layout_groups = {}
    local screen_children_f = {}
    local key_hits_f = {}
    local setting_hit_f = false

    local function next_seq()
        event_seq = event_seq + 1
        return event_seq
    end

    local TRACKED_WRITE_KEYS = {
        Text = true, Selected = true, Enabled = true, ButtonEnabled = true, BarScroll = true,
        ToolTip = true, Visible = true, RelativeSize = true, Color = true, HoverColor = true,
        SelectedColor = true, PressedColor = true, DisabledColor = true, TextColor = true,
    }

    local function make_tracked_widget(kind, rt, initial)
        widgets_created = widgets_created + 1
        local w = make_strict_widget(kind, rt, initial, {
            on_write = function(_, key)
                if TRACKED_WRITE_KEYS[key] then
                    prop_writes[key] = (prop_writes[key] or 0) + 1
                end
            end,
            on_child_added = function(p)
                if p._kind == "LayoutGroup" then
                    p._last_child_seq = next_seq()
                end
            end,
            on_clear_children = function(w)
                clear_children_calls = clear_children_calls + 1
                if w ~= nil and w._kind == "ListBoxContent" then
                    content_clear_calls = content_clear_calls + 1
                end
                if w ~= nil then
                    cleared_widgets[w] = (cleared_widgets[w] or 0) + 1
                end
            end,
            on_recalculate = function(backing)
                backing._recalc_count = (backing._recalc_count or 0) + 1
                backing._recalc_seq = next_seq()
            end,
            on_created = function(_, backing)
                if kind == "LayoutGroup" then
                    backing._last_child_seq = 0
                    backing._recalc_count = 0
                    backing._recalc_seq = 0
                    created_layout_groups[#created_layout_groups + 1] = backing
                end
            end,
        })
        return w
    end

    local function reset_gui_metrics()
        widgets_created = 0
        clear_children_calls = 0
        content_clear_calls = 0
        cleared_widgets = {}
        prop_writes = {}
        created_layout_groups = {}
    end

    local function sum_prop_writes()
        local total = 0
        for _, n in pairs(prop_writes) do
            total = total + n
        end
        return total
    end

    setup_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = sub_3k,
        characters = { bot_alice, bot_bob, bot_carl },
    })
    Hook.Patch = function(identifier, class_name, method_name, a4, a5, a6)
        local param_types, callback, hook_type
        if type(a4) == "function" then
            param_types, callback, hook_type = nil, a4, a5
        else
            param_types, callback, hook_type = a4, a5, a6
        end
        patches[identifier] = {
            identifier = identifier, class_name = class_name, method_name = method_name,
            parameter_types = param_types, callback = callback, hook_type = hook_type,
        }
    end
    Hook.RemovePatch = function(identifier)
        patches[identifier] = nil
    end
    Vector2 = make_strict_vector2
    Color = make_strict_color
    Keys = { F6 = "F6", Escape = "Escape" }
    PlayerInput = { KeyHit = function(key) return key_hits_f[key] == true end }
    local screen_frame_f = {
        Children = screen_children_f,
        RemoveChild = function(child)
            for i = #screen_children_f, 1, -1 do
                if screen_children_f[i] == child then
                    table.remove(screen_children_f, i)
                end
            end
        end,
    }
    screen_frame_f.RectTransform = { _owner = screen_frame_f }
    local active_list_box = nil
    GUI = {
        Anchor = make_strict_enum("Anchor", {
            "TopLeft", "TopCenter", "TopRight",
            "CenterLeft", "Center", "CenterRight",
            "BottomLeft", "BottomCenter", "BottomRight",
        }),
        Alignment = make_strict_enum("Alignment", {
            "TopLeft", "TopCenter", "TopRight",
            "CenterLeft", "Center", "CenterRight",
            "BottomLeft", "BottomCenter", "BottomRight",
        }),
        Style = { Font = "Font", SubHeadingFont = "SubHeadingFont", SmallFont = "SmallFont" },
        KeyboardDispatcher = { Subscriber = nil },
        InputBlockingMenuOpen = false,
        PauseMenuOpen = false,
        SettingsMenuOpen = false,
        Screen = { Selected = { Frame = screen_frame_f } },
        RectTransform = function(size, parent_rt, anchor)
            return make_strict_rt(size, parent_rt, anchor)
        end,
        Frame = function(rt, style, color)
            return make_tracked_widget("Frame", rt, { _style = style, Color = color })
        end,
        LayoutGroup = function(rt, is_horizontal, child_anchor)
            return make_tracked_widget("LayoutGroup", rt, {
                _horizontal = is_horizontal, _child_anchor = child_anchor,
            })
        end,
        TextBlock = function(rt, text, color, font, align, wrap, style)
            local tb
            tb = make_tracked_widget("TextBlock", rt, {
                Text = text, TextColor = color, HoverTextColor = color, SelectedTextColor = color,
                DisabledTextColor = color, _color = color, _font = font, _align = align,
                _wrap = wrap, _style = style, OverflowClip = false, Shadow = false,
            })
            tb.OverrideTextColor = function(c)
                tb.TextColor = c
                tb.HoverTextColor = c
                tb.SelectedTextColor = c
                tb.DisabledTextColor = c
            end
            return tb
        end,
        Image = function(rt, sprite, scale_to_fit)
            return make_tracked_widget("Image", rt, {
                Sprite = sprite, _scale_to_fit = scale_to_fit, LoadAsynchronously = false,
            })
        end,
        Button = function(rt, text, align, style, color)
            local btn_frame = make_tracked_widget("Frame", nil, { _style = style, Color = color, CanBeFocused = false })
            local btn_tb
            btn_tb = make_tracked_widget("TextBlock", nil, {
                Text = text, Wrap = false, OverflowClip = false, CanBeFocused = false,
            })
            btn_tb.OverrideTextColor = function(c)
                btn_tb.TextColor = c
                btn_tb.HoverTextColor = c
                btn_tb.SelectedTextColor = c
                btn_tb.DisabledTextColor = c
            end
            return make_tracked_widget("Button", rt, {
                Text = text, TextBlock = btn_tb, Frame = btn_frame, Color = color,
                _align = align, _style = style, Selected = false, Enabled = true,
            })
        end,
        ListBox = function(rt)
            local content = make_tracked_widget("ListBoxContent", nil, {})
            local lb = make_tracked_widget("ListBox", rt, {
                Content = content,
                BarScroll = 0,
                Spacing = 0,
                RecalculateChildren = function() end,
                UpdateScrollBarSize = function() end,
            })
            active_list_box = lb
            return lb
        end,
        DropDown = function(rt, text, elem_count)
            local dd = make_tracked_widget("DropDown", rt, {
                Text = text, _elem_count = elem_count, _items = {},
                SelectedData = nil, Dropped = false, ButtonEnabled = true,
            })
            dd.AddItem = function(label, data)
                dd._items[#dd._items + 1] = { label = label, data = data }
            end
            dd.Select = function(zero_idx)
                prop_writes["Select"] = (prop_writes["Select"] or 0) + 1
                local item = dd._items[zero_idx + 1]
                if item ~= nil then
                    dd.SelectedData = item.data
                    dd.Text = item.label
                end
            end
            return dd
        end,
    }
    SettingControl = { _type = "SettingControl" }
    local f_pkgs = { { Name = "Turret Ammo Orders" } }
    local f_pkg_i = 0
    ContentPackageManager = {
        EnabledPackages = {
            All = function()
                f_pkg_i = f_pkg_i + 1
                return f_pkgs[f_pkg_i]
            end,
        },
    }
    ConfigService = {
        TryGetConfig = function()
            return true, { IsHit = function() return setting_hit_f == true end }
        end,
    }

    local function find_in_f(node, pred, out)
        if node == nil then return end
        if pred(node) then out[#out + 1] = node end
        if node._kind == "ListBox" and node.Content ~= nil then find_in_f(node.Content, pred, out) end
        for _, child in ipairs(node.Children or {}) do
            find_in_f(child, pred, out)
        end
    end
    local function find_f_widgets(kind, pred)
        local out = {}
        for _, root in ipairs(screen_children_f) do
            find_in_f(root, function(w)
                return w._kind == kind and (pred == nil or pred(w))
            end, out)
        end
        return out
    end

    load_autorun()
    TurretAmmoOrders.clock = fake_clock
    local last_step_completed = false
    local panel_step_calls = 0
    local draw_thinks_that_scanned = 0
    local real_panel_step_f = TurretAmmoOrders.panel_step
    TurretAmmoOrders.panel_step = function(on_before)
        panel_step_calls = panel_step_calls + 1
        local res = real_panel_step_f(on_before)
        last_step_completed = (type(res) == "table" and res.completed == true)
        return res
    end
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    dofile(mod_lua_dir .. "/Autorun/turretammo_panel.lua")
    print = real_print

    local f_think = hook_adds["think/turretammo.panel.think"]
    local f_roundend_core = hook_adds["roundEnd/turretammo.roundend"]
    local f_roundend_panel = hook_adds["roundEnd/turretammo.panel.roundend"]
    local f_stop_core = hook_adds["stop/turretammo.stop"]
    local f_stop_panel = hook_adds["stop/turretammo.panel.stop"]

    -- F6: closed does zero work.
    fake_clock_enabled = true
    non_ammo_reads = {}
    sub_3k_get_items_calls = 0
    for i = 1, 15 do
        clock = i * 0.5
        f_think()
    end
    eq("F6: zero GetItems calls while closed", sub_3k_get_items_calls, 0)
    eq("F6: zero non-ammo item reads while closed", next(non_ammo_reads), nil)

    -- F3 + F6 + F2: first open on 3,000-item / 15-turret sub shows "Reading turrets..." at once,
    -- lays out root/header/footer top-down with Recalculate(), and finishes over several thinks within 6 ms budget.
    reset_gui_metrics()
    clock = 10.0
    fake_now = 10.0
    setting_hit_f = true
    local open_start = fake_now
    f_think()
    local open_elapsed = fake_now - open_start
    setting_hit_f = false

    eq("F6: first open shows panel immediately", #screen_children_f, 1)
    local reading_tbs = find_f_widgets("TextBlock", function(w) return w.Text == "Reading turrets..." end)
    eq("F6: first open shows Reading turrets... until first pass finishes", #reading_tbs, 1)
    check("F3: first open think stays within 6 ms budget",
        open_elapsed <= 0.0061, string.format("%.3f ms", open_elapsed * 1000))

    -- F2: root, header, and legend layout groups all had Recalculate() called after their last child, top-down.
    eq("F2: open created 5 chrome layout groups (root, header, legend + 2 legend items)", #created_layout_groups, 5)
    local root_lg, header_lg, legend_lg = created_layout_groups[1], created_layout_groups[2], created_layout_groups[3]
    check("F2: root Recalculate called after its last child",
        root_lg._recalc_count >= 1 and root_lg._recalc_seq > root_lg._last_child_seq)
    check("F2: header Recalculate called after its last child and after root",
        header_lg._recalc_count >= 1 and header_lg._recalc_seq > header_lg._last_child_seq
        and header_lg._recalc_seq > root_lg._recalc_seq)
    check("F2: legend Recalculate called after its last child and after header",
        legend_lg._recalc_count >= 1 and legend_lg._recalc_seq > legend_lg._last_child_seq
        and legend_lg._recalc_seq > header_lg._recalc_seq)

    local function find_f_row_names()
        return find_f_widgets("TextBlock", function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 14) == "console index "
        end)
    end
    local function find_f_tiles(tooltip_prefix)
        return find_f_widgets("Button", function(w)
            return type(w.ToolTip) == "string"
                and string.sub(w.ToolTip, 1, #tooltip_prefix) == tooltip_prefix
        end)
    end
    local function find_f_footer_text()
        local tbs = find_f_widgets("TextBlock")
        return tbs[#tbs] and tbs[#tbs].Text or nil
    end

    -- Step until first scan completes; record worst scan think time and total thinks.
    local first_scan_steps = 1
    local first_scan_worst = open_elapsed
    for _ = 1, 200 do
        if last_step_completed then
            break
        end
        clock = clock + (1 / 60)
        local t0 = fake_now
        f_think()
        local dt = fake_now - t0
        first_scan_steps = first_scan_steps + 1
        if dt > first_scan_worst then
            first_scan_worst = dt
        end
    end
    check("F3: first scan on 3,000 items finishes over several thinks (> 5)",
        first_scan_steps > 5, tostring(first_scan_steps))
    check("F3: no think in first scan exceeds 6 ms budget",
        first_scan_worst <= 0.0061, string.format("%.3f ms", first_scan_worst * 1000))
    eq("F3: first scan took GetItems snapshot exactly once", sub_3k_get_items_calls, 1)

    -- N1: first draw builds 14 rows at most 2 per think (7 draw thinks: 2, 4, 6, 8, 10, 12, 14).
    do
        local first_draw_thinks = 0
        local first_draw_max_delta = 0
        for _ = 1, 20 do
            local prev_n = #find_f_row_names()
            if prev_n >= 14 then
                break
            end
            clock = clock + (1 / 60)
            f_think()
            local delta = #find_f_row_names() - prev_n
            first_draw_thinks = first_draw_thinks + 1
            if delta > first_draw_max_delta then
                first_draw_max_delta = delta
            end
        end
        eq("N1: first draw of 14 rows took 7 thinks at 2 rows/think", first_draw_thinks, 7)
        check("N1: no first-draw think built more than 2 rows",
            first_draw_max_delta <= 2, tostring(first_draw_max_delta))
    end

    -- Verify 14 loader-backed turrets rendered (Turret 15 Hardpoint has no loader -> filtered out by M1!).
    eq("M1/Data precondition: 14 loader-backed turrets rendered (hardpoint filtered out)", #find_f_row_names(), 14)
    -- S1: the railgun's six-slot loader is a refill loader now, so its row has tiles and no multi-slot message.
    local rail_details = find_f_widgets("TextBlock", function(w)
        return w.Text == "Multi-slot loader: not supported yet"
    end)
    eq("M1/Data precondition: the railgun row no longer says multi-slot", #rail_details, 0)
    local rail_names = find_f_widgets("TextBlock", function(w)
        return w.Text == "Railgun"
    end)
    eq("M1/Data precondition: railgun row shown", #rail_names, 1)
    local hp_names = find_f_widgets("TextBlock", function(w)
        return w.Text == "Hardpoint"
    end)
    eq("M1/Data precondition: no-loader hardpoint filtered out", #hp_names, 0)

    -- F4: verify shared loader (turrets 1 & 2) was checked exactly once per distinct identifier (32 total, not 64).
    local shared_can_first_pass = loader_can_calls[shared_loader.ID] or 0
    eq("F4: shared loader CanBeContained checked once per distinct identifier (32)",
        shared_can_first_pass, 32)

    -- Helper: run one complete steady-state pass (advancing wall clock >= 1.0 s) and return step count & worst elapsed.
    local function run_one_steady_pass(draw_thinks)
        clock = clock + 1.2
        local get_before = sub_3k_get_items_calls
        local steps = 0
        local worst = 0
        last_step_completed = false
        for _ = 1, 200 do
            local t0 = fake_now
            f_think()
            local dt = fake_now - t0
            steps = steps + 1
            if dt > worst then
                worst = dt
            end
            if last_step_completed then
                break
            end
            clock = clock + (1 / 60)
        end
        -- F3: the finished pass is drawn in its own thinks: 5 for pure in-place updates (1 model + 4 row thinks),
        -- or more when rows rebuild/spread-build (N1/N2).
        local n_draw = draw_thinks or 5
        for _ = 1, n_draw do
            clock = clock + (1 / 60)
            local scans = panel_step_calls
            f_think()
            if panel_step_calls ~= scans then
                draw_thinks_that_scanned = draw_thinks_that_scanned + 1
            end
        end
        return steps, worst, sub_3k_get_items_calls - get_before
    end

    -- F3 + F4: steady-state pass stays within 2 ms budget over several thinks, reuses turret & accept caches,
    -- and reads ONLY identifier (Prefab) on items no loader accepts!
    non_ammo_reads = {}
    turret_get_comp_calls = 0
    loader_can_calls = {}
    reset_gui_metrics()
    local steady_steps, steady_worst, steady_get_items = run_one_steady_pass()
    check("F3: steady-state pass on 3,000 items finishes over several thinks (> 5)",
        steady_steps > 5, tostring(steady_steps))
    check("F3: no think in steady-state pass exceeds 2 ms budget",
        steady_worst <= 0.0021, string.format("%.3f ms", steady_worst * 1000))
    eq("F3: steady-state pass took GetItems snapshot once", steady_get_items, 1)
    eq("F4: steady-state pass skips turret discovery (0 Turret GetComponentString calls)", turret_get_comp_calls, 0)
    eq("F4: steady-state pass reuses round accept cache (0 CanBeContained calls)", next(loader_can_calls), nil)
    -- F4: an item no loader accepts has ONLY its identifier (Prefab) read!
    check("F4: non-ammo items had Prefab read", (non_ammo_reads.Prefab or 0) > 0, tostring(non_ammo_reads.Prefab))
    eq("F4: non-ammo items had 0 Removed reads", non_ammo_reads.Removed or 0, 0)
    eq("F4: non-ammo items had 0 Submarine reads", non_ammo_reads.Submarine or 0, 0)
    eq("F4: non-ammo items had 0 Condition reads", non_ammo_reads.Condition or 0, 0)
    eq("F4: non-ammo items had 0 Container reads", non_ammo_reads.Container or 0, 0)
    eq("F4: non-ammo items had 0 GetComponentString reads", non_ammo_reads.GetComponentString or 0, 0)
    eq("F4: non-ammo items had 0 HasTag reads", non_ammo_reads.HasTag or 0, 0)
    eq("F4: non-ammo items had 0 Name reads", non_ammo_reads.Name or 0, 0)

    -- F4: even a brand-new never-seen-before non-ammo identifier has ONLY Prefab read on its very first appearance!
    local brand_new_reads = {}
    local brand_new_prefab = make_prefab("weldingtool", { "tool" }, "Welding Tool")
    local brand_new_raw = make_item({
        id = next_id(), name = "Welding Tool", prefab_id = "weldingtool",
        prefab = brand_new_prefab, tags = { "tool" }, submarine = sub_3k,
    })
    sub_3k_raw_items[#sub_3k_raw_items] = setmetatable({}, {
        __index = function(_, key)
            brand_new_reads[key] = (brand_new_reads[key] or 0) + 1
            return brand_new_raw[key]
        end,
    })
    run_one_steady_pass()
    eq("F4: brand-new non-ammo item had Prefab read once", brand_new_reads.Prefab or 0, 1)
    eq("F4: brand-new non-ammo item had 0 Removed reads", brand_new_reads.Removed or 0, 0)
    eq("F4: brand-new non-ammo item had 0 Condition reads", brand_new_reads.Condition or 0, 0)
    eq("F4: brand-new non-ammo item had 0 HasTag reads", brand_new_reads.HasTag or 0, 0)
    eq("F4: brand-new non-ammo item had 0 Container reads", brand_new_reads.Container or 0, 0)

    -- F1: ten refreshes with the same structure (dropdown closed so F2 cannot mask rebuilds) create zero widgets,
    -- clear zero children, write zero unchanged properties, and preserve BarScroll; an open dropdown also survives.
    active_list_box.BarScroll = 0.42
    local f_dds = find_f_widgets("DropDown")
    eq("F1 setup: Turret 3 Send dropdown exists", #f_dds, 1)
    local kept_dd = f_dds[1]
    reset_gui_metrics()
    for _ = 1, 10 do
        run_one_steady_pass()
    end
    eq("F3: drawing a finished pass never shares a think with the scan", draw_thinks_that_scanned, 0)
    eq("F1: 10 unchanged refreshes create 0 widgets", widgets_created, 0)
    eq("F1: 10 unchanged refreshes clear 0 children", clear_children_calls, 0)
    eq("F1: 10 unchanged refreshes write 0 properties", sum_prop_writes(), 0)
    eq("F1: scroll position survives 10 refreshes", active_list_box.BarScroll, 0.42)
    kept_dd.Dropped = true
    reset_gui_metrics()
    run_one_steady_pass()
    eq("F1: open dropdown widget survives refresh", find_f_widgets("DropDown")[1], kept_dd)
    eq("F1: open dropdown stays Dropped=true", kept_dd.Dropped, true)
    eq("F1: refresh with open dropdown creates 0 widgets", widgets_created, 0)

    -- F1/M10: changed condition, count, choice, and swap state update IN PLACE (0 widgets created, 0 ClearChildren).
    t3_state.loaded.Condition = 45
    t3_state.loaded.ConditionPercentage = 45
    -- Replace one non-ammo item with an extra free physicoriumammobox (count 2 -> 3, keeps 3,000 items).
    sub_3k_raw_items[#sub_3k_raw_items - 1] = make_ammo_box(next_id(), "physicoriumammobox", 100, sub_3k, 28, 0)
    -- Change choice on bot-manned Turret 1 (show_send stays false, tiles stay same three ids).
    t1_shared_a.AddTag("ammowant:coilgunammoboxpiercing")
    -- Start a pending swap on Turret 3 so status changes to "Bob is swapping to ..." and Send disables.
    print = function() end
    TurretAmmoOrders.send(bot_bob.ID, 3, { turret_id = t3_state.turret.ID })
    print = real_print

    reset_gui_metrics()
    run_one_steady_pass()
    eq("F1/M10: condition/count/choice/swap change creates 0 widgets", widgets_created, 0)
    eq("F1/M10: condition/count/choice/swap change clears 0 children", clear_children_calls, 0)
    check("F1/M10: changed condition (45%) updated loaded bar width in place",
        (prop_writes.RelativeSize or 0) >= 1, tostring(prop_writes.RelativeSize))
    check("F1/M10: changed count (x3) updated in place",
        #find_f_widgets("TextBlock", function(w) return w.Text == "x3" end) >= 1)
    local t1_chosen_piercing = find_f_tiles("Piercing Coilgun Ammunition Box")
    eq("F1/M10: changed choice Selected=true updated in place", t1_chosen_piercing[1].Selected, true)
    check("F1/M10: changed choice tooltip updated in place",
        string.find(t1_chosen_piercing[1].ToolTip, "Click again to clear", 1, true) ~= nil,
        tostring(t1_chosen_piercing[1].ToolTip))
    check("F1/M10: changed swap state updated in place",
        #find_f_widgets("TextBlock", function(w)
            return w.Text == "Bob is swapping to Physicorium Coilgun Ammunition Box"
        end) == 1)
    eq("F1: Send dropdown disabled in place while swapping", kept_dd.ButtonEnabled, false)
    local off_send = find_f_widgets("Button", function(w) return w.Text == "Send" end)[1]
    eq("F1: disabled Send button loses its bright border", off_send.Children[#off_send.Children].Color.R, 54)
    eq("F1: Send button disabled in place while swapping",
        find_f_widgets("Button", function(w) return w.Text == "Send" end)[1].Enabled, false)

    -- F2 & N2-N3: structure change on row 3 waits while row 3's dropdown is open (other changed rows rebuild
    -- inside their own row_frames without waiting, 0 ListBox.Content clears); when row 3's dropdown closes,
    -- row 3 rebuilds inside its existing row_frame with every created LayoutGroup recalculated top-down.
    -- Add a brand-new ammo type (coilgunharpoonbox) so coilgun rows 1..6 gain a tile -> per-row structure change!
    do
        local row3_frame_f2 = active_list_box.Content.Children[3]
        sub_3k_raw_items[#sub_3k_raw_items - 2] = make_ammo_box(next_id(), "coilgunharpoonbox", 100, sub_3k, 29, 0)
        reset_gui_metrics()
        run_one_steady_pass(6)
        eq("F2/N2: same turret list causes 0 full-list ClearChildren", content_clear_calls, 0)
        eq("F2/N3: row 3 waits while its own dropdown is open (0 clears on row 3)",
            cleared_widgets[row3_frame_f2] or 0, 0)
        eq("F2/N3: other 5 changed coilgun rows rebuilt without waiting for row 3's dropdown", clear_children_calls, 5)
        eq("F2: dropdown still intact while waiting", find_f_widgets("DropDown")[1], kept_dd)

        -- Close dropdown -> next think rebuilds ONLY row 3 and calls Recalculate on its LayoutGroups top-down.
        kept_dd.Dropped = false
        reset_gui_metrics()
        clock = clock + (1 / 60)
        f_think()
        eq("F2/N2: row 3 rebuilds inside its existing row_frame after dropdown closes", clear_children_calls, 1)
        eq("F2/N2: closing dropdown clears row 3 frame only (0 ListBox.Content clears)", content_clear_calls, 0)
        eq("F2/N2: row 3 frame was the cleared widget", cleared_widgets[row3_frame_f2] or 0, 1)
        check("F2: row 3 rebuild created its 5 row layout groups", #created_layout_groups == 5,
            tostring(#created_layout_groups))
        local all_recalc_after_children = true
        local all_top_down = true
        for _, lg in ipairs(created_layout_groups) do
            if lg._recalc_count < 1 or lg._recalc_seq <= lg._last_child_seq then
                all_recalc_after_children = false
            end
            if lg.Parent ~= nil and lg.Parent._kind == "LayoutGroup" then
                if lg._recalc_seq <= lg.Parent._recalc_seq then
                    all_top_down = false
                end
            end
        end
        eq("F2: every LayoutGroup had Recalculate called after its last child before tick ended",
            all_recalc_after_children, true)
        eq("F2: nested LayoutGroups recalculated top-down (parent before child)", all_top_down, true)
    end

    -- F5/M6: clicks (set, shared-loader refusal, send, click-again-to-clear) perform ZERO item scans
    -- and update the row in the same tick!
    -- First clear Turret 3's swap by clicking its chosen Physicorium tile again (M6: no Clear button).
    local t3_phys_tile = find_f_tiles("Physicorium Coilgun Ammunition Box")[3]
    local scans_before_click = sub_3k_get_items_calls
    print = function() end
    t3_phys_tile.OnClicked()
    print = real_print
    eq("F5/M6: click-chosen-to-clear performs 0 item scans", sub_3k_get_items_calls, scans_before_click)
    eq("F5/M6: click-chosen-to-clear removes tag in same tick",
        t3_state.turret.HasTag("ammowant:physicoriumammobox"), false)
    eq("F5/M6: click-chosen-to-clear updates row in same tick (Send row removed)", #find_f_widgets("DropDown"), 0)

    -- Click ammo tile on Turret 4 (unmanned coilgun) -> 0 scans, same-tick row update with chosen mark and Send row!
    local t4_phys_btns = find_f_tiles("Physicorium Coilgun Ammunition Box")
    scans_before_click = sub_3k_get_items_calls
    t4_phys_btns[4].OnClicked()
    eq("F5: Set click performs 0 item scans", sub_3k_get_items_calls, scans_before_click)
    eq("F5: Set click writes ammowant tag", t4_turret.HasTag("ammowant:physicoriumammobox"), true)
    eq("F5: Set click updates row in same tick (Send dropdown appeared)", #find_f_widgets("DropDown"), 1)
    eq("F5/M6: Set click marks chosen tile Selected=true in same tick",
        find_f_tiles("Physicorium Coilgun Ammunition Box")[4].Selected, true)

    -- Shared-loader refusal on Turret 2 (shares loader with Turret 1, which wants coilgunammoboxpiercing): 0 scans!
    scans_before_click = sub_3k_get_items_calls
    local t2_phys_btns = find_f_tiles("Physicorium Coilgun Ammunition Box")
    t2_phys_btns[2].OnClicked()
    eq("F5: shared-loader refusal click performs 0 item scans", sub_3k_get_items_calls, scans_before_click)
    eq("F5: shared-loader refusal wrote no tag on Turret 2", t2_shared_b.HasTag("ammowant:physicoriumammobox"), false)
    check("F5/M9: shared-loader refusal names [1] Coilgun Shared A in footer",
        string.find(find_f_footer_text() or "", "shared with [1] Coilgun Shared A", 1, true) ~= nil,
        tostring(find_f_footer_text()))

    -- Click Send on Turret 4 -> 0 item scans, builds MoveItem, updates row in same tick!
    scans_before_click = sub_3k_get_items_calls
    local moves_before_f5_send = #constructed_moves
    local send_btn_f5 = find_f_widgets("Button", function(w) return w.Text == "Send" end)[1]
    print = function() end
    send_btn_f5.OnClicked()
    print = real_print
    eq("F5: Send click performs 0 item scans", sub_3k_get_items_calls, scans_before_click)
    eq("F5: Send click constructed MoveItem", #constructed_moves, moves_before_f5_send + 1)
    eq("F5: Send click disables Send button in same tick",
        find_f_widgets("Button", function(w) return w.Text == "Send" end)[1].Enabled, false)

    -- F5/M1: console `turretammo list` still runs its own full scan and prints all 15 turrets (including Hardpoint).
    local scans_before_console = sub_3k_get_items_calls
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    commands["turretammo"].fn({ "list" })
    print = real_print
    eq("F5: console list keeps its own full scan", sub_3k_get_items_calls, scans_before_console + 1)
    eq("F5/M1: console list still outputs all 15 turrets", #printed, 15)

    -- F4: counts are NOT published mid-pass (mutate count mid-pass; old count stays until pass completes).
    sub_3k_raw_items[#sub_3k_raw_items - 3] = make_ammo_box(next_id(), "physicoriumammobox", 100, sub_3k, 31, 0)
    clock = clock + 1.5
    f_think() -- start pass (only first ~40 items read; not finished yet!)
    f_think()
    check("F4: mid-pass count is not published yet (still x3, not x4)",
        #find_f_widgets("TextBlock", function(w) return w.Text == "x3" end) >= 1
        and #find_f_widgets("TextBlock", function(w) return w.Text == "x4" end) == 0)
    -- Finish the pass: now x4 is published.
    for _ = 1, 200 do
        clock = clock + (1 / 60)
        f_think()
        if #find_f_widgets("TextBlock", function(w) return w.Text == "x4" end) >= 1 then
            break
        end
    end
    check("F4: completed pass publishes updated x4 count",
        #find_f_widgets("TextBlock", function(w) return w.Text == "x4" end) >= 1)

    -- F4: turret cache re-finds at >= 30 s, and immediately when a cached turret is Removed.
    turret_get_comp_calls = 0
    clock = clock + 31.0
    print = function() end
    run_one_steady_pass()
    print = real_print
    check("F4: turrets re-found after 30 s", turret_get_comp_calls > 0, tostring(turret_get_comp_calls))

    turret_get_comp_calls = 0
    t15_hardpoint.Removed = true
    print = function() end
    run_one_steady_pass()
    print = real_print
    check("F4: turrets re-found when cached turret is Removed", turret_get_comp_calls > 0,
        tostring(turret_get_comp_calls))
    t15_hardpoint.Removed = false
    -- Restore 15 turrets via 30s refresh before F7/F6 checks.
    clock = clock + 31.0
    print = function() end
    run_one_steady_pass()
    print = real_print

    -- F7: closing the panel prints the evidence line with worst step ms, steps, items, and rebuild count.
    local close_btn_f = find_f_widgets("Button", function(w) return w.Text == "X" end)[1]
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    close_btn_f.OnClicked()
    print = real_print
    eq("F7: closing panel prints one evidence line", #printed, 1)
    check("F7: evidence line format matches spec (ms, steps, 3000 items, rebuilds)",
        string.match(printed[1] or "",
            "^%[TurretAmmoOrders%] panel closed: worst step %d+%.%d ms, %d+ steps, 3000 items, %d+ rebuilds?$") ~= nil,
        tostring(printed[1]))
    local f7_ms, f7_steps, f7_rebuilds = string.match(printed[1] or "",
        "worst step (%d+%.%d) ms, (%d+) steps, %d+ items, (%d+) rebuild")
    check("F7: worst step is measured and within the first-scan budget",
        (tonumber(f7_ms) or 0) > 0 and (tonumber(f7_ms) or 99) <= 6.1, tostring(f7_ms))
    check("F7: steps are counted", (tonumber(f7_steps) or 0) > 100, tostring(f7_steps))
    check("F7: rebuilds are counted", (tonumber(f7_rebuilds) or 0) >= 2, tostring(f7_rebuilds))

    -- F6: closed does zero work, and reopening in the same round shows rows at once (first 2, rest spread)
    -- with 0 scans.
    non_ammo_reads = {}
    local scans_while_closed_start = sub_3k_get_items_calls
    for _ = 1, 20 do
        clock = clock + 0.5
        f_think()
    end
    eq("F6: zero GetItems while closed after closing", sub_3k_get_items_calls, scans_while_closed_start)
    eq("F6: zero item reads while closed", next(non_ammo_reads), nil)

    setting_hit_f = true
    f_think()
    setting_hit_f = false
    eq("F6: reopen shows panel immediately", #screen_children_f, 1)
    eq("F6: reopen shows zero Reading turrets... placeholder",
        #find_f_widgets("TextBlock", function(w) return w.Text == "Reading turrets..." end), 0)
    eq("F6/N1: reopen builds first 2 loader-backed rows on open tick", #find_f_row_names(), 2)
    eq("F6: reopen performed zero item scans on open tick", sub_3k_get_items_calls, scans_while_closed_start)
    for _ = 1, 6 do
        clock = clock + (1 / 60)
        f_think()
    end
    eq("F6/N1: reopen finishes all 14 loader-backed rows across 7 thinks with 0 scans", #find_f_row_names(), 14)
    eq("F6/N1: reopen spread build performed zero item scans", sub_3k_get_items_calls, scans_while_closed_start)

    -- F6: close mid-pass stops unfinished pass; zero work while closed.
    clock = clock + 2.0
    f_think() -- starts a pass
    local scans_mid_pass = sub_3k_get_items_calls
    print = function() end
    find_f_widgets("Button", function(w) return w.Text == "X" end)[1].OnClicked()
    print = real_print
    non_ammo_reads = {}
    for _ = 1, 10 do
        clock = clock + 0.5
        f_think()
    end
    eq("F6: unfinished pass stops when closed (0 GetItems)", sub_3k_get_items_calls, scans_mid_pass)
    eq("F6: unfinished pass stops when closed (0 item reads)", next(non_ammo_reads), nil)

    -- F3/Rule 5: sub changing midway through a pass aborts cleanly and scans the new sub.
    setting_hit_f = true
    f_think()
    setting_hit_f = false
    -- Finish N1 spread build (6 more thinks for rows 3..14) before starting the next scan pass.
    for _ = 1, 6 do
        clock = clock + (1 / 60)
        f_think()
    end
    clock = clock + 2.0
    f_think() -- starts pass on sub_3k
    Submarine.MainSub = sub_other
    clock = clock + (1 / 60)
    f_think() -- detects sub change, resets and scans sub_other (0 turrets -> empty text)
    f_think() -- draws the finished pass
    local other_empty = find_f_widgets("TextBlock", function(w)
        return w.Text == "No turrets found on main submarine."
    end)
    eq("F3: sub changing mid-pass switches cleanly to new sub", #other_empty, 1)
    Submarine.MainSub = sub_3k
    for _ = 1, 200 do
        clock = clock + (1 / 60)
        f_think()
        if #find_f_widgets("DropDown") > 0 then
            break
        end
    end
    check("F6 setup: rows of this sub are published before the round ends", #find_f_widgets("DropDown") > 0)

    -- F5: a click on a turret removed since the scan is refused and writes nothing.
    t4_turret.Removed = true
    local ok_gone = TurretAmmoOrders.set(4, "coilgunammoboxpiercing", { turret_id = t4_turret.ID })
    t4_turret.Removed = false
    eq("F5: set on a removed turret is refused", ok_gone, false)
    eq("F5: set on a removed turret writes no tag", t4_turret.HasTag("ammowant:coilgunammoboxpiercing"), false)

    -- H9: panel & scan gaps + rules H1-H7 on the 3,000-item / 15-turret fixture.
    local f_core_think = hook_adds["think/turretammo.think"]
    local f_crew_patch = patches["turretammo.crewaioperate.before"]

    -- Wait for panel to finish its fresh open scan and N1 spread build so all 14 loader-backed rows are rendered.
    for _ = 1, 200 do
        clock = clock + (1 / 60)
        f_think()
        if #find_f_row_names() >= 14 then
            break
        end
    end

    -- H9: at most 4 rows updated per draw think (change all single-slot loaded boxes so 13 rows update bar width).
    -- First advance past any active back-off countdown so only bar_frame.RectTransform.RelativeSize changes.
    clock = clock + 40.0
    run_one_steady_pass()
    for _, box_item in ipairs(single_slot_loaded_boxes) do
        box_item.Condition = 37
        box_item.ConditionPercentage = 37
    end
    clock = clock + 1.5
    last_step_completed = false
    for _ = 1, 200 do
        f_think()
        if last_step_completed then
            break
        end
        clock = clock + (1 / 60)
    end
    eq("H9 draw-cap setup: scan completed", last_step_completed, true)
    -- Draw think 1 builds row models only (0 bar RelativeSize writes).
    reset_gui_metrics()
    clock = clock + (1 / 60)
    f_think()
    eq("H9: draw think 1 builds models with 0 row bar writes", prop_writes.RelativeSize or 0, 0)
    -- Draw thinks 2..5 update at most 4 rows each (total 13 single-slot rows changed -> 4, 4, 4, 1).
    local draw_think_writes = {}
    for d = 1, 4 do
        reset_gui_metrics()
        clock = clock + (1 / 60)
        f_think()
        draw_think_writes[d] = prop_writes.RelativeSize or 0
        check("H9: draw think " .. tostring(d + 1) .. " updates at most 4 rows",
            draw_think_writes[d] <= 4, tostring(draw_think_writes[d]))
    end
    eq("H9: all 13 changed rows updated across the 4 row-draw thinks (4+4+4+1)",
        draw_think_writes[1] + draw_think_writes[2] + draw_think_writes[3] + draw_think_writes[4], 13)

    -- H9: a click rebuilds immediately even with a dropdown open (F2 exception).
    -- Put a wanted tag on unmanned Turret 4 via its ammo tile so a dropdown exists, open it, then click tile to clear.
    local h9_dd_before = find_f_widgets("DropDown")
    if #h9_dd_before == 0 then
        find_f_tiles("Physicorium Coilgun Ammunition Box")[4].OnClicked()
        h9_dd_before = find_f_widgets("DropDown")
    end
    check("H9 click-with-dropdown setup: dropdown present", #h9_dd_before >= 1)
    h9_dd_before[1].Dropped = true
    reset_gui_metrics()
    print = function() end
    find_f_tiles("Physicorium Coilgun Ammunition Box")[4].OnClicked()
    print = real_print
    eq("H9: click rebuilds immediately with dropdown open (ClearChildren=1)", clear_children_calls, 1)
    eq("H9: click with dropdown open applied structure change immediately", #find_f_widgets("DropDown"), 0)

    -- H1: a click mid-pass (after build_entries already built Turret 1) is NOT undone when the pass completes,
    -- and fast clicking does not drop the running pass!
    t1_shared_a.RemoveTag("ammowant:coilgunammoboxpiercing")
    t1_shared_a.AddTag("ammowant:physicoriumammobox")
    run_one_steady_pass()
    -- Start a new steady pass and step until build_entries has processed Turret 1.
    local scans_before_h1 = sub_3k_get_items_calls
    clock = clock + 1.5
    last_step_completed = false
    local h1_build_started = false
    local orig_t1_get_tags = t1_shared_a.GetTags
    t1_shared_a.GetTags = function()
        h1_build_started = true
        return orig_t1_get_tags()
    end
    for _ = 1, 200 do
        f_think()
        if h1_build_started then
            break
        end
        clock = clock + (1 / 60)
    end
    t1_shared_a.GetTags = orig_t1_get_tags
    eq("H1 setup: pass reached build_entries and built Turret 1 with old tag", h1_build_started, true)
    eq("H1 setup: pass has not completed yet", last_step_completed, false)
    -- Click Piercing on Turret 1 mid-pass!
    local t1_pierce_btn = find_f_tiles("Piercing Coilgun Ammunition Box")[1]
    t1_pierce_btn.OnClicked()
    eq("H1: click immediately marked Piercing on Turret 1",
        find_f_tiles("Piercing Coilgun Ammunition Box")[1].Selected, true)
    -- Finish the running pass without starting a new one!
    for _ = 1, 200 do
        clock = clock + (1 / 60)
        f_think()
        if last_step_completed then
            break
        end
    end
    for _ = 1, 5 do
        clock = clock + (1 / 60)
        f_think()
    end
    eq("H1: click mid-pass did not drop or restart the running pass (only 1 GetItems)",
        sub_3k_get_items_calls, scans_before_h1 + 1)
    eq("H1: completed older pass did NOT undo the click (Piercing still chosen)",
        find_f_tiles("Piercing Coilgun Ammunition Box")[1].Selected, true)
    -- Clear Turret 1 tag by clicking Piercing again (M6) so shared loader stays clean.
    find_f_tiles("Piercing Coilgun Ammunition Box")[1].OnClicked()

    -- H2: panel Send finding no usable box in its cached pool requests a pass and returns exact refusal text;
    -- console send keeps the unchanged refusal text.
    local phys_boxes_in_3k = {}
    for _, it in ipairs(sub_3k_raw_items) do
        if it.Prefab ~= nil and it.Prefab.Identifier ~= nil and it.Prefab.Identifier.Value == "physicoriumammobox" then
            phys_boxes_in_3k[#phys_boxes_in_3k + 1] = it
        end
    end
    t4_turret.AddTag("ammowant:physicoriumammobox")
    run_one_steady_pass(6)
    -- Now deplete all physicorium boxes AFTER the pass completed so cached pool has only Condition=0 boxes.
    for _, b in ipairs(phys_boxes_in_3k) do
        b.Condition = 0
    end
    local scans_before_h2 = sub_3k_get_items_calls
    local ok_h2_panel, msg_h2_panel = TurretAmmoOrders.send(bot_alice.ID, 4, { turret_id = t4_turret.ID })
    eq("H2: panel send with no usable box refused", ok_h2_panel, false)
    eq("H2: panel send exact refusal message",
        msg_h2_panel,
        "no usable physicoriumammobox box found for Alice; counting again, try again in a few seconds")
    -- Next think immediately starts a recount without waiting for PASS_INTERVAL (clock did not advance by 1 s!).
    clock = clock + 0.05
    f_think()
    eq("H2: panel send refusal requested immediate recount without waiting PASS_INTERVAL",
        sub_3k_get_items_calls, scans_before_h2 + 1)
    -- Console send message is unchanged.
    local ok_h2_console, msg_h2_console = TurretAmmoOrders.send("Alice", 4)
    eq("H2: console send refused", ok_h2_console, false)
    eq("H2: console send message unchanged",
        msg_h2_console, "no usable physicoriumammobox box aboard for Alice")
    -- Restore physicorium boxes and finish the requested pass.
    for _, b in ipairs(phys_boxes_in_3k) do
        b.Condition = 100
    end
    t4_turret.RemoveTag("ammowant:physicoriumammobox")
    for _ = 1, 200 do
        clock = clock + (1 / 60)
        f_think()
        if last_step_completed then
            break
        end
    end
    for _ = 1, 6 do
        clock = clock + (1 / 60)
        f_think()
    end

    -- H3 + H9: clear and send on a removed turret and on an uncached turret id,
    -- plus clicks while the turret cache is empty (leaves running pass alone).
    -- Case 1: uncached turret id (999999) in a present cache -> "turret is no longer available",
    -- only requests a pass (does NOT invalidate turret cache!).
    turret_get_comp_calls = 0
    local scans_before_h3_miss = sub_3k_get_items_calls
    local ok_miss_set, msg_miss_set = TurretAmmoOrders.set(4, "physicoriumammobox", { turret_id = 999999 })
    local ok_miss_clr, msg_miss_clr = TurretAmmoOrders.clear(4, { turret_id = 999999 })
    local ok_miss_snd, msg_miss_snd = TurretAmmoOrders.send(bot_alice.ID, 4, { turret_id = 999999 })
    eq("H3: set on uncached turret id refused", ok_miss_set, false)
    eq("H3: set on uncached turret id message", msg_miss_set, "turret is no longer available")
    eq("H3/H9: clear on uncached turret id refused", ok_miss_clr, false)
    eq("H3/H9: clear on uncached turret id message", msg_miss_clr, "turret is no longer available")
    eq("H3/H9: send on uncached turret id refused", ok_miss_snd, false)
    eq("H3/H9: send on uncached turret id message", msg_miss_snd, "turret is no longer available")
    -- Verify pass was requested without waiting PASS_INTERVAL AND turret cache was NOT invalidated!
    clock = clock + 0.05
    f_think()
    eq("H3: missing turret id requested pass immediately", sub_3k_get_items_calls, scans_before_h3_miss + 1)
    for _ = 1, 200 do
        clock = clock + (1 / 60)
        f_think()
        if last_step_completed then
            break
        end
    end
    for _ = 1, 5 do
        clock = clock + (1 / 60)
        f_think()
    end
    eq("H3: missing turret id did NOT invalidate turret cache (0 Turret GetComponentString)", turret_get_comp_calls, 0)

    -- Case 2: clear and send on a Removed turret -> "turret is no longer available" AND invalidates turret cache!
    t4_turret.Removed = true
    local ok_rem_clr, msg_rem_clr = TurretAmmoOrders.clear(4, { turret_id = t4_turret.ID })
    eq("H3/H9: clear on removed turret refused", ok_rem_clr, false)
    eq("H3/H9: clear on removed turret message", msg_rem_clr, "turret is no longer available")
    t4_turret.Removed = false
    -- Immediately after invalidation, turret cache is EMPTY! Start a pass (mid find_turrets) and click:
    -- Case 3 (H3): clicks with NO turret cache for current sub refuse with the refreshing message
    -- and leave the running pass alone!
    local scans_before_h3_empty = sub_3k_get_items_calls
    clock = clock + (1 / 60)
    f_think() -- starts find_turrets (turret_cache is still nil!)
    eq("H3 empty-cache setup: pass started once", sub_3k_get_items_calls, scans_before_h3_empty + 1)
    local ok_emp_set, msg_emp_set = TurretAmmoOrders.set(4, "physicoriumammobox", { turret_id = t4_turret.ID })
    local ok_emp_clr, msg_emp_clr = TurretAmmoOrders.clear(4, { turret_id = t4_turret.ID })
    local ok_emp_snd, msg_emp_snd = TurretAmmoOrders.send(bot_alice.ID, 4, { turret_id = t4_turret.ID })
    eq("H3: set with empty turret cache refused", ok_emp_set, false)
    eq("H3: set with empty turret cache exact message",
        msg_emp_set, "turret list is refreshing; try again in a moment")
    eq("H3: clear with empty turret cache refused", ok_emp_clr, false)
    eq("H3: clear with empty turret cache exact message",
        msg_emp_clr, "turret list is refreshing; try again in a moment")
    eq("H3: send with empty turret cache refused", ok_emp_snd, false)
    eq("H3: send with empty turret cache exact message",
        msg_emp_snd, "turret list is refreshing; try again in a moment")
    -- Running pass finishes without calling GetItems again!
    last_step_completed = false
    for _ = 1, 200 do
        clock = clock + (1 / 60)
        f_think()
        if last_step_completed then
            break
        end
    end
    for _ = 1, 5 do
        clock = clock + (1 / 60)
        f_think()
    end
    eq("H3: empty-cache clicks left running pass alone (still 1 GetItems)",
        sub_3k_get_items_calls, scans_before_h3_empty + 1)

    -- Now also test send on a Removed turret (turret cache is present again).
    t4_turret.Removed = true
    local ok_rem_snd, msg_rem_snd = TurretAmmoOrders.send(bot_alice.ID, 4, { turret_id = t4_turret.ID })
    eq("H3/H9: send on removed turret refused", ok_rem_snd, false)
    eq("H3/H9: send on removed turret message", msg_rem_snd, "turret is no longer available")
    t4_turret.Removed = false
    -- Finish rediscovery pass after removal invalidation.
    last_step_completed = false
    for _ = 1, 200 do
        clock = clock + (1 / 60)
        f_think()
        if last_step_completed then
            break
        end
    end
    for _ = 1, 5 do
        clock = clock + (1 / 60)
        f_think()
    end

    -- H4: newest data wins — when a newer pass is queued while row 3's dropdown is open,
    -- row 3's deferred Pass 1 rebuild is superseded by Pass 2 (row 3 rebuilds ONCE on close, never for Pass 1),
    -- while Pass 2 still obeys F2/N3 for row 3 as long as its dropdown stays open.
    do
        t3_state.turret.AddTag("ammowant:physicoriumammobox")
        run_one_steady_pass(6)
        local h4_dd = find_f_widgets("DropDown")[1]
        local h4_row3_frame = active_list_box.Content.Children[3]
        check("H4 setup: dropdown exists on Turret 3", h4_dd ~= nil)
        h4_dd.Dropped = true
        -- Pass 1: introduce a structure change (remove harpoon box so coilgun rows lose it -> row 3 deferred!).
        local saved_harpoon_slot = nil
        local saved_harpoon_item = nil
        for idx_i = #sub_3k_raw_items, 1, -1 do
            local it = sub_3k_raw_items[idx_i]
            if it.Prefab ~= nil and it.Prefab.Identifier ~= nil
                and it.Prefab.Identifier.Value == "coilgunharpoonbox" then
                saved_harpoon_slot = idx_i
                saved_harpoon_item = it
                sub_3k_raw_items[idx_i] = make_item({
                    id = next_id(), name = "wire", prefab_id = "wire",
                    prefab = non_ammo_prefabs["wire"], tags = { "smallitem" }, submarine = sub_3k,
                })
                break
            end
        end
        check("H4 setup: found harpoon box to toggle structure", saved_harpoon_slot ~= nil)
        reset_gui_metrics()
        run_one_steady_pass(6)
        eq("H4/N3 setup: Pass 1 structure change deferred on row 3 (0 row-3 clears)",
            cleared_widgets[h4_row3_frame] or 0, 0)
        -- Pass 2: while dropdown is STILL open, add coilgunammobox (Cond 100) for a DIFFERENT structure!
        local saved_extra_slot = #sub_3k_raw_items - 5
        local saved_extra_item = sub_3k_raw_items[saved_extra_slot]
        sub_3k_raw_items[saved_extra_slot] = make_ammo_box(next_id(), "coilgunammobox", 100, sub_3k, 32, 0)
        clock = clock + 1.5
        last_step_completed = false
        for _ = 1, 200 do
            f_think()
            if last_step_completed then
                break
            end
            clock = clock + (1 / 60)
        end
        eq("H4 setup: Pass 2 completed and queued while dropdown open", last_step_completed, true)
        -- Close dropdown RIGHT NOW (before next think): row 3 must rebuild ONCE directly to Pass 2 (Pass 1 dropped)!
        h4_dd.Dropped = false
        reset_gui_metrics()
        for _ = 1, 6 do
            clock = clock + (1 / 60)
            f_think()
        end
        eq("H4/N2: closing dropdown after Pass 2 queued rebuilds row 3 ONCE (Pass 1 dropped)",
            cleared_widgets[h4_row3_frame] or 0, 1)
        check("H4: rendered widgets reflect Pass 2 (Coilgun Ammunition Box count x1 present)",
            #find_f_tiles("Coilgun Ammunition Box") >= 1
            and #find_f_widgets("TextBlock", function(w) return w.Text == "x1" end) >= 1)
        -- Subcase 4b: keep dropdown open across Pass 2 queueing -> row 3 still obeys F2/N3 (0 clears until closed)!
        local h4_dd2 = find_f_widgets("DropDown")[1]
        h4_dd2.Dropped = true
        sub_3k_raw_items[saved_extra_slot] = saved_extra_item
        sub_3k_raw_items[saved_harpoon_slot] = saved_harpoon_item
        reset_gui_metrics()
        clock = clock + 1.5
        last_step_completed = false
        for _ = 1, 200 do
            f_think()
            if last_step_completed then
                break
            end
            clock = clock + (1 / 60)
        end
        for _ = 1, 6 do
            clock = clock + (1 / 60)
            f_think()
        end
        eq("H4/N3: queued pass still obeys F2 on row 3 while dropdown open (0 row-3 clears)",
            cleared_widgets[h4_row3_frame] or 0, 0)
        h4_dd2.Dropped = false
        reset_gui_metrics()
        clock = clock + (1 / 60)
        f_think()
        eq("H4/N3: deferred Pass 2 applies to row 3 once dropdown closes", cleared_widgets[h4_row3_frame] or 0, 1)
        for _ = 1, 4 do
            clock = clock + (1 / 60)
            f_think()
        end
    end

    -- H9: turret removed mid-pass (during build_entries) drops pass & rediscovers without error.
    clock = clock + 1.5
    local mid_rem_triggered = false
    local orig_t1_get_tags_rem = t1_shared_a.GetTags
    t1_shared_a.GetTags = function()
        if not mid_rem_triggered then
            mid_rem_triggered = true
            t4_turret.Removed = true
        end
        return orig_t1_get_tags_rem()
    end
    last_step_completed = false
    for _ = 1, 400 do
        f_think()
        if last_step_completed then
            break
        end
        clock = clock + (1 / 60)
    end
    t1_shared_a.GetTags = orig_t1_get_tags_rem
    eq("H9: turret removed mid-pass triggered during build_entries", mid_rem_triggered, true)
    eq("H9: pass recovered and completed after turret removed mid-pass", last_step_completed, true)
    for _ = 1, 7 do
        clock = clock + (1 / 60)
        f_think()
    end
    eq("H9: 13 loader-backed turrets rendered after t4_turret removed mid-pass", #find_f_row_names(), 13)
    t4_turret.Removed = false
    clock = clock + 31.0
    run_one_steady_pass(7)

    -- H9: loader removed mid-pass (during build_entries) drops pass & rediscovers without error.
    clock = clock + 1.5
    local mid_ldr_triggered = false
    local orig_t1_get_tags_ldr = t1_shared_a.GetTags
    t1_shared_a.GetTags = function()
        if not mid_ldr_triggered then
            mid_ldr_triggered = true
            t4_loader.Removed = true
        end
        return orig_t1_get_tags_ldr()
    end
    last_step_completed = false
    for _ = 1, 400 do
        f_think()
        if last_step_completed then
            break
        end
        clock = clock + (1 / 60)
    end
    t1_shared_a.GetTags = orig_t1_get_tags_ldr
    eq("H9: loader removed mid-pass triggered during build_entries", mid_ldr_triggered, true)
    eq("H9: pass recovered and completed after loader removed mid-pass", last_step_completed, true)
    for _ = 1, 7 do
        clock = clock + (1 / 60)
        f_think()
    end
    t4_loader.Removed = false
    eq("H9: t4_loader restored after mid-pass removal", t4_loader.Removed, false)
    clock = clock + 31.0
    run_one_steady_pass(7)

    -- H9: snapshot shorter than cached turret count (< 15 items) marks turret cache stale and re-finds turrets.
    local saved_sub3k_raw = sub_3k_raw_items
    sub_3k_raw_items = { t1_shared_a, shared_loader, shared_loaded }
    turret_get_comp_calls = 0
    clock = clock + 1.5
    last_step_completed = false
    for _ = 1, 50 do
        f_think()
        if last_step_completed then
            break
        end
        clock = clock + (1 / 60)
    end
    for _ = 1, 5 do
        clock = clock + (1 / 60)
        f_think()
    end
    check("H9: snapshot shorter than cached turret count re-ran find_turrets", turret_get_comp_calls > 0)
    eq("H9: shorter snapshot rendered 1 turret", #find_f_row_names(), 1)
    sub_3k_raw_items = saved_sub3k_raw
    clock = clock + 31.0
    run_one_steady_pass(7)

    -- H9: no main sub -> panel shows error placeholder cleanly without closing.
    Submarine.MainSub = nil
    clock = clock + 1.5
    f_think()
    eq("H9: no main sub keeps panel open", #screen_children_f, 1)
    check("H9: no main sub shows error message",
        #find_f_widgets("TextBlock", function(w) return w.Text == "no main submarine loaded" end) == 1)
    Submarine.MainSub = sub_3k
    last_step_completed = false
    for _ = 1, 200 do
        clock = clock + (1 / 60)
        f_think()
        if last_step_completed then
            break
        end
    end
    for _ = 1, 7 do
        clock = clock + (1 / 60)
        f_think()
    end

    -- F9 / H9: GetItems throwing reaches the panel error handler (closes panel without publishing an empty list)
    -- and leaves swaps active.
    local orig_sub3k_get_items = sub_3k.GetItems
    sub_3k.GetItems = function()
        error("simulated GetItems boom")
    end
    local prev_pub_before_boom = select(2, TurretAmmoOrders.panel_snapshot())
    clock = clock + 1.5
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    f_think()
    f_think()
    print = real_print
    sub_3k.GetItems = orig_sub3k_get_items
    eq("F9/H9: GetItems throwing closes panel cleanly", #screen_children_f, 0)
    check("F9/H9: GetItems throwing logged panel error",
        has_line(printed, "panel error (think): ") and has_line(printed, "simulated GetItems boom"),
        table.concat(printed, "|"))
    eq("F9/H9: GetItems throwing did not publish an empty list",
        select(2, TurretAmmoOrders.panel_snapshot()), prev_pub_before_boom)
    eq("F9/H9: swaps stay active after GetItems error", select(2, TurretAmmoOrders.status_data()).mode, "active")
    eq("H7 setup: panel is closed", #screen_children_f, 0)

    -- H7 Data Precondition (3,000 items, 15 turrets, panel CLOSED):
    -- (a) With a matching box aboard: 0 GetItems inside CrewAIOperate, no think over scan budget, swap starts cleanly!
    print = function() end
    f_roundend_core()
    f_roundend_panel()
    print = real_print
    t1_shared_a.AddTag("ammowant:physicoriumammobox")
    clock = 300.0
    fake_now = 300.0
    sub_3k_get_items_calls = 0
    local h7_moves_before = #constructed_moves
    local h7_pt = { character = bot_alice, objective = make_operate_objective(bot_alice), PreventExecution = false }
    local h7_ret_n = select("#", f_crew_patch.callback(t1_comp, h7_pt))
    eq("H7 data precondition (match): first CrewAIOperate returns 0 values", h7_ret_n, 0)
    eq("H7 data precondition (match): 0 GetItems inside CrewAIOperate", sub_3k_get_items_calls, 0)
    eq("H7 data precondition (match): 0 moves yet", #constructed_moves, h7_moves_before)
    -- Step core think until pass completes (first scan <= 6.1 ms budget).
    local h7_steps = 0
    local h7_worst = 0
    for _ = 1, 200 do
        local t0 = fake_now
        f_core_think()
        local dt = fake_now - t0
        if dt > h7_worst then
            h7_worst = dt
        end
        if dt > 0 then
            h7_steps = h7_steps + 1
        end
        clock = clock + (1 / 60)
        local ok_s, snap_s = TurretAmmoOrders.panel_snapshot()
        if ok_s and snap_s ~= nil then
            break
        end
    end
    check("H7 data precondition (match): core scan ran over several thinks (> 5)", h7_steps > 5, tostring(h7_steps))
    check("H7 data precondition (match): no think exceeded first-scan budget (<= 6.1 ms)",
        h7_worst <= 0.0061, string.format("%.3f ms", h7_worst * 1000))
    eq("H7 data precondition (match): GetItems called once during scan", sub_3k_get_items_calls, 1)
    -- After pass completes, core think does ZERO scan work!
    non_ammo_reads = {}
    for _ = 1, 10 do
        clock = clock + 0.05
        f_core_think()
    end
    eq("H7: core think stops after pass completes (0 extra GetItems)", sub_3k_get_items_calls, 1)
    eq("H7: core think stops after pass completes (0 item reads)", next(non_ammo_reads), nil)
    -- Next CrewAIOperate starts swap with 0 GetItems calls inside CrewAIOperate!
    local scans_before_swap_call = sub_3k_get_items_calls
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local h7_swap_ret = f_crew_patch.callback(t1_comp, h7_pt)
    print = real_print
    eq("H7 data precondition (match): gunner swap starts after scan", h7_swap_ret, false)
    eq("H7 data precondition (match): 0 GetItems inside CrewAIOperate on swap start",
        sub_3k_get_items_calls, scans_before_swap_call)
    eq("H7 data precondition (match): MoveItem built", #constructed_moves, h7_moves_before + 1)

    -- (b) With NO matching box aboard (steady scan <= 2.1 ms budget): 0 GetItems, no think over budget.
    print = function() end
    f_roundend_core()
    print = real_print
    -- Seed published once so the next gunner scan is a steady scan (2 ms budget).
    t1_shared_a.RemoveTag("ammowant:physicoriumammobox")
    t1_shared_a.AddTag("ammowant:coilgunammoboxexplosive") -- none aboard on sub_3k!
    clock = 400.0
    fake_now = 400.0
    -- Prime first scan via gunner, then advance > 5 s so no_candidate expires and published is stale -> steady scan.
    local h7_no_pt = { character = bot_alice, objective = make_operate_objective(bot_alice), PreventExecution = false }
    f_crew_patch.callback(t1_comp, h7_no_pt)
    for _ = 1, 200 do
        f_core_think()
        clock = clock + (1 / 60)
        local _, snap_n = TurretAmmoOrders.panel_snapshot()
        if snap_n ~= nil then
            break
        end
    end
    f_crew_patch.callback(t1_comp, h7_no_pt) -- caches no_candidate for 5 s
    clock = clock + 125.0 -- both no_candidate (5 s) and published (120 s) expired -> triggers STEADY scan!
    sub_3k_get_items_calls = 0
    local h7_no_moves_before = #constructed_moves
    eq("H7 data precondition (none): CrewAIOperate returns 0 values",
        select("#", f_crew_patch.callback(t1_comp, h7_no_pt)), 0)
    eq("H7 data precondition (none): 0 GetItems inside CrewAIOperate", sub_3k_get_items_calls, 0)
    local h7_steady_steps = 0
    local h7_steady_worst = 0
    local prev_comp_at = select(2, TurretAmmoOrders.panel_snapshot()).completed_at
    for _ = 1, 200 do
        local t0 = fake_now
        f_core_think()
        local dt = fake_now - t0
        if dt > h7_steady_worst then
            h7_steady_worst = dt
        end
        if dt > 0 then
            h7_steady_steps = h7_steady_steps + 1
        end
        clock = clock + (1 / 60)
        local _, snap_cur = TurretAmmoOrders.panel_snapshot()
        if snap_cur ~= nil and snap_cur.completed_at ~= prev_comp_at then
            break
        end
    end
    check("H7 data precondition (none): steady core scan ran over several thinks (> 5)",
        h7_steady_steps > 5, tostring(h7_steady_steps))
    check("H7 data precondition (none): no steady think exceeded 2 ms budget (<= 2.1 ms)",
        h7_steady_worst <= 0.0021, string.format("%.3f ms", h7_steady_worst * 1000))
    eq("H7 data precondition (none): 1 GetItems during steady scan", sub_3k_get_items_calls, 1)
    eq("H7 data precondition (none): CrewAIOperate after scan returns 0 values and 0 GetItems",
        select("#", f_crew_patch.callback(t1_comp, h7_no_pt)), 0)
    eq("H7 data precondition (none): still 0 extra GetItems inside CrewAIOperate", sub_3k_get_items_calls, 1)
    eq("H7 data precondition (none): 0 moves constructed", #constructed_moves, h7_no_moves_before)
    -- No-candidate stays cached within 5 s (no scan started even after > 2 s).
    clock = clock + 3.0
    f_crew_patch.callback(t1_comp, h7_no_pt)
    f_core_think()
    eq("H7: no_candidate cached 5 s does not re-scan at +3 s", sub_3k_get_items_calls, 1)

    -- H7: closing panel during a gunner's request must NOT lose the request; core think finishes it!
    -- Also verify core think and panel think NEVER both step the scan in the same frame!
    t1_shared_a.RemoveTag("ammowant:coilgunammoboxexplosive")
    t1_shared_a.AddTag("ammowant:physicoriumammobox")
    clock = clock + 125.0 -- stale (> 120 s)
    setting_hit_f = true
    f_think() -- reopens panel
    setting_hit_f = false
    -- Trigger gunner request while panel is open, then run core_think + panel_think in same frame!
    local scan_step_count = 0
    local orig_scan_step_spy = scan.step
    scan.step = function(scan_st, ops)
        scan_step_count = scan_step_count + 1
        return orig_scan_step_spy(scan_st, ops)
    end
    f_crew_patch.callback(t1_comp, h7_pt) -- sets gunner_scan_requested = true & request_pass
    -- Frame 1: core_think runs first, then panel_think runs -> at most ONE scan.step call in this frame!
    scan_step_count = 0
    f_core_think()
    f_think()
    eq("H7: core think and panel think never both step in one frame (open tick)", scan_step_count, 1)
    -- Frame 2: panel_stepping is now true -> core_think skips, panel_think steps -> still 1 scan.step!
    scan_step_count = 0
    f_core_think()
    f_think()
    eq("H7: core think skips while panel is stepping (1 step per frame)", scan_step_count, 1)
    -- Now CLOSE the panel mid-pass! Gunner request must NOT be lost!
    local prev_comp_h7_close = select(2, TurretAmmoOrders.panel_snapshot()).completed_at
    print = function() end
    find_f_widgets("Button", function(w) return w.Text == "X" end)[1].OnClicked()
    print = real_print
    local core_finished_after_close = false
    for _ = 1, 200 do
        f_core_think()
        clock = clock + (1 / 60)
        local _, snap_c = TurretAmmoOrders.panel_snapshot()
        if snap_c ~= nil and snap_c.completed_at ~= prev_comp_h7_close then
            core_finished_after_close = true
            break
        end
    end
    scan.step = orig_scan_step_spy
    eq("H7: closing panel mid-pass does not lose gunner request; core think finishes it",
        core_finished_after_close, true)

    -- H7: core think does NOT step while paused, and core step errors are caught, rate-limited,
    -- drop the pass, do not disable the mod, and never escape think.
    clock = clock + 125.0 -- stale (> 120 s)
    f_crew_patch.callback(t1_comp, h7_pt)
    Game.Paused = true
    local scans_paused = sub_3k_get_items_calls
    f_core_think()
    eq("H7: core think does not step while paused", sub_3k_get_items_calls, scans_paused)
    Game.Paused = false

    -- Error in core step: caught, logged once per ERROR_INTERVAL, drops pass, does NOT disable mod.
    local saved_clock_fn = TurretAmmoOrders.clock
    TurretAmmoOrders.clock = function() error("simulated core scan boom") end
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    f_core_think()
    print = real_print
    eq("H7: core step error logs one line", #printed, 1)
    check("H7: core step error logs error in core_scan without disabling",
        has_line(printed, "error in core_scan:") and not has_line(printed, "disabled for this round"),
        table.concat(printed, "|"))
    -- Second error within ERROR_INTERVAL (10 s) logs 0 lines (rate-limited).
    -- Step wall clock backwards slightly to end L1's 30 s fallback while mod_clock stays within ERROR_INTERVAL.
    clock = clock - 1.0
    f_crew_patch.callback(t1_comp, h7_pt)
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    f_core_think()
    print = real_print
    eq("H7: core step error rate-limited within ERROR_INTERVAL", #printed, 0)
    TurretAmmoOrders.clock = saved_clock_fn
    local _, st_after_core_err = TurretAmmoOrders.status_data()
    eq("H7: core step error did NOT disable mod", st_after_core_err.disabled, false)

    -- F6: roundEnd and stop clear all cached state -> next open shows "Reading turrets..." again!
    print = function() end
    f_roundend_core()
    f_roundend_panel()
    f_stop_core()
    f_stop_panel()
    print = real_print
    eq("F6: roundEnd/stop closes panel", #screen_children_f, 0)
    setting_hit_f = true
    clock = 100.0
    f_think()
    setting_hit_f = false
    eq("F6: after roundEnd/stop, next open starts fresh with Reading turrets...",
        #find_f_widgets("TextBlock", function(w) return w.Text == "Reading turrets..." end), 1)
    print = function() end
    f_stop_core()
    f_stop_panel()
    print = real_print
    TurretAmmoOrders.clock = function() return 0 end

    -- H7: F6 pressed in the very think in which the core already stepped the first scan: still one step.
    do
        f_roundend_core()
        clock = clock + 20.0
        local steps, orig_step = 0, scan.step
        scan.step = function(scan_st, ops)
            steps = steps + 1
            return orig_step(scan_st, ops)
        end
        f_crew_patch.callback(t1_comp, h7_no_pt)
        setting_hit_f = true
        f_core_think()
        f_think()
        setting_hit_f = false
        eq("H7: opening the panel in a core step's think steps the scan once", steps, 1)
        eq("H7 setup: that scan had published nothing yet", select(2, TurretAmmoOrders.panel_snapshot()), nil)
        steps = 0
        f_core_think()
        f_think()
        eq("H7: the next think steps once too", steps, 1)
        -- The panel's think runs first (LuaCs fixes no order) and fails after its step: the core must not step again.
        clock = clock + (1 / 60)
        f_crew_patch.callback(t1_comp, h7_no_pt)
        steps = 0
        local counting_step = scan.step
        scan.step = function(scan_st, ops)
            counting_step(scan_st, ops)
            error("step boom")
        end
        local frames_print = print
        print = function() end
        f_think()
        scan.step = counting_step
        f_core_think()
        print = frames_print
        eq("H7: a panel error in its own step leaves the core no second step", steps, 1)
        clock = clock + (1 / 60)
        f_core_think()
        eq("H7: the core takes over in the next frame", steps, 2)
        -- The panel opens first in a frame after a core step: last frame's mark must not cost it its step.
        clock = clock + (1 / 60)
        steps = 0
        setting_hit_f = true
        f_think()
        setting_hit_f = false
        f_core_think()
        eq("H7: panel first after a core frame still steps once", steps, 1)
        scan.step = orig_step
        setting_hit_f = true
        f_think()
        setting_hit_f = false
    end

    -- L8d (Data precondition: 3,000-item, 15-turret fixture, panel CLOSED, wanted box aboard):
    -- gunner freshness at completed_at + 14.9 s (pool used, no request), + 120.1 s (searching + request),
    -- and clock backwards.
    ;(function()
        local l_quiet = print
        print = function() end
        f_roundend_core()
        f_roundend_panel()
        print = l_quiet
        eq("L8d setup: panel closed", #screen_children_f, 0)
        TurretAmmoOrders.clock = fake_clock
        t1_shared_a.RemoveTag("ammowant:coilgunammoboxexplosive")
        t1_shared_a.AddTag("ammowant:physicoriumammobox")
        clock = 800.0
        fake_now = 800.0
        -- Complete a fresh core scan via gunner request.
        local pt_seed = {
            character = bot_alice,
            objective = make_operate_objective(bot_alice),
            PreventExecution = false,
        }
        eq("L8d setup: initial CrewAIOperate requests scan",
            select("#", f_crew_patch.callback(t1_comp, pt_seed)), 0)
        for _ = 1, 200 do
            f_core_think()
            clock = clock + (1 / 60)
            local _, snap_d = TurretAmmoOrders.panel_snapshot()
            if snap_d ~= nil then
                break
            end
        end
        local _, pub_d = TurretAmmoOrders.panel_snapshot()
        check("L8d setup: published snapshot exists", pub_d ~= nil and type(pub_d.completed_at) == "number")
        local comp_at = pub_d.completed_at

        -- At completed_at + 14.9 s: pool is fresh -> swap starts with 0 GetItems and 0 scan requests.
        local l8d_steps = 0
        local orig_step_l8d = scan.step
        scan.step = function(scan_st, ops_t)
            l8d_steps = l8d_steps + 1
            return orig_step_l8d(scan_st, ops_t)
        end
        clock = comp_at + 1.9
        sub_3k_get_items_calls = 0
        local moves_before_19 = #constructed_moves
        local pt_19 = { character = bot_alice, objective = make_operate_objective(bot_alice), PreventExecution = false }
        print = function() end
        local ret_19 = f_crew_patch.callback(t1_comp, pt_19)
        print = l_quiet
        eq("L8d (+1.9 s): pool used, swap starts", ret_19, false)
        eq("L8d (+1.9 s): MoveItem built", #constructed_moves, moves_before_19 + 1)
        eq("L8d (+1.9 s): 0 GetItems inside CrewAIOperate", sub_3k_get_items_calls, 0)
        f_core_think()
        eq("L8d (+1.9 s): no scan requested (0 scan.step)", l8d_steps, 0)

        -- Release t1 pending swap without clearing published (clear then set invalidates decision cache too).
        print = function() end
        TurretAmmoOrders.clear(1)
        TurretAmmoOrders.set(1, "physicoriumammobox")
        print = l_quiet

        -- At completed_at + 120.1 s: stale -> CrewAIOperate requests scan and core think steps it.
        clock = comp_at + 2.1
        sub_3k_get_items_calls = 0
        l8d_steps = 0
        local pt_21 = { character = bot_alice, objective = make_operate_objective(bot_alice), PreventExecution = false }
        eq("L8d (+2.1 s): stale pool returns 0 values (searching)",
            select("#", f_crew_patch.callback(t1_comp, pt_21)), 0)
        eq("L8d (+2.1 s): 0 GetItems inside CrewAIOperate", sub_3k_get_items_calls, 0)
        f_core_think()
        eq("L8d (+2.1 s): scan requested and stepped once", l8d_steps, 1)
        -- Finish that pass so completed_at updates.
        for _ = 1, 200 do
            clock = clock + (1 / 60)
            f_core_think()
            local _, snap_d2 = TurretAmmoOrders.panel_snapshot()
            if snap_d2 ~= nil and snap_d2.completed_at ~= comp_at then
                pub_d = snap_d2
                break
            end
        end
        check("L8d setup: second pass completed", pub_d.completed_at ~= comp_at)

        -- Clock backwards (< completed_at): requests scan and core think steps it.
        clock = pub_d.completed_at - 0.5
        sub_3k_get_items_calls = 0
        l8d_steps = 0
        local pt_back = {
            character = bot_alice,
            objective = make_operate_objective(bot_alice),
            PreventExecution = false,
        }
        eq("L8d (clock backwards): returns 0 values (searching)",
            select("#", f_crew_patch.callback(t1_comp, pt_back)), 0)
        eq("L8d (clock backwards): 0 GetItems inside CrewAIOperate", sub_3k_get_items_calls, 0)
        f_core_think()
        eq("L8d (clock backwards): scan requested and stepped once", l8d_steps, 1)
        scan.step = orig_step_l8d
    end)()

    -- L1 (Data precondition: 3,000-item, 15-turret fixture, panel CLOSED, wanted box aboard):
    -- after a forced core scan error the gunner still starts the swap via direct search, the failing scan
    -- is not stepped again within 30 s, decision caches as usual, shared scan is retried after 30 s,
    -- a backwards clock ends the window, and reset_runtime_state clears it.
    ;(function()
        local l_quiet = print
        print = function() end
        f_roundend_core()
        f_roundend_panel()
        print = l_quiet
        TurretAmmoOrders.clock = function() return 0 end
        t1_shared_a.AddTag("ammowant:physicoriumammobox")
        t4_turret.AddTag("ammowant:coilgunammoboxexplosive") -- none aboard on sub_3k
        local t4_comp_l1 = t4_turret.GetComponentString("Turret")
        clock = 900.0
        sub_3k_get_items_calls = 0

        local l1_step_calls = 0
        local l1_force_error = true
        local orig_step_l1 = scan.step
        scan.step = function(scan_st, ops_t)
            l1_step_calls = l1_step_calls + 1
            if l1_force_error then
                error("forced L1 core scan error", 0)
            end
            return orig_step_l1(scan_st, ops_t)
        end

        -- Gunner triggers a scan request, then core think catches the forced error.
        local pt_l1_seed = {
            character = bot_alice,
            objective = make_operate_objective(bot_alice),
            PreventExecution = false,
        }
        eq("L1 setup: initial CrewAIOperate requests scan",
            select("#", f_crew_patch.callback(t1_comp, pt_l1_seed)), 0)
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        f_core_think()
        print = l_quiet
        eq("L1 setup: failing core scan stepped once", l1_step_calls, 1)
        check("L1 setup: error logged without disabling mod",
            has_line(printed, "error in core_scan:") and not has_line(printed, "disabled for this round"),
            table.concat(printed, "|"))

        -- Within 30 s (+1 s): gunner STILL starts swap via direct search and sets NO scan request.
        l1_step_calls = 0
        sub_3k_get_items_calls = 0
        clock = 901.0
        local moves_l1 = #constructed_moves
        local pt_l1_swap = {
            character = bot_alice,
            objective = make_operate_objective(bot_alice),
            PreventExecution = false,
        }
        print = function() end
        local ret_l1 = f_crew_patch.callback(t1_comp, pt_l1_swap)
        print = l_quiet
        eq("L1 (+1 s): gunner still starts swap after core scan error", ret_l1, false)
        eq("L1 (+1 s): MoveItem constructed via direct search", #constructed_moves, moves_l1 + 1)
        eq("L1 (+1 s): direct search read main sub items once", sub_3k_get_items_calls, 1)

        -- Failing scan is NOT stepped again anywhere within 30 s (+5 s, +15 s, +29.9 s).
        -- Also verify decision caching works during the fallback window (no_candidate cached for 5 s on t4).
        clock = 905.0
        f_core_think()
        local pt_l1_t4 = {
            character = bot_alice,
            objective = make_operate_objective(bot_alice),
            PreventExecution = false,
        }
        sub_3k_get_items_calls = 0
        eq("L1 (+5 s, no candidate): direct search returns 0 values",
            select("#", f_crew_patch.callback(t4_comp_l1, pt_l1_t4)), 0)
        eq("L1 (+5 s, no candidate): direct search ran once", sub_3k_get_items_calls, 1)
        clock = 907.0
        f_crew_patch.callback(t4_comp_l1, pt_l1_t4)
        eq("L1 (+7 s, cached): decision cached as usual (0 extra GetItems)", sub_3k_get_items_calls, 1)
        clock = 929.9
        f_core_think()
        eq("L1 (within 30 s): failing scan was NOT stepped again", l1_step_calls, 0)

        -- After 30 s (+30.0 s): shared scan is tried again!
        clock = 930.0
        sub_3k_get_items_calls = 0
        l1_force_error = false
        eq("L1 (+30.0 s): shared scan tried again (returns 0 values)",
            select("#", f_crew_patch.callback(t4_comp_l1, pt_l1_t4)), 0)
        eq("L1 (+30.0 s): 0 direct GetItems inside CrewAIOperate", sub_3k_get_items_calls, 0)
        f_core_think()
        eq("L1 (+30.0 s): core think steps shared scan again", l1_step_calls, 1)

        -- Backwards clock ends the 30 s fallback window immediately.
        l1_force_error = true
        clock = 960.0
        print = function() end
        f_roundend_core()
        print = l_quiet
        f_crew_patch.callback(t4_comp_l1, pt_l1_t4)
        print = function() end
        f_core_think() -- sets core_scan_failed_at = 960.0
        print = l_quiet
        l1_step_calls = 0
        l1_force_error = false
        clock = 959.0 -- clock went backwards!
        sub_3k_get_items_calls = 0
        eq("L1 (clock backwards): fallback window ended (returns 0 values)",
            select("#", f_crew_patch.callback(t4_comp_l1, pt_l1_t4)), 0)
        eq("L1 (clock backwards): 0 direct GetItems inside CrewAIOperate", sub_3k_get_items_calls, 0)
        f_core_think()
        eq("L1 (clock backwards): shared scan stepped immediately", l1_step_calls, 1)

        -- reset_runtime_state (roundEnd) clears the 30 s fallback window.
        l1_force_error = true
        clock = 1000.0
        print = function() end
        f_roundend_core()
        print = l_quiet
        f_crew_patch.callback(t4_comp_l1, pt_l1_t4)
        print = function() end
        f_core_think() -- sets core_scan_failed_at = 1000.0
        f_roundend_core() -- reset_runtime_state clears core_scan_failed_at
        print = l_quiet
        l1_step_calls = 0
        l1_force_error = false
        clock = 1001.0 -- only +1 s after error, but reset cleared the window!
        sub_3k_get_items_calls = 0
        eq("L1 (after reset_runtime_state): returns 0 values (no fallback)",
            select("#", f_crew_patch.callback(t4_comp_l1, pt_l1_t4)), 0)
        eq("L1 (after reset_runtime_state): 0 direct GetItems inside CrewAIOperate", sub_3k_get_items_calls, 0)
        f_core_think()
        eq("L1 (after reset_runtime_state): shared scan stepped immediately", l1_step_calls, 1)

        t4_turret.RemoveTag("ammowant:coilgunammoboxexplosive")
        scan.step = orig_step_l1
    end)()

    -- L2: same-frame core error returns { state = "error", error = <text> } to api_panel_step,
    -- and the panel keeps its existing "error" handling (shows error placeholder, stays open, no second scan.step).
    ;(function()
        local l_quiet = print
        print = function() end
        f_roundend_core()
        f_roundend_panel()
        print = l_quiet
        TurretAmmoOrders.clock = function() return 0 end
        t1_shared_a.AddTag("ammowant:physicoriumammobox")
        clock = 1100.0

        local l2_steps = 0
        local orig_step_l2 = scan.step
        scan.step = function()
            l2_steps = l2_steps + 1
            error("forced L2 same-frame boom", 0)
        end
        local pt_l2 = {
            character = bot_alice,
            objective = make_operate_objective(bot_alice),
            PreventExecution = false,
        }
        f_crew_patch.callback(t1_comp, pt_l2)
        print = function() end
        f_core_think() -- catches error at clock 1100.0
        print = l_quiet
        eq("L2 setup: core stepped once", l2_steps, 1)

        -- Subcase 1: direct api_panel_step in same frame gets state="error" and error text, no second scan.step.
        local l2_res = TurretAmmoOrders.panel_step()
        eq("L2: same-frame panel_step state is error", l2_res.state, "error")
        check("L2: same-frame panel_step carries error text",
            type(l2_res.error) == "string" and string.find(l2_res.error, "forced L2 same-frame boom", 1, true) ~= nil,
            tostring(l2_res.error))
        eq("L2: no second scan.step in same frame", l2_steps, 1)
        TurretAmmoOrders.panel_pause()

        -- Subcase 2: panel opens in the same frame a core error happened -> stays open and displays error text!
        print = function() end
        f_roundend_core()
        f_roundend_panel()
        print = l_quiet
        clock = 1120.0
        l2_steps = 0
        f_crew_patch.callback(t1_comp, pt_l2)
        print = function() end
        f_core_think()
        setting_hit_f = true
        f_think() -- opens panel in same frame -> step_refresh() calls panel_step() -> sees state="error"!
        setting_hit_f = false
        print = l_quiet
        eq("L2 panel: panel stays open on same-frame core error", #screen_children_f, 1)
        eq("L2 panel: no second scan.step in same frame", l2_steps, 1)
        check("L2 panel: existing error placeholder shows core error text",
            #find_f_widgets("TextBlock", function(w)
                return w.Text == "forced L2 same-frame boom"
            end) == 1)
        print = function() end
        find_f_widgets("Button", function(w) return w.Text == "X" end)[1].OnClicked()
        print = l_quiet
        scan.step = orig_step_l2
    end)()

    -- L8c: core completes a pass, panel steps in the same frame -> panel gets the rows, no second scan.step.
    ;(function()
        local l_quiet = print
        print = function() end
        f_roundend_core()
        f_roundend_panel()
        print = l_quiet
        TurretAmmoOrders.clock = function() return 0 end -- still clock so scan completes quickly
        t1_shared_a.AddTag("ammowant:physicoriumammobox")
        clock = 1200.0
        local pt_l8c = {
            character = bot_alice,
            objective = make_operate_objective(bot_alice),
            PreventExecution = false,
        }
        -- Open panel first so it has an active list_box (showing "Reading turrets..."), then pause panel_stepping
        -- so core can finish the pass in one frame and panel steps in that exact same frame.
        local l8c_steps = 0
        local orig_step_l8c = scan.step
        scan.step = function(scan_st, ops_t)
            l8c_steps = l8c_steps + 1
            return orig_step_l8c(scan_st, ops_t)
        end
        -- First open panel (steps once; 3,000 items capped at 300 -> still working, showing "Reading turrets...").
        setting_hit_f = true
        f_think()
        setting_hit_f = false
        eq("L8c setup: panel open and showing Reading turrets...",
            #find_f_widgets("TextBlock", function(w) return w.Text == "Reading turrets..." end), 1)
        -- Trigger gunner request and pause panel stepping so core takes over stepping this pass.
        f_crew_patch.callback(t1_comp, pt_l8c)
        TurretAmmoOrders.panel_pause()
        -- Step core until the exact frame where core completes the pass (WITHOUT advancing clock after completion).
        local completed_in_core = false
        for _ = 1, 200 do
            clock = clock + (1 / 60)
            l8c_steps = 0
            f_core_think()
            local _, snap_c = TurretAmmoOrders.panel_snapshot()
            if snap_c ~= nil then
                completed_in_core = true
                break
            end
        end
        eq("L8c setup: core completed the pass", completed_in_core, true)
        eq("L8c setup: core used 1 scan.step on completion frame", l8c_steps, 1)
        -- In the EXACT SAME FRAME (same clock!), panel thinks -> api_panel_step returns ready with 0 extra scan.step!
        f_think()
        eq("L8c: panel stepping in same frame did NO second scan.step", l8c_steps, 1)
        -- Draw thinks spread-build the 14 loader-backed rows received from core's same-frame completion (N1: 2/think)!
        clock = clock + (1 / 60)
        f_think()
        eq("L8c/N1: first draw think renders first 2 rows from core's completed pass",
            #find_f_row_names(), 2)
        for _ = 1, 6 do
            clock = clock + (1 / 60)
            f_think()
        end
        eq("L8c: panel rendered all 14 loader-backed rows from core's completed pass",
            #find_f_row_names(), 14)
        print = function() end
        find_f_widgets("Button", function(w) return w.Text == "X" end)[1].OnClicked()
        print = l_quiet
        scan.step = orig_step_l8c
    end)()

    -- N1, N2, N3 tests on the 3,000-item / 15-turret (14 shown rows) fixture (Data Precondition).
    ;(function()
        local n_quiet = print
        local function check_all_lgs_top_down(label)
            local ok_after = true
            local ok_td = true
            for _, lg in ipairs(created_layout_groups) do
                if lg._recalc_count < 1 or lg._recalc_seq <= lg._last_child_seq then
                    ok_after = false
                end
                if lg.Parent ~= nil and lg.Parent._kind == "LayoutGroup" then
                    if lg._recalc_seq <= lg.Parent._recalc_seq then
                        ok_td = false
                    end
                end
            end
            eq(label .. ": every LayoutGroup recalculated after last child", ok_after, true)
            eq(label .. ": LayoutGroups recalculated top-down", ok_td, true)
        end
        local function find_row_btn(row_idx, pred)
            local rf = active_list_box.Content.Children[row_idx]
            local out = {}
            find_in_f(rf, function(w) return w._kind == "Button" and pred(w) end, out)
            return out[1]
        end
        local function find_row_dd(row_idx)
            local rf = active_list_box.Content.Children[row_idx]
            local out = {}
            find_in_f(rf, function(w) return w._kind == "DropDown" end, out)
            return out[1]
        end
        local function collect_row_names()
            local names = {}
            for _, tb in ipairs(find_f_row_names()) do
                names[#names + 1] = tb.Text
            end
            return names
        end
        local function close_panel_quiet()
            local xs = find_f_widgets("Button", function(w) return w.Text == "X" end)
            if #xs > 0 then
                print = function() end
                xs[1].OnClicked()
                print = n_quiet
            end
        end
        local function open_with_toggle()
            setting_hit_f = true
            f_think()
            setting_hit_f = false
        end
        local function find_turret_by_name(name)
            for _, it in ipairs(sub_3k_raw_items) do
                if it.Name == name then
                    return it
                end
            end
            return nil
        end
        local t5_turret = find_turret_by_name("Coilgun 5")
        local t6_turret = find_turret_by_name("Coilgun 6")
        local t10_turret = find_turret_by_name("Flak Cannon 10")
        check("N1-N3 setup: found Coilgun 5, Coilgun 6, Flak Cannon 10",
            t5_turret ~= nil and t6_turret ~= nil and t10_turret ~= nil)

        -- Reset round cleanly and run initial scan so published snapshot has all 14 rows with clean tags.
        print = function() end
        f_roundend_core()
        f_roundend_panel()
        print = n_quiet
        local clean_turrets = {
            t1_shared_a, t2_shared_b, t3_state.turret, t4_turret, t5_turret, t6_turret, t10_turret,
        }
        for _, tur in ipairs(clean_turrets) do
            tur.RemoveTag("ammowant:physicoriumammobox")
            tur.RemoveTag("ammowant:coilgunammoboxpiercing")
            tur.RemoveTag("ammowant:coilgunharpoonbox")
            tur.RemoveTag("ammowant:flakcannonammoboxexplosive")
        end
        TurretAmmoOrders.clock = function() return 0 end
        clock = 1300.0
        open_with_toggle()
        last_step_completed = false
        for _ = 1, 200 do
            if last_step_completed then break end
            clock = clock + (1 / 60)
            f_think()
        end
        eq("N1 setup: initial scan completed", last_step_completed, true)

        -- N1a: first draw builds 2 rows per think in order, each laid out in its build think, built rows work at once.
        local expected_counts = { 2, 4, 6, 8, 10, 12, 14 }
        for step_i = 1, 7 do
            reset_gui_metrics()
            clock = clock + (1 / 60)
            f_think()
            eq("N1a: first-draw think " .. tostring(step_i) .. " row count",
                #active_list_box.Content.Children, expected_counts[step_i])
            check_all_lgs_top_down("N1a first-draw think " .. tostring(step_i))
            if step_i == 1 then
                -- Row 1 works at once before rows 3..14 exist!
                local r1_phys = find_row_btn(1, function(w)
                    return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
                end)
                check("N1a: row 1 tile exists and works on think 1", r1_phys ~= nil)
                r1_phys.OnClicked()
                eq("N1a: clicking row 1 on think 1 sets tag immediately",
                    t1_shared_a.HasTag("ammowant:physicoriumammobox"), true)
                -- Clear row 1 back so state stays clean.
                find_row_btn(1, function(w)
                    return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
                end).OnClicked()
                eq("N1a: row 1 cleared cleanly on think 1",
                    t1_shared_a.HasTag("ammowant:physicoriumammobox"), false)
                eq("N1a: clicking row 1 on think 1 kept row count at 2 (no duplicates)",
                    #active_list_box.Content.Children, 2)
            end
        end
        local baseline_names = collect_row_names()
        eq("N1a: all 14 rows present in order", #baseline_names, 14)

        -- N1 budget: when one row already uses the think's build time, each think builds one row and all still arrive.
        close_panel_quiet()
        do
            local slow_t = 0
            TurretAmmoOrders.clock = function()
                slow_t = slow_t + 0.010
                return slow_t
            end
            open_with_toggle()
            local max_step, prev = #active_list_box.Content.Children, #active_list_box.Content.Children
            eq("N1 budget: slow opening think builds 1 row", prev, 1)
            for _ = 1, 20 do
                if #active_list_box.Content.Children >= 14 then break end
                clock = clock + (1 / 60)
                f_think()
                local n = #active_list_box.Content.Children
                max_step = math.max(max_step, n - prev)
                prev = n
            end
            eq("N1 budget: never more than 1 slow row per think", max_step, 1)
            eq("N1 budget: all 14 rows still arrive", prev, 14)
            TurretAmmoOrders.clock = function() return 0 end
        end

        -- N1a (reopen with data): builds first 2 rows in opening think, then 2 per think until 14, laid out each think.
        close_panel_quiet()
        reset_gui_metrics()
        open_with_toggle()
        eq("N1a reopen: opening think builds exactly 2 rows", #active_list_box.Content.Children, 2)
        check_all_lgs_top_down("N1a reopen think 1")
        for step_i = 2, 7 do
            reset_gui_metrics()
            clock = clock + (1 / 60)
            f_think()
            eq("N1a reopen: think " .. tostring(step_i) .. " row count",
                #active_list_box.Content.Children, expected_counts[step_i])
            check_all_lgs_top_down("N1a reopen think " .. tostring(step_i))
        end
        eq("N1a reopen: exact same 14 rows in order",
            table.concat(collect_row_names(), "|"), table.concat(baseline_names, "|"))

        -- N1b: click interruption in the middle of spread building (4 of 14 rows built -> click row 3 to show Send).
        close_panel_quiet()
        open_with_toggle() -- rows 1..2
        clock = clock + (1 / 60)
        f_think() -- rows 3..4
        eq("N1b setup: 4 rows built mid-build", #active_list_box.Content.Children, 4)
        local r3_frame_mid = active_list_box.Content.Children[3]
        local r4_child_mid = active_list_box.Content.Children[4].Children[1]
        reset_gui_metrics()
        local r3_phys = find_row_btn(3, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end)
        r3_phys.OnClicked()
        eq("N1b: click mid-build did not reset list (still 4 rows, 0 content clears)",
            #active_list_box.Content.Children, 4)
        eq("N1b: click mid-build had 0 full-list clears", content_clear_calls, 0)
        eq("N1b: click mid-build rebuilt row 3 inside existing row_frame",
            active_list_box.Content.Children[3], r3_frame_mid)
        eq("N1b: click mid-build showed Send on row 3 immediately", find_row_dd(3) ~= nil, true)
        eq("N1b: click mid-build left row 4 untouched",
            active_list_box.Content.Children[4].Children[1], r4_child_mid)
        for _ = 1, 5 do
            clock = clock + (1 / 60)
            f_think()
        end
        eq("N1b: finished building all 14 rows with no duplicates or missing rows",
            table.concat(collect_row_names(), "|"), table.concat(baseline_names, "|"))
        eq("N1b: row 3 kept its mid-build click state (Send present)", find_row_dd(3) ~= nil, true)
        -- Clear row 3 tag.
        find_row_btn(3, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end).OnClicked()

        -- N1c: newer data interruption in the middle of spread building (unbuilt row 10 updated in published data,
        -- then delivered mid-build -> remaining rows build from newest data, no stale/duplicate/missing row).
        close_panel_quiet()
        open_with_toggle() -- rows 1..2
        clock = clock + (1 / 60)
        f_think() -- rows 3..4
        eq("N1c setup: 4 rows built mid-build", #active_list_box.Content.Children, 4)
        -- Mutate unbuilt row 10 (Flak 10) in published data before it is built, then trigger click refresh on row 1.
        TurretAmmoOrders.set(10, "flakcannonammoboxexplosive", { turret_id = t10_turret.ID })
        TurretAmmoOrders.panel_refresh_row(t10_turret.ID)
        find_row_btn(1, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end).OnClicked()
        for _ = 1, 5 do
            clock = clock + (1 / 60)
            f_think()
        end
        eq("N1c: exact 14 rows after mid-build newer data",
            table.concat(collect_row_names(), "|"), table.concat(baseline_names, "|"))
        eq("N1c: unbuilt row 10 was built from newest data (Send dropdown shown)", find_row_dd(10) ~= nil, true)
        -- Clean up row 1 & row 10 tags.
        find_row_btn(1, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end).OnClicked()
        find_row_btn(10, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 14) == "Explosive Flak"
        end).OnClicked()

        -- N1c subcase 2: newer data with a shorter turret list arrives mid-build -> cleanly rebuilds newest 13 rows.
        close_panel_quiet()
        open_with_toggle() -- rows 1..2
        clock = clock + (1 / 60)
        f_think() -- rows 3..4
        local real_refresh_n1c = TurretAmmoOrders.panel_refresh_row
        TurretAmmoOrders.panel_refresh_row = function(tid)
            local ok_r, data_r = real_refresh_n1c(tid)
            if ok_r and type(data_r) == "table" and type(data_r.turrets) == "table" then
                local trimmed = {}
                for _, entry in ipairs(data_r.turrets) do
                    if entry.turret_id ~= t10_turret.ID then
                        trimmed[#trimmed + 1] = entry
                    end
                end
                return true, { turrets = trimmed, bots = data_r.bots, completed_at = data_r.completed_at }
            end
            return ok_r, data_r
        end
        find_row_btn(1, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end).OnClicked()
        TurretAmmoOrders.panel_refresh_row = real_refresh_n1c
        eq("N1c-2: mid-build turret-list change restarted spread build at 2 rows", #active_list_box.Content.Children, 2)
        for _ = 1, 6 do
            clock = clock + (1 / 60)
            f_think()
        end
        eq("N1c-2: finished exact 13 rows from newest shorter list (no duplicates/stale)",
            #active_list_box.Content.Children, 13)
        -- Clean up row 1 tag and restore full 14 rows via reopen with real snapshot.
        t1_shared_a.RemoveTag("ammowant:physicoriumammobox")
        TurretAmmoOrders.panel_refresh_row(t1_shared_a.ID)

        -- N1d: close interruption in the middle of spread building -> closes cleanly, reopen builds exact 14 rows.
        close_panel_quiet()
        open_with_toggle() -- rows 1..2
        clock = clock + (1 / 60)
        f_think() -- rows 3..4
        eq("N1d setup: 4 rows built before close", #active_list_box.Content.Children, 4)
        close_panel_quiet()
        eq("N1d: panel closed cleanly mid-build", #screen_children_f, 0)
        for _ = 1, 5 do
            clock = clock + (1 / 60)
            f_think()
        end
        eq("N1d: closed panel stays closed with 0 widgets built", #screen_children_f, 0)
        open_with_toggle()
        eq("N1d: reopen after mid-build close starts fresh at 2 rows", #active_list_box.Content.Children, 2)
        for _ = 1, 6 do
            clock = clock + (1 / 60)
            f_think()
        end
        eq("N1d: reopen finishes exact 14 rows (no duplicates/missing)",
            table.concat(collect_row_names(), "|"), table.concat(baseline_names, "|"))

        -- N1e: roundEnd interruption in the middle of spread building -> clears cleanly, next round builds 14 rows.
        close_panel_quiet()
        open_with_toggle() -- rows 1..2
        clock = clock + (1 / 60)
        f_think() -- rows 3..4
        eq("N1e setup: 4 rows built before roundEnd", #active_list_box.Content.Children, 4)
        print = function() end
        f_roundend_core()
        f_roundend_panel()
        print = n_quiet
        eq("N1e: roundEnd mid-build closed panel cleanly", #screen_children_f, 0)
        clock = 1400.0
        open_with_toggle()
        eq("N1e: next round open shows Reading turrets...",
            #find_f_widgets("TextBlock", function(w) return w.Text == "Reading turrets..." end), 1)
        last_step_completed = false
        for _ = 1, 200 do
            if last_step_completed then break end
            clock = clock + (1 / 60)
            f_think()
        end
        for _ = 1, 7 do
            clock = clock + (1 / 60)
            f_think()
        end
        eq("N1e: next round builds exact 14 rows with no stale/duplicate rows",
            table.concat(collect_row_names(), "|"), table.concat(baseline_names, "|"))

        -- N2a (Data Precondition): click making Send appear on row 3 rebuilds row 3 ONLY, inside its existing
        -- row_frame, preserving all 13 other rows' widgets and BarScroll.
        active_list_box.BarScroll = 0.65
        local saved_frames_n2 = {}
        local saved_first_child_n2 = {}
        for i = 1, 14 do
            saved_frames_n2[i] = active_list_box.Content.Children[i]
            saved_first_child_n2[i] = saved_frames_n2[i].Children[1]
        end
        reset_gui_metrics()
        find_row_btn(3, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end).OnClicked()
        eq("N2a: click showing Send on row 3 does 0 full-list clears", content_clear_calls, 0)
        eq("N2a: click showing Send on row 3 clears exactly 1 row frame", clear_children_calls, 1)
        eq("N2a: cleared widget is row 3's existing row_frame", cleared_widgets[saved_frames_n2[3]] or 0, 1)
        eq("N2a: row 3 reused its existing row_frame", active_list_box.Content.Children[3], saved_frames_n2[3])
        check("N2a: row 3 children were rebuilt and Send appeared",
            saved_frames_n2[3].Children[1] ~= saved_first_child_n2[3] and find_row_dd(3) ~= nil)
        check_all_lgs_top_down("N2a row 3 rebuild")
        local others_intact_n2a = true
        for i = 1, 14 do
            if i ~= 3 then
                if active_list_box.Content.Children[i] ~= saved_frames_n2[i]
                    or saved_frames_n2[i].Children[1] ~= saved_first_child_n2[i] then
                    others_intact_n2a = false
                end
            end
        end
        eq("N2a: all 13 other rows kept their exact row_frame and child widgets", others_intact_n2a, true)
        eq("N2a: BarScroll preserved across one-row rebuild", active_list_box.BarScroll, 0.65)
        -- Clear row 3 and drain any pending updates.
        find_row_btn(3, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end).OnClicked()
        for _ = 1, 5 do clock = clock + (1 / 60); f_think() end

        -- N2b: multi-row structural change rebuilds ONLY the changed rows at most ROWS_PER_BUILD=2 per think,
        -- keeping unchanged rows and BarScroll intact.
        t4_turret.AddTag("ammowant:physicoriumammobox")
        t5_turret.AddTag("ammowant:physicoriumammobox")
        t6_turret.AddTag("ammowant:physicoriumammobox")
        active_list_box.BarScroll = 0.37
        local saved_n2b_frames = {}
        local saved_n2b_children = {}
        for i = 1, 14 do
            saved_n2b_frames[i] = active_list_box.Content.Children[i]
            saved_n2b_children[i] = saved_n2b_frames[i].Children[1]
        end
        clock = clock + 1.5
        last_step_completed = false
        for _ = 1, 200 do
            f_think()
            if last_step_completed then break end
            clock = clock + (1 / 60)
        end
        -- Draw think 1: models only (0 clears).
        reset_gui_metrics()
        clock = clock + (1 / 60)
        f_think()
        eq("N2b: draw think 1 builds models only (0 clears)", clear_children_calls, 0)
        -- Draw think 2: rebuilds rows 4 and 5 (at most ROWS_PER_BUILD = 2).
        reset_gui_metrics()
        clock = clock + (1 / 60)
        f_think()
        eq("N2b: draw think 2 rebuilds 2 rows (rows 4 & 5)", clear_children_calls, 2)
        eq("N2b: draw think 2 has 0 full-list clears", content_clear_calls, 0)
        eq("N2b: draw think 2 rebuilt row 4", cleared_widgets[saved_n2b_frames[4]] or 0, 1)
        eq("N2b: draw think 2 rebuilt row 5", cleared_widgets[saved_n2b_frames[5]] or 0, 1)
        check_all_lgs_top_down("N2b draw think 2")
        -- Draw think 3: rebuilds row 6 (1 row).
        reset_gui_metrics()
        clock = clock + (1 / 60)
        f_think()
        eq("N2b: draw think 3 rebuilds remaining row 6 (1 clear)", clear_children_calls, 1)
        eq("N2b: draw think 3 rebuilt row 6", cleared_widgets[saved_n2b_frames[6]] or 0, 1)
        local unchanged_intact_n2b = true
        for i = 1, 14 do
            if i < 4 or i > 6 then
                if active_list_box.Content.Children[i] ~= saved_n2b_frames[i]
                    or saved_n2b_frames[i].Children[1] ~= saved_n2b_children[i] then
                    unchanged_intact_n2b = false
                end
            end
        end
        eq("N2b: all 11 unchanged rows kept their exact widgets", unchanged_intact_n2b, true)
        eq("N2b: BarScroll preserved across multi-row partial rebuild", active_list_box.BarScroll, 0.37)
        for _ = 1, 5 do clock = clock + (1 / 60); f_think() end

        -- N2c: clicked row rebuilds FIRST and in the click's own think even when earlier rows are also dirty.
        t4_turret.RemoveTag("ammowant:physicoriumammobox")
        t5_turret.RemoveTag("ammowant:physicoriumammobox")
        clock = clock + 1.5
        last_step_completed = false
        for _ = 1, 200 do
            f_think()
            if last_step_completed then break end
            clock = clock + (1 / 60)
        end
        -- Unpack models (draw think 1 -> dirty_rebuild[4]=true, dirty_rebuild[5]=true; not rebuilt yet!).
        clock = clock + (1 / 60)
        f_think()
        -- Now click row 6 to clear Physicorium BEFORE draw think 2 runs -> row 6 must rebuild FIRST in click's think!
        local f4_n2c = active_list_box.Content.Children[4]
        local f5_n2c = active_list_box.Content.Children[5]
        local f6_n2c = active_list_box.Content.Children[6]
        reset_gui_metrics()
        find_row_btn(6, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end).OnClicked()
        eq("N2c: clicked row 6 rebuilt FIRST in click's own think", cleared_widgets[f6_n2c] or 0, 1)
        eq("N2c: earlier dirty row 4 waited for next think", cleared_widgets[f4_n2c] or 0, 0)
        eq("N2c: earlier dirty row 5 waited for next think", cleared_widgets[f5_n2c] or 0, 0)
        eq("N2c: row 6 Send disappeared immediately in click's own think", find_row_dd(6), nil)
        -- Next think rebuilds rows 4 and 5!
        reset_gui_metrics()
        clock = clock + (1 / 60)
        f_think()
        eq("N2c: next think rebuilt rows 4 and 5 (2 clears)", clear_children_calls, 2)
        eq("N2c: row 4 rebuilt on next think", cleared_widgets[f4_n2c] or 0, 1)
        eq("N2c: row 5 rebuilt on next think", cleared_widgets[f5_n2c] or 0, 1)
        for _ = 1, 5 do clock = clock + (1 / 60); f_think() end

        -- N2d: full rebuild happens when turret order changes (same turret IDs, swapped order of rows 3 & 4).
        local real_step_n2d = TurretAmmoOrders.panel_step
        local swapped_once = false
        local function swapping_step(on_before)
            local res = real_step_n2d(on_before)
            if not swapped_once and type(res) == "table" and res.completed == true and type(res.data) == "table" then
                swapped_once = true
                local tcopy = {}
                for idx_t = 1, #res.data.turrets do
                    tcopy[idx_t] = res.data.turrets[idx_t]
                end
                tcopy[3], tcopy[4] = tcopy[4], tcopy[3]
                res = {
                    state = res.state, did_work = res.did_work, completed = true,
                    items_in_pass = res.items_in_pass,
                    data = { turrets = tcopy, bots = res.data.bots, completed_at = res.data.completed_at },
                }
            end
            return res
        end
        local function deliver_swapped_pass()
            swapped_once = false
            TurretAmmoOrders.panel_step = swapping_step
            clock = clock + 1.5
            last_step_completed = false
            for _ = 1, 200 do
                f_think()
                if last_step_completed then break end
                clock = clock + (1 / 60)
            end
            TurretAmmoOrders.panel_step = real_step_n2d
        end
        active_list_box.BarScroll = 0.5
        deliver_swapped_pass()
        eq("N2d setup: intercepted completed pass with swapped order", swapped_once, true)
        reset_gui_metrics()
        clock = clock + (1 / 60)
        f_think()
        eq("N2d: changed turret order triggers 1 full-list ClearChildren", content_clear_calls, 1)
        eq("N2d: full rebuild spreads at 2 rows on first think", #active_list_box.Content.Children, 2)
        active_list_box.BarScroll = 0 -- the game resets the bar while the list is short
        for _ = 1, 6 do clock = clock + (1 / 60); f_think() end
        local swapped_names = collect_row_names()
        eq("N2d: swapped order has Coilgun 4 at row 3 and Coilgun 3 at row 4",
            swapped_names[3] .. "|" .. swapped_names[4], "Coilgun 4|Coilgun 3")
        eq("N2d: scroll position restored once the last row is built", active_list_box.BarScroll, 0.5)
        -- Restore original order via next normal pass.
        clock = clock + 1.5
        last_step_completed = false
        for _ = 1, 200 do
            f_think()
            if last_step_completed then break end
            clock = clock + (1 / 60)
        end
        for _ = 1, 7 do clock = clock + (1 / 60); f_think() end

        -- N2e: a second full rebuild that interrupts the first keeps the scroll position still to be restored.
        active_list_box.BarScroll = 0.5
        deliver_swapped_pass()
        clock = clock + (1 / 60)
        f_think()
        eq("N2e setup: rebuild with the swapped order is under way", #active_list_box.Content.Children, 2)
        active_list_box.BarScroll = 0
        reset_gui_metrics()
        find_row_btn(1, function(w) return type(w.ToolTip) == "string" and w._kind == "Button" end).OnClicked()
        eq("N2e setup: the click brings back the published order with a full rebuild", content_clear_calls, 1)
        for _ = 1, 7 do clock = clock + (1 / 60); f_think() end
        eq("N2e: all rows are back", table.concat(collect_row_names(), "|"), table.concat(baseline_names, "|"))
        eq("N2e: scroll position survives the interrupted rebuild", active_list_box.BarScroll, 0.5)
        find_row_btn(1, function(w) return type(w.ToolTip) == "string" and w._kind == "Button" end).OnClicked()
        for _ = 1, 7 do clock = clock + (1 / 60); f_think() end

        -- N3a: open bot dropdown on row 3 defers ONLY row 3; row 4 rebuilds without waiting for row 3.
        find_row_btn(3, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end).OnClicked()
        find_row_btn(4, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end).OnClicked()
        for _ = 1, 5 do clock = clock + (1 / 60); f_think() end
        local dd3_n3 = find_row_dd(3)
        local dd4_n3 = find_row_dd(4)
        local f3_n3 = active_list_box.Content.Children[3]
        local f4_n3 = active_list_box.Content.Children[4]
        check("N3a setup: both row 3 and row 4 have dropdowns with 3 bots",
            dd3_n3 ~= nil and dd4_n3 ~= nil and #dd3_n3._items == 3 and #dd4_n3._items == 3)
        dd3_n3.Dropped = true
        -- Kill bot_carl so BOTH row 3 and row 4 change send_bots structure (3 -> 2 bots).
        bot_carl.IsDead = true
        reset_gui_metrics()
        clock = clock + 1.5
        last_step_completed = false
        for _ = 1, 200 do
            f_think()
            if last_step_completed then break end
            clock = clock + (1 / 60)
        end
        for _ = 1, 6 do clock = clock + (1 / 60); f_think() end
        eq("N3a: row 4 rebuilt WITHOUT waiting for row 3's open dropdown", cleared_widgets[f4_n3] or 0, 1)
        eq("N3a: row 4 now has 2 bots", #find_row_dd(4)._items, 2)
        eq("N3a: row 3 stayed deferred while its dropdown was open (0 clears)", cleared_widgets[f3_n3] or 0, 0)
        eq("N3a: row 3 kept its exact open dropdown widget", find_row_dd(3), dd3_n3)
        eq("N3a: row 3 dropdown stayed Dropped=true", dd3_n3.Dropped, true)
        -- Closing row 3's dropdown immediately rebuilds row 3 on the next think!
        dd3_n3.Dropped = false
        reset_gui_metrics()
        clock = clock + (1 / 60)
        f_think()
        eq("N3a: row 3 rebuilt immediately after its dropdown closed", cleared_widgets[f3_n3] or 0, 1)
        eq("N3a: row 3 now has 2 bots", #find_row_dd(3)._items, 2)
        bot_carl.IsDead = false

        -- N3b: dropdown list forgets the widgets of a rebuilt row (even if discarded widget stays Dropped=true).
        -- Clear row 4 so only row 3 has a dropdown, open row 3's dropdown, then click row 3 to clear & rebuild it!
        find_row_btn(4, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end).OnClicked()
        local dd3_discarded = find_row_dd(3)
        check("N3b setup: row 3 has dropdown before click", dd3_discarded ~= nil)
        dd3_discarded.Dropped = true
        find_row_btn(3, function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 11) == "Physicorium"
        end).OnClicked()
        eq("N3b: row 3 Send dropdown removed by rebuild", find_row_dd(3), nil)
        eq("N3b: discarded dropdown reference still has Dropped=true", dd3_discarded.Dropped, true)
        -- Escape via think fallback checks `not is_any_dropdown_open()`; if dd3_discarded were still tracked,
        -- Escape would be blocked and panel would stay open!
        key_hits_f[Keys.Escape] = true
        print = function() end
        f_think()
        print = n_quiet
        key_hits_f[Keys.Escape] = false
        eq("N3b: dropdown list forgot rebuilt row's widget (Escape closes panel)", #screen_children_f, 0)
    end)()
end)()

-- Part 7: Pure scan H1/H2, H5 ops reuse, H6 to_list_checked, H7 dedicated server & off-main-sub --

;(function()
    local scan = require("TurretAmmoOrders.scan")

    -- Pure H1 + H2 unit tests on scan.lua.
    do
        local wall = 0
        local real = 0
        local live_wanted = { [10] = "old_a", [20] = "old_b" }
        local t10 = { ID = 10 }
        local t20 = { ID = 20 }
        local l10 = { ID = 110 }
        local l20 = { ID = 120 }
        local sub_u = { ID = 77 }
        local get_snap_calls = 0
        local scan_st = scan.new_state({
            steady_turret_cap = 1,
            first_scan_turret_cap = 1,
            steady_item_cap = 100,
            first_scan_item_cap = 100,
            pass_interval = 1.0,
        })
        local ops = {
            real_clock = function() return real end,
            wall_clock = function() return wall end,
            get_main_sub = function() return sub_u, 77 end,
            get_sub_items_snapshot = function()
                get_snap_calls = get_snap_calls + 1
                return { t10, t20 }
            end,
            is_removed = function() return false end,
            is_same_sub = function() return true end,
            entity_id = function(e) return e.ID end,
            get_turret_component = function(e) return e == t10 or e == t20 end,
            find_loader = function(t)
                if t == t10 then return l10, { Capacity = 1 }, 110, "L10", 1 end
                return l20, { Capacity = 1 }, 120, "L20", 1
            end,
            collect_turret_loader_ids = function(t, ids)
                ids[t == t10 and 110 or 120] = true
            end,
            item_identifier_and_prefab = function() return nil, nil end,
            can_loader_contain_prefab = function() return false end,
            item_condition = function() return 100 end,
            is_in_turret_loader = function() return false end,
            prefab_display_name = function(_, _, id) return id end,
            collect_player_bots = function() return { { id = 1, name = "Bot1" } } end,
            build_turret_entry = function(idx, rec)
                return { index = idx, turret_id = rec.id, wanted = live_wanted[rec.id] }
            end,
        }

        -- Complete pass 1.
        local res
        for _ = 1, 20 do
            res = scan.step(scan_st, ops)
            if res.completed then break end
        end
        eq("H1/H2 pure: pass 1 completed", res.completed, true)
        eq("H1/H2 pure: pass 1 turret 10 wanted", res.data.turrets[1].wanted, "old_a")

        -- H2: within PASS_INTERVAL, step is idle; request_pass starts next pass immediately and clears request.
        wall = 0.2
        eq("H2 pure: idle within PASS_INTERVAL", scan.step(scan_st, ops).state, "idle")
        scan.request_pass(scan_st)
        eq("H2 pure: pass_requested set", scan_st.pass_requested, true)
        local r_req = scan.step(scan_st, ops)
        eq("H2 pure: request_pass starts pass immediately", r_req.state, "working")
        eq("H2 pure: starting pass clears pass_requested", scan_st.pass_requested, false)

        -- H1: while pass 2 is in build_entries (t10 already built with "old_a"), replace_row patches published
        -- AND marks t10 dirty without dropping the running pass!
        eq("H1 pure: pass 2 built turret 10 first (entry_idx == 2)", scan_st.pass.entry_idx, 2)
        live_wanted[10] = "clicked_new"
        scan.replace_row(
            scan_st, 10, { index = 1, turret_id = 10, wanted = "clicked_new" }, { { id = 2, name = "Bot2" } }
        )
        eq("H1 pure: replace_row patched published row", scan_st.published.turrets[1].wanted, "clicked_new")
        eq("H1 pure: replace_row patched published bots", scan_st.published.bots[1].name, "Bot2")
        check("H1 pure: replace_row kept running pass alive", scan_st.pass ~= nil)
        eq("H1 pure: replace_row marked turret 10 dirty on running pass", scan_st.pass.dirty_turrets[10], true)

        -- H1: rebuilding a clicked turret clears its mark, so clicks never keep a pass from finishing.
        scan_st.pass.dirty_turrets[20] = true

        -- H2: request_pass while pass 2 is running queues a follow-up pass right after pass 2 finishes!
        scan.request_pass(scan_st)
        local snaps_before_finish = get_snap_calls
        for _ = 1, 10 do
            res = scan.step(scan_st, ops)
            if res.completed then break end
        end
        eq("H1 pure: pass 2 completed without restart", get_snap_calls, snaps_before_finish)
        eq("H1 pure: dirty turret 10 rebuilt from live state before publishing",
            res.data.turrets[1].wanted, "clicked_new")
        eq("H2 pure: request made mid-pass stays set until follow-up starts", scan_st.pass_requested, true)
        local r_follow = scan.step(scan_st, ops)
        eq("H2 pure: follow-up pass starts immediately after running pass finishes", r_follow.state, "working")
        eq("H2 pure: follow-up pass took new snapshot", get_snap_calls, snaps_before_finish + 1)
        eq("H2 pure: follow-up pass cleared pass_requested", scan_st.pass_requested, false)

        -- L8b: dirty turret removed before publish -> pass dropped, published unchanged,
        -- pass_requested true, next step starts a new pass.
        local removed_b = {}
        ops.is_removed = function(e) return removed_b[e] == true end
        -- Finish the follow-up pass cleanly first so published is fresh and turret_cache is ready.
        for _ = 1, 20 do
            res = scan.step(scan_st, ops)
            if res.completed then break end
        end
        eq("L8b setup: baseline pass completed", res.completed, true)
        local pub_before_b = scan_st.published
        wall = wall + 2.0
        -- Step 1: starts pass in count_boxes -> transitions to build_entries, builds turret 10 (turret_cap = 1).
        local r_b1 = scan.step(scan_st, ops)
        eq("L8b setup: built turret 10 and paused", r_b1.state, "working")
        eq("L8b setup: entry_idx == 2", scan_st.pass.entry_idx, 2)
        -- Mark turret 10 dirty on the running pass.
        scan.replace_row(scan_st, 10, { index = 1, turret_id = 10, wanted = "dirty_click" })
        eq("L8b setup: turret 10 marked dirty", scan_st.pass.dirty_turrets[10], true)
        -- Step 2: builds turret 20 (hits turret_cap = 1 before dirty loop rebuilds turret 10).
        local r_b2 = scan.step(scan_st, ops)
        eq("L8b setup: built turret 20 and paused before dirty rebuild", r_b2.state, "working")
        eq("L8b setup: turret 10 still dirty", scan_st.pass.dirty_turrets[10], true)
        -- Now turret 10 is removed right before the dirty loop rebuilds it!
        removed_b[t10] = true
        local snaps_before_b = get_snap_calls
        local r_b3 = scan.step(scan_st, ops)
        eq("L8b: step returns working (not ready)", r_b3.state, "working")
        eq("L8b: step did not complete", r_b3.completed, false)
        eq("L8b: pass dropped", scan_st.pass, nil)
        eq("L8b: published unchanged", scan_st.published, pub_before_b)
        eq("L8b: pass_requested is true", scan_st.pass_requested, true)
        -- Next step starts a new pass immediately!
        removed_b[t10] = false
        local r_b4 = scan.step(scan_st, ops)
        eq("L8b: next step starts a new pass", r_b4.state, "working")
        eq("L8b: new pass took a new snapshot", get_snap_calls, snaps_before_b + 1)
        check("L8b: new pass is active", scan_st.pass ~= nil)
    end

    -- H5 + H6 + H7 (dedicated server without Game.RoundStarted + off-main-sub direct search).
    do
        local h_sub = { ID = 801 }
        local h_other_sub = { ID = 802 }
        local h_loaded = make_ammo_box(8101, "coilgunammobox", 80, h_sub, 10, 0)
        local h_phys = make_ammo_box(8102, "physicoriumammobox", 100, h_sub, 12, 0)
        local h_loader, _ = make_loader(
            8103, "Coilgun Loader", "coilgunloader",
            { "coilgunequipment", "coilgunammosource", "turretammosource" },
            1, "coilgunammo", h_sub, 10, 0, { h_loaded }
        )
        local h_turret, h_comp = make_turret(
            8104, "Server Coilgun", "coilgun", { "turret", "smallturret" }, h_sub, { h_loader }
        )
        -- H6: give linkedTo a 1-based Lua table WITH a .Count field!
        -- Old 5c334d4 to_list_checked tried 0-based indexing [0..Count-1] and got nil; 82dcf73 uses ipairs.
        h_turret.linkedTo = { h_loader, Count = 1 }
        h_turret.AddTag("ammowant:physicoriumammobox")

        local h_sub_get_calls = 0
        h_sub.GetItems = function()
            h_sub_get_calls = h_sub_get_calls + 1
            return { h_turret, h_loader, h_loaded, h_phys }
        end

        -- Off-main-sub turret (shuttle) for H7 direct-search verification.
        local sh_loaded = make_ammo_box(8201, "coilgunammobox", 80, h_other_sub, 10, 0)
        local sh_phys = make_ammo_box(8202, "physicoriumammobox", 100, h_other_sub, 12, 0)
        local sh_loader, _ = make_loader(
            8203, "Shuttle Loader", "coilgunloader",
            { "coilgunequipment", "coilgunammosource", "turretammosource" },
            1, "coilgunammo", h_other_sub, 10, 0, { sh_loaded }
        )
        local sh_turret, sh_comp = make_turret(
            8204, "Shuttle Coilgun", "coilgun", { "turret", "smallturret" }, h_other_sub, { sh_loader }
        )
        sh_turret.AddTag("ammowant:physicoriumammobox")
        local sh_get_calls = 0
        h_other_sub.GetItems = function()
            sh_get_calls = sh_get_calls + 1
            return { sh_turret, sh_loader, sh_loaded, sh_phys }
        end

        local srv_bot = make_bot("ServerBot", true, true)
        setup_stubs({
            client = false,
            server = true,
            is_multiplayer = true,
            round_started = false, -- H7: Game.RoundStarted is false on dedicated server!
            main_sub = h_sub,
            characters = { srv_bot },
        })
        load_autorun()

        -- H6: console list uses to_list_checked on linkedTo = { h_loader, Count = 1 } and finds Coilgun Loader!
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        commands["turretammo"].fn({ "list" })
        print = real_print
        check("H6: to_list_checked iterates 1-based table with .Count field (finds loader)",
            has_line(printed, "loader: Coilgun Loader"), table.concat(printed, "|"))

        -- H5: spy on scan.step to confirm the exact same ops table is reused and on_before_build_entries is per-call.
        local seen_ops = {}
        local seen_cbs = {}
        local orig_step_h5 = scan.step
        scan.step = function(scan_st, ops_tbl)
            seen_ops[#seen_ops + 1] = ops_tbl
            seen_cbs[#seen_cbs + 1] = ops_tbl.on_before_build_entries
            return orig_step_h5(scan_st, ops_tbl)
        end

        local dummy_cb = function() return true, {} end
        TurretAmmoOrders.panel_step(dummy_cb)
        TurretAmmoOrders.panel_step(nil)
        TurretAmmoOrders.panel_pause()
        eq("H5: panel_step reuses exact same ops table across calls", seen_ops[1], seen_ops[2])
        eq("H5: panel_step sets on_before_build_entries per call (1st has callback)", seen_cbs[1], dummy_cb)
        eq("H5: panel_step sets on_before_build_entries per call (2nd has nil)", seen_cbs[2], nil)

        -- H7 dedicated server: Game.RoundStarted is false, yet gunner request + core think completes scan
        -- with NO on_before_build_entries callback and starts the swap with 0 GetItems inside CrewAIOperate!
        hook_adds["roundEnd/turretammo.roundend"]()
        clock = 10.0
        h_sub_get_calls = 0
        local srv_crew = patches["turretammo.crewaioperate.before"]
        local srv_think = hook_adds["think/turretammo.think"]
        local srv_pt = { character = srv_bot, objective = make_operate_objective(srv_bot), PreventExecution = false }
        eq("H7 server: first CrewAIOperate returns 0 values", select("#", srv_crew.callback(h_comp, srv_pt)), 0)
        eq("H7 server: 0 GetItems inside CrewAIOperate", h_sub_get_calls, 0)
        local cb_idx_before_core = #seen_cbs
        for _ = 1, 5 do
            srv_think()
        end
        eq("H7 server: core think completed scan with Game.RoundStarted=false", h_sub_get_calls, 1)
        eq("H5/H7: core step reused exact same ops table as panel_step", seen_ops[cb_idx_before_core + 1], seen_ops[1])
        eq("H7 server: core step passed nil on_before_build_entries", seen_cbs[cb_idx_before_core + 1], nil)
        local srv_moves_before = #constructed_moves
        clock = clock + 0.25
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        eq("H7 server: gunner swap starts after core scan", srv_crew.callback(h_comp, srv_pt), false)
        print = real_print
        eq("H7 server: 0 GetItems inside CrewAIOperate on swap start", h_sub_get_calls, 1)
        eq("H7 server: MoveItem constructed", #constructed_moves, srv_moves_before + 1)

        -- H7 off-main-sub turret keeps direct search inside CrewAIOperate!
        sh_get_calls = 0
        local sh_pt = { character = srv_bot, objective = make_operate_objective(srv_bot), PreventExecution = false }
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        eq("H7 off-main-sub: shuttle turret swaps directly in first CrewAIOperate",
            srv_crew.callback(sh_comp, sh_pt), false)
        print = real_print
        eq("H7 off-main-sub: shuttle turret called its own GetItems directly", sh_get_calls, 1)
        eq("H7 off-main-sub: main sub GetItems untouched", h_sub_get_calls, 1)

        scan.step = orig_step_h5
    end

    -- L8e: pub.loader_ids fallback after invalidate_turrets keeps untagged legacy loaders excluded.
    do
        local e_sub = { ID = 850 }
        local e_loaded_1 = make_ammo_box(8501, "coilgunammobox", 80, e_sub, 10, 0)
        local e_phys = make_ammo_box(8502, "physicoriumammobox", 100, e_sub, 12, 0)
        local e_loader_1 = make_loader(
            8503, "Coilgun Loader 1", "coilgunloader",
            { "coilgunequipment", "coilgunammosource", "turretammosource" },
            1, "coilgunammo", e_sub, 10, 0, { e_loaded_1 }
        )
        local e_turret_1, e_comp_1 = make_turret(
            8504, "Coilgun 1", "coilgun", { "turret", "smallturret" }, e_sub, { e_loader_1 }
        )
        -- Untagged legacy loader (NO turretammosource / depthchargeammosource tag!).
        local e_legacy_loader = make_loader(
            8505, "Legacy Loader 2", "coilgunloader", {},
            1, "coilgunammo", e_sub, 20, 0, {}
        )
        local e_turret_2 = make_turret(
            8506, "Legacy Coilgun 2", "coilgun", { "turret", "smallturret" }, e_sub, { e_legacy_loader }
        )
        e_turret_1.AddTag("ammowant:physicoriumammobox")
        e_sub.GetItems = function()
            return { e_turret_1, e_loader_1, e_loaded_1, e_turret_2, e_legacy_loader, e_phys }
        end
        local e_bot = make_bot("Eva", true, true)
        setup_stubs({
            client = true,
            server = false,
            is_multiplayer = false,
            main_sub = e_sub,
            characters = { e_bot },
        })
        load_autorun()

        local e_crew = patches["turretammo.crewaioperate.before"]
        local e_think = hook_adds["think/turretammo.think"]
        clock = 10.0
        -- Run a scan while e_phys is free on the floor so pub.boxes_by_id has e_phys AND pub.loader_ids has legacy ID.
        for _ = 1, 10 do
            local r = TurretAmmoOrders.panel_step()
            if r.completed then break end
        end
        TurretAmmoOrders.panel_pause()
        local _, e_pub = TurretAmmoOrders.panel_snapshot()
        check("L8e setup: published snapshot holds untagged legacy loader id",
            e_pub ~= nil and e_pub.loader_ids ~= nil and e_pub.loader_ids[e_legacy_loader.ID] == true)

        -- Move e_phys into the untagged legacy loader, then invalidate turret_cache via click on removed Turret 2.
        e_phys.Container = e_legacy_loader
        e_turret_2.Removed = true
        local ok_inv = TurretAmmoOrders.clear(2, { turret_id = e_turret_2.ID })
        eq("L8e setup: click on removed turret invalidated turret_cache", ok_inv, false)
        e_turret_2.Removed = false
        -- Confirm turret_cache is now nil (click on intact turret 1 gets refreshing message), while published remains!
        local ok_chk, msg_chk = TurretAmmoOrders.clear(1, { turret_id = e_turret_1.ID })
        eq("L8e setup: turret_cache is nil after invalidation", ok_chk, false)
        eq("L8e setup: refreshing message confirms nil turret_cache",
            msg_chk, "turret list is refreshing; try again in a moment")

        -- Within 2 s of completed_at: gunner evaluates Turret 1 using pub.loader_ids fallback -> rejects e_phys!
        clock = e_pub.completed_at + 0.5
        local e_moves_before = #constructed_moves
        local e_pt = { character = e_bot, objective = make_operate_objective(e_bot), PreventExecution = false }
        eq("L8e: box inside untagged legacy loader rejected via pub.loader_ids fallback",
            select("#", e_crew.callback(e_comp_1, e_pt)), 0)
        eq("L8e: no MoveItem built for box in untagged legacy loader", #constructed_moves, e_moves_before)
        -- Take e_phys back out of the untagged legacy loader and expire the 5 s no_candidate cache;
        -- verify with a fresh scan that e_phys IS chosen when free.
        e_phys.Container = nil
        clock = clock + 6.0
        for _ = 1, 10 do
            local r = TurretAmmoOrders.panel_step()
            if r.completed then break end
        end
        TurretAmmoOrders.panel_pause()
        print = function() end
        eq("L8e: box outside untagged legacy loader starts swap normally", e_crew.callback(e_comp_1, e_pt), false)
        print = real_print
        eq("L8e: MoveItem built once box is free", #constructed_moves, e_moves_before + 1)
        -- Silence unused e_think check cleanly by stepping once.
        e_think()
    end

    -- L6: real-clock timing for api_send, CrewAIOperate ("gunner"), and core think ("think"):
    -- >= 15 ms logs "slow <name>: <ms> ms", rate-limited per name by logic.ERROR_INTERVAL; < 15 ms logs nothing.
    do
        local t_sub = { ID = 860 }
        local t_loaded = make_ammo_box(8601, "coilgunammobox", 80, t_sub, 10, 0)
        local t_phys = make_ammo_box(8602, "physicoriumammobox", 100, t_sub, 12, 0)
        local t_loader = make_loader(
            8603, "Coilgun Loader", "coilgunloader",
            { "coilgunequipment", "coilgunammosource", "turretammosource" },
            1, "coilgunammo", t_sub, 10, 0, { t_loaded }
        )
        local t_turret, t_comp = make_turret(
            8604, "Timing Coilgun", "coilgun", { "turret", "smallturret" }, t_sub, { t_loader }
        )
        local t_bot = make_bot("Tim", true, true)
        local real_now = 0.0
        local send_delay = 0.0
        local gunner_delay = 0.0
        local think_delay = 0.0

        t_sub.GetItems = function()
            real_now = real_now + send_delay
            return { t_turret, t_loader, t_loaded, t_phys }
        end
        local orig_t_get_tags = t_turret.GetTags
        t_turret.GetTags = function()
            real_now = real_now + gunner_delay
            return orig_t_get_tags()
        end

        setup_stubs({
            client = true,
            server = false,
            is_multiplayer = false,
            main_sub = t_sub,
            characters = { t_bot },
        })
        local orig_timer_get = Timer.GetTime
        Timer.GetTime = function()
            real_now = real_now + think_delay
            return orig_timer_get()
        end
        load_autorun()
        TurretAmmoOrders.clock = function() return real_now end

        local t_crew = patches["turretammo.crewaioperate.before"]
        local t_think = hook_adds["think/turretammo.think"]
        clock = 50.0

        -- 1. api_send below limit (14.9 ms): logs nothing.
        real_now = 0.0
        send_delay = 0.0149
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        TurretAmmoOrders.send("Tim", 1)
        print = real_print
        check("L6 send (< 15 ms): no slow send logged",
            not has_line(printed, "slow send:"), table.concat(printed, "|"))

        -- 2. api_send at exact limit (15.0 ms): logs "slow send: 15.0 ms".
        real_now = 0.0
        send_delay = 0.015
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        TurretAmmoOrders.send("Tim", 1)
        print = real_print
        check("L6 send (>= 15 ms): logs slow send: 15.0 ms",
            has_line(printed, "[TurretAmmoOrders] slow send: 15.0 ms"), table.concat(printed, "|"))

        -- 3. Second slow api_send within ERROR_INTERVAL (10 s): rate-limited.
        clock = 55.0
        send_delay = 0.025
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        TurretAmmoOrders.send("Tim", 1)
        print = real_print
        check("L6 send (within 10 s): rate-limited",
            not has_line(printed, "slow send:"), table.concat(printed, "|"))

        -- 4. Independent per-name rate-limit: gunner & think still log at clock = 55.0!
        send_delay = 0.0
        local t_pt = { character = t_bot, objective = make_operate_objective(t_bot), PreventExecution = false }

        -- Gunner below limit (14 ms): logs nothing, returns 0 values.
        gunner_delay = 0.014
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        local g_ret_n = select("#", t_crew.callback(t_comp, t_pt))
        print = real_print
        eq("L6 gunner (< 15 ms): returns 0 values when not swapping", g_ret_n, 0)
        check("L6 gunner (< 15 ms): no slow gunner logged",
            not has_line(printed, "slow gunner:"), table.concat(printed, "|"))

        -- Gunner at 18 ms (cache expired by advancing clock 2 s): logs "slow gunner: 18.0 ms".
        clock = 57.0
        gunner_delay = 0.018
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        local g_slow_ret_n = select("#", t_crew.callback(t_comp, t_pt))
        print = real_print
        eq("L6 gunner (>= 15 ms): still returns 0 values when not swapping", g_slow_ret_n, 0)
        check("L6 gunner (>= 15 ms): logs slow gunner: 18.0 ms",
            has_line(printed, "[TurretAmmoOrders] slow gunner: 18.0 ms"), table.concat(printed, "|"))

        -- Second slow gunner within 10 s: rate-limited.
        clock = 60.0
        gunner_delay = 0.022
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        t_crew.callback(t_comp, t_pt)
        print = real_print
        check("L6 gunner (within 10 s): rate-limited",
            not has_line(printed, "slow gunner:"), table.concat(printed, "|"))
        gunner_delay = 0.0

        -- The round's first scan runs in these thinks: finish it before timing any.
        send_delay = 0.0
        for _ = 1, 5 do
            t_think()
        end

        -- Think below limit (14 ms): logs nothing.
        think_delay = 0.014
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        t_think()
        print = real_print
        check("L6 think (< 15 ms): no slow think logged",
            not has_line(printed, "slow think:"), table.concat(printed, "|"))

        -- Think at 19 ms: logs "slow think: 19.0 ms".
        think_delay = 0.019
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        t_think()
        print = real_print
        check("L6 think (>= 15 ms): logs slow think: 19.0 ms",
            has_line(printed, "[TurretAmmoOrders] slow think: 19.0 ms"), table.concat(printed, "|"))

        -- Second slow think within 10 s: rate-limited.
        clock = 65.0
        think_delay = 0.030
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        t_think()
        print = real_print
        check("L6 think (within 10 s): rate-limited",
            not has_line(printed, "slow think:"), table.concat(printed, "|"))

        -- After ERROR_INTERVAL (10 s) passes for each name, all three log again!
        clock = 75.0
        think_delay = 0.016
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        t_think()
        print = real_print
        check("L6 think (after 10 s): logs again",
            has_line(printed, "[TurretAmmoOrders] slow think: 16.0 ms"), table.concat(printed, "|"))
        think_delay = 0.0

        send_delay = 0.021
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        TurretAmmoOrders.send("Tim", 1)
        print = real_print
        check("L6 send (after 10 s): logs again",
            has_line(printed, "[TurretAmmoOrders] slow send: 21.0 ms"), table.concat(printed, "|"))
        send_delay = 0.0

        gunner_delay = 0.017
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        t_crew.callback(t_comp, t_pt)
        print = real_print
        check("L6 gunner (after 10 s): logs again",
            has_line(printed, "[TurretAmmoOrders] slow gunner: 17.0 ms"), table.concat(printed, "|"))
    end
end)()

-- Part 8: 0.3.0 icon menu (rules M1-M10, DA(V) Knuckle Duster data precondition) --------------

;(function()
    local panel_model = require("TurretAmmoOrders.panel_model")

    -- Strict stub self-check: unknown members on strict stubs MUST raise.
    do
        local bad_col = make_strict_color(10, 20, 30, 255)
        local ok_bad_c = pcall(function() return bad_col.Alpha end)
        eq("Strict stub: unknown Color member raises", ok_bad_c, false)
        local bad_img = make_strict_widget("Image", nil, {})
        local ok_bad_i = pcall(function() bad_img.ScaleToFit = true end)
        eq("Strict stub: unknown GUIImage member raises", ok_bad_i, false)
        local bad_fr = make_strict_widget("Frame", nil, {})
        local ok_bad_f = pcall(function() bad_fr.Recalculate() end)
        eq("Strict stub: Frame.Recalculate raises", ok_bad_f, false)
    end

    -- Pure M8 precedence & all 7 status cases + colours + M4 tile sizing (> 7 shrinks).
    do
        local function make_m8_entry(overrides)
            local e = {
                index = 3, turret_id = 301, turret_name = "Swarm Torpedo Launcher",
                loader_name = "Swarm Loader", capacity = 1,
                contained = { { identifier = "swarm_he", condition = 80, condition_pct = 80 } },
                loaded_id = "swarm_he", loaded_name = "Explosive Swarm Torpedoes",
                loaded_condition = 80, loaded_condition_pct = 80,
                wanted = "swarm_aa", wanted_name = "Anti-Armor Swarm Torpedoes",
                aboard = { { identifier = "swarm_aa", name = "Anti-Armor Swarm Torpedoes", count = 2 } },
                manned_by = { kind = "unmanned" },
                pending_bot = nil,
                backoff_seconds = 0,
            }
            for k, v in pairs(overrides or {}) do
                if v == false then
                    e[k] = nil
                else
                    e[k] = v
                end
            end
            return e
        end
        local bots = { { id = 1, name = "Artie Dolittle", label = "Artie Dolittle" } }

        -- 1. No choice -> grey
        local r1 = panel_model.build_row(make_m8_entry({ wanted = false, wanted_name = false }), bots)
        eq("M8 #1 no choice text", r1.status_text, "No choice: bots reload as usual")
        eq("M8 #1 no choice color", r1.status_color, "grey")
        eq("M8 #1 no choice hides Send", r1.show_send, false)

        -- 2. Swap running (beats backoff, loaded, none aboard) -> orange
        local r2 = panel_model.build_row(make_m8_entry({
            pending_bot = "Pamela Carey", backoff_seconds = 15,
            contained = { { identifier = "swarm_aa", condition = 100 } },
            aboard = {},
        }), bots)
        eq("M8 #2 swap running text", r2.status_text, "Pamela Carey is swapping to Anti-Armor Swarm Torpedoes")
        eq("M8 #2 swap running color", r2.status_color, "orange")

        -- 3. Backed off (beats loaded, none aboard) -> orange
        local r3 = panel_model.build_row(make_m8_entry({ backoff_seconds = 11.2, aboard = {} }), bots)
        eq("M8 #3 backed off text", r3.status_text, "Retrying in 12 s")
        eq("M8 #3 backed off color", r3.status_color, "orange")

        -- Q7: with a spare aboard, Send stays visible during a back-off but is disabled.
        local r3_spare = panel_model.build_row(make_m8_entry({ backoff_seconds = 11.2 }), bots)
        eq("Q7: Send shown while backed off with a spare aboard", r3_spare.show_send, true)
        eq("Q7: Send disabled while backed off", r3_spare.send_enabled, false)
        eq("Q7: Send enabled once the back-off ends",
            panel_model.build_row(make_m8_entry({}), bots).send_enabled, true)

        -- 4. Chosen type loaded (beats none aboard) -> green
        local r4 = panel_model.build_row(make_m8_entry({
            contained = { { identifier = "swarm_aa", condition = 70 } },
            loaded_id = "swarm_aa", loaded_name = "Anti-Armor Swarm Torpedoes",
            aboard = {},
        }), bots)
        eq("M8 #4 loaded text", r4.status_text, "Ready: Anti-Armor Swarm Torpedoes")
        eq("M8 #4 loaded color", r4.status_color, "green")
        eq("M8 #4 loaded hides Send", r4.show_send, false)

        -- 5. None aboard -> red, and Send is NOT offered!
        local r5 = panel_model.build_row(make_m8_entry({ aboard = {} }), bots)
        eq("M8 #5 none aboard text", r5.status_text, "None left: Anti-Armor Swarm Torpedoes")
        eq("M8 #5 none aboard color", r5.status_color, "red")
        eq("M8 #5 none aboard hides Send", r5.show_send, false)

        -- 6. Manned by a bot -> orange, no Send
        local r6 = panel_model.build_row(make_m8_entry({
            manned_by = { kind = "bot", name = "Ignatius May" },
        }), bots)
        eq("M8 #6 manned by bot text", r6.status_text, "Waiting for Ignatius May")
        eq("M8 #6 manned by bot color", r6.status_color, "orange")
        eq("M8 #6 manned by bot hides Send", r6.show_send, false)

        -- 7. Else (unmanned or player, spare aboard) -> orange, offers Send
        local r7 = panel_model.build_row(make_m8_entry({}), bots)
        eq("M8 #7 send a bot text", r7.status_text, "Send a bot: Anti-Armor Swarm Torpedoes")
        eq("M8 #7 send a bot color", r7.status_color, "orange")
        eq("M8 #7 send a bot offers Send", r7.show_send, true)

        -- M4 tile layout: <= 7 full size, > 7 shrinks to fit within width 1.0.
        local lay3 = panel_model.compute_tile_layout(3)
        local lay7 = panel_model.compute_tile_layout(7)
        local lay10 = panel_model.compute_tile_layout(10)
        eq("M4: 3 tiles and 7 tiles share full width", lay3.width, lay7.width)
        eq("M4: 3 tiles and 7 tiles share full height", lay3.height, lay7.height)
        check("M4: 7 tiles fit inside 1.0", 7 * lay7.width + 6 * lay7.gap <= 1.0001)
        check("M4: 10 tiles shrink width below 7-tile size", lay10.width < lay7.width)
        check("M4: 10 tiles shrink height below 7-tile size", lay10.height < lay7.height)
        check("M4: 10 tiles fit inside 1.0", 10 * lay10.width + 9 * lay10.gap <= 1.0001)

        -- M2: filtered-out turret with duplicate name does NOT trigger numbering on shown row.
        local dup_filtered = panel_model.build_rows({
            bots = {},
            turrets = {
                { index = 1, turret_id = 1, turret_name = "Depth Charge Tube", loader_name = nil, capacity = 0 },
                {
                    index = 2, turret_id = 2, turret_name = "Depth Charge Tube",
                    loader_name = "DC Loader", capacity = 1,
                },
            },
        })
        eq("M1/M2: filtered duplicate leaves 1 row", #dup_filtered, 1)
        eq("M2: shown row not numbered when duplicate was filtered out",
            dup_filtered[1].display_name, "Depth Charge Tube")
        eq("M2: kept row preserves original console index 2", dup_filtered[1].index, 2)
        eq("M2: kept row tooltip shows console index 2",
            dup_filtered[1].name_tooltip, "console index 2")
    end

    -- DA(V) Knuckle Duster Data Precondition fixture (8 turrets: 2 filtered out, 6 shown; 2 Depth Charge Tubes).
    local kd_sub = { ID = 8800 }
    local kd_items = {}
    kd_sub.GetItems = function() return kd_items end

    local kd_prefab_reads = {}
    local function add_kd_prefab(id, name, accept_tag, icon_opts)
        local p = make_prefab(id, { accept_tag }, name, icon_opts)
        if icon_opts and icon_opts.throw_icon then
            local raw = p
            p = setmetatable({}, {
                __index = function(_, key)
                    kd_prefab_reads[id] = (kd_prefab_reads[id] or 0) + 1
                    if key == "InventoryIcon" then
                        error("simulated icon getter boom", 0)
                    end
                    return raw[key]
                end,
            })
        elseif icon_opts and icon_opts.track_reads then
            local raw = p
            p = setmetatable({}, {
                __index = function(_, key)
                    if key == "InventoryIcon" or key == "Sprite" then
                        kd_prefab_reads[id] = (kd_prefab_reads[id] or 0) + 1
                    end
                    return raw[key]
                end,
            })
        end
        prefab_map[id] = p
        return p
    end

    add_kd_prefab("swarm_he", "Explosive Swarm Torpedoes", "swarmammo")
    add_kd_prefab("swarm_aa", "Anti-Armor Swarm Torpedoes", "swarmammo", {
        inventory_icon = { _sprite_id = "swarm_aa_inv" },
        inventory_icon_color = { R = 255, G = 200, B = 120, A = 255 },
        sprite = { _sprite_id = "swarm_aa_spr" },
        sprite_color = { R = 10, G = 20, B = 30, A = 255 },
        track_reads = true,
    })
    add_kd_prefab("swarm_inc", "Incendiary Swarm Torpedoes", "swarmammo")
    add_kd_prefab("swarm_adv", "Advanced Swarm Torpedoes", "swarmammo")
    add_kd_prefab("depthcharge", "Depth Charge", "depthchargeammo")
    add_kd_prefab("nucleardepthcharge", "Nuclear Depth Charge", "depthchargeammo")
    add_kd_prefab("thales_std", "Thales Ammo", "thalesammo", {
        no_inventory_icon = true,
        sprite = { _sprite_id = "thales_std_spr", Loaded = true },
        sprite_color = { R = 120, G = 180, B = 240, A = 255 },
    })
    add_kd_prefab("thales_chain", "Chaining Thales Ammo", "thalesammo")
    add_kd_prefab("thales_power", "Powerful Thales Ammo", "thalesammo")
    add_kd_prefab("cut_std", "Cutting Laser Ammo", "cuttinglaserammo")
    add_kd_prefab("cut_aa", "Anti-Armor Cutting Laser Ammo", "cuttinglaserammo")
    add_kd_prefab("cut_bio", "Anti-Bio Cutting Laser Ammo", "cuttinglaserammo", { no_sprite = true })
    add_kd_prefab("torp_exp", "Explosive Torpedo", "torpedoammo")
    add_kd_prefab("torp_board", "Boarding Torpedo", "torpedoammo")
    add_kd_prefab("torp_hull", "Hullbuster Torpedo", "torpedoammo", { throw_icon = true })

    local kd_seq = 8801
    local function kd_id()
        kd_seq = kd_seq + 1
        return kd_seq
    end
    local function make_kd_box(pid, cond, x)
        local p = prefab_map[pid]
        local b = make_item({
            id = kd_id(), name = p.Name.Value, prefab_id = pid, prefab = p,
            tags = p.Tags, submarine = kd_sub, condition = cond, x = x or 10, y = 0,
        })
        b.ConditionPercentage = cond
        return b
    end

    local bot_pam = make_bot("Pamela Carey", true, true)
    local bot_ign = make_bot("Ignatius May", true, true)
    local bot_ros = make_bot("Rosina Little", true, true)
    local bot_art = make_bot("Artie Dolittle", true, true)
    local player_cap = make_bot("Captain", false, true)

    -- [1] plasmathruster: Turret component, NO linked loader (filtered out by M1).
    local kd_thruster = make_turret(8810, "Plasma Thruster", "plasmathruster", { "turret" }, kd_sub, {})
    -- [2] turrethardpoint: linked to blankloader WITHOUT ItemContainer (filtered out by M1).
    local kd_blankloader = make_item({
        id = 8811, name = "Blank Loader", prefab_id = "blankloader", tags = {}, submarine = kd_sub, components = {},
    })
    local kd_hardpoint = make_turret(8812, "Turret Hardpoint", "turrethardpoint", { "turret" }, kd_sub,
        { kd_blankloader })

    -- [3] swarmlauncher (Pamela Carey, loaded swarm_aa 80%, chosen swarm_aa)
    local kd_swarm_loaded = make_kd_box("swarm_aa", 80, 10)
    local kd_swarm_loader = make_loader(8813, "Swarm Loader", "swarmlauncherloader", { "turretammosource" },
        1, "swarmammo", kd_sub, 10, 0, { kd_swarm_loaded })
    local kd_swarm, kd_swarm_comp = make_turret(8814, "Swarm Torpedo Launcher", "swarmlauncher", { "turret" },
        kd_sub, { kd_swarm_loader })
    kd_swarm_comp.User = bot_pam
    kd_swarm.AddTag("ammowant:swarm_aa")

    -- [4] depthchargetube #1 (Unmanned, loaded depthcharge 100%)
    local kd_dc1_loaded = make_kd_box("depthcharge", 100, 20)
    local kd_dc1_loader = make_loader(8815, "Depth Charge Loader", "depthchargeloader", { "depthchargeammosource" },
        1, "depthchargeammo", kd_sub, 20, 0, { kd_dc1_loaded })
    local kd_dc1 = make_turret(8816, "Depth Charge Tube", "depthchargetube", { "turret" }, kd_sub, { kd_dc1_loader })

    -- [5] depthchargetube #2 (Unmanned, empty loader)
    local kd_dc2_loader = make_loader(8817, "Depth Charge Loader", "depthchargeloader", { "depthchargeammosource" },
        1, "depthchargeammo", kd_sub, 25, 0, {})
    local kd_dc2 = make_turret(8818, "Depth Charge Tube", "depthchargetube", { "turret" }, kd_sub, { kd_dc2_loader })

    -- [6] thalescannon (Ignatius May, loaded thales_std 45%, chosen thales_power)
    local kd_thales_loaded = make_kd_box("thales_std", 45, 30)
    local kd_thales_loader = make_loader(8819, "Thales Loader", "thalesloader", { "turretammosource" },
        1, "thalesammo", kd_sub, 30, 0, { kd_thales_loaded })
    local kd_thales, kd_thales_comp = make_turret(8820, "Thales Arc Cannon", "thalescannon", { "turret" },
        kd_sub, { kd_thales_loader })
    kd_thales_comp.User = bot_ign
    kd_thales.AddTag("ammowant:thales_power")

    -- [7] cuttinglaserturret (Rosina Little, loaded cut_std 60%, chosen cut_bio with 0 spare!)
    local kd_cut_loaded = make_kd_box("cut_std", 60, 40)
    local kd_cut_loader = make_loader(8821, "Cutting Laser Loader", "cuttinglaserloader", { "turretammosource" },
        1, "cuttinglaserammo", kd_sub, 40, 0, { kd_cut_loaded })
    local kd_cut, kd_cut_comp = make_turret(8822, "Cutting Laser", "cuttinglaserturret", { "turret" },
        kd_sub, { kd_cut_loader })
    kd_cut_comp.User = bot_ros
    kd_cut.AddTag("ammowant:cut_bio")

    -- [8] torpedotube (Player-manned, loaded torp_board 100% with 0 spare!, chosen torp_exp)
    local kd_torp_loaded = make_kd_box("torp_board", 100, 50)
    local kd_torp_loader = make_loader(8823, "Torpedo Loader", "torpedoloader", { "turretammosource" },
        1, "torpedoammo", kd_sub, 50, 0, { kd_torp_loaded })
    local kd_torp, kd_torp_comp = make_turret(8824, "Torpedo Tube", "torpedotube", { "turret" },
        kd_sub, { kd_torp_loader })
    kd_torp_comp.User = player_cap
    kd_torp.AddTag("ammowant:torp_exp")

    local kd_spare_cut_aa = make_kd_box("cut_aa", 100, 42)
    kd_items = {
        kd_thruster, kd_blankloader, kd_hardpoint,
        kd_swarm_loader, kd_swarm_loaded, kd_swarm,
        kd_dc1_loader, kd_dc1_loaded, kd_dc1,
        kd_dc2_loader, kd_dc2,
        kd_thales_loader, kd_thales_loaded, kd_thales,
        kd_cut_loader, kd_cut_loaded, kd_cut,
        kd_torp_loader, kd_torp_loaded, kd_torp,
        -- Spares aboard:
        make_kd_box("swarm_he", 100), make_kd_box("swarm_he", 100),
        make_kd_box("swarm_he", 100), make_kd_box("swarm_he", 100),
        make_kd_box("swarm_aa", 100), make_kd_box("swarm_aa", 100), make_kd_box("swarm_aa", 100),
        make_kd_box("swarm_inc", 100), make_kd_box("swarm_inc", 100),
        make_kd_box("swarm_adv", 100),
        make_kd_box("depthcharge", 100), make_kd_box("depthcharge", 100),
        make_kd_box("nucleardepthcharge", 100),
        make_kd_box("thales_std", 100), make_kd_box("thales_chain", 100), make_kd_box("thales_power", 100),
        make_kd_box("cut_std", 100), kd_spare_cut_aa,
        make_kd_box("torp_exp", 100), make_kd_box("torp_exp", 100), make_kd_box("torp_hull", 100),
    }

    local kd_screen_children = {}
    local kd_widgets_created = 0
    local kd_clear_calls = 0
    local kd_fail_image = nil
    local kd_fail_image_calls = 0
    local kd_setting_hit = false
    local function make_kd_widget(kind, rt, initial)
        kd_widgets_created = kd_widgets_created + 1
        return make_strict_widget(kind, rt, initial, {
            on_clear_children = function() kd_clear_calls = kd_clear_calls + 1 end,
        })
    end

    setup_stubs({
        client = true,
        is_multiplayer = false,
        main_sub = kd_sub,
        characters = { bot_pam, bot_ign, bot_ros, bot_art, player_cap },
    })
    Hook.Patch = function(identifier, class_name, method_name, a4, a5, a6)
        local param_types, callback, hook_type
        if type(a4) == "function" then
            param_types, callback, hook_type = nil, a4, a5
        else
            param_types, callback, hook_type = a4, a5, a6
        end
        patches[identifier] = {
            identifier = identifier, class_name = class_name, method_name = method_name,
            parameter_types = param_types, callback = callback, hook_type = hook_type,
        }
    end
    Hook.RemovePatch = function(identifier) patches[identifier] = nil end
    Vector2 = make_strict_vector2
    Color = make_strict_color
    Keys = { F6 = "F6", Escape = "Escape" }
    PlayerInput = { KeyHit = function() return false end }
    local kd_screen_frame = {
        Children = kd_screen_children,
        RemoveChild = function(child)
            for i = #kd_screen_children, 1, -1 do
                if kd_screen_children[i] == child then
                    table.remove(kd_screen_children, i)
                end
            end
        end,
    }
    kd_screen_frame.RectTransform = { _owner = kd_screen_frame }
    GUI = {
        Anchor = make_strict_enum("Anchor", {
            "TopLeft", "TopCenter", "TopRight",
            "CenterLeft", "Center", "CenterRight",
            "BottomLeft", "BottomCenter", "BottomRight",
        }),
        Alignment = make_strict_enum("Alignment", {
            "TopLeft", "TopCenter", "TopRight",
            "CenterLeft", "Center", "CenterRight",
            "BottomLeft", "BottomCenter", "BottomRight",
        }),
        Style = { Font = "Font", SubHeadingFont = "SubHeadingFont", SmallFont = "SmallFont" },
        KeyboardDispatcher = { Subscriber = nil },
        InputBlockingMenuOpen = false,
        PauseMenuOpen = false,
        SettingsMenuOpen = false,
        Screen = { Selected = { Frame = kd_screen_frame } },
        RectTransform = function(size, parent_rt, anchor) return make_strict_rt(size, parent_rt, anchor) end,
        Frame = function(rt, style, color) return make_kd_widget("Frame", rt, { _style = style, Color = color }) end,
        LayoutGroup = function(rt, is_h, anchor)
            return make_kd_widget("LayoutGroup", rt, { _horizontal = is_h, _child_anchor = anchor })
        end,
        TextBlock = function(rt, text, color, font, align, wrap, style)
            local tb
            tb = make_kd_widget("TextBlock", rt, {
                Text = text, TextColor = color, HoverTextColor = color, SelectedTextColor = color,
                DisabledTextColor = color, _color = color, _font = font, _align = align,
                _wrap = wrap, _style = style, OverflowClip = false, Shadow = false,
            })
            tb.OverrideTextColor = function(c)
                tb.TextColor = c
                tb.HoverTextColor = c
                tb.SelectedTextColor = c
                tb.DisabledTextColor = c
            end
            return tb
        end,
        Image = function(rt, sprite, scale_to_fit)
            if sprite._sprite_id == kd_fail_image then
                kd_fail_image_calls = kd_fail_image_calls + 1
                error("simulated image boom", 0)
            end
            return make_kd_widget("Image", rt, {
                Sprite = sprite, _scale_to_fit = scale_to_fit, LoadAsynchronously = false,
            })
        end,
        Button = function(rt, text, align, style, color)
            local bf = make_kd_widget("Frame", nil, { _style = style, Color = color, CanBeFocused = false })
            local btb
            btb = make_kd_widget("TextBlock", nil, {
                Text = text, Wrap = false, OverflowClip = false, CanBeFocused = false,
            })
            btb.OverrideTextColor = function(c)
                btb.TextColor = c
                btb.HoverTextColor = c
                btb.SelectedTextColor = c
                btb.DisabledTextColor = c
            end
            return make_kd_widget("Button", rt, {
                Text = text, TextBlock = btb, Frame = bf, Color = color,
                _align = align, _style = style, Selected = false, Enabled = true,
            })
        end,
        ListBox = function(rt)
            local content = make_kd_widget("ListBoxContent", nil, {})
            return make_kd_widget("ListBox", rt, {
                Content = content, BarScroll = 0, Spacing = 0,
                RecalculateChildren = function() end, UpdateScrollBarSize = function() end,
            })
        end,
        DropDown = function(rt, text, elem_count)
            local dd = make_kd_widget("DropDown", rt, {
                Text = text, _elem_count = elem_count, _items = {},
                SelectedData = nil, Dropped = false, ButtonEnabled = true,
            })
            dd.AddItem = function(label, data) dd._items[#dd._items + 1] = { label = label, data = data } end
            dd.Select = function(zero_idx)
                local item = dd._items[zero_idx + 1]
                if item ~= nil then
                    dd.SelectedData = item.data
                    dd.Text = item.label
                end
            end
            return dd
        end,
    }
    SettingControl = { _type = "SettingControl" }
    SettingBase = { Boolean = { _type = "Boolean" } }
    local kd_pkgs = { { Name = "Turret Ammo Orders" } }
    local kd_pkg_i = 0
    ContentPackageManager = {
        EnabledPackages = { All = function() kd_pkg_i = kd_pkg_i + 1; return kd_pkgs[kd_pkg_i] end },
    }
    ConfigService = {
        TryGetConfig = function(kind, _, name)
            if kind == SettingControl and name == "PanelKey" then
                return true, { IsHit = function() return kd_setting_hit == true end }
            end
            if kind == SettingBase.Boolean and name == "PauseOnOpen" then
                return true, { Value = false }
            end
            return false, nil
        end,
    }

    load_autorun()
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    dofile(mod_lua_dir .. "/Autorun/turretammo_panel.lua")
    print = real_print

    local kd_think = hook_adds["think/turretammo.panel.think"]
    local kd_roundend = hook_adds["roundEnd/turretammo.panel.roundend"]

    local function kd_step_draw()
        for _ = 1, 8 do
            kd_think()
        end
    end
    local function kd_find(kind, pred)
        local out = {}
        local function walk(node)
            if node == nil then return end
            if node._kind == kind and (pred == nil or pred(node)) then
                out[#out + 1] = node
            end
            if node._kind == "ListBox" and node.Content ~= nil then
                walk(node.Content)
            end
            for _, c in ipairs(node.Children or {}) do
                walk(c)
            end
        end
        for _, root in ipairs(kd_screen_children) do
            walk(root)
        end
        return out
    end

    -- Open panel on Knuckle Duster and verify M1-M10!
    clock = 10.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    kd_setting_hit = true
    kd_think()
    kd_setting_hit = false
    kd_step_draw()
    print = real_print

    -- M5: missing sprite (cut_bio) and throwing icon getter (torp_hull) logged once each.
    check("M5: missing sprite logged once for cut_bio",
        has_line(printed, "icon fallback for cut_bio: no sprite"), table.concat(printed, "|"))
    check("M5: throwing icon getter logged once for torp_hull",
        has_line(printed, "icon fallback for torp_hull: simulated icon getter boom"), table.concat(printed, "|"))

    -- M1 & M2: Knuckle Duster data precondition — 6 rows, Depth Charge Tubes numbered 1 and 2, indexes preserved.
    local kd_names = kd_find("TextBlock", function(w)
        return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 14) == "console index "
    end)
    eq("M1 Knuckle Duster: exactly 6 rows shown (plasmathruster & turrethardpoint filtered)", #kd_names, 6)
    local got_names = {}
    local got_tips = {}
    for i, tb in ipairs(kd_names) do
        got_names[i] = tb.Text
        got_tips[i] = tb.ToolTip
        eq("M2: turret name CanBeFocused=true for tooltip hover " .. tostring(i), tb.CanBeFocused, true)
    end
    eq("M2 Knuckle Duster: row display names",
        table.concat(got_names, "|"),
        "Swarm Torpedo Launcher|Depth Charge Tube 1|Depth Charge Tube 2|Thales Arc Cannon|Cutting Laser|Torpedo Tube")
    eq("M2 Knuckle Duster: row console index tooltips (unrenumbered)",
        table.concat(got_tips, "|"),
        "console index 3|console index 4|console index 5|console index 6|console index 7|console index 8")

    -- M1: console `turretammo list` is unchanged (lists all 8 turrets!).
    local kd_console_lines = {}
    print = function(line) kd_console_lines[#kd_console_lines + 1] = tostring(line) end
    commands["turretammo"].fn({ "list" })
    print = real_print
    eq("M1 Knuckle Duster: console list still prints all 8 turrets", #kd_console_lines, 8)

    -- M3: all 6 rows have identical height; crew lines match "Pamela Carey", "Unmanned", "You / a player".
    local kd_listbox = kd_find("ListBox")[1]
    local row_frames = kd_listbox.Content.Children
    eq("M3: 6 row frames in ListBox", #row_frames, 6)
    local first_row_h = row_frames[1].RectTransform.RelativeSize.Y
    for i = 2, #row_frames do
        eq("M3: uniform row height row " .. tostring(i), row_frames[i].RectTransform.RelativeSize.Y, first_row_h)
    end
    check("M3: crew line Pamela Carey", #kd_find("TextBlock", function(w) return w.Text == "Pamela Carey" end) == 1)
    check("M3: crew line You / a player", #kd_find("TextBlock", function(w) return w.Text == "You / a player" end) == 1)
    check("M3: crew line Unmanned", #kd_find("TextBlock", function(w) return w.Text == "Unmanned" end) == 2)

    -- M4, M5, M6, M7: inspect tiles on Swarm, Thales, Cutting Laser, and Torpedo Tube!
    eq("M6: zero Clear buttons anywhere in panel", #kd_find("Button", function(w) return w.Text == "Clear" end), 0)
    -- Header legend names both marks (M7).
    eq("M7: header legend has Your choice",
        #kd_find("TextBlock", function(w) return w.Text == "Your choice" end), 1)
    eq("M7: header legend has Loaded now",
        #kd_find("TextBlock", function(w) return w.Text == "Loaded now" end), 1)

    local function find_kd_tile(tip_prefix)
        return kd_find("Button", function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, #tip_prefix) == tip_prefix
        end)[1]
    end

    -- Verify every child of every tile has CanBeFocused = false!
    local all_tiles = kd_find("Button", function(w)
        return w.Text ~= "X" and w.Text ~= "Send" and string.sub(tostring(w.Text), 1, 8) ~= "Change: "
    end)
    check("M4: Knuckle Duster rendered 17 tiles total", #all_tiles == 17, tostring(#all_tiles))
    local all_children_unfocused = true
    for _, tile in ipairs(all_tiles) do
        for _, child in ipairs(tile.Children) do
            if child.CanBeFocused ~= false then
                all_children_unfocused = false
            end
        end
    end
    eq("M4/M5/M6: every child of every tile has CanBeFocused=false", all_children_unfocused, true)

    -- M5: swarm_aa uses InventoryIcon + InventoryIconColor (255,200,120) + scaleToFit + LoadAsynchronously.
    local swarm_aa_tile = find_kd_tile("Anti-Armor Swarm Torpedoes")
    check("M5: swarm_aa tile exists", swarm_aa_tile ~= nil)
    local swarm_aa_img = swarm_aa_tile.Children[1]
    eq("M5: swarm_aa first child is GUIImage", swarm_aa_img._kind, "Image")
    eq("M5: swarm_aa chose InventoryIcon over Sprite", swarm_aa_img.Sprite._sprite_id, "swarm_aa_inv")
    eq("M5: swarm_aa applied InventoryIconColor R", swarm_aa_img.Color.R, 255)
    eq("M5: swarm_aa applied InventoryIconColor G", swarm_aa_img.Color.G, 200)
    eq("M5: swarm_aa applied InventoryIconColor B", swarm_aa_img.Color.B, 120)
    eq("M5: GUIImage scaleToFit is true", swarm_aa_img._scale_to_fit, true)
    eq("M5: a texture not yet in memory loads asynchronously", swarm_aa_img.LoadAsynchronously, true)
    local title_tbs = kd_find("TextBlock", function(w)
        return string.sub(tostring(w.Text), 1, 18) == "Turret Ammo Orders"
    end)
    check("Title is laid out again after OverflowClip is set", title_tbs[1] ~= nil and title_tbs[1]._laid_clip == true)

    -- M6: chosen tile has 4 orange border frames drawn LAST!
    local n_ch = #swarm_aa_tile.Children
    for bi = n_ch - 3, n_ch do
        local bf = swarm_aa_tile.Children[bi]
        eq("M6: border child " .. tostring(bi) .. " is Frame", bf._kind, "Frame")
        eq("M6: chosen border orange R", bf.Color.R, 240)
        eq("M6: chosen border orange G", bf.Color.G, 166)
        eq("M6: chosen border orange B", bf.Color.B, 60)
        eq("M6: chosen border HoverColor orange R", bf.HoverColor.R, 240)
    end
    check("M6: chosen tile tooltip has Click again to clear",
        string.find(swarm_aa_tile.ToolTip, "Click again to clear", 1, true) ~= nil)

    -- M7: loaded green bar width proportional to condition % (swarm_aa 80% vs thales_std 45% vs non-loaded hidden).
    local swarm_aa_bar = swarm_aa_tile.Children[n_ch - 4]
    eq("M7: swarm_aa loaded bar Visible=true", swarm_aa_bar.Visible, true)
    eq("M7: swarm_aa loaded bar green R", swarm_aa_bar.Color.R, 108)
    eq("M7: swarm_aa loaded bar green G", swarm_aa_bar.Color.G, 192)
    eq("M7: swarm_aa loaded bar green B", swarm_aa_bar.Color.B, 143)
    local swarm_bar_w = swarm_aa_bar.RectTransform.RelativeSize.X

    local thales_std_tile = find_kd_tile("Thales Ammo")
    local thales_img = thales_std_tile.Children[1]
    eq("M5: thales_std falls back to Sprite when InventoryIcon nil", thales_img.Sprite._sprite_id, "thales_std_spr")
    eq("M5: a texture already in memory draws without an async frame", thales_img.LoadAsynchronously, false)
    eq("M5: thales_std uses SpriteColor R", thales_img.Color.R, 120)
    eq("M5: thales_std uses SpriteColor G", thales_img.Color.G, 180)
    eq("M5: thales_std uses SpriteColor B", thales_img.Color.B, 240)
    local thales_bar = thales_std_tile.Children[#thales_std_tile.Children - 4]
    eq("M7: thales_std loaded bar Visible=true", thales_bar.Visible, true)
    check("M7: 45% bar is narrower than 80% bar",
        thales_bar.RectTransform.RelativeSize.X < swarm_bar_w)
    check("M7: bar ratio matches 45/80",
        math.abs((thales_bar.RectTransform.RelativeSize.X / swarm_bar_w) - (45 / 80)) < 0.01)

    local swarm_he_tile = find_kd_tile("Explosive Swarm Torpedoes")
    local swarm_he_bar = swarm_he_tile.Children[#swarm_he_tile.Children - 4]
    eq("M7: non-loaded tile green bar Visible=false", swarm_he_bar.Visible, false)

    -- M4: torp_board (loaded, 0 spare) appears at x0 and is NOT dimmed; cut_bio (chosen, 0 spare, no sprite)
    -- falls back to text, appears at x0, and IS dimmed; torp_hull (throwing icon) falls back to text.
    local torp_board_tile = find_kd_tile("Boarding Torpedo")
    check("M4: loaded x0 spare tile Boarding Torpedo exists", torp_board_tile ~= nil)
    eq("M4: loaded x0 spare tile count text is x0", torp_board_tile.Children[2].Text, "x0")
    eq("M4: loaded x0 spare tile image NOT dimmed (R=255)", torp_board_tile.Children[1].Color.R, 255)
    eq("M4: loaded x0 spare tile image HoverColor NOT dimmed", torp_board_tile.Children[1].HoverColor.R, 255)

    local cut_bio_tile = find_kd_tile("Anti-Bio Cutting Laser Ammo")
    check("M5: missing-sprite tile shows name as button text", cut_bio_tile.Text == "Anti-Bio Cutting Laser Ammo")
    eq("M4: chosen x0 non-loaded tile count text is x0", cut_bio_tile.Children[1].Text, "x0")
    eq("M4: chosen x0 non-loaded tile is dimmed", cut_bio_tile.Children[1].TextColor.A, 180)
    local torp_hull_tile = find_kd_tile("Hullbuster Torpedo")
    eq("M5: throwing-icon tile shows name as button text", torp_hull_tile.Text, "Hullbuster Torpedo")
    check("M5: text tile is laid out again after Wrap is set", torp_hull_tile.TextBlock._laid_wrap == true)
    local laid_names = kd_find("TextBlock", function(w) return w.Text == "Depth Charge Tube 1" end)
    check("M3: turret name is laid out again after OverflowClip is set",
        laid_names[1] ~= nil and laid_names[1]._laid_clip == true)

    -- M8 in panel: check status lines & colours across the Knuckle Duster rows!
    local ready_tb = kd_find("TextBlock", function(w) return w.Text == "Ready: Anti-Armor Swarm Torpedoes" end)[1]
    check("M8 panel: Swarm status Ready", ready_tb ~= nil and ready_tb.TextColor.G == 214)
    local none_tb = kd_find("TextBlock", function(w) return w.Text == "None left: Anti-Bio Cutting Laser Ammo" end)[1]
    check("M8 panel: Cutting Laser status None aboard (red)", none_tb ~= nil and none_tb.TextColor.R == 255)
    local wait_tb = kd_find("TextBlock", function(w) return w.Text == "Waiting for Ignatius May" end)[1]
    check("M8 panel: Thales status Waiting for Ignatius May (orange)", wait_tb ~= nil and wait_tb.TextColor.R == 246)
    local send_tb = kd_find("TextBlock", function(w) return w.Text == "Send a bot: Explosive Torpedo" end)[1]
    check("M8 panel: Torpedo Tube status Send a bot (orange)", send_tb ~= nil and send_tb.TextColor.R == 246)

    -- M1/M6: clicking Nuclear Depth Charge on Depth Charge Tube 2 sends unrenumbered index 5 and clears on 2nd click!
    local nuc_tiles = kd_find("Button", function(w)
        return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 20) == "Nuclear Depth Charge"
    end)
    eq("M1: two Nuclear Depth Charge tiles (one per depth charge tube)", #nuc_tiles, 2)
    nuc_tiles[2].OnClicked()
    check("M1/M6: clicking Depth Charge Tube 2 tile writes tag to kd_dc2 (console index 5)",
        kd_dc2.HasTag("ammowant:nucleardepthcharge"))
    check("M1/M9: footer confirms console index [5] without renumbering",
        string.find(kd_find("TextBlock")[#kd_find("TextBlock")].Text, "set [5] Depth Charge Tube -> nucleardepthcharge",
            1, true) ~= nil)
    -- Second click on same chosen tile clears it (M6)!
    local nuc_tiles_chosen = kd_find("Button", function(w)
        return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 20) == "Nuclear Depth Charge"
    end)
    nuc_tiles_chosen[2].OnClicked()
    eq("M6: second click on chosen tile clears ammowant tag", kd_dc2.HasTag("ammowant:nucleardepthcharge"), false)

    -- M10: in-place update changes count, dimming (all 5 GUIImage states!), orange border, bar width,
    -- tooltip, crew, and status WITHOUT rebuilding (0 widgets created, 0 ClearChildren)!
    kd_cut.RemoveTag("ammowant:cut_bio")
    kd_cut.AddTag("ammowant:cut_aa")
    clock = clock + 2.0
    kd_step_draw()
    local cut_aa_tile_before = find_kd_tile("Anti-Armor Cutting Laser Ammo")
    local cut_aa_img_before = cut_aa_tile_before.Children[1]
    eq("M10 setup: cut_aa tile image full brightness", cut_aa_img_before.Color.R, 255)
    kd_spare_cut_aa.Condition = 0
    kd_swarm.RemoveTag("ammowant:swarm_aa")
    kd_swarm.AddTag("ammowant:swarm_he")
    kd_swarm_loaded.Condition = 35
    kd_swarm_loaded.ConditionPercentage = 35
    kd_cut_comp.User = bot_art

    kd_widgets_created = 0
    kd_clear_calls = 0
    local reads_before_inplace = kd_prefab_reads["swarm_aa"] or 0
    clock = clock + 2.0
    kd_step_draw()
    eq("M10: in-place update creates 0 widgets", kd_widgets_created, 0)
    eq("M10: in-place update calls ClearChildren 0 times", kd_clear_calls, 0)
    eq("M5: icon cache prevented extra prefab reads across refresh",
        kd_prefab_reads["swarm_aa"] or 0, reads_before_inplace)
    eq("M10/M4: cut_aa count updated in place to x0", cut_aa_tile_before.Children[2].Text, "x0")
    check("M10/M4: cut_aa GUIImage Color dimmed in place", cut_aa_img_before.Color.R < 200)
    eq("M10/M4: cut_aa GUIImage HoverColor matches dimmed Color",
        cut_aa_img_before.HoverColor.R, cut_aa_img_before.Color.R)
    eq("M10/M4: cut_aa GUIImage SelectedColor matches dimmed Color",
        cut_aa_img_before.SelectedColor.R, cut_aa_img_before.Color.R)
    eq("M10/M4: cut_aa GUIImage PressedColor matches dimmed Color",
        cut_aa_img_before.PressedColor.R, cut_aa_img_before.Color.R)
    eq("M10/M4: cut_aa GUIImage DisabledColor matches dimmed Color",
        cut_aa_img_before.DisabledColor.R, cut_aa_img_before.Color.R)
    local swarm_he_after = find_kd_tile("Explosive Swarm Torpedoes")
    local swarm_aa_after = find_kd_tile("Anti-Armor Swarm Torpedoes")
    eq("M10/M6: swarm_he border turned orange in place", swarm_he_after.Children[#swarm_he_after.Children].Color.R, 240)
    eq("M10/M6: swarm_aa border turned default in place", swarm_aa_after.Children[#swarm_aa_after.Children].Color.R, 54)
    check("M10/M6: swarm_he tooltip gained Click again to clear in place",
        string.find(swarm_he_after.ToolTip, "Click again to clear", 1, true) ~= nil)
    check("M10/M7: swarm_aa loaded bar shrank to 35% in place",
        swarm_aa_after.Children[#swarm_aa_after.Children - 4].RectTransform.RelativeSize.X < swarm_bar_w)
    eq("M10/M3: crew updated in place to Artie Dolittle",
        #kd_find("TextBlock", function(w) return w.Text == "Artie Dolittle" end), 1)
    eq("M10/M8: status updated in place to Waiting for Pamela Carey",
        #kd_find("TextBlock", function(w) return w.Text == "Waiting for Pamela Carey" end), 1)
    swarm_he_after.OnClicked()
    eq("M6/M10: clicking tile toggled chosen in-place clears choice", kd_swarm.HasTag("ammowant:swarm_he"), false)

    -- M9: newer swap event replaces older click result in one-line footer!
    local kd_footer_before = kd_find("TextBlock")[#kd_find("TextBlock")].Text
    check("M9: footer shows clear result after click",
        string.find(kd_footer_before, "cleared [3]", 1, true) ~= nil, tostring(kd_footer_before))
    print = function() end
    commands["turretammo"].fn({ "send", "Artie", "8" })
    print = real_print
    clock = clock + 2.0
    kd_step_draw()
    local kd_footer_after = kd_find("TextBlock")[#kd_find("TextBlock")].Text
    check("M9: newer event replaces older click result in one-line footer",
        string.find(kd_footer_after, "swap start:", 1, true) ~= nil, tostring(kd_footer_after))

    -- M1: sub where EVERY turret is filtered out (only plasmathruster + turrethardpoint) shows M1 empty message!
    local kd_all_items = kd_items
    kd_items = { kd_thruster, kd_blankloader, kd_hardpoint }
    clock = clock + 32.0
    kd_step_draw()
    eq("M1: all-filtered-out sub shows exact M1 empty message",
        #kd_find("TextBlock", function(w)
            return w.Text == "No turrets with an ammo loader on the main submarine."
        end), 1)

    -- M5: roundEnd clears the icon cache; a refused GUI.Image and a missing prefab fall back to text, once each.
    print = function() end
    kd_roundend()
    print = real_print
    kd_items = kd_all_items
    kd_fail_image = "swarm_aa_inv"
    prefab_map["thales_power"] = nil
    local reads_before_reopen = kd_prefab_reads["swarm_aa"] or 0
    local function kd_toggle()
        kd_setting_hit = true
        kd_think()
        kd_setting_hit = false
        kd_step_draw()
    end
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    clock = clock + 32.0
    kd_toggle()
    check("M5: round end cleared the icon cache", (kd_prefab_reads["swarm_aa"] or 0) > reads_before_reopen)
    check("M5: a refused image is logged",
        has_line(printed, "icon fallback for swarm_aa: simulated image boom"), table.concat(printed, "|"))
    check("M5: a missing prefab is logged as such",
        has_line(printed, "icon fallback for thales_power: prefab not found"), table.concat(printed, "|"))
    local refused_tile = find_kd_tile("Anti-Armor Swarm Torpedoes")
    check("M5: the panel stays open with a refused image", refused_tile ~= nil)
    eq("M5: a refused image shows the name as text", refused_tile.Text, "Anti-Armor Swarm Torpedoes")
    check("M5: a refused image leaves the count as the first child", refused_tile.Children[1]._kind == "TextBlock")
    kd_toggle()
    kd_toggle()
    eq("M5: a refused image is not tried again this round", kd_fail_image_calls, 1)

    -- A panel error stays in the footer when a newer swap event arrives, until the next click.
    kd_toggle()
    local real_kd_listbox = GUI.ListBox
    GUI.ListBox = function() error("simulated list boom", 0) end
    kd_toggle()
    GUI.ListBox = real_kd_listbox
    commands["turretammo"].fn({ "set", "8", "torp_exp" })
    printed = {}
    commands["turretammo"].fn({ "send", "Artie", "8" })
    check("Q2 setup: a swap event was logged after the panel error",
        has_line(printed, "swap start:"), table.concat(printed, "|"))
    clock = clock + 2.0
    kd_toggle()
    local function kd_footer_text()
        local tbs = kd_find("TextBlock")
        return tostring(tbs[#tbs].Text)
    end
    check("Q2: a panel error is not replaced by a newer swap event",
        string.find(kd_footer_text(), "panel error (open_panel): simulated list boom", 1, true) ~= nil,
        kd_footer_text())
    find_kd_tile("Explosive Swarm Torpedoes").OnClicked()
    check("Q2: the next click replaces the panel error",
        string.find(kd_footer_text(), "[3]", 1, true) ~= nil, kd_footer_text())

    -- After a bot gives up on a box, the row says "Retrying" for as long as every spare box is skipped.
    local function kd_wait(seconds)
        for _ = 1, seconds do
            clock = clock + 1.0
            kd_step_draw()
            hook_adds["think/turretammo.think"]()
        end
    end
    local function tube_status()
        for _, prefix in ipairs({ "Retrying in ", "Send a bot: Explosive Torpedo", "Ready: Explosive Torpedo",
            "Artie Dolittle is swapping" }) do
            local tb = kd_find("TextBlock", function(w)
                return string.sub(tostring(w.Text), 1, #prefix) == prefix
            end)[1]
            if tb ~= nil then return tb.Text end
        end
        return "none"
    end
    local function retry_seconds()
        return tonumber(string.match(tube_status(), "^Retrying in (%d+) s$")) or 0
    end
    kd_wait(62)
    check("retry: the timed-out Send starts the 30 s back-off", retry_seconds() > 20 and retry_seconds() <= 30,
        tube_status())
    kd_wait(32)
    eq("retry: with another spare box the row offers Send after the back-off", tube_status(),
        "Send a bot: Explosive Torpedo")
    commands["turretammo"].fn({ "send", "Artie", "8" })
    kd_wait(62)
    local both_skipped = retry_seconds()
    check("retry: with every spare box skipped the row counts down to the first one",
        both_skipped > 30 and both_skipped <= 180, tube_status())
    kd_wait(35)
    check("retry: still retrying after the 30 s back-off", retry_seconds() > 0 and retry_seconds() < both_skipped,
        tube_status())
    eq("retry: no Send button can be pressed meanwhile",
        #kd_find("Button", function(w) return w.Text == "Send" and w.Enabled == true end), 0)
    local hand_loaded = make_kd_box("torp_exp", 100, 50)
    kd_torp_loader.ContainedItems[1] = hand_loaded
    kd_wait(3)
    eq("retry: a turret that already holds the chosen type says Ready", tube_status(), "Ready: Explosive Torpedo")
    kd_torp_loader.ContainedItems[1] = kd_torp_loaded
    kd_wait(3)
    kd_wait(retry_seconds() + 3)
    eq("retry: Send is offered again once the first box may be tried", tube_status(), "Send a bot: Explosive Torpedo")

    -- A bot that gives up on nuclear ammo: the row and the footer point at the setting that can cause it.
    commands["turretammo"].fn({ "set", "4", "nucleardepthcharge" })
    local function dc_entry()
        local _, data = TurretAmmoOrders.list_data()
        return data.turrets[4]
    end
    local function send_nuke()
        local before = #constructed_moves
        commands["turretammo"].fn({ "send", "Artie", "4" })
        eq("nuclear hint: Send starts a move", #constructed_moves, before + 1)
        eq("nuclear hint: a new swap starts without it", dc_entry().has_nuclear_failure, false)
        return constructed_moves[#constructed_moves]
    end
    send_nuke().Abandon = true
    kd_wait(3)
    eq("nuclear hint: a given-up nuclear Send is marked", dc_entry().has_nuclear_failure, true)
    check("nuclear hint: the footer names the setting",
        string.find(kd_footer_text(), "Bots load nuclear ammo", 1, true) ~= nil, kd_footer_text())
    eq("nuclear hint: the row says it was not loaded", #kd_find("TextBlock", function(w)
        return string.find(tostring(w.Text), "Nuclear ammo not loaded, retrying in ", 1, true) == 1
    end), 1)
    commands["turretammo"].fn({ "set", "4", "nucleardepthcharge" })
    send_nuke()
    kd_wait(62)
    eq("nuclear hint: a timed-out nuclear Send is not marked", dc_entry().has_nuclear_failure, false)
    commands["turretammo"].fn({ "clear", "4" })
    kd_wait(2)

    -- O2: type mode. One click sets every Depth Charge Tube, the next one clears them all.
    local function mode_button()
        return kd_find("Button", function(w) return string.sub(tostring(w.Text), 1, 8) == "Change: " end)[1]
    end
    local function nuke_tiles()
        return kd_find("Button", function(w)
            return type(w.ToolTip) == "string" and string.sub(w.ToolTip, 1, 20) == "Nuclear Depth Charge"
        end)
    end
    local function dc_wants(tag)
        return tostring(kd_dc1.HasTag("ammowant:" .. tag)) .. "|" .. tostring(kd_dc2.HasTag("ammowant:" .. tag))
    end
    local function orange_nukes()
        local n = 0
        for _, tile in ipairs(nuke_tiles()) do
            if tile.Children[#tile.Children].Color.R == 240 then n = n + 1 end
        end
        return n
    end
    commands["turretammo"].fn({ "clear", "4" })
    commands["turretammo"].fn({ "clear", "5" })
    kd_wait(2)
    eq("O2: starts by changing one turret", mode_button().Text, "Change: this turret")
    nuke_tiles()[1].OnClicked()
    eq("O2: with the mode off only the clicked turret changes", dc_wants("nucleardepthcharge"), "true|false")
    local tag_of_swarm = kd_swarm.HasTag("ammowant:swarm_he")
    mode_button().OnClicked()
    eq("O2: button shows the mode", mode_button().Text, "Change: all of this type")
    nuke_tiles()[1].OnClicked()
    eq("O2: a click on a choice only one turret has gives it to all", dc_wants("nucleardepthcharge"), "true|true")
    check("O2: footer says how many changed",
        string.find(kd_footer_text(), "set 1 x Depth Charge Tube -> nucleardepthcharge", 1, true) ~= nil,
        kd_footer_text())
    kd_step_draw()
    eq("O2: both rows show the orange border without a new count", orange_nukes(), 2)
    eq("O2: other turret types keep their choice", kd_swarm.HasTag("ammowant:swarm_he"), tag_of_swarm)
    kd_toggle()
    kd_toggle()
    eq("O2: the mode survives closing the panel", mode_button().Text, "Change: all of this type")
    nuke_tiles()[2].OnClicked()
    eq("O2: a click on a choice every turret has clears it on all", dc_wants("nucleardepthcharge"), "false|false")
    check("O2: footer says how many were cleared",
        string.find(kd_footer_text(), "cleared 2 x Depth Charge Tube", 1, true) ~= nil, kd_footer_text())
    kd_step_draw()
    eq("O2: both rows lose the orange border", orange_nukes(), 0)
    nuke_tiles()[2].OnClicked()
    eq("O2: a click sets every turret of the type", dc_wants("nucleardepthcharge"), "true|true")
    mode_button().OnClicked()
    nuke_tiles()[2].OnClicked()
    eq("O2: with the mode off again one click clears one turret", dc_wants("nucleardepthcharge"), "true|false")

    -- O2: a turret of the type that cannot take the ammo is left out; a shared loader inside the group is no conflict.
    local toggle = TurretAmmoOrders.toggle_type
    local dc1_links, dc2_links = kd_dc1.linkedTo, kd_dc2.linkedTo
    kd_dc2.linkedTo = dc1_links
    kd_wait(40)
    commands["turretammo"].fn({ "set", "5", "nucleardepthcharge" })
    local ok_shared = toggle(kd_dc1.ID, "depthcharge")
    eq("O2: turrets of one type sharing a loader change together", ok_shared, true)
    eq("O2: both sharing turrets want the new type", dc_wants("depthcharge"), "true|true")
    kd_dc2.linkedTo = kd_torp.linkedTo
    kd_wait(40)
    local _, msg_left_out = toggle(kd_dc1.ID, "nucleardepthcharge")
    eq("O2: a turret that cannot take the ammo is not reported as a failure", msg_left_out,
        "set 1 x Depth Charge Tube -> nucleardepthcharge")
    eq("O2: a turret whose loader refuses the ammo is left alone",
        dc_wants("nucleardepthcharge") .. " " .. dc_wants("depthcharge"), "true|false false|true")
    local ok_again, msg_again = toggle(kd_dc1.ID, "nucleardepthcharge")
    check("O2: it does not stop the rest from being cleared",
        ok_again == true and string.find(msg_again, "cleared 1 x ", 1, true) ~= nil, tostring(msg_again))
    kd_dc2.linkedTo = dc2_links
    local dc2_container = kd_dc2_loader.GetComponentString("ItemContainer")
    dc2_container.Capacity = 2
    commands["turretammo"].fn({ "clear", "5" })
    kd_wait(40)
    toggle(kd_dc1.ID, "nucleardepthcharge")
    eq("O2: a multi-slot turret of the type is left alone", dc_wants("nucleardepthcharge"), "true|false")
    dc2_container.Capacity = 1
    local ok_unknown, msg_unknown = toggle(kd_dc1.ID, "no_such_ammo")
    eq("O2: unknown ammo refused", tostring(ok_unknown) .. " " .. tostring(msg_unknown),
        "false unknown item identifier: no_such_ammo")
    eq("O2: unknown turret refused", toggle(123456, "depthcharge"), false)

    -- O2: a turret of another type on the same loader that wants something else still blocks the change.
    local kd_torp_links = kd_torp.linkedTo
    kd_torp.linkedTo = dc1_links
    kd_wait(40)
    commands["turretammo"].fn({ "clear", "5" })
    local ok_blocked, msg_blocked = toggle(kd_dc1.ID, "depthcharge")
    check("O2: one blocked turret does not stop the others and is reported", ok_blocked == true
        and string.find(msg_blocked, "; not changed: [4]: loader ", 1, true) ~= nil, tostring(msg_blocked))

    -- O2: a click that cannot give the ammo to the last turret never clears the others instead.
    kd_torp.linkedTo, kd_dc2.linkedTo = kd_torp_links, kd_torp_links
    commands["turretammo"].fn({ "clear", "4" })
    commands["turretammo"].fn({ "clear", "5" })
    commands["turretammo"].fn({ "set", "4", "torp_exp" })
    kd_dc2.linkedTo = dc2_links
    commands["turretammo"].fn({ "set", "4", "nucleardepthcharge" })
    commands["turretammo"].fn({ "set", "8", "torp_exp" })
    kd_torp.linkedTo = dc2_links
    kd_wait(40)
    local ok_stuck, msg_stuck = toggle(kd_dc1.ID, "nucleardepthcharge")
    eq("O2: a blocked set does not turn into a clear", dc_wants("nucleardepthcharge"), "true|false")
    check("O2: a click that changed nothing fails and names the turret first", ok_stuck == false
        and string.find(msg_stuck, "not changed: [5]: loader ", 1, true) == 1, tostring(msg_stuck))
    local swarm_links = kd_swarm.linkedTo
    kd_swarm.AddTag("ammowant:swarm_he")
    commands["turretammo"].fn({ "clear", "4" })
    kd_swarm.linkedTo = dc1_links
    kd_wait(40)
    local ok_two, msg_two = toggle(kd_dc1.ID, "nucleardepthcharge")
    kd_swarm.linkedTo = swarm_links
    check("O2: every turret that did not change is listed", ok_two == false
        and string.find(msg_two, "not changed: [4], [5]: loader ", 1, true) == 1, tostring(msg_two))
    kd_torp.linkedTo = kd_torp_links
    commands["turretammo"].fn({ "clear", "5" })
    kd_wait(40)

    -- O3: the player's character calls out changed orders once, when the panel closes.
    local shouts = {}
    local real_controlled, real_text_manager = Character.Controlled, TextManager
    local captain = { ID = 4242, IsDead = false, IsIncapacitated = false }
    function captain:Speak(text, message_type, delay, id, min_duration)
        shouts[#shouts + 1] = {
            self = self, text = text, type = message_type, delay = delay, id = id, min = min_duration,
        }
    end
    Character.Controlled = captain
    TextManager = {
        Get = function(key) return { Value = key == "turretammo.ordersupdated" and "New orders!" or "" } end,
    }
    if #kd_find("ListBox") == 0 then kd_toggle() end
    if string.find(mode_button().Text, "all of", 1, true) then mode_button().OnClicked() end
    kd_toggle()
    shouts = {}
    kd_toggle()
    kd_toggle()
    eq("O3: silent when nothing was clicked", #shouts, 0)
    kd_toggle()
    nuke_tiles()[2].OnClicked()
    eq("O3: silent while the panel is open", #shouts, 0)
    nuke_tiles()[1].OnClicked()
    kd_toggle()
    eq("O3: one shout for several changes", #shouts, 1)
    eq("O3: the controlled character shouts the line from the text file",
        shouts[1] and shouts[1].self == captain and shouts[1].text, "New orders!")
    eq("O3: the shout has no delay and its own speech id",
        shouts[1] and (tostring(shouts[1].delay) .. " " .. tostring(shouts[1].id)), "0 turretammoordersupdated")
    eq("O3: no minimum gap, so a second visit right after is heard", shouts[1] and shouts[1].min, 0)
    kd_toggle()
    kd_toggle()
    eq("O3: the shout is not repeated", #shouts, 1)
    kd_toggle()
    nuke_tiles()[1].OnClicked()
    nuke_tiles()[1].OnClicked()
    kd_toggle()
    eq("O3: silent when the clicks cancel out", #shouts, 1)
    local function change_and_close(close)
        kd_toggle()
        nuke_tiles()[1].OnClicked()
        close()
    end
    change_and_close(function()
        kd_find("Button", function(w) return w.Text == "X" end)[1].OnClicked()
    end)
    eq("O3: the X button shouts too", #shouts, 2)
    commands["turretammo"].fn({ "set", "5", "depthcharge" })
    kd_toggle()
    kd_toggle()
    eq("O3: console commands do not shout", #shouts, 2)
    TextManager = { Get = function() error("text boom") end }
    change_and_close(kd_toggle)
    eq("O3: built-in line when the text cannot be read", shouts[3] and shouts[3].text, "Ammo orders updated!")
    captain.IsIncapacitated = true
    change_and_close(kd_toggle)
    captain.IsIncapacitated = false
    captain.IsDead = true
    change_and_close(kd_toggle)
    captain.IsDead = false
    Character.Controlled = nil
    change_and_close(kd_toggle)
    Character.Controlled = captain
    eq("O3: silent without a character able to speak", #shouts, 3)
    kd_toggle()
    kd_toggle()
    eq("O3: a skipped shout does not come later", #shouts, 3)
    printed = {}
    captain.Speak = function() error("speak boom") end
    change_and_close(kd_toggle)
    check("O3: a failing shout is logged", has_line(printed, "error in order shout: "), table.concat(printed, "|"))
    eq("O3: a failing shout still closes the panel", #kd_find("ListBox"), 0)
    captain.Speak = function() shouts[#shouts + 1] = {} end
    change_and_close(function()
        kd_roundend()
        hook_adds["roundEnd/turretammo.roundend"]()
    end)
    eq("O3: a round end does not shout", #shouts, 3)
    TurretAmmoOrders.announce_orders()
    eq("O3: a round end forgets the changes", #shouts, 3)
    kd_wait(3)
    kd_toggle()
    nuke_tiles()[1].OnClicked()
    local kd_core_patch = patches["turretammo.crewaioperate.before"].callback
    kd_core_patch(setmetatable({}, { __index = function() error("crew boom") end }), {})
    eq("O3: an error in the swap hook turned swaps off", select(2, TurretAmmoOrders.status_data()).mode, "disabled")
    kd_toggle()
    eq("O3: no shout while swaps are off", #shouts, 3)
    hook_adds["roundEnd/turretammo.roundend"]()
    captain.Speak = function(_, text) shouts[#shouts + 1] = { text = text } end
    local before_count = #shouts
    kd_wait(3)
    for _, first in ipairs({ 1, 2 }) do
        kd_toggle()
        nuke_tiles()[first].OnClicked()
        nuke_tiles()[3 - first].OnClicked()
        nuke_tiles()[3 - first].OnClicked()
        kd_toggle()
    end
    eq("O3: a cancelled click does not hide a real change on another turret", #shouts, before_count + 2)
    commands["turretammo"].fn({ "set", "4", "depthcharge" })
    commands["turretammo"].fn({ "clear", "4" })
    TurretAmmoOrders.announce_orders()
    eq("O3: console set and clear leave nothing to shout", #shouts, before_count + 2)
    kd_toggle()
    kd_wait(40)
    kd_toggle()
    TextManager = { Get = function(key) return { Value = key } end }
    change_and_close(kd_toggle)
    eq("O3: built-in line when the text is missing", shouts[#shouts].text, "Ammo orders updated!")
    local real_refresh = TurretAmmoOrders.panel_refresh_row
    TurretAmmoOrders.panel_refresh_row = function() error("refresh boom") end
    change_and_close(function() end)
    TurretAmmoOrders.panel_refresh_row = real_refresh
    eq("O3: a menu error closes the panel", #kd_find("ListBox"), 0)
    eq("O3: a change is still called out when a menu error closes the panel", #shouts, before_count + 4)
    kd_toggle()
    kd_toggle()
    eq("O3: and not again on the next visit", #shouts, before_count + 4)
    shouts = { {}, {}, {} }
    local real_key_hit = PlayerInput.KeyHit
    local function press_escape(fn)
        PlayerInput.KeyHit = function(key) return key == Keys.Escape end
        fn()
        PlayerInput.KeyHit = real_key_hit
    end
    kd_wait(3)
    change_and_close(function()
        press_escape(function() patches["turretammo.panel.escape"].callback(nil, {}) end)
    end)
    eq("O3: Escape shouts too", #shouts, 4)
    kd_think()
    change_and_close(function() press_escape(kd_think) end)
    eq("O3: Escape the game did not route shouts too", #shouts, 5)
    Character.Controlled, TextManager = real_controlled, real_text_manager
    kd_roundend()
    print = real_print
end)()

-- Part 9: out-of-ammo callout (rule O1) ------------------------------------------------------

;(function()
    eq("O1: callout fills both names as plain text",
        logic.callout_text("No [old] left! Switching to [new]. [x]", "100% AP", "Box %1"),
        "No 100% AP left! Switching to Box %1. [x]")

    local o_sub = { ID = 9900 }
    local far_sub = { ID = 9901 }
    local items = {}
    o_sub.GetItems = function() return items end
    far_sub.GetItems = o_sub.GetItems
    local spoken, text_calls, text_fails = {}, 0, false
    local bot = make_bot("Artie Dolittle", true, true)
    bot.Speak = function(_, text, message_type, delay, id, min_duration)
        spoken[#spoken + 1] = { text = text, message_type = message_type, delay = delay, id = id, min = min_duration }
    end
    local phys = make_ammo_box(9911, "physicoriumammobox", 100, o_sub, 10, 0)
    local std = make_ammo_box(9912, "coilgunammobox", 100, o_sub, 10, 0)
    local spare_phys = make_ammo_box(9913, "physicoriumammobox", 100, o_sub, 12, 0)
    local loader = make_loader(9914, "Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource" }, 1, "coilgunammo", o_sub, 10, 0, { phys })
    local container = loader.GetComponentString("ItemContainer")
    local turret2, comp2 = make_turret(9916, "Coilgun", "coilgun", { "turret" }, o_sub, { loader })
    local turret, comp = make_turret(9915, "Coilgun", "coilgun", { "turret" }, o_sub, { loader })
    local patch, think

    local function start()
        setup_stubs({ client = true, is_multiplayer = false, main_sub = o_sub, characters = { bot } })
        TextManager = {
            Get = function(key)
                text_calls = text_calls + 1
                if text_fails then error("text boom") end
                return { Value = key == "turretammo.outofammo" and "No [old] left! Switching to [new]." or "" }
            end,
        }
        load_autorun()
        patch = patches["turretammo.crewaioperate.before"].callback
        think = hook_adds["think/turretammo.think"]
        printed = {}
        spoken = {}
        turret.Submarine = o_sub
        loader.Submarine = o_sub
        phys.Condition = 100
        phys.Container = loader
        loader.ContainedItems = { phys }
        items = { turret, loader, phys, std }
    end
    local function man(seconds, no_bot)
        local op = make_operate_objective(bot)
        print = function(line) printed[#printed + 1] = tostring(line) end
        for _ = 1, seconds * 10 do
            clock = clock + 0.1
            if not no_bot then
                patch(comp, { character = bot, objective = op, PreventExecution = false })
            end
            think()
        end
        print = real_print
    end
    -- The loaded box runs dry, the loader stands empty for a while, then the bot loads the standard box.
    local function run_dry_and_reload()
        phys.Condition = 0
        man(5)
        loader.ContainedItems = { std }
        man(5)
    end

    start()
    man(3)
    eq("O1: silent while the same type stays loaded", #spoken, 0)
    phys.Condition = 0
    man(5)
    eq("O1: silent while the loader is empty", #spoken, 0)
    loader.ContainedItems = { std }
    man(5)
    eq("O1: one callout when the last box is gone and another type is loaded", #spoken, 1)
    eq("O1: callout names both types", spoken[1] and spoken[1].text,
        "No " .. prefab_map["physicoriumammobox"].Name.Value .. " left! Switching to "
            .. prefab_map["coilgunammobox"].Name.Value .. ".")
    eq("O1: callout goes out without delay", spoken[1] and spoken[1].delay, 0)
    eq("O1: callout has its own speech id", spoken[1] and spoken[1].id, "turretammooutofammo")
    check("O1: callout is logged", has_line(printed, "out of "), table.concat(printed, "|"))
    man(30)
    eq("O1: the callout is not repeated", #spoken, 1)

    start()
    items[#items + 1] = spare_phys
    man(3)
    run_dry_and_reload()
    man(20)
    eq("O1: silent while a box of the old type is still aboard", #spoken, 0)

    -- The player swaps a part-used box out: it is still aboard.
    start()
    man(3)
    loader.ContainedItems = { std }
    phys.Container = nil
    man(20)
    eq("O1: silent when the old box was only taken out", #spoken, 0)

    -- The same swap while a count is running that already skipped the box as loaded: that count must not be used.
    start()
    for i = 1, 400 do
        items[#items + 1] = make_item({ id = 20000 + i, name = "filler", prefab_id = "filler", submarine = o_sub })
    end
    for _ = 1, 50 do
        clock = clock + 0.1
        if TurretAmmoOrders.panel_step().completed then break end
    end
    man(3)
    clock = clock + 2.0
    eq("O1 setup: a count is under way", TurretAmmoOrders.panel_step().state, "working")
    loader.ContainedItems = { std }
    phys.Container = nil
    clock = clock + 1.0
    patch(comp, { character = bot, objective = make_operate_objective(bot), PreventExecution = false })
    TurretAmmoOrders.panel_pause()
    man(20)
    eq("O1: a count started before the change is not used", #spoken, 0)

    -- Two gunners on turrets that share the loader: one callout.
    start()
    items[#items + 1] = turret2
    print = function() end
    for step = 1, 130 do
        clock = clock + 0.1
        if step == 30 then phys.Condition = 0 end
        if step == 60 then loader.ContainedItems = { std } end
        for _, c in ipairs({ comp, comp2 }) do
            patch(c, { character = bot, objective = make_operate_objective(bot), PreventExecution = false })
        end
        think()
    end
    print = real_print
    eq("O1: two gunners sharing a loader call out once", #spoken, 1)

    -- A chosen type that is aboard: the swap and the callout both happen.
    start()
    man(3)
    commands["turretammo"].fn({ "set", "1", "coilgunammobox" })
    phys.Condition = 0
    man(3)
    eq("O1: the swap to the chosen type still starts", #constructed_moves, 1)
    loader.ContainedItems = { std }
    man(8)
    eq("O1: the callout follows the mod's own swap", #spoken, 1)
    turret.RemoveTag("ammowant:coilgunammobox")

    -- The loader is read once a second, not every tick.
    start()
    local reads = 0
    local real_contained = loader.ContainedItems
    loader.ContainedItems = nil
    setmetatable(loader, { __index = function(_, key)
        if key == "ContainedItems" then
            reads = reads + 1
            return real_contained
        end
        return nil
    end })
    man(10)
    setmetatable(loader, nil)
    check("O1: the loader is read about once a second", reads >= 9 and reads <= 12, tostring(reads))

    -- L1: a count that fails is not asked for again by a waiting callout, and the callout gives up after 15 s.
    start()
    man(3)
    phys.Condition = 0
    man(2)
    loader.ContainedItems = { std }
    local scan_module = require("TurretAmmoOrders.scan")
    local real_scan_step, failed_steps = scan_module.step, 0
    scan_module.step = function()
        failed_steps = failed_steps + 1
        error("scan boom")
    end
    man(14)
    eq("O1/L1: a failed count is not repeated while a callout waits", failed_steps, 1)
    man(4)
    scan_module.step = real_scan_step
    man(40)
    eq("O1: a callout that waited over 15 s for a count is dropped", #spoken, 0)
    local skipped = 0
    for _, line in ipairs(printed) do
        if string.find(line, "callout skipped on Coilgun: no fresh box count (", 1, true) then skipped = skipped + 1 end
    end
    eq("O1: the dropped callout is logged once", skipped, 1)

    -- A loader first seen empty: its first box is no change, the next type is.
    start()
    phys.Condition = 0
    man(3)
    loader.ContainedItems = { std }
    man(10)
    eq("O1: silent when a loader first seen empty gets its first box", #spoken, 0)
    check("O1: and no error is logged", not has_line(printed, "error in callout"), table.concat(printed, "|"))
    std.Condition = 0
    man(2)
    phys.Condition = 100
    loader.ContainedItems = { phys }
    man(5)
    eq("O1: the next change of that loader is called out", #spoken, 1)
    std.Condition = 100

    do
        local box_a = { { identifier = "a", condition = 100, name = "A" } }
        local box_b = { { identifier = "b", condition = 100, name = "B" } }
        local memory = {}
        logic.observe_loaded_ammo(memory, 1, box_a, 100, 100)
        check("O1: a change is seen while the clock runs on",
            logic.observe_loaded_ammo(memory, 1, box_b, 101, 101) ~= nil)
        memory = {}
        logic.observe_loaded_ammo(memory, 1, box_a, 100, 100)
        eq("O1: a clock that went back forgets the old type",
            logic.observe_loaded_ammo(memory, 1, box_b, 50, 50), nil)
    end

    -- Round end forgets what the loaders held.
    start()
    man(3)
    print = function() end
    hook_adds["roundEnd/turretammo.roundend"]()
    print = real_print
    man(10, true)
    phys.Condition = 0
    loader.ContainedItems = { std }
    man(10)
    eq("O1: nothing is remembered across rounds", #spoken, 0)

    start()
    container.Capacity = 2
    loader.ContainedItems = { phys, std }
    man(3)
    loader.ContainedItems = { std }
    items = { turret, loader, std }
    man(5)
    eq("O1: multi-slot loader calls out once its first type is used up", #spoken, 1)

    start()
    loader.ContainedItems = { std, phys }
    std.Container = loader
    man(3)
    loader.ContainedItems = { phys, std }
    man(5)
    eq("O1: silent while the old type is still in another slot", #spoken, 0)
    container.Capacity = 1
    std.Container = nil

    start()
    man(3)
    phys.Condition = 0
    loader.ContainedItems = { std }
    man(130, true)
    man(10)
    eq("O1: an ammo type seen over 120 s ago is forgotten", #spoken, 0)

    start()
    turret.Submarine = far_sub
    loader.Submarine = far_sub
    items = { std } -- the main sub's own list
    man(3)
    run_dry_and_reload()
    eq("O1: silent off the main submarine", #spoken, 0)

    start()
    text_fails = true
    man(3)
    run_dry_and_reload()
    text_fails = false
    eq("O1: built-in line when the text cannot be read", spoken[1] and spoken[1].text,
        "That was our last " .. prefab_map["physicoriumammobox"].Name.Value .. ". Switching to "
            .. prefab_map["coilgunammobox"].Name.Value .. ".")

    start()
    TextManager = { Get = function(key) return { Value = key } end }
    man(3)
    run_dry_and_reload()
    eq("O1: built-in line when the text is missing", spoken[1] and spoken[1].text,
        "That was our last " .. prefab_map["physicoriumammobox"].Name.Value .. ". Switching to "
            .. prefab_map["coilgunammobox"].Name.Value .. ".")

    start()
    local real_speak = bot.Speak
    bot.Speak = function() error("speak boom") end
    man(3)
    run_dry_and_reload()
    bot.Speak = real_speak
    check("O1: a failing callout is logged", has_line(printed, "error in callout: "), table.concat(printed, "|"))
    eq("O1: a failing callout leaves swaps on", select(2, TurretAmmoOrders.status_data()).mode, "active")
    TextManager = nil
    print = function() end
    hook_adds["roundEnd/turretammo.roundend"]()
    print = real_print
end)()

-- Part 10: refill loaders, the multi-slot railgun loader (rules S1 to S3) -----------------------------------------
-- Test names start with the rule they check:
--   S1: railgun loaders (multi-slot with railgunammosource) are acted on; other multi-slot loaders stay skipped.
--   S2: a loader the mod acts on is watched while holding usable ammo so the check runs in the frame it runs dry.
--   S3: watched loaders accept a published box count up to 120 s old and ask for a refresh once 15 s old.
--   R3: an ended swap is settled and the loader watched again before the gun can fire what was just put in.
--   R4: immediate fetch on a refill loader removes at most 1 item when full (RemoveExistingMax = 1) and always stores
--       removed items (StoreRemovedItems = true).
--   R5: with no spare of the pick aboard, the mod leaves vanilla to reload.
--   R6: a pending refill fetch ends early only when the loader gets a usable pick shell (externally_satisfied).
--   R7: dry-loader watch fires even on a scheduled check or objective change, and never starts a fetch while busy.
--   R8/R9: panel Send visibility/reorder and Ready / Moving to the front status rules.
--   R14: single-slot loader parity and non-railgun multi-slot skips.

;(function()
    local r_sub = { ID = 9950 }
    local items = {}
    local sub_item_reads = 0
    r_sub.GetItems = function()
        sub_item_reads = sub_item_reads + 1
        return items
    end
    local bot = make_bot("Rhea Railer", true, true)
    local helper = make_bot("Bob Loader", true, true)
    local next_id = 9960
    local function new_id()
        next_id = next_id + 1
        return next_id
    end
    local RAIL_TAGS = { "railgunequipment", "railgunammosource", "turretammosource", "railgunammoloader" }
    local count_reads = 0
    local patch, think
    local got, last_shell, nuke_a

    local function start()
        setup_stubs({ client = true, is_multiplayer = false, main_sub = r_sub, characters = { bot, helper } })
        load_autorun()
        patch = patches["turretammo.crewaioperate.before"].callback
        think = hook_adds["think/turretammo.think"]
        printed = {}
        count_reads = 0
        sub_item_reads = 0
        items = {}
        clock = 1000.0
        -- The bots start each scenario with no objective of their own.
        for _, one in ipairs({ bot, helper }) do
            local manager = one.AIController.ObjectiveManager
            manager.Objectives = {}
            for i = #manager.added, 1, -1 do
                manager.added[i] = nil
            end
        end
    end

    local function shell(prefab_id, container, condition)
        return make_ammo_box(new_id(), prefab_id, condition or 100, r_sub, 10, 0, { container = container })
    end

    local function new_cabinet()
        return make_item({
            id = new_id(), name = "Steel Cabinet", prefab_id = "steelcabinet", tags = { "cabinet" },
            submarine = r_sub, x = 40, y = 0,
        })
    end

    -- A railgun with its loader. The loader's container answers ContainedNonBrokenItemCount as the game does (the items
    -- with Condition > 0, read live; options.fake_count answers a number instead, as a loader whose items fail to read
    -- would) and counts the reads; the gun counts how often its tags are read, which every full check does once.
    local function new_gun(name, shells, options)
        options = options or {}
        local loader, container = make_loader(
            new_id(), name .. " Loader", options.loader_prefab or "railgunloadersmall",
            options.loader_tags or RAIL_TAGS, options.capacity or 6, "railgunammo", r_sub, 10, 0, shells or {}
        )
        local turret, comp = make_turret(
            new_id(), name, "railgun", { "turret", "slowturret", "largeturret" }, r_sub, { loader }
        )
        loader.linkedTo = { turret }
        setmetatable(container, {
            __index = function(_, key)
                if key ~= "ContainedNonBrokenItemCount" then
                    return nil
                end
                count_reads = count_reads + 1
                if options.broken_count then
                    error("count boom")
                end
                if options.fake_count ~= nil then
                    return options.fake_count
                end
                local usable = 0
                for _, held in ipairs(loader.ContainedItems) do
                    if held.Condition > 0 then
                        usable = usable + 1
                    end
                end
                return usable
            end,
        })
        local gun = { turret = turret, comp = comp, loader = loader, container = container, tag_reads = 0 }
        local real_get_tags = turret.GetTags
        turret.GetTags = function()
            gun.tag_reads = gun.tag_reads + 1
            return real_get_tags()
        end
        return gun
    end

    local function load_into(gun, held)
        for _, one in ipairs(held) do
            one.Container = gun.loader
        end
        gun.loader.ContainedItems = held
    end

    local function operate()
        return make_operate_objective(bot)
    end
    local function values(...)
        return select("#", ...), ...
    end
    -- One CrewAIOperate call: how many values the patch returned, the first of them, and the table it was given.
    local function crew(gun, op, who)
        local pt = { character = who or bot, objective = op, PreventExecution = false }
        print = function(line) printed[#printed + 1] = tostring(line) end
        local n, first = values(patch(gun.comp, pt))
        print = real_print
        return n, first, pt
    end
    local function run_thinks(count)
        print = function(line) printed[#printed + 1] = tostring(line) end
        for _ = 1, count do
            think()
        end
        print = real_print
    end
    local function result_of(n, pt)
        return tostring(n) .. tostring(pt.PreventExecution) .. tostring(#constructed_moves)
    end

    -- R7 / S2: dry-loader watch stays. With the pick loaded in slot 0, the loader is watched; when that last shell
    -- is fired and the loader runs dry between checks, the check runs in that exact frame before vanilla reloads.
    start()
    local cabinet = new_cabinet()
    local loaded_nuke = shell("nuclearshell")
    local gun = new_gun("Railgun", { loaded_nuke })
    local spare = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, loaded_nuke, cabinet, spare }
    run_cmd({ "set", "1", "nuclearshell" })
    local op = operate()
    local n, _, pt = crew(gun, op)
    eq("R1/R4: a refill loader already holding the pick starts no fetch", result_of(n, pt), "0false0")
    run_thinks(5)
    clock = clock + 1.0
    op = operate()
    n, _, pt = crew(gun, op)
    eq("R1/R4: ... also with a fresh box count and another spare aboard", result_of(n, pt), "0false0")
    local reads_before = count_reads
    clock = clock + 0.05
    n, _, pt = crew(gun, op)
    eq("R7: between two checks the gun's shell count is read, once per frame", count_reads - reads_before, 1)
    eq("R7: ... and nothing else happens while the pick is loaded", result_of(n, pt), "0false0")
    gun.loader.ContainedItems = {}
    clock = clock + 0.05
    local first_value
    n, first_value, pt = crew(gun, op)
    eq("R7: the loader runs dry 0.1 s after the last check: the check comes in that frame",
        tostring(first_value) .. result_of(n, pt), "false1true1")
    local move = constructed_moves[1]
    eq("R4: it sends the shell of the choice from the cabinet", move and move.box, spare)
    eq("R4: ... into the gun's loader", move and move.targetContainer, gun.container)
    eq("R4: ... as a sub-objective of the gunner's operate objective", op.added_subs[1], move)
    eq("R4: ... a shell pushed out later is stored, RemoveExistingWhenNecessary true, RemoveExistingMax 1",
        tostring(move and move.StoreRemovedItems) .. tostring(move and move.RemoveExistingWhenNecessary)
            .. tostring(move and move.RemoveExistingMax), "truetrue1")
    check("R4: the swap is logged", has_line(printed, "swap start: Railgun"), table.concat(printed, "|"))
    reads_before = count_reads
    clock = clock + 0.05
    n, _, pt = crew(gun, op)
    eq("R7: afterwards the gun is not read between checks while swap is pending", count_reads - reads_before, 0)
    eq("R4: ... and no second objective is added", result_of(n, pt), "0false1")

    -- R5 / R7: once per emptying. Nothing of the choice is aboard, so no swap starts and vanilla fires/reloads.
    start()
    local lone = shell("railgunshell")
    gun = new_gun("Railgun", { lone })
    items = { gun.turret, gun.loader, lone }
    run_cmd({ "set", "1", "nuclearshell" })
    op = operate()
    crew(gun, op)
    run_thinks(5)
    clock = clock + 1.0
    op = operate()
    crew(gun, op)
    gun.tag_reads = 0
    gun.loader.ContainedItems = {}
    clock = clock + 0.05
    n, _, pt = crew(gun, op)
    eq("R5: with none of the choice aboard nothing is injected and the game reloads", result_of(n, pt), "0false0")
    eq("R7: ... the full check ran once, in the frame the loader ran dry", gun.tag_reads, 1)
    count_reads = 0
    for _ = 1, 40 do
        clock = clock + 0.05
        crew(gun, op)
    end
    eq("R7: ... and not again in the 40 frames after it", gun.tag_reads, 1)
    check("R7: ... the shell count is read at the 4 checks a second only, not each frame",
        count_reads >= 1 and count_reads <= 9, tostring(count_reads))
    local refilled = shell("railgunshell")
    load_into(gun, { refilled })
    items[#items + 1] = refilled
    clock = clock + 0.3
    crew(gun, op)
    count_reads = 0
    for _ = 1, 4 do
        clock = clock + 0.05
        crew(gun, op)
    end
    eq("R7: a check that finds shells again watches the loader again, one read per frame", count_reads, 4)
    gun.loader.ContainedItems = {}
    clock = clock + 0.05
    crew(gun, op)
    eq("R7: ... and checks again the next time it runs dry", gun.tag_reads, 2)

    -- R7: the loader runs dry while a bot is already on its way with a shell (sent by hand): the check that comes in
    -- that frame ends at the open swap, and the gun is not looked at again each frame.
    start()
    cabinet = new_cabinet()
    last_shell = shell("nuclearshell")
    gun = new_gun("Railgun", { last_shell })
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, last_shell, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    op = operate()
    crew(gun, op)
    gun.loader.ContainedItems = {}
    got = run_cmd({ "send", "Bob", "Loader", "1" })
    check("R8: a bot is sent to the empty loader", has_line(got, "sent Bob Loader to [1] Railgun (nuclearshell)"),
        table.concat(got, "|"))
    clock = clock + 0.05
    n, _, pt = crew(gun, op)
    eq("R7: the check in the frame the loader ran dry leaves the open swap alone (no second move)",
        result_of(n, pt), "0false1")
    count_reads = 0
    for _ = 1, 14 do
        clock = clock + 0.016
        crew(gun, op)
    end
    eq("R7: ... and the gun is not read again each frame while the swap is open", count_reads, 0)

    -- S3: an old count of the boxes aboard is good enough for a refill loader, and for a single-slot one it is not.
    start()
    cabinet = new_cabinet()
    last_shell = shell("nuclearshell")
    gun = new_gun("Railgun", { last_shell })
    local coil_box = make_ammo_box(new_id(), "coilgunammobox", 80, r_sub, 20, 0)
    local cg_loader = make_loader(
        new_id(), "Coilgun Loader", "coilgunloader",
        { "coilgunequipment", "coilgunammosource", "turretammosource", "coilgunammoloader" },
        1, "coilgunammo", r_sub, 20, 0, { coil_box }
    )
    local cg_turret, cg_comp = make_turret(
        new_id(), "Coilgun", "coilgun", { "turret", "smallturret" }, r_sub, { cg_loader }
    )
    local coil_gun = { turret = cg_turret, comp = cg_comp }
    nuke_a = shell("nuclearshell", cabinet)
    local phys_box = make_ammo_box(new_id(), "physicoriumammobox", 100, r_sub, 30, 0, { container = cabinet })
    items = { gun.turret, gun.loader, last_shell, cg_turret, cg_loader, coil_box, cabinet, nuke_a, phys_box }
    run_cmd({ "set", "1", "nuclearshell" })
    run_cmd({ "set", "2", "physicoriumammobox" })
    crew(gun, operate())
    run_thinks(5)
    clock = clock + 30.0
    op = operate()
    crew(gun, op)
    clock = clock + 0.05
    gun.loader.ContainedItems = {}
    n, first_value, pt = crew(gun, op)
    eq("S3: a count of the boxes 30 s old is used by a refill loader",
        tostring(first_value) .. result_of(n, pt), "false1true1")
    eq("S3: ... for the shell it names", constructed_moves[1] and constructed_moves[1].box, nuke_a)
    n, _, pt = crew(coil_gun, operate())
    eq("S3/E3: a single-slot gun still holding usable ammo waits for a fresh count", result_of(n, pt), "0false1")
    coil_box.Condition = 0
    clock = clock + 0.3
    n, _, pt = crew(coil_gun, operate())
    eq("S3/E3: ... and acts on the 30 s old count once it is dry", result_of(n, pt), "1true2")
    local reads_then = sub_item_reads
    run_thinks(5)
    check("S3: a new count was asked for meanwhile", sub_item_reads > reads_then)

    -- S3: no count at all yet (the first reload of a round) or one older than 2 minutes: the game's own reload runs
    -- this once, and a count is asked for.
    start()
    cabinet = new_cabinet()
    last_shell = shell("railgunshell")
    gun = new_gun("Railgun", { last_shell })
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, last_shell, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    gun.loader.ContainedItems = {}
    op = operate()
    n, _, pt = crew(gun, op)
    eq("S3: with no count of the boxes yet nothing is injected", result_of(n, pt), "0false0")
    reads_then = sub_item_reads
    run_thinks(5)
    check("S3: ... and a count was asked for", sub_item_reads > reads_then)
    clock = clock + 0.3
    n, first_value, pt = crew(gun, op)
    eq("S3: ... once it is there the choice goes in", tostring(first_value) .. result_of(n, pt), "false1true1")
    round_end_hook()
    start()
    cabinet = new_cabinet()
    last_shell = shell("nuclearshell")
    gun = new_gun("Railgun", { last_shell })
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, last_shell, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    crew(gun, operate())
    run_thinks(5)
    clock = clock + 130.0
    gun.loader.ContainedItems = {}
    op = operate()
    n, _, pt = crew(gun, op)
    eq("S3: a count 130 s old is not used", result_of(n, pt), "0false0")
    reads_then = sub_item_reads
    run_thinks(5)
    check("S3: ... and a new one is asked for", sub_item_reads > reads_then)
    clock = clock + 0.3
    n, first_value, pt = crew(gun, op)
    eq("S3: ... then the choice goes in", tostring(first_value) .. result_of(n, pt), "false1true1")

    -- R7 / R4: if operate already has a sub-objective, do not start a fetch; once that sub-objective finishes and
    -- leaves only a foreign shell in the loader, the next check immediately fetches the pick.
    start()
    cabinet = new_cabinet()
    gun = new_gun("Railgun", {})
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    crew(gun, operate())
    run_thinks(5)
    clock = clock + 1.0
    op = operate()
    op.SubObjectives = { { Identifier = { Value = "contain item" } } }
    n, _, pt = crew(gun, op)
    eq("R7: with a sub-objective already in operate nothing is added", result_of(n, pt) .. #op.added_subs, "0false00")
    eq("R7: ... and no swap is started", select(2, TurretAmmoOrders.status_data()).pending[1], nil)
    local vanilla_shell = shell("railgunshell", gun.loader)
    load_into(gun, { vanilla_shell })
    items[#items + 1] = vanilla_shell
    op.SubObjectives = {}
    clock = clock + 0.3
    n, first_value, pt = crew(gun, op)
    eq("R4: once sub-objective clears with foreign shell in loader, pick is fetched at once",
        tostring(first_value) .. result_of(n, pt), "false1true1")
    eq("R4: ... storing removed shell if full", constructed_moves[1] and constructed_moves[1].StoreRemovedItems, true)
    eq("R4: ... allowing RemoveExistingWhenNecessary",
        constructed_moves[1] and constructed_moves[1].RemoveExistingWhenNecessary, true)

    -- R2/R4: if a usable pick shell lands in the loader after a cached mismatch decision, no duplicate fetch starts and
    -- the pick shell is reordered first instead.
    start()
    cabinet = new_cabinet()
    gun = new_gun("Railgun", {})
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    crew(gun, operate())
    run_thinks(5)
    clock = clock + 1.0
    op = operate()
    op.SubObjectives = { { Identifier = { Value = "contain item" } } }
    crew(gun, op)
    local foreign_first = shell("railgunshell", gun.loader)
    local arrived_pick = shell("nuclearshell", gun.loader)
    load_into(gun, { foreign_first, arrived_pick })
    items[#items + 1] = foreign_first
    items[#items + 1] = arrived_pick
    op.SubObjectives = {}
    clock = clock + 0.3
    n, _, pt = crew(gun, op)
    eq("R2/R4: pick arrived in slot 1 after cached decision: no fetch starts", result_of(n, pt), "0false0")
    eq("R2: ... and pick is swapped into slot 0", gun.container.Inventory.GetItemAt(0), arrived_pick)
    eq("R2: ... keeping foreign shell in slot 1", gun.container.Inventory.GetItemAt(1), foreign_first)

    -- A multi-slot loader that is not a railgun loader is left alone, empty or not.
    start()
    cabinet = new_cabinet()
    gun = new_gun("Railgun", {}, { loader_tags = { "turretammosource" } })
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, cabinet, nuke_a }
    got = run_cmd({ "set", "1", "nuclearshell" })
    check("R14: Set says that a multi-slot loader of another kind is not acted on",
        has_line(got, "set [1] Railgun -> nuclearshell (multi-slot loader: not acted on yet)"), table.concat(got, "|"))
    crew(gun, operate())
    run_thinks(5)
    clock = clock + 1.0
    n, _, pt = crew(gun, operate())
    eq("R14: an empty multi-slot loader without the railgun tag is left alone", result_of(n, pt), "0false0")
    local list_ok, list_data = TurretAmmoOrders.list_data()
    eq("R14: ... it is listed as a multi loader", list_ok and list_data.turrets[1].loader_mode, "multi")

    -- A railgun linked to two loaders (a community submarine): only the first loader is read.
    start()
    cabinet = new_cabinet()
    gun = new_gun("Railgun", {})
    local second_shell = shell("railgunshell")
    local second_loader = make_loader(
        new_id(), "Second Railgun Loader", "railgunloadersmall", RAIL_TAGS, 6, "railgunammo", r_sub, 10, 0,
        { second_shell }
    )
    second_shell.Container = second_loader
    gun.turret.linkedTo = { gun.loader, second_loader }
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, second_loader, second_shell, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    crew(gun, operate())
    run_thinks(5)
    clock = clock + 0.3
    n, first_value, pt = crew(gun, operate())
    eq("two loaders: read by first loader only", tostring(first_value) .. result_of(n, pt), "false1true1")
    eq("two loaders: ... into first loader", constructed_moves[1] and constructed_moves[1].targetContainer,
        gun.container)
    round_end_hook()

    -- R1/R4: a refill loader that already holds the pick in slot 0 starts no fetch (one shell per trip).
    start()
    cabinet = new_cabinet()
    local held_nuke = shell("nuclearshell")
    gun = new_gun("Railgun", { held_nuke })
    items = { gun.turret, gun.loader, held_nuke, cabinet, shell("nuclearshell", cabinet) }
    run_cmd({ "set", "1", "nuclearshell" })
    crew(gun, operate())
    run_thinks(5)
    clock = clock + 1.0
    n, _, pt = crew(gun, operate())
    eq("R4: a loader that holds the pick starts no second trip", result_of(n, pt), "0false0")
    list_ok, list_data = TurretAmmoOrders.list_data()
    eq("R4: ... it is listed as a refill loader", list_ok and list_data.turrets[1].loader_mode, "refill")
    eq("R4: ... with the shells it holds", list_ok and #list_data.turrets[1].contained, 1)

    -- Counts: shells inside any turret's loader, including another six-slot railgun loader, are neither spare nor
    -- candidates.
    start()
    cabinet = new_cabinet()
    local held_1, held_2 = shell("nuclearshell"), shell("nuclearshell")
    local gun_a = new_gun("Railgun A", {})
    local gun_b = new_gun("Railgun B", { held_1, held_2 })
    local in_cabinet = shell("nuclearshell", cabinet)
    items = { gun_a.turret, gun_a.loader, gun_b.turret, gun_b.loader, held_1, held_2, cabinet, in_cabinet }
    run_cmd({ "set", "1", "nuclearshell" })
    got = run_cmd({ "list" })
    eq("R9: spare shells do not count the ones in either loader", #got, 2)
    check("R9: ... first railgun", has_line(got, "[1] Railgun A | loader: Railgun A Loader (cap 6, mode: Fill)"
        .. " | loaded: empty | wanted: nuclearshell | aboard: nuclearshell x 1"),
        table.concat(got, "\n"))
    check("R9: ... second railgun", has_line(got, "[2] Railgun B | loader: Railgun B Loader (cap 6, mode: Fill)"
        .. " | loaded: nuclearshell x2 | wanted: none | aboard: nuclearshell x 1"),
        table.concat(got, "\n"))
    op = operate()
    crew(gun_a, op)
    run_thinks(5)
    clock = clock + 0.3
    n, first_value, pt = crew(gun_a, op)
    eq("R4: the empty loader gets the shell from the cabinet", tostring(first_value) .. result_of(n, pt), "false1true1")
    eq("R4: ... and not one of the shells in the other loader", constructed_moves[1] and constructed_moves[1].box,
        in_cabinet)
    in_cabinet.Container = nil
    round_end_hook()
    start()
    items = { gun_a.turret, gun_a.loader, gun_b.turret, gun_b.loader, held_1, held_2, cabinet }
    run_cmd({ "set", "1", "nuclearshell" })
    got = run_cmd({ "list" })
    check("R5: with only the other loader's shells left none is spare", has_line(got, "| aboard: none"),
        table.concat(got, "\n"))
    op = operate()
    crew(gun_a, op)
    run_thinks(5)
    clock = clock + 0.3
    n, _, pt = crew(gun_a, op)
    eq("R5: ... and no shell is sent", result_of(n, pt), "0false0")

    -- R8: Send to a refill loader fetches even while other shells are in it; after Send completes into a loader with
    -- room, R2 puts the new pick shell first; if the pick is already in the loader behind others, Send reorders and
    -- says so without sending a bot.
    start()
    cabinet = new_cabinet()
    last_shell = shell("railgunshell")
    gun = new_gun("Railgun", { last_shell })
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, last_shell, cabinet, nuke_a }
    run_cmd({ "mode", "1", "one" })
    run_cmd({ "set", "1", "nuclearshell" })
    got = run_cmd({ "send", "Bob", "Loader", "1" })
    check("R8: Send is accepted while loader holds other shells",
        has_line(got, "sent Bob Loader to [1] Railgun (nuclearshell)"), table.concat(got, "|"))
    eq("R8: ... with the box from the cabinet", constructed_moves[1] and constructed_moves[1].box, nuke_a)
    eq("R8: ... as a top-level objective of the bot", helper.AIController.ObjectiveManager.added[1],
        constructed_moves[1])
    eq("R4: ... RemoveExistingWhenNecessary true, RemoveExistingMax 1, StoreRemovedItems true",
        tostring(constructed_moves[1].RemoveExistingWhenNecessary) .. tostring(constructed_moves[1].RemoveExistingMax)
            .. tostring(constructed_moves[1].StoreRemovedItems), "true1true")
    -- Simulate Send putting nuke_a into slot 1 (room available, nothing removed from slot 0).
    load_into(gun, { last_shell, nuke_a })
    constructed_moves[1].IsCompleted = true
    clock = clock + 0.1
    run_thinks(1)
    check("R3/R8: Send completion settles immediately and logs completed", has_line(printed, "swap completed: Railgun"),
        table.concat(printed, "|"))
    eq("R3/R8: ... and R2 reorders the newly loaded pick into slot 0", gun.container.Inventory.GetItemAt(0), nuke_a)
    eq("R3/R8: ... keeping the other shell in slot 1", gun.container.Inventory.GetItemAt(1), last_shell)
    eq("R8: ... and no swap is pending", #select(2, TurretAmmoOrders.status_data()).pending, 0)
    -- Swap shells back so pick is behind again, then call Send: it reorders and says so without sending a bot.
    load_into(gun, { last_shell, nuke_a })
    got = run_cmd({ "send", "Bob", "Loader", "1" })
    check("R8: Send when pick is already behind another shell reorders and says so",
        has_line(got, "reordered [1] Railgun: nuclearshell is now the next shot"), table.concat(got, "|"))
    eq("R8: ... without building a MoveItem", #constructed_moves, 1)
    eq("R8: ... putting pick in slot 0", gun.container.Inventory.GetItemAt(0), nuke_a)
    eq("R8: ... keeping other shell in slot 1", gun.container.Inventory.GetItemAt(1), last_shell)
    -- Calling Send again when pick is already in slot 0 says already_loaded.
    got = run_cmd({ "send", "Bob", "Loader", "1" })
    check("R8: Send when pick is already first refuses with already_loaded",
        has_line(got, "already_loaded"), table.concat(got, "|"))
    eq("R8: ... still no second MoveItem", #constructed_moves, 1)

    -- R3: per-type click acts on every railgun the mod acts on, skips other multi-slot loaders, and reorders both
    -- newly set and already-set railgun loaders immediately.
    start()
    local rails = {
        new_gun("Railgun A", { shell("railgunshell"), shell("nuclearshell") }),
        new_gun("Railgun B", { shell("railgunshell"), shell("nuclearshell") }),
        new_gun("Railgun C", {}, { loader_tags = { "turretammosource" } }),
        new_gun("Railgun D", {}, { capacity = 1, loader_prefab = "railgunloadersinglevertical" }),
    }
    items = {}
    for _, one in ipairs(rails) do
        items[#items + 1] = one.turret
        items[#items + 1] = one.loader
        for _, held in ipairs(one.loader.ContainedItems) do
            items[#items + 1] = held
        end
    end
    run_cmd({ "set", "1", "nuclearshell" })
    crew(rails[1], operate())
    run_thinks(5)
    -- Put Railgun A's pick back behind another shell while it ALREADY has the pick, so toggle_type covers both
    -- already-set (Railgun A) and newly-set (Railgun B) refill loaders.
    local a_reg, a_nuke = rails[1].loader.ContainedItems[2], rails[1].loader.ContainedItems[1]
    load_into(rails[1], { a_reg, a_nuke })
    local b_nuke = rails[2].loader.ContainedItems[2]
    local ok_type, message_type = TurretAmmoOrders.toggle_type(rails[1].turret.ID, "nuclearshell")
    eq("R3: toggle_type sets the remaining acted-on railguns",
        tostring(ok_type) .. " " .. message_type, "true set 2 x Railgun A -> nuclearshell")
    eq("R3: toggle_type reordered already-set Railgun A", rails[1].container.Inventory.GetItemAt(0), a_nuke)
    eq("R3: toggle_type reordered newly-set Railgun B", rails[2].container.Inventory.GetItemAt(0), b_nuke)
    local wants = {}
    for i, one in ipairs(rails) do
        wants[i] = tostring(one.turret.HasTag("ammowant:nuclearshell"))
    end
    eq("R14: A, B (refill) and D (single-slot) have pick; C (other multi-slot) does not",
        table.concat(wants, ","), "true,true,false,true")
    ok_type, message_type = TurretAmmoOrders.toggle_type(rails[1].turret.ID, "nuclearshell")
    eq("R3: second toggle_type clears all three", tostring(ok_type) .. " " .. message_type,
        "true cleared 3 x Railgun A (was nuclearshell)")

    -- A gun whose shell count cannot be read is checked 4 times a second as before, and logs once.
    start()
    cabinet = new_cabinet()
    last_shell = shell("nuclearshell")
    gun = new_gun("Railgun", { last_shell }, { broken_count = true })
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, last_shell, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    crew(gun, operate())
    run_thinks(5)
    clock = clock + 1.0
    op = operate()
    n, _, pt = crew(gun, op)
    eq("R7: a count that cannot be read does not stop the check", result_of(n, pt), "0false0")
    check("R7: ... it is logged", has_line(printed, "error in shell count: "), table.concat(printed, "|"))
    gun.loader.ContainedItems = {}
    clock = clock + 0.05
    n, _, pt = crew(gun, op)
    eq("R7: ... the check just waits for its turn", result_of(n, pt), "0false0")
    clock = clock + 0.3
    n, first_value, pt = crew(gun, op)
    eq("R7: ... and the shell goes in then", tostring(first_value) .. result_of(n, pt), "false1true1")

    -- A count that is not a number is no count either.
    start()
    cabinet = new_cabinet()
    last_shell = shell("nuclearshell")
    gun = new_gun("Railgun", { last_shell }, { fake_count = "many" })
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, last_shell, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    crew(gun, operate())
    run_thinks(5)
    clock = clock + 1.0
    op = operate()
    n, _, pt = crew(gun, op)
    eq("R7: a count that is not a number does not stop the check", result_of(n, pt), "0false0")
    check("R7: ... it is logged as such", has_line(printed, "error in shell count: not a number"),
        table.concat(printed, "|"))
    gun.loader.ContainedItems = {}
    clock = clock + 0.3
    n, first_value, pt = crew(gun, op)
    eq("R7: ... and the shell goes in at the next check", tostring(first_value) .. result_of(n, pt), "false1true1")

    -- A loader that went away while it was watched ends in a check that finds no loader.
    start()
    cabinet = new_cabinet()
    last_shell = shell("nuclearshell")
    gun = new_gun("Railgun", { last_shell })
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, last_shell, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    crew(gun, operate())
    run_thinks(5)
    clock = clock + 1.0
    op = operate()
    crew(gun, op)
    gun.loader.Removed = true
    gun.turret.linkedTo = {}
    gun.loader.ContainedItems = {}
    clock = clock + 0.05
    n, _, pt = crew(gun, op)
    eq("R7: a loader that is gone is not an error and starts nothing", result_of(n, pt), "0false0")
    check("R7: ... and nothing is logged", not has_line(printed, "error"), table.concat(printed, "|"))
    round_end_hook()

    -- R7: the loader runs dry on a frame that is also a scheduled check (after firing its pick shell).
    start()
    cabinet = new_cabinet()
    local dry_a, dry_b = shell("nuclearshell"), shell("nuclearshell")
    gun = new_gun("Railgun", { dry_a, dry_b })
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, dry_a, dry_b, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    op = operate()
    crew(gun, op)
    run_thinks(5)
    clock = clock + 1.0
    crew(gun, op)
    clock = clock + 0.3
    n, _, pt = crew(gun, op)
    eq("R7: a scheduled check with pick left changes nothing", result_of(n, pt), "0false0")
    gun.loader.ContainedItems = {}
    clock = clock + 0.3
    n, first_value, pt = crew(gun, op)
    eq("R7: dry on the frame of a scheduled check: the choice goes in",
        tostring(first_value) .. result_of(n, pt), "false1true1")
    eq("R7: ... the shell of the choice", constructed_moves[1] and constructed_moves[1].box, nuke_a)
    round_end_hook()

    -- R7: the same when the gunner works the gun under another objective in the frame the loader runs dry.
    start()
    cabinet = new_cabinet()
    dry_a, dry_b = shell("nuclearshell"), shell("nuclearshell")
    gun = new_gun("Railgun", { dry_a, dry_b })
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, dry_a, dry_b, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    op = operate()
    crew(gun, op)
    run_thinks(5)
    clock = clock + 1.0
    crew(gun, op)
    gun.loader.ContainedItems = {}
    clock = clock + 0.05
    n, first_value, pt = crew(gun, operate())
    eq("R7: dry in the frame the gun gets another objective: the choice goes in",
        tostring(first_value) .. result_of(n, pt), "false1true1")
    round_end_hook()

    -- R4: full loader of 6 usable foreign shells fetches 1 pick shell with RemoveExistingWhenNecessary = true,
    -- RemoveExistingMax = 1, StoreRemovedItems = true. Full loader of 6 broken shells also fetches with
    -- StoreRemovedItems = true (a refill loader may fill up with usable shells while the bot is on its way).
    start()
    cabinet = new_cabinet()
    local six_usable = {}
    for i = 1, 6 do
        six_usable[i] = shell("railgunshell")
    end
    gun = new_gun("Railgun", six_usable)
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, cabinet, nuke_a }
    for _, one in ipairs(six_usable) do
        items[#items + 1] = one
    end
    run_cmd({ "set", "1", "nuclearshell" })
    op = operate()
    crew(gun, op)
    run_thinks(5)
    clock = clock + 0.3
    n, first_value, pt = crew(gun, op)
    eq("R4: full loader of 6 usable foreign shells fetches at once",
        tostring(first_value) .. result_of(n, pt), "false1true1")
    eq("R4: ... RemoveExistingWhenNecessary true, RemoveExistingMax 1, StoreRemovedItems true",
        tostring(constructed_moves[1].RemoveExistingWhenNecessary)
            .. tostring(constructed_moves[1].RemoveExistingMax)
            .. tostring(constructed_moves[1].StoreRemovedItems), "true1true")
    -- Simulate game removing exactly 1 shell from slot 0 and placing nuke_a in slot 0: 6 shells remain, 5 old + 1 pick.
    local remaining_after_full = { nuke_a, six_usable[2], six_usable[3], six_usable[4], six_usable[5], six_usable[6] }
    six_usable[1].Container = nil
    load_into(gun, remaining_after_full)
    constructed_moves[1].IsCompleted = true
    op.SubObjectives = {}
    clock = clock + 0.1
    crew(gun, op)
    eq("R4: full loader loses exactly one shell and holds 6", #gun.loader.ContainedItems, 6)
    eq("R4: ... with pick in slot 0", gun.container.Inventory.GetItemAt(0), nuke_a)
    round_end_hook()

    start()
    cabinet = new_cabinet()
    local broken = {}
    for i = 1, 6 do
        broken[i] = shell("railgunshell", nil, 0)
    end
    gun = new_gun("Railgun", broken)
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, cabinet, nuke_a }
    for _, one in ipairs(broken) do
        items[#items + 1] = one
    end
    run_cmd({ "set", "1", "nuclearshell" })
    op = operate()
    crew(gun, op)
    run_thinks(5)
    clock = clock + 0.3
    n, first_value, pt = crew(gun, op)
    eq("R4: full loader of 6 broken shells fetches pick", tostring(first_value) .. result_of(n, pt), "false1true1")
    eq("R4: ... RemoveExistingWhenNecessary true, RemoveExistingMax 1, StoreRemovedItems true",
        tostring(constructed_moves[1].RemoveExistingWhenNecessary)
            .. tostring(constructed_moves[1].RemoveExistingMax)
            .. tostring(constructed_moves[1].StoreRemovedItems), "true1true")
    round_end_hook()

    -- R6: a foreign shell put into the loader while a fetch is pending does NOT call the bot off; only a usable pick
    -- shell ends the fetch early (externally_satisfied), and R2 reorders it first.
    start()
    cabinet = new_cabinet()
    gun = new_gun("Railgun", {})
    nuke_a = shell("nuclearshell", cabinet)
    local nuke_b_ext = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, cabinet, nuke_a, nuke_b_ext }
    run_cmd({ "set", "1", "nuclearshell" })
    op = operate()
    crew(gun, op)
    run_thinks(5)
    clock = clock + 0.3
    n, first_value, pt = crew(gun, op)
    eq("R6: bot is sent to empty loader", tostring(first_value) .. result_of(n, pt), "false1true1")
    local sent_move = constructed_moves[1]
    local other_shell = shell("railgunshell", gun.loader)
    load_into(gun, { other_shell })
    items[#items + 1] = other_shell
    clock = clock + 2.0
    run_thinks(1)
    check("R6: a foreign shell put in meanwhile does NOT call the bot off",
        not has_line(printed, "swap abandoned"), table.concat(printed, "|"))
    eq("R6: ... the bot's move is still active", sent_move.Abandon, false)
    eq("R6: ... swap stays pending", #select(2, TurretAmmoOrders.status_data()).pending, 1)
    -- Now a usable pick shell arrives in slot 1 (behind the foreign shell): ends as externally_satisfied and reorders.
    load_into(gun, { other_shell, nuke_b_ext })
    clock = clock + 2.0
    run_thinks(1)
    check("R6: a usable pick shell ends the fetch early (loader already satisfied)",
        has_line(printed, "swap abandoned (loader already satisfied): Railgun"), table.concat(printed, "|"))
    eq("R6: ... move is abandoned with no back-off", sent_move.Abandon, true)
    check("R6: ... no back-off", not has_line(printed, "back-off"), table.concat(printed, "|"))
    eq("R3/R6: ... and the arrived pick shell is reordered into slot 0",
        gun.container.Inventory.GetItemAt(0), nuke_b_ext)
    eq("R3/R6: ... keeping the foreign shell in slot 1", gun.container.Inventory.GetItemAt(1), other_shell)
    round_end_hook()

    -- Carry over swap under a new order for the same gun keeps RemoveExistingWhenNecessary = true.
    start()
    cabinet = new_cabinet()
    gun = new_gun("Railgun", {})
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    op = operate()
    crew(gun, op)
    run_thinks(5)
    clock = clock + 0.3
    crew(gun, op)
    local first_move = constructed_moves[1]
    local op_new = operate()
    op_new.Component = gun.comp
    rawset(bot.AIController.ObjectiveManager, "CurrentObjective", op_new)
    op.SubObjectives = {}
    clock = clock + 2.0
    run_thinks(1)
    check("carry over: swap goes on under new order", has_line(printed, "swap goes on under a new order: Railgun"),
        table.concat(printed, "|"))
    eq("carry over: same shell", constructed_moves[2] and constructed_moves[2].box, first_move and first_move.box)
    eq("carry over: RemoveExistingWhenNecessary true",
        constructed_moves[2] and constructed_moves[2].RemoveExistingWhenNecessary, true)
    eq("carry over: a shell pushed out later is stored",
        constructed_moves[2] and constructed_moves[2].StoreRemovedItems, true)
    rawset(bot.AIController.ObjectiveManager, "CurrentObjective", nil)
    round_end_hook()

    -- Carry over still releases when the loader changes type (single <-> refill <-> multi) or to another railgun
    -- loader.
    local SIDE_RAIL = { prefab = "railgunloadersmall", capacity = 6, tags = RAIL_TAGS, holds = true }
    local SIDE_MULTI = { prefab = "modloader", capacity = 3, tags = { "turretammosource" } }
    for _, case in ipairs({
        { label = "a single-slot loader first, then a railgun loader", single_first = true },
        { label = "a single-slot loader first, then a railgun loader, in the gunner's call", single_first = true,
            via_hook = true },
        { label = "a railgun loader first, then a single-slot loader", single_first = false },
        {
            label = "a single-slot loader first, then a loader the mod leaves alone", single_first = true,
            other = { capacity = 3, loader_tags = { "turretammosource" } },
        },
        { label = "a railgun loader first, then a loader the mod leaves alone", single_first = false,
            side = SIDE_MULTI },
        { label = "a railgun loader first, then another railgun loader that holds a shell", single_first = false,
            side = SIDE_RAIL },
    }) do
        start()
        cabinet = new_cabinet()
        local held_shell = shell("railgunshell")
        local side = case.side or { prefab = "pulselaserloader", capacity = 1, tags = { "turretammosource" } }
        local side_shell = shell("railgunshell")
        gun = new_gun("Railgun", case.single_first and { held_shell } or {}, case.other)
        local side_loader, side_container = make_loader(
            new_id(), "Side Loader", side.prefab, side.tags, side.capacity, "railgunammo", r_sub, 10, 0,
            side.holds and { side_shell } or {}
        )
        local first_loader, next_loader = side_loader, gun.loader
        if not case.single_first then
            first_loader, next_loader = gun.loader, side_loader
        end
        gun.turret.linkedTo = { first_loader, next_loader }
        nuke_a = shell("nuclearshell", cabinet)
        items = { gun.turret, gun.loader, side_loader, cabinet, nuke_a }
        if case.single_first then
            items[#items + 1] = held_shell
        end
        if side.holds then
            items[#items + 1] = side_shell
        end
        run_cmd({ "set", "1", "nuclearshell" })
        op = operate()
        crew(gun, op)
        run_thinks(5)
        clock = clock + 0.3
        n, first_value, pt = crew(gun, op)
        eq("loader switch: " .. case.label .. ": bot sent to first loader",
            tostring(first_value) .. result_of(n, pt), "false1true1")
        eq("loader switch: ... into that loader", constructed_moves[1] and constructed_moves[1].targetContainer,
            case.single_first and side_container or gun.container)
        first_move = constructed_moves[1]
        bot.AIController.IgnoredItems = { first_loader }
        op_new = operate()
        op_new.Component = gun.comp
        if case.via_hook then
            clock = clock + 0.3
            crew(gun, op_new)
        else
            rawset(bot.AIController.ObjectiveManager, "CurrentObjective", op_new)
            op.SubObjectives = {}
            clock = clock + 2.0
            run_thinks(1)
        end
        check("loader switch: ... new order releases swap (loader changed)",
            has_line(printed, "swap abandoned (new order, loader changed): Railgun"), table.concat(printed, "|"))
        eq("loader switch: ... first move abandoned", first_move and first_move.Abandon, true)
        -- If triggered via_hook, after releasing the old swap, crew() continues and may start a new move for the
        -- new loader (if it is an acted-on loader without the pick).
        if not case.via_hook then
            eq("loader switch: ... no second move built in poll", #constructed_moves, 1)
            eq("loader switch: ... nothing pending", #select(2, TurretAmmoOrders.status_data()).pending, 0)
        end
        check("loader switch: ... no back-off", not has_line(printed, "back-off"), table.concat(printed, "|"))
        bot.AIController.IgnoredItems = {}
        rawset(bot.AIController.ObjectiveManager, "CurrentObjective", nil)
        round_end_hook()
    end

    do
        -- Two single-slot loaders carry over as before.
        start()
        cabinet = new_cabinet()
        gun = new_gun("Railgun", {}, { capacity = 1, loader_tags = { "turretammosource" } })
        local side_loader = make_loader(
            new_id(), "Side Loader", "pulselaserloader", { "turretammosource" }, 1, "railgunammo", r_sub, 10, 0, {}
        )
        gun.turret.linkedTo = { side_loader, gun.loader }
        nuke_a = shell("nuclearshell", cabinet)
        items = { gun.turret, gun.loader, side_loader, cabinet, nuke_a }
        run_cmd({ "set", "1", "nuclearshell" })
        op = operate()
        crew(gun, op)
        run_thinks(5)
        clock = clock + 0.3
        n, first_value, pt = crew(gun, op)
        eq("R14: two single-slot loaders: bot sent to first", tostring(first_value) .. result_of(n, pt),
            "false1true1")
        bot.AIController.IgnoredItems = { side_loader }
        op_new = operate()
        op_new.Component = gun.comp
        rawset(bot.AIController.ObjectiveManager, "CurrentObjective", op_new)
        op.SubObjectives = {}
        clock = clock + 2.0
        run_thinks(1)
        check("R14: ... new order carries swap over to other single-slot loader",
            has_line(printed, "swap goes on under a new order: Railgun"), table.concat(printed, "|"))
        eq("R14: ... with a new move into it", constructed_moves[2] and constructed_moves[2].targetContainer,
            gun.container)
        load_into(gun, { nuke_a })
        clock = clock + 2.0
        run_thinks(1)
        check("R14: ... poll watches that loader",
            has_line(printed, "swap abandoned (loader already satisfied): Railgun"), table.concat(printed, "|"))
        bot.AIController.IgnoredItems = {}
        rawset(bot.AIController.ObjectiveManager, "CurrentObjective", nil)
        round_end_hook()
    end

    -- R7: the shell count stops being readable while the loader is watched: watch ends, next check looks at loader.
    start()
    cabinet = new_cabinet()
    last_shell = shell("nuclearshell")
    local count_options = {}
    gun = new_gun("Railgun", { last_shell }, count_options)
    nuke_a = shell("nuclearshell", cabinet)
    items = { gun.turret, gun.loader, last_shell, cabinet, nuke_a }
    run_cmd({ "set", "1", "nuclearshell" })
    op = operate()
    crew(gun, op)
    run_thinks(5)
    clock = clock + 1.0
    crew(gun, op)
    count_options.broken_count = true
    gun.loader.ContainedItems = {}
    clock = clock + 0.05
    n, _, pt = crew(gun, op)
    eq("R7: a count that stops being readable between two checks is not an error", result_of(n, pt), "0false0")
    check("R7: ... it is logged", has_line(printed, "error in shell count: "), table.concat(printed, "|"))
    clock = clock + 0.3
    n, first_value, pt = crew(gun, op)
    eq("R7: ... and the next check looks at the loader itself", tostring(first_value) .. result_of(n, pt),
        "false1true1")
    round_end_hook()

    -- S3: a count of the boxes aboard that is 15 s old or more is used, and a new one is asked for.
    for _, age in ipairs({ 10.0, 20.0 }) do
        start()
        cabinet = new_cabinet()
        gun = new_gun("Railgun", {})
        items = { gun.turret, gun.loader, cabinet }
        run_cmd({ "set", "1", "nuclearshell" })
        op = operate()
        crew(gun, op)
        run_thinks(5)
        clock = clock + age
        crew(gun, op)
        reads_then = sub_item_reads
        run_thinks(5)
        eq("S3: a count " .. age .. " s old: a new one is asked for only from 15 s", sub_item_reads > reads_then,
            age > 15.0)
        round_end_hook()
    end

    do
        -- R6: a broken shell put in while pending does not call the bot off.
        start()
        cabinet = new_cabinet()
        gun = new_gun("Railgun", {})
        nuke_a = shell("nuclearshell", cabinet)
        items = { gun.turret, gun.loader, cabinet, nuke_a }
        run_cmd({ "set", "1", "nuclearshell" })
        op = operate()
        crew(gun, op)
        run_thinks(5)
        clock = clock + 0.3
        n, first_value, pt = crew(gun, op)
        eq("R6: bot sent to empty loader (broken shell case)",
            tostring(first_value) .. result_of(n, pt), "false1true1")
        local broken_one = shell("railgunshell", gun.loader, 0)
        load_into(gun, { broken_one })
        items[#items + 1] = broken_one
        clock = clock + 2.0
        run_thinks(1)
        check("R6: ... a broken shell that got in meanwhile does not call the bot off",
            not has_line(printed, "swap abandoned"), table.concat(printed, "|"))
        eq("R6: ... the swap goes on", #select(2, TurretAmmoOrders.status_data()).pending, 1)
        round_end_hook()
    end

    do
        -- R3/R4/R7: settle-in-next-call when fetch completes into a loader with room (other shell in slot 0, pick
        -- lands in slot 1): R2 puts pick in slot 0 BEFORE the gun can fire, and the loader is watched again so when
        -- empty the next pick goes in in the dry frame.
        start()
        cabinet = new_cabinet()
        local existing_reg = shell("railgunshell")
        gun = new_gun("Railgun", { existing_reg })
        nuke_a = shell("nuclearshell", cabinet)
        local nuke_b = shell("nuclearshell", cabinet)
        items = { gun.turret, gun.loader, existing_reg, cabinet, nuke_a, nuke_b }
        run_cmd({ "set", "1", "nuclearshell" })
        op = operate()
        crew(gun, op)
        run_thinks(5)
        clock = clock + 0.3
        n, first_value, pt = crew(gun, op)
        eq("R3/R4: bot sent to loader with room holding foreign shell", tostring(first_value) .. result_of(n, pt),
            "false1true1")
        local done_move = constructed_moves[1]
        done_move.IsCompleted = true
        -- Room available: existing_reg stays in slot 0, newly loaded pick lands in slot 1.
        load_into(gun, { existing_reg, done_move.box })
        op.SubObjectives = {}
        clock = clock + 0.1
        n, _, pt = crew(gun, op)
        eq("R3: first call after move settles swap and lets gun fire", result_of(n, pt), "0false1")
        check("R3: ... logs swap completed in that call", has_line(printed, "swap completed: Railgun"),
            table.concat(printed, "|"))
        eq("R3: ... R2 reordered newly loaded pick into slot 0 before gun can fire",
            gun.container.Inventory.GetItemAt(0), done_move.box)
        eq("R4: ... loader with room lost no shell (existing_reg stays in slot 1)",
            gun.container.Inventory.GetItemAt(1), existing_reg)
        eq("R4: ... total shells in loader is 2", #gun.loader.ContainedItems, 2)
        eq("R3: ... nothing is pending", #select(2, TurretAmmoOrders.status_data()).pending, 0)
        count_reads = 0
        clock = clock + 0.05
        crew(gun, op)
        eq("R7: ... and loader is watched from then on", count_reads, 1)
        gun.loader.ContainedItems = {}
        clock = clock + 0.05
        n, first_value, pt = crew(gun, op)
        eq("R7: when loader runs dry, next pick goes in in that exact frame",
            tostring(first_value) .. result_of(n, pt), "false1true2")
        check("R7: ... with the other shell",
            constructed_moves[2] ~= nil and constructed_moves[2].box ~= done_move.box, "second move: "
            .. tostring(constructed_moves[2] and constructed_moves[2].box))
        round_end_hook()
    end

    do
        -- Abandoned refill move is settled in the gun's next call, triggers back-off and box exclusion.
        start()
        cabinet = new_cabinet()
        gun = new_gun("Railgun", {})
        nuke_a = shell("nuclearshell", cabinet)
        items = { gun.turret, gun.loader, cabinet, nuke_a }
        run_cmd({ "set", "1", "nuclearshell" })
        op = operate()
        crew(gun, op)
        run_thinks(5)
        clock = clock + 0.3
        n, first_value, pt = crew(gun, op)
        eq("R3: bot sent to empty loader (abandoned move)", tostring(first_value) .. result_of(n, pt), "false1true1")
        constructed_moves[1].Abandon = true
        op.SubObjectives = {}
        clock = clock + 0.05
        n, _, pt = crew(gun, op)
        eq("R3: first call after abandoned move sends nothing", result_of(n, pt), "0false1")
        check("R3: ... settles swap in that call",
            has_line(printed, "swap abandoned (objective abandoned): Railgun"), table.concat(printed, "|"))
        check("R3: ... with a back-off", has_line(printed, "back-off: Railgun"), table.concat(printed, "|"))
        clock = clock + 0.3
        n, _, pt = crew(gun, op)
        eq("R3: ... and no second shell is sent while back-off lasts", result_of(n, pt), "0false1")
        round_end_hook()
    end

    -- R3/R7: swap settled outside the gun's own call (poll or status, completed or externally satisfied) still arms
    -- recheck so the gun's next call watches the loader again.
    for _, how in ipairs({ "poll: completed", "status: completed", "poll: externally_satisfied" }) do
        start()
        cabinet = new_cabinet()
        gun = new_gun("Railgun", {})
        nuke_a = shell("nuclearshell", cabinet)
        local nuke_b = shell("nuclearshell", cabinet)
        items = { gun.turret, gun.loader, cabinet, nuke_a, nuke_b }
        run_cmd({ "set", "1", "nuclearshell" })
        op = operate()
        crew(gun, op)
        run_thinks(5)
        clock = clock + 0.3
        n, first_value, pt = crew(gun, op)
        eq("R3 (" .. how .. "): bot sent to empty loader", tostring(first_value) .. result_of(n, pt), "false1true1")
        local sent = constructed_moves[1]
        op.SubObjectives = {}
        clock = clock + 0.05
        if how == "poll: externally_satisfied" then
            load_into(gun, { nuke_b })
        else
            sent.IsCompleted = true
            load_into(gun, { sent.box })
        end
        if how == "status: completed" then
            TurretAmmoOrders.status_data()
        else
            run_thinks(1)
        end
        eq("R3 (" .. how .. "): swap settled outside gun's call",
            #select(2, TurretAmmoOrders.status_data()).pending, 0)
        count_reads = 0
        clock = clock + 0.05
        n, _, pt = crew(gun, op)
        eq("R3 (" .. how .. "): gun's next call leaves game reload alone", result_of(n, pt), "0false1")
        eq("R7 (" .. how .. "): ... watches loader from then on", count_reads, 1)
        gun.loader.ContainedItems = {}
        clock = clock + 0.05
        n, first_value, pt = crew(gun, op)
        eq("R7 (" .. how .. "): shell fired: choice goes in again in that frame",
            tostring(first_value) .. result_of(n, pt), "false1true2")
        round_end_hook()
    end

    do
        -- E3: single-slot swap settled by poll arms recheck so the gun's next call watches the loader
        -- and catches it running dry in that exact frame.
        start()
        cabinet = new_cabinet()
        gun = new_gun("Railgun", {}, { capacity = 1, loader_prefab = "railgunloadersinglevertical" })
        nuke_a = shell("nuclearshell", cabinet)
        local nuke_b = shell("nuclearshell", cabinet)
        nuke_a.Condition = 60
        nuke_b.Condition = 80
        items = { gun.turret, gun.loader, cabinet, nuke_a, nuke_b }
        run_cmd({ "set", "1", "nuclearshell" })
        op = operate()
        crew(gun, op)
        run_thinks(5)
        clock = clock + 0.3
        n, first_value, pt = crew(gun, op)
        eq("E3: bot sent to empty single-slot loader", tostring(first_value) .. result_of(n, pt), "false1true1")
        local single_move = constructed_moves[1]
        single_move.IsCompleted = true
        load_into(gun, { single_move.box })
        op.SubObjectives = {}
        clock = clock + 0.05
        run_thinks(1)
        check("E3: ... poll settles single-slot swap immediately",
            has_line(printed, "swap completed: Railgun"), table.concat(printed, "|"))
        count_reads = 0
        clock = clock + 0.05
        crew(gun, op)
        eq("E3: ... gun's next call rechecks and watches the single-slot loader", count_reads, 1)
        -- Emptying the single-slot box triggers the mod's fetch in that exact frame before vanilla reloads!
        single_move.box.Condition = 0
        clock = clock + 0.05
        n, first_value, pt = crew(gun, op)
        eq("E3: single-slot box runs dry -> next box fetched in that frame",
            tostring(first_value) .. result_of(n, pt), "false1true2")
        eq("E3: ... fetches remaining spare", constructed_moves[2] and constructed_moves[2].box, nuke_b)
        round_end_hook()
    end

    -- S3: while a refill loader holds the pick, the count of boxes aboard is renewed once 15 s old.
    for _, age in ipairs({ 10.0, 20.0 }) do
        start()
        cabinet = new_cabinet()
        last_shell = shell("nuclearshell")
        gun = new_gun("Railgun", { last_shell })
        items = { gun.turret, gun.loader, last_shell, cabinet }
        run_cmd({ "set", "1", "nuclearshell" })
        op = operate()
        crew(gun, op)
        run_thinks(5)
        clock = clock + age
        crew(gun, op)
        reads_then = sub_item_reads
        run_thinks(5)
        eq("S3: a loader holding pick: count " .. age .. " s old is renewed only from 15 s",
            sub_item_reads > reads_then, age > 15.0)
        round_end_hook()
    end
end)()

-- Part 11: Next-shot reorder (R1-R5, R8, R10) and Load Items steering (R11-R13) ------------------------------
-- Test-label key for Part 11:
--   R1: next shot (lowest occupied slot) is the chosen ammo on a refill loader.
--   R2: in-loader slot swap via Inventory.TryPutItem, verified by re-reading slots, 5 s wait on failure.
--   R3: reorder triggers (set, gunner check including pending/back-off, think pass, round-start scan, swap settle).
--   R4/R5: immediate fetch when pick absent (RemoveExistingMax = 1, StoreRemovedItems = true); vanilla when no spare.
--   R8/R10: Send reorder / status rules and multi-slot out-of-ammo callout.
--   R11-R13: AIObjectiveLoadItem.IsValidContainable steering, caching/direct fallback, and optional error safety.
;(function()
    local sub = { ID = 11000 }
    local items = {}
    local sub_reads = 0
    sub.GetItems = function()
        sub_reads = sub_reads + 1
        return items
    end
    local RAIL_TAGS = { "railgunequipment", "railgunammosource", "turretammosource", "railgunammoloader" }
    local COIL_TAGS = { "coilgunequipment", "coilgunammosource", "turretammosource", "coilgunammoloader" }
    local seq = 11100
    local function nid()
        seq = seq + 1
        return seq
    end

    local r_gunner = make_bot("Gina Gunner", true, true)
    local helper = make_bot("Hank Helper", true, true)
    local enemy = make_bot("Enemy Bot", true, false)
    local spoken = {}
    r_gunner.Speak = function(_, text)
        spoken[#spoken + 1] = tostring(text)
    end

    local crew_cb, load_cb, think_cb, round_end_cb
    local function start(stub_opts)
        local opts = {
            client = true,
            is_multiplayer = false,
            main_sub = sub,
            characters = { r_gunner, helper, enemy },
        }
        for k, v in pairs(stub_opts or {}) do
            opts[k] = v
        end
        setup_stubs(opts)
        load_autorun()
        crew_cb = patches["turretammo.crewaioperate.before"] and patches["turretammo.crewaioperate.before"].callback
        load_cb = patches["turretammo.loaditem.isvalidcontainable.after"]
            and patches["turretammo.loaditem.isvalidcontainable.after"].callback
        think_cb = hook_adds["think/turretammo.think"]
        round_end_cb = hook_adds["roundEnd/turretammo.roundend"]
        printed = {}
        spoken = {}
        sub_reads = 0
        items = {}
        clock = 2000.0
        for _, b in ipairs({ r_gunner, helper, enemy }) do
            b.AIController.ObjectiveManager.Objectives = {}
            for i = #b.AIController.ObjectiveManager.added, 1, -1 do
                b.AIController.ObjectiveManager.added[i] = nil
            end
        end
    end

    local function make_shell(pid, container, cond)
        return make_ammo_box(nid(), pid, cond ~= nil and cond or 100, sub, 20, 0, { container = container })
    end
    local function make_cab()
        return make_item({
            id = nid(), name = "Cabinet", prefab_id = "steelcabinet", tags = { "cabinet" },
            submarine = sub, x = 40, y = 0,
        })
    end
    local function make_railgun(name, shells, cap, prefab_id, tags)
        local loader, container = make_loader(
            nid(), name .. " Loader", prefab_id or "railgunloadersmall", tags or RAIL_TAGS,
            cap or 6, "railgunammo", sub, 10, 0, shells or {}
        )
        local turret, comp = make_turret(
            nid(), name, "railgun", { "turret", "slowturret", "largeturret" }, sub, { loader }
        )
        loader.linkedTo = { turret }
        return { turret = turret, comp = comp, loader = loader, container = container }
    end
    local function make_coilgun(name, boxes)
        local loader, container = make_loader(
            nid(), name .. " Loader", "coilgunloader", COIL_TAGS, 1, "coilgunammo", sub, 10, 0, boxes or {}
        )
        local turret, comp = make_turret(
            nid(), name, "coilgun", { "turret", "smallturret" }, sub, { loader }
        )
        loader.linkedTo = { turret }
        return { turret = turret, comp = comp, loader = loader, container = container }
    end
    local function do_crew(gun, op, who)
        local pt = { character = who or r_gunner, objective = op, PreventExecution = false }
        print = function(line) printed[#printed + 1] = tostring(line) end
        local n = select("#", crew_cb(gun.comp, pt))
        print = real_print
        return n, pt
    end
    local function do_think(times)
        print = function(line) printed[#printed + 1] = tostring(line) end
        for _ = 1, (times or 1) do
            think_cb()
        end
        print = real_print
    end

    -- 1. R2: pick behind others is reordered into slot 0 and all shells remain (both 6-slot and legacy 5-slot),
    -- including sparse slots (slot 0 empty -> lowest occupied slot is slot 1), and no reorder when already first.
    for _, spec in ipairs({
        { label = "6-slot railgunloadersmall", prefab = "railgunloadersmall", cap = 6 },
        { label = "5-slot legacy railgunloader", prefab = "railgunloader", cap = 5 },
    }) do
        start()
        local r1, r2, nk = make_shell("railgunshell"), make_shell("railgunshell"), make_shell("nuclearshell")
        local gun = make_railgun("Railgun", { r1, r2, nk }, spec.cap, spec.prefab)
        items = { gun.turret, gun.loader, r1, r2, nk }
        local put_calls = 0
        local real_put = gun.container.Inventory.TryPutItem
        gun.container.Inventory.TryPutItem = function(item, slot, allow_swap, allow_comb, user)
            put_calls = put_calls + 1
            eq("R2 (" .. spec.label .. "): TryPutItem allowSwapping true, allowCombine false",
                tostring(allow_swap) .. tostring(allow_comb), "truefalse")
            return real_put(item, slot, allow_swap, allow_comb, user)
        end
        run_cmd({ "set", "1", "nuclearshell" })
        eq("R2/R3 (" .. spec.label .. "): set reorders pick into slot 0", gun.container.Inventory.GetItemAt(0), nk)
        eq("R2 (" .. spec.label .. "): occupant moved to pick's old slot (slot 2)",
            gun.container.Inventory.GetItemAt(2), r1)
        eq("R2 (" .. spec.label .. "): middle shell untouched (slot 1)", gun.container.Inventory.GetItemAt(1), r2)
        eq("R2 (" .. spec.label .. "): all 3 shells remain", #gun.loader.ContainedItems, 3)
        eq("R2 (" .. spec.label .. "): TryPutItem called once", put_calls, 1)
        eq("R2 (" .. spec.label .. "): no bot trip", #constructed_moves, 0)
        -- Already first: calling gunner check or think does NOT call TryPutItem again.
        local op = make_operate_objective(r_gunner)
        do_crew(gun, op)
        clock = clock + 2.0
        do_think(1)
        eq("R2 (" .. spec.label .. "): no reorder when already first", put_calls, 1)

        -- Sparse slots: slot 0 empty, slot 1 railgunshell, slot 3 nuclearshell -> swaps into lowest occupied slot (1).
        gun.container.Inventory.set_slots({ [1] = r1, [3] = nk })
        put_calls = 0
        clock = clock + 1.0
        do_crew(gun, op)
        eq("R2 (" .. spec.label .. "): sparse slots swaps into lowest occupied slot (1)",
            gun.container.Inventory.GetItemAt(1), nk)
        eq("R2 (" .. spec.label .. "): occupant moved to slot 3", gun.container.Inventory.GetItemAt(3), r1)
        eq("R2 (" .. spec.label .. "): slot 0 stays empty", gun.container.Inventory.GetItemAt(0), nil)
        eq("R2 (" .. spec.label .. "): count stays 2", #gun.loader.ContainedItems, 2)
        round_end_cb()
    end

    -- 2. R1/R2/R4: broken shell in the first slot.
    start()
    local brk_foreign = make_shell("railgunshell", nil, 0)
    local usable_pick = make_shell("nuclearshell", nil, 100)
    local gun_brk = make_railgun("Railgun", { brk_foreign, usable_pick })
    items = { gun_brk.turret, gun_brk.loader, brk_foreign, usable_pick }
    run_cmd({ "set", "1", "nuclearshell" })
    eq("R2: broken foreign shell in slot 0 swapped with usable pick in slot 1",
        gun_brk.container.Inventory.GetItemAt(0), usable_pick)
    eq("R2: broken shell kept in slot 1", gun_brk.container.Inventory.GetItemAt(1), brk_foreign)
    eq("R2: no bot trip when usable pick was behind broken shell", #constructed_moves, 0)

    local brk_pick = make_shell("nuclearshell", nil, 0)
    gun_brk.container.Inventory.set_slots({ [0] = brk_pick, [1] = usable_pick })
    clock = clock + 1.0
    do_crew(gun_brk, make_operate_objective(r_gunner))
    eq("R2: broken pick in slot 0 swapped with usable pick in slot 1",
        gun_brk.container.Inventory.GetItemAt(0), usable_pick)
    eq("R2: broken pick kept in slot 1", gun_brk.container.Inventory.GetItemAt(1), brk_pick)

    -- Broken pick in slot 0 and NO usable pick in loader -> fetches spare usable pick!
    local cab_brk = make_cab()
    local spare_nuke = make_shell("nuclearshell", cab_brk)
    gun_brk.container.Inventory.set_slots({ [0] = brk_pick })
    items = { gun_brk.turret, gun_brk.loader, brk_pick, cab_brk, spare_nuke }
    local op_brk = make_operate_objective(r_gunner)
    clock = clock + 1.0
    do_crew(gun_brk, op_brk)
    do_think(5)
    clock = clock + 0.3
    local n_brk, pt_brk = do_crew(gun_brk, op_brk)
    eq("R1/R4: broken pick in slot 0 with no usable pick in loader triggers fetch",
        tostring(n_brk) .. tostring(pt_brk.PreventExecution) .. tostring(#constructed_moves), "1true1")
    eq("R4: ... StoreRemovedItems true even over a broken shell", constructed_moves[1].StoreRemovedItems, true)
    round_end_cb()

    -- 3. R2: reorder failures (false return, thrown error, true return that put shell inside occupant / dropped
    -- item / left occupant first) + 5 s wait + rate-limited log + round NEVER disabled!
    local fail_modes = { "return_false", "throw", "true_inside_occupant", "true_no_move", "true_dropped_one" }
    for _, fail_mode in ipairs(fail_modes) do
        start()
        local f1, f2 = make_shell("railgunshell"), make_shell("nuclearshell")
        local gun_f = make_railgun("Railgun", { f1, f2 })
        items = { gun_f.turret, gun_f.loader, f1, f2 }
        local attempts = 0
        local should_fail = true
        local real_put = gun_f.container.Inventory.TryPutItem
        gun_f.container.Inventory.TryPutItem = function(item, slot, allow_swap, allow_comb, user)
            attempts = attempts + 1
            if not should_fail then
                return real_put(item, slot, allow_swap, allow_comb, user)
            end
            if fail_mode == "return_false" then
                return false
            elseif fail_mode == "throw" then
                error("swap boom")
            elseif fail_mode == "true_inside_occupant" then
                -- Simulates TryPutItem putting f2 inside f1's container: count drops from 2 to 1, f1 still in slot 0!
                gun_f.container.Inventory.set_slots({ [0] = f1 })
                return true
            elseif fail_mode == "true_no_move" then
                return true
            elseif fail_mode == "true_dropped_one" then
                -- Simulates f2 ending up in slot 0 while f1 disappeared: count dropped from 2 to 1!
                gun_f.container.Inventory.set_slots({ [0] = f2 })
                return true
            end
        end
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        TurretAmmoOrders.set(1, "nuclearshell")
        print = real_print
        eq("R2 (" .. fail_mode .. "): first attempt ran", attempts, 1)
        check("R2 (" .. fail_mode .. "): logged rate-limited error",
            has_line(printed, "could not reorder Railgun Loader:"), table.concat(printed, "|"))
        if fail_mode == "true_inside_occupant" or fail_mode == "true_dropped_one" then
            check("F12 (" .. fail_mode .. "): reorder error names item counts before and after",
                has_line(printed, "item count changed (2 -> 1)"), table.concat(printed, "|"))
        elseif fail_mode == "return_false" or fail_mode == "true_no_move" then
            check("F12 (" .. fail_mode .. "): unchanged count logs did not move to first slot",
                has_line(printed, "shell did not move to first slot"), table.concat(printed, "|"))
        end
        eq("R2 (" .. fail_mode .. "): round NOT disabled", select(2, TurretAmmoOrders.status_data()).mode, "active")

        -- Restore both shells if the simulated failure removed one, and verify 5 s wait suppresses retries.
        gun_f.container.Inventory.set_slots({ [0] = f1, [1] = f2 })
        clock = clock + 2.0
        do_think(1)
        clock = clock + 2.9
        do_think(1)
        eq("R2 (" .. fail_mode .. "): waits at least 5 s before retrying", attempts, 1)
        should_fail = false
        clock = clock + 1.1 -- now +6.0 s since failure and > 1.0 s since last think reorder pass
        do_think(1)
        eq("R2 (" .. fail_mode .. "): retries after 5 s", attempts, 2)
        eq("R2 (" .. fail_mode .. "): succeeds once TryPutItem works", gun_f.container.Inventory.GetItemAt(0), f2)
        eq("R2 (" .. fail_mode .. "): round still active", select(2, TurretAmmoOrders.status_data()).mode, "active")
        round_end_cb()
    end

    -- 4. R3: reorder runs during a pending swap AND during back-off!
    start()
    local cab_pb = make_cab()
    local reg_pb = make_shell("railgunshell")
    local nuke_spare_pb = make_shell("nuclearshell", cab_pb)
    local nuke_arrived_pb = make_shell("nuclearshell")
    local gun_pb = make_railgun("Railgun", { reg_pb })
    items = { gun_pb.turret, gun_pb.loader, reg_pb, cab_pb, nuke_spare_pb, nuke_arrived_pb }
    run_cmd({ "set", "1", "nuclearshell" })
    local op_pb = make_operate_objective(r_gunner)
    do_crew(gun_pb, op_pb)
    do_think(5)
    clock = clock + 0.3
    do_crew(gun_pb, op_pb)
    eq("R3 pending: fetch started", #constructed_moves, 1)
    -- While swap is pending, another pick shell arrives in slot 1 behind reg_pb.
    gun_pb.container.Inventory.set_slots({ [0] = reg_pb, [1] = nuke_arrived_pb })
    clock = clock + 0.3
    do_crew(gun_pb, op_pb)
    eq("R3: reorder runs while a swap is pending (pick moved to slot 0)",
        gun_pb.container.Inventory.GetItemAt(0), nuke_arrived_pb)
    eq("R3: ... occupant moved to slot 1", gun_pb.container.Inventory.GetItemAt(1), reg_pb)

    -- Back-off case: remove pick, abandon fetch so turret enters 30 s back-off, then put pick in slot 1.
    gun_pb.container.Inventory.set_slots({ [0] = reg_pb })
    constructed_moves[1].Abandon = true
    op_pb.SubObjectives = {}
    clock = clock + 0.3
    do_crew(gun_pb, op_pb)
    eq("R3 back-off: turret is backed off", #select(2, TurretAmmoOrders.status_data()).backoffs, 1)
    gun_pb.container.Inventory.set_slots({ [0] = reg_pb, [1] = nuke_arrived_pb })
    clock = clock + 0.3
    do_crew(gun_pb, op_pb)
    eq("R3: reorder runs while turret is backed off (pick moved to slot 0)",
        gun_pb.container.Inventory.GetItemAt(0), nuke_arrived_pb)
    eq("R3: ... occupant moved to slot 1", gun_pb.container.Inventory.GetItemAt(1), reg_pb)
    round_end_cb()

    -- 5. R3: player-manned gun through think (learned from set, gunner checks, and scans; zero item scans in think;
    -- skipped while paused; forgotten on round reset).
    for _, learn_how in ipairs({ "set", "gunner", "scan" }) do
        start()
        local p_reg, p_nuke = make_shell("railgunshell"), make_shell("nuclearshell")
        local gun_p = make_railgun("Railgun", { p_reg, p_nuke })
        items = { gun_p.turret, gun_p.loader, p_reg, p_nuke }
        if learn_how == "set" then
            run_cmd({ "set", "1", "nuclearshell" })
        elseif learn_how == "gunner" then
            gun_p.turret.AddTag("ammowant:nuclearshell")
            do_crew(gun_p, make_operate_objective(r_gunner))
            -- Drain the initial pool-freshness scan requested by the gunner check before testing think-only reorder.
            do_think(5)
        else
            gun_p.turret.AddTag("ammowant:nuclearshell")
            TurretAmmoOrders.list_data()
        end
        do_think(5) -- finish the round's first scan
        -- Put pick back behind p_reg (simulating player firing / manually inserting shells).
        gun_p.container.Inventory.set_slots({ [0] = p_reg, [1] = p_nuke })
        sub_reads = 0
        -- While paused: think must NOT reorder.
        Game.Paused = true
        clock = clock + 2.0
        do_think(1)
        eq("R3 (" .. learn_how .. "): think does not reorder while paused",
            gun_p.container.Inventory.GetItemAt(0), p_reg)
        Game.Paused = false
        clock = clock + 2.0
        do_think(1)
        eq("R3 (" .. learn_how .. "): think reorders player-manned gun without item scan",
            gun_p.container.Inventory.GetItemAt(0), p_nuke)
        eq("R3 (" .. learn_how .. "): think performed 0 GetItems scans", sub_reads, 0)
        -- Round reset forgets known turrets.
        round_end_cb()
        gun_p.container.Inventory.set_slots({ [0] = p_reg, [1] = p_nuke })
        clock = clock + 5.0
        do_think(1)
        eq("R3 (" .. learn_how .. "): known turrets forgotten on round reset",
            gun_p.container.Inventory.GetItemAt(0), p_reg)
    end

    -- 5b. R3: a pick saved with the submarine is learned by one scan per round, with nobody opening the panel.
    start()
    local s_reg, s_nuke = make_shell("railgunshell"), make_shell("nuclearshell")
    local gun_s = make_railgun("Railgun", { s_reg, s_nuke })
    items = { gun_s.turret, gun_s.loader, s_reg, s_nuke }
    gun_s.turret.AddTag("ammowant:nuclearshell")
    Game.RoundStarted = false
    do_think(5)
    eq("R3 first scan: none before the round has started", sub_reads, 0)
    Game.RoundStarted = true
    do_think(10)
    eq("R3 first scan: a saved pick is put first", gun_s.container.Inventory.GetItemAt(0), s_nuke)
    eq("R3 first scan: one item scan", sub_reads, 1)
    clock = clock + 60.0
    do_think(10)
    eq("R3 first scan: not repeated later in the round", sub_reads, 1)
    round_end_cb()
    gun_s.container.Inventory.set_slots({ [0] = s_reg, [1] = s_nuke })
    do_think(10)
    eq("R3 first scan: runs again in the next round", sub_reads, 2)
    eq("R3 first scan: ... and puts the pick first again", gun_s.container.Inventory.GetItemAt(0), s_nuke)
    round_end_cb()

    start()
    local good_get_items = sub.GetItems
    local failed_reads = 0
    sub.GetItems = function()
        failed_reads = failed_reads + 1
        error("items boom")
    end
    do_think(10)
    clock = clock + 60.0
    do_think(10)
    sub.GetItems = good_get_items
    eq("R3 first scan: a failed one is not repeated", failed_reads, 1)
    eq("R3 first scan: ... and leaves swaps on", select(2, TurretAmmoOrders.status_data()).mode, "active")
    round_end_cb()

    -- A dedicated server, where Game.RoundStarted may not read true; and another main submarine later on.
    start({ client = false, server = true, is_multiplayer = true, round_started = false })
    local v_reg, v_nuke = make_shell("railgunshell"), make_shell("nuclearshell")
    local gun_v = make_railgun("Railgun", { v_reg, v_nuke })
    items = { gun_v.turret, gun_v.loader, v_reg, v_nuke }
    gun_v.turret.AddTag("ammowant:nuclearshell")
    do_think(10)
    eq("R3 first scan: runs on a server", gun_v.container.Inventory.GetItemAt(0), v_nuke)
    eq("R3 first scan: ... once", sub_reads, 1)
    round_end_cb()
    do_think(10) -- late thinks after the round has ended
    local next_reads = 0
    local next_sub = { ID = sub.ID, GetItems = function()
        next_reads = next_reads + 1
        return {}
    end }
    Submarine.MainSub = next_sub
    do_think(10)
    eq("R3 first scan: a new submarine with the same ID is scanned after late thinks", next_reads, 1)
    round_end_cb()

    -- An unreadable Game.RoundStarted is no error.
    start()
    local real_game = Game
    Game = setmetatable({}, { __index = function(_, key)
        if key == "RoundStarted" then
            error("no flag")
        end
        return real_game[key]
    end })
    do_think(3)
    Game = real_game
    eq("R3 first scan: an unreadable round flag leaves swaps on",
        select(2, TurretAmmoOrders.status_data()).mode, "active")
    eq("R3 first scan: ... and scans nothing", sub_reads, 0)
    round_end_cb()

    -- R4: Send into an empty loader also stores a shell pushed out later.
    start()
    local m_cab = make_cab()
    local m_nuke = make_shell("nuclearshell", m_cab)
    local gun_m = make_railgun("Railgun", {})
    items = { gun_m.turret, gun_m.loader, m_cab, m_nuke }
    run_cmd({ "set", "1", "nuclearshell" })
    eq("R4 send: started for an empty loader", TurretAmmoOrders.send(helper.ID, 1), true)
    eq("R4 send: a shell pushed out later is stored", constructed_moves[#constructed_moves].StoreRemovedItems, true)
    round_end_cb()

    -- 5c. R3: the think pass runs once a second.
    start()
    local i_reg, i_nuke = make_shell("railgunshell"), make_shell("nuclearshell")
    local gun_i = make_railgun("Railgun", { i_reg, i_nuke })
    items = { gun_i.turret, gun_i.loader, i_reg, i_nuke }
    run_cmd({ "set", "1", "nuclearshell" })
    do_think(10)
    clock = clock + 2.0
    do_think(1)
    gun_i.container.Inventory.set_slots({ [0] = i_reg, [1] = i_nuke })
    clock = clock + 0.5
    do_think(1)
    eq("R3 interval: no second pass after 0.5 s", gun_i.container.Inventory.GetItemAt(0), i_reg)
    clock = clock + 0.6
    do_think(1)
    eq("R3 interval: next pass after 1 s", gun_i.container.Inventory.GetItemAt(0), i_nuke)
    round_end_cb()

    -- 5d. R3: with a player on the gun, a Send that ends (or is met by another hand) puts the pick first as it settles,
    -- without waiting for the once-a-second pass.
    for _, how in ipairs({ "completed", "externally satisfied" }) do
        start()
        local e_cab = make_cab()
        local e_reg, e_nuke = make_shell("railgunshell"), make_shell("nuclearshell", e_cab)
        local e_other = make_shell("nuclearshell")
        local gun_e = make_railgun("Railgun", { e_reg })
        items = { gun_e.turret, gun_e.loader, e_reg, e_cab, e_nuke }
        run_cmd({ "set", "1", "nuclearshell" })
        do_think(10)
        clock = clock + 2.0
        eq("R3 send (" .. how .. "): started", TurretAmmoOrders.send(helper.ID, 1), true)
        local e_move = constructed_moves[#constructed_moves]
        eq("R4 send (" .. how .. "): a shell pushed out is stored", e_move.StoreRemovedItems, true)
        do_think(1) -- the pass and the poll have both just run
        local arrived = how == "completed" and e_nuke or e_other
        gun_e.container.Inventory.set_slots({ [0] = e_reg, [1] = arrived })
        if how == "completed" then
            e_move.IsCompleted = true
            clock = clock + 0.05
            do_think(1)
        else
            clock = clock + 0.05
            TurretAmmoOrders.status_data() -- settles pending swaps, as the panel does
        end
        eq("R3 send (" .. how .. "): pick is first as soon as it settles",
            gun_e.container.Inventory.GetItemAt(0), arrived)
        eq("R3 send (" .. how .. "): swap settled", #select(2, TurretAmmoOrders.status_data()).pending, 0)
        round_end_cb()
    end

    -- 6. R10: out-of-ammo callout is silent while the refill loader still holds a usable shell of the old type,
    -- and speaks once the old type is gone from both loader and aboard.
    start()
    local c_reg1, c_reg2 = make_shell("railgunshell"), make_shell("railgunshell")
    local c_nuke = make_shell("nuclearshell")
    local gun_c = make_railgun("Railgun", { c_reg1, c_reg2 })
    items = { gun_c.turret, gun_c.loader, c_reg1, c_reg2, c_nuke }
    local op_c = make_operate_objective(r_gunner)
    -- Observe railgunshell as initial ammo.
    do_crew(gun_c, op_c)
    -- Swap nuclear shell into slot 0 while railgunshell stays in slot 1 (0 spare railgunshell aboard!).
    gun_c.container.Inventory.set_slots({ [0] = c_nuke, [1] = c_reg1 })
    clock = clock + 2.0
    do_crew(gun_c, op_c)
    do_think(5)
    clock = clock + 2.0
    do_crew(gun_c, op_c)
    eq("R10: callout silent while old type is still usable in the loader", #spoken, 0)
    -- Now the last railgunshell leaves the loader and none is aboard -> speaks after fresh scan!
    gun_c.container.Inventory.set_slots({ [0] = c_nuke })
    items = { gun_c.turret, gun_c.loader, c_nuke }
    clock = clock + 2.0
    do_crew(gun_c, op_c)
    clock = clock + 2.0
    do_think(5)
    clock = clock + 2.0
    do_crew(gun_c, op_c)
    eq("R10: callout speaks once old type is gone from loader and none aboard", #spoken, 1)
    check("R10: callout names old and new shell",
        string.find(spoken[1], "Railgun Shell", 1, true) ~= nil
            and string.find(spoken[1], "Nuclear Railgun Shell", 1, true) ~= nil,
        tostring(spoken[1]))
    round_end_cb()

    -- 7. R11 & R12: AIObjectiveLoadItem.IsValidContainable After patch.
    -- Helper that builds a realistic AIObjectiveLoadItem stub whose own IsValidContainable invokes our After patch
    -- (just like Harmony/LuaCs), exercising the re-entrancy guard on every inner call!
    local function make_load_obj(who, loader, container, opts)
        opts = opts or {}
        local ignored = {}
        for _, it in ipairs(opts.ignored or {}) do
            ignored[it] = true
        end
        local obj = {
            character = who,
            Container = loader,
            ItemContainer = container,
            targetItem = opts.target_item,
            IsCompleted = false,
            Abandon = false,
            inner_calls = 0,
        }
        local function call_cb(o, pt)
            local function pack(...)
                return select("#", ...), (...)
            end
            return pack(load_cb(o, pt))
        end
        function obj.IsValidContainable(item)
            obj.inner_calls = obj.inner_calls + 1
            if opts.throw_on ~= nil and opts.throw_on == item then
                error("valid check boom")
            end
            local orig = true
            if opts.orig_result ~= nil then
                orig = opts.orig_result
            elseif item == nil or item.Removed or ignored[item] then
                orig = false
            elseif opts.reject_fn ~= nil and opts.reject_fn(item) then
                orig = false
            elseif not container.CanBeContained(item) then
                orig = false
            elseif item.Container == loader then
                orig = false
            end
            local pt = { item = item, OriginalReturnValue = orig, ReturnValue = orig }
            print = function(line) printed[#printed + 1] = tostring(line) end
            local n, res = call_cb(obj, pt)
            print = real_print
            if n > 0 then
                return res
            end
            return orig
        end
        -- Direct patch call returning (n_values, first_value) to assert "return nothing" vs "return false"!
        function obj.call_patch(item, orig_val)
            local pt = { item = item, OriginalReturnValue = orig_val ~= false, ReturnValue = orig_val ~= false }
            print = function(line) printed[#printed + 1] = tostring(line) end
            local n, first = call_cb(obj, pt)
            print = real_print
            return n, first
        end
        return obj
    end

    -- R11a/b on refill loader (6-slot railgun) + single-slot loader (coilgun) + self-contained turret + multi-slot
    -- skip.
    start()
    local cab_l = make_cab()
    local rail_l = make_railgun("Railgun", {})
    local coil_l = make_coilgun("Coilgun", {})
    local multi_l = make_railgun("ModGun", {}, 4, "modloader", { "turretammosource" })
    local self_cont = {
        Capacity = 1,
        CanBeContained = function(x)
            return x ~= nil and (x._tag_set and x._tag_set["coilgunammo"] or x.HasTag("coilgunammo"))
        end,
    }
    local self_t = make_turret(
        nid(), "SelfGun", "coilgun", { "turret", "turretammosource" }, sub, {}, self_cont
    )
    local sp_reg = make_shell("railgunshell", cab_l)
    local sp_nuke1 = make_shell("nuclearshell", cab_l)
    local sp_nuke2 = make_shell("nuclearshell", cab_l)
    local sp_coil = make_ammo_box(nid(), "coilgunammobox", 100, sub, 30, 0, { container = cab_l })
    local sp_phys = make_ammo_box(nid(), "physicoriumammobox", 100, sub, 30, 0, { container = cab_l })
    items = {
        rail_l.turret, rail_l.loader, coil_l.turret, coil_l.loader, multi_l.turret, multi_l.loader, self_t,
        cab_l, sp_reg, sp_nuke1, sp_nuke2, sp_coil, sp_phys,
    }
    -- Publish shared scan once so R12 uses published spares (0 whole-sub searches).
    TurretAmmoOrders.panel_step()
    for _ = 1, 5 do
        TurretAmmoOrders.panel_step()
    end
    TurretAmmoOrders.panel_pause()

    -- No pick -> returns nothing.
    local lo_rail = make_load_obj(helper, rail_l.loader, rail_l.container)
    local n_l, v_l
    n_l = lo_rail.call_patch(sp_reg, true)
    eq("R11: no pick returns nothing", n_l, 0)

    -- Set pick on railgun, coilgun, self-contained turret, and multi-slot turret.
    run_cmd({ "set", "1", "nuclearshell" })
    run_cmd({ "set", "2", "physicoriumammobox" })
    run_cmd({ "set", "3", "nuclearshell" })
    run_cmd({ "set", "4", "physicoriumammobox" })
    sub_reads = 0

    -- Original result false -> returns nothing.
    n_l = lo_rail.call_patch(sp_reg, false)
    eq("R11: OriginalReturnValue false returns nothing", n_l, 0)

    -- Wrong team -> returns nothing.
    local lo_enemy = make_load_obj(enemy, rail_l.loader, rail_l.container)
    n_l = lo_enemy.call_patch(sp_reg, true)
    eq("R11: wrong team returns nothing", n_l, 0)

    -- Multi-slot non-railgun loader -> returns nothing (skipped).
    local lo_multi = make_load_obj(helper, multi_l.loader, multi_l.container)
    n_l = lo_multi.call_patch(sp_reg, true)
    eq("R11/R14: other multi-slot loader returns nothing", n_l, 0)

    -- Refill loader with pick and spare aboard: rejects non-pick (false), accepts pick (nothing), 0 GetItems.
    n_l, v_l = lo_rail.call_patch(sp_reg, true)
    eq("R11(b): refill loader rejects non-pick when valid pick spare exists", tostring(n_l) .. tostring(v_l), "1false")
    eq("R12: re-entrancy guard let inner IsValidContainable run once", lo_rail.inner_calls, 1)
    eq("R12: took spares from published shared scan (0 GetItems)", sub_reads, 0)
    -- Second call within 1 s hits per-objective cache (no extra inner_calls).
    n_l, v_l = lo_rail.call_patch(sp_reg, true)
    eq("R12: cached answer (b) returns false without re-checking spares",
        tostring(n_l) .. tostring(v_l) .. tostring(lo_rail.inner_calls), "1false1")
    -- Pick itself is accepted (returns nothing).
    n_l = lo_rail.call_patch(sp_nuke1, true)
    eq("R11: unreserved pick shell accepted (returns nothing)", n_l, 0)

    -- Single-slot loader (coilgun) and self-contained turret also steer Load Items!
    local lo_coil = make_load_obj(helper, coil_l.loader, coil_l.container)
    n_l, v_l = lo_coil.call_patch(sp_coil, true)
    eq("R11: single-slot loader rejects non-pick when valid pick spare exists",
        tostring(n_l) .. tostring(v_l), "1false")
    n_l = lo_coil.call_patch(sp_phys, true)
    eq("R11: single-slot loader accepts unreserved pick", n_l, 0)

    local lo_self = make_load_obj(helper, self_t, self_cont)
    n_l, v_l = lo_self.call_patch(sp_coil, true)
    eq("R11/R12: self-contained turret loader rejects non-pick", tostring(n_l) .. tostring(v_l), "1false")

    -- R11(b): spare rejected by game / KAIO (e.g. KAIO nuclear block) -> returns nothing so gun is not starved!
    local lo_kaio = make_load_obj(helper, rail_l.loader, rail_l.container, {
        reject_fn = function(it) return it.HasTag("nuclearexplosive") end,
    })
    n_l = lo_kaio.call_patch(sp_reg, true)
    eq("R11(b): KAIO rejects nuclear spares -> returns nothing (gun not starved)", n_l, 0)
    eq("R11(b): checked both nuclear spares before allowing fallback", lo_kaio.inner_calls, 2)

    -- R11(b): first spare in objective's ignored items -> tries second spare and still rejects non-pick!
    local lo_ign1 = make_load_obj(helper, rail_l.loader, rail_l.container, { ignored = { sp_nuke1 } })
    n_l, v_l = lo_ign1.call_patch(sp_reg, true)
    eq("R11(b): first spare ignored, second passes -> rejects non-pick", tostring(n_l) .. tostring(v_l), "1false")
    eq("R11(b): tried both spares", lo_ign1.inner_calls, 2)

    -- Both spares ignored -> returns nothing!
    local lo_ign_all = make_load_obj(helper, rail_l.loader, rail_l.container, { ignored = { sp_nuke1, sp_nuke2 } })
    n_l = lo_ign_all.call_patch(sp_reg, true)
    eq("R11(b): all spares ignored -> returns nothing", n_l, 0)

    -- R11(a) & (b): reserved by pending swap (this turret's own swap included)!
    -- Start a Send swap on railgun (reserves sp_nuke1) and check both (a) and (b).
    local ok_snd = TurretAmmoOrders.send(helper.ID, 1)
    eq("R11(a): send started on railgun", ok_snd, true)
    local reserved_nuke = constructed_moves[#constructed_moves].box
    local free_nuke = (reserved_nuke == sp_nuke1) and sp_nuke2 or sp_nuke1
    -- Cache was dropped on swap start! Verify (a) rejects reserved_nuke even for this turret's own swap.
    n_l, v_l = lo_rail.call_patch(reserved_nuke, true)
    eq("R11(a): reserved pick shell rejected (own turret swap included)", tostring(n_l) .. tostring(v_l), "1false")
    n_l = lo_rail.call_patch(free_nuke, true)
    eq("R11(a): unreserved second pick shell accepted", n_l, 0)
    -- Because free_nuke is still unreserved, non-pick is still rejected by (b)!
    n_l, v_l = lo_rail.call_patch(sp_reg, true)
    eq("R11(b): with second unreserved pick spare, non-pick still rejected", tostring(n_l) .. tostring(v_l), "1false")
    -- If free_nuke is ignored by the objective, the only spare left is reserved -> (b) returns nothing!
    local lo_only_res = make_load_obj(helper, rail_l.loader, rail_l.container, { ignored = { free_nuke } })
    n_l = lo_only_res.call_patch(sp_reg, true)
    eq("R11(b): when only remaining pick spare is reserved -> returns nothing", n_l, 0)

    -- Cache drop on clear and set!
    run_cmd({ "clear", "1" })
    n_l = lo_rail.call_patch(sp_reg, true)
    eq("R12: cache dropped on clear (now returns nothing)", n_l, 0)
    run_cmd({ "set", "1", "alienshell" }) -- no alienshell aboard!
    n_l = lo_rail.call_patch(sp_reg, true)
    eq("R12: cache dropped on set to ammo with no spare (returns nothing)", n_l, 0)
    run_cmd({ "set", "1", "nuclearshell" })
    n_l, v_l = lo_rail.call_patch(sp_reg, true)
    eq("R12: cache dropped on set back to ammo with spare (rejects non-pick)", tostring(n_l) .. tostring(v_l), "1false")

    -- T4 / R12: bounded cache really evicts when >= CACHE_MAX (64) live objectives fill it, and prunes completed
    -- objectives while keeping live ones cached.
    run_cmd({ "set", "1", "nuclearshell" }) -- drop cache so we start at 0 entries
    local live_objs = {}
    for i = 1, 64 do
        live_objs[i] = make_load_obj(helper, rail_l.loader, rail_l.container)
        live_objs[i].call_patch(sp_reg, true)
    end
    eq("T4: first live objective cached before overflow", live_objs[1].inner_calls, 1)
    live_objs[1].call_patch(sp_reg, true)
    eq("T4: cache hit keeps inner_calls at 1", live_objs[1].inner_calls, 1)
    -- 65th live objective triggers prune_cache; all 64 are live & fresh so cache is cleared (evicts live_objs[1]).
    local overflow_obj = make_load_obj(helper, rail_l.loader, rail_l.container)
    overflow_obj.call_patch(sp_reg, true)
    live_objs[1].call_patch(sp_reg, true)
    eq("T4: after 65th live objective, first objective was evicted and re-checked", live_objs[1].inner_calls, 2)
    -- Mixed prune: 63 completed + 1 live + 1 new -> completed entries pruned, the live entry stays cached!
    run_cmd({ "set", "1", "nuclearshell" })
    local survivor = make_load_obj(helper, rail_l.loader, rail_l.container)
    survivor.call_patch(sp_reg, true)
    for _ = 1, 63 do
        local done_obj = make_load_obj(helper, rail_l.loader, rail_l.container)
        done_obj.call_patch(sp_reg, true)
        done_obj.IsCompleted = true
    end
    local trigger_prune = make_load_obj(helper, rail_l.loader, rail_l.container)
    trigger_prune.call_patch(sp_reg, true)
    survivor.call_patch(sp_reg, true)
    eq("T4: pruning completed entries keeps live objective cached", survivor.inner_calls, 1)
    eq("R12: bounded cache keeps swaps active", select(2, TurretAmmoOrders.status_data()).mode, "active")

    -- Direct fallback search (when no published scan exists): at most ONE whole-sub search per loader and second!
    round_end_cb()
    sub_reads = 0
    local lo_nopub1 = make_load_obj(helper, rail_l.loader, rail_l.container)
    local lo_nopub2 = make_load_obj(helper, rail_l.loader, rail_l.container)
    n_l, v_l = lo_nopub1.call_patch(sp_reg, true)
    eq("R12 fallback: without published scan, rejects non-pick via direct search",
        tostring(n_l) .. tostring(v_l), "1false")
    eq("R12 fallback: ran 1 whole-sub search", sub_reads, 1)
    -- Second objective on same loader within 1 s reuses per-loader search cache -> still 1 whole-sub search!
    n_l, v_l = lo_nopub2.call_patch(sp_reg, true)
    eq("R12 fallback: second objective within 1 s still rejects", tostring(n_l) .. tostring(v_l), "1false")
    eq("R12 fallback: still at most 1 whole-sub search per loader and second", sub_reads, 1)

    -- R13 & F7: runtime error in IsValidContainable on one spare logs one rate-limited line, counts that spare as not
    -- accepted, continues the loop to accept the next spare, caches the result, and NEVER disables swaps!
    local lo_err = make_load_obj(helper, rail_l.loader, rail_l.container, { throw_on = sp_nuke1 })
    printed = {}
    n_l, v_l = lo_err.call_patch(sp_reg, true)
    eq("F7/R13: throwing spare skipped, loop accepts second spare and rejects non-pick",
        tostring(n_l) .. tostring(v_l), "1false")
    check("F7/R13: runtime error logged", has_line(printed, "error in AIObjectiveLoadItem.IsValidContainable"),
        table.concat(printed, "|"))
    eq("F7/R13: runtime error never disables swaps", select(2, TurretAmmoOrders.status_data()).mode, "active")
    local err_calls_after = lo_err.inner_calls
    lo_err.call_patch(sp_reg, true)
    eq("F7: result after throwing spare is cached (no extra inner calls)", lo_err.inner_calls, err_calls_after)
    -- When all spares fail/throw, returns nothing and caches the nil result.
    local lo_err_all = make_load_obj(helper, rail_l.loader, rail_l.container, {
        throw_on = sp_nuke1,
        ignored = { sp_nuke2 },
    })
    n_l = lo_err_all.call_patch(sp_reg, true)
    eq("F7/R13: when no other spare passes, returns nothing", n_l, 0)
    local all_err_calls = lo_err_all.inner_calls
    lo_err_all.call_patch(sp_reg, true)
    eq("F7: nil result after throwing spare is also cached", lo_err_all.inner_calls, all_err_calls)

    -- R12: the cached answer is dropped by set, clear, swap start and swap end, and expires after 1 s.
    start()
    local cab_d = make_cab()
    local rail_d = make_railgun("Railgun", {})
    local d_reg, d_nuke = make_shell("railgunshell", cab_d), make_shell("nuclearshell", cab_d)
    items = { rail_d.turret, rail_d.loader, cab_d, d_reg, d_nuke }
    do_think(10)
    run_cmd({ "set", "1", "nuclearshell" })
    local is_blocked = false
    local lo_d = make_load_obj(helper, rail_d.loader, rail_d.container, {
        reject_fn = function(it) return is_blocked and it == d_nuke end,
    })
    local function rejects_other()
        return (lo_d.call_patch(d_reg, true)) == 1
    end
    eq("R12 drop: an acceptable spare steers the helper", rejects_other(), true)
    is_blocked = true
    clock = clock + 0.5
    eq("R12 expiry: a remembered box the bot can no longer take is dropped at once", rejects_other(), false)
    is_blocked = false
    clock = clock + 0.5
    eq("R12 expiry: the answer 'nothing to take' is kept within 1 s", rejects_other(), false)
    clock = clock + 0.6
    eq("R12 expiry: asked again after 1 s", rejects_other(), true)
    run_cmd({ "set", "1", "alienshell" })
    run_cmd({ "set", "1", "nuclearshell" })
    eq("R12 drop: set drops the answer", rejects_other(), true)
    is_blocked = true
    run_cmd({ "clear", "1" })
    rail_d.turret.AddTag("ammowant:nuclearshell")
    eq("R12 drop: clear drops the answer", rejects_other(), false)
    is_blocked = false
    clock = clock + 1.1
    eq("R12 drop: steering again before the swap", rejects_other(), true)
    eq("R12 drop: swap started", TurretAmmoOrders.send(helper.ID, 1), true)
    eq("R12 drop: swap start drops the answer (the only spare is reserved)", rejects_other(), false)
    constructed_moves[#constructed_moves].Abandon = true
    clock = clock + 0.05
    do_think(1)
    eq("R12 drop: swap ended", #select(2, TurretAmmoOrders.status_data()).pending, 0)
    eq("R12 drop: swap end drops the answer (the spare is free again)", rejects_other(), true)

    -- F2 / R12: on the main sub an old published list is used without direct search, requests a new scan,
    -- and finds a pick brought aboard since once that scan finishes (at most ~1 s later).
    d_nuke.Removed = true
    clock = clock + 5.0
    do_think(10)
    TurretAmmoOrders.list_data()
    clock = clock + 1200.0
    items[#items + 1] = make_shell("nuclearshell", cab_d)
    sub_reads = 0
    eq("F2/R12 old list: uses old list first (no direct search) and requests scan", rejects_other(), false)
    eq("F2/R12 old list: 0 direct GetItems calls inside IsValidContainable", sub_reads, 0)
    do_think(10)
    clock = clock + 1.1
    eq("F2/R12 old list: pick brought aboard since is found after next scan", rejects_other(), true)

    -- R11: no steering where the mod does not run the bots.
    Game.IsMultiplayer = true
    eq("R11: a multiplayer client steers nothing", rejects_other(), false)
    Game.IsMultiplayer = false
    eq("R11: ... control: singleplayer steers", rejects_other(), true)
    round_end_cb()

    -- R13: optional patch registration failures (register / member / patch) log one line, NEVER disable swaps,
    -- show in turretammo status, and base-class field fallback succeeds!
    for _, kind in ipairs({ "register", "member", "patch" }) do
        start({ fail_load_item = kind })
        local _, st_data = TurretAmmoOrders.status_data()
        eq("R13 (" .. kind .. "): swaps stay active", st_data.mode, "active")
        check("R13 (" .. kind .. "): status shows load_item=FAILED",
            has_line(st_data.patches, "load_item=FAILED:"), table.concat(st_data.patches, ", "))
        check("R13 (" .. kind .. "): crew_ai_operate is still on",
            has_line(st_data.patches, "crew_ai_operate=on"), table.concat(st_data.patches, ", "))
    end
    -- The public field AIObjective.character must not be unlocked: LuaCs throws, which switched steering off.
    for _, kind in ipairs({ "none", "field" }) do
        start({ fail_load_item = kind })
        local _, st_field = TurretAmmoOrders.status_data()
        check("R13 (" .. kind .. "): Load Items steering registers with LuaCs's non-public field rule",
            has_line(st_field.patches, "load_item=on"), table.concat(st_field.patches, ", "))
        check("R13 (" .. kind .. "): the steering patch is installed",
            patches["turretammo.loaditem.isvalidcontainable.after"] ~= nil)
    end
    round_end_cb()
end)()

-- Part 12: Most-used box first (E1-E4), review fixes (F1-F16), and missing test coverage (T1-T8) --------------
;(function()
    local RAIL_TAGS = { "railgunequipment", "railgunammosource", "turretammosource", "railgunammoloader" }
    local COIL_TAGS = { "coilgunequipment", "coilgunammosource", "turretammosource", "coilgunammoloader" }
    local sub = { ID = 12000 }
    local items = {}
    local sub_reads = 0
    sub.GetItems = function()
        sub_reads = sub_reads + 1
        return items
    end
    local seq = 12100
    local function nid()
        seq = seq + 1
        return seq
    end

    local gunner_bot = make_bot("Gwen Gunner", true, true)
    local helper_b = make_bot("Hal Helper", true, true)
    local spoken = {}
    gunner_bot.Speak = function(_, text)
        spoken[#spoken + 1] = tostring(text)
    end

    local crew_cb, load_cb, think_cb, round_end_cb
    local function start(stub_opts)
        local opts = {
            client = true,
            is_multiplayer = false,
            main_sub = sub,
            characters = { gunner_bot, helper_b },
        }
        for k, v in pairs(stub_opts or {}) do
            opts[k] = v
        end
        setup_stubs(opts)
        load_autorun()
        crew_cb = patches["turretammo.crewaioperate.before"] and patches["turretammo.crewaioperate.before"].callback
        load_cb = patches["turretammo.loaditem.isvalidcontainable.after"]
            and patches["turretammo.loaditem.isvalidcontainable.after"].callback
        think_cb = hook_adds["think/turretammo.think"]
        round_end_cb = hook_adds["roundEnd/turretammo.roundend"]
        printed = {}
        spoken = {}
        sub_reads = 0
        items = {}
        clock = 3000.0
        for _, b in ipairs({ gunner_bot, helper_b }) do
            b.HasItem = nil
            b.AIController.IgnoredItems = {}
            b.AIController.ObjectiveManager.Objectives = {}
            for i = #b.AIController.ObjectiveManager.added, 1, -1 do
                b.AIController.ObjectiveManager.added[i] = nil
            end
        end
    end

    local function make_cab(owner_sub)
        return make_item({
            id = nid(), name = "Cabinet", prefab_id = "steelcabinet", tags = { "cabinet" },
            submarine = owner_sub or sub, x = 40, y = 0,
        })
    end
    local function make_box(pid, cond, opts)
        opts = opts or {}
        return make_ammo_box(nid(), pid, cond, opts.sub or sub, opts.x or 20, opts.y or 0, opts)
    end
    local function make_rail(name, shells, owner_sub, one_way)
        local s = owner_sub or sub
        local loader, container = make_loader(
            nid(), name .. " Loader", "railgunloadersmall", RAIL_TAGS, 6, "railgunammo", s, 10, 0, shells or {}
        )
        local turret, comp = make_turret(
            nid(), name, "railgun", { "turret", "slowturret", "largeturret" }, s, { loader }
        )
        if not one_way then
            loader.linkedTo = { turret }
        end
        return { turret = turret, comp = comp, loader = loader, container = container }
    end
    local function make_coil(name, boxes, owner_sub, one_way)
        local s = owner_sub or sub
        local loader, container = make_loader(
            nid(), name .. " Loader", "coilgunloader", COIL_TAGS, 1, "coilgunammo", s, 10, 0, boxes or {}
        )
        local turret, comp = make_turret(
            nid(), name, "coilgun", { "turret", "smallturret" }, s, { loader }
        )
        if not one_way then
            loader.linkedTo = { turret }
        end
        return { turret = turret, comp = comp, loader = loader, container = container }
    end
    local function do_crew(gun, op, who)
        local pt = { character = who or gunner_bot, objective = op, PreventExecution = false }
        print = function(line) printed[#printed + 1] = tostring(line) end
        local n, first = (function(...) return select("#", ...), (...) end)(crew_cb(gun.comp, pt))
        print = real_print
        return n, first, pt
    end
    local function do_think(times)
        print = function(line) printed[#printed + 1] = tostring(line) end
        for _ = 1, (times or 1) do
            think_cb()
        end
        print = real_print
    end
    local function make_load_obj(who, loader, container, opts)
        opts = opts or {}
        local ignored = {}
        for _, it in ipairs(opts.ignored or {}) do
            ignored[it] = true
        end
        local obj = {
            character = who,
            Container = loader,
            ItemContainer = container,
            IsCompleted = false,
            Abandon = false,
            inner_calls = 0,
        }
        if opts.throw_target_item then
            setmetatable(obj, {
                __index = function(_, key)
                    if key == "targetItem" then
                        error("targetItem unreadable")
                    end
                    return nil
                end,
            })
        else
            obj.targetItem = opts.target_item
        end
        local function call_cb(o, pt)
            local function pack(...) return select("#", ...), (...) end
            return pack(load_cb(o, pt))
        end
        function obj.IsValidContainable(item)
            obj.inner_calls = obj.inner_calls + 1
            local orig = true
            if item == nil or item.Removed or ignored[item] then
                orig = false
            elseif opts.reject_fn ~= nil and opts.reject_fn(item) then
                orig = false
            elseif not container.CanBeContained(item) then
                orig = false
            elseif item.Container == loader then
                orig = false
            end
            local pt = { item = item, OriginalReturnValue = orig, ReturnValue = orig }
            local prev_print = print
            print = function(line) printed[#printed + 1] = tostring(line) end
            local n, res = call_cb(obj, pt)
            print = prev_print
            if n > 0 then
                return res
            end
            return orig
        end
        function obj.call_patch(item, orig_val)
            local pt = { item = item, OriginalReturnValue = orig_val ~= false, ReturnValue = orig_val ~= false }
            local prev_print = print
            print = function(line) printed[#printed + 1] = tostring(line) end
            local n, first = call_cb(obj, pt)
            print = prev_print
            return n, first
        end
        return obj
    end

    -- E1 & E2: Gunner and Send pick lowest ConditionPercentage > 0 (including 5%, higher-quality box with higher
    -- raw Condition but lower ConditionPercentage, and fallback when ConditionPercentage is unreadable);
    -- E2: loaded 80% box of the pick stays even when a 60% spare is aboard.
    start()
    local cab = make_cab()
    local std_loaded = make_box("coilgunammobox", 100)
    local b_100 = make_box("physicoriumammobox", 100, { container = cab, condition_pct = 100, x = 15 })
    local b_80 = make_box("physicoriumammobox", 80, { container = cab, condition_pct = 80, x = 25 })
    local b_60 = make_box("physicoriumammobox", 60, { container = cab, condition_pct = 60, x = 200 })
    local b_qual = make_box("physicoriumammobox", 66, { container = cab, condition_pct = 55, x = 300 }) -- MaxCond 120
    local cg = make_coil("Coilgun", { std_loaded })
    items = { cg.turret, cg.loader, std_loaded, cab, b_100, b_80, b_60, b_qual }
    run_cmd({ "set", "1", "physicoriumammobox" })
    do_think(10)
    local op = make_operate_objective(gunner_bot)
    local n, first = do_crew(cg, op)
    eq("E1 gunner: quality box with lower ConditionPercentage (55% < 60%) wins over lower raw Condition (60)",
        tostring(n) .. tostring(first), "1false")
    eq("E1 gunner: picked quality 55% box", constructed_moves[#constructed_moves].box, b_qual)
    round_end_cb()

    -- E1 Send with 5% box (no lower limit) and fallback when ConditionPercentage throws.
    start()
    cab = make_cab()
    std_loaded = make_box("coilgunammobox", 100)
    b_100 = make_box("physicoriumammobox", 100, { container = cab, condition_pct = 100, x = 15 })
    b_80 = make_box("physicoriumammobox", 80, { container = cab, condition_pct = 80, x = 25 })
    local b_5 = make_box("physicoriumammobox", 5, { container = cab, condition_pct = 5, x = 400 })
    cg = make_coil("Coilgun", { std_loaded })
    items = { cg.turret, cg.loader, std_loaded, cab, b_100, b_80, b_5 }
    run_cmd({ "set", "1", "physicoriumammobox" })
    eq("E1 send: succeeds with 5% box", TurretAmmoOrders.send(helper_b.ID, 1), true)
    eq("E1 send: picks 5% box over 80% and 100%", constructed_moves[#constructed_moves].box, b_5)
    -- Unreadable ConditionPercentage falls back to Condition.
    round_end_cb()
    local b_fb = make_box("physicoriumammobox", 40, { container = cab, x = 50 })
    setmetatable(b_fb, {
        __index = function(_, key)
            if key == "ConditionPercentage" then
                error("no pct")
            end
            return nil
        end,
    })
    items = { cg.turret, cg.loader, std_loaded, cab, b_100, b_80, b_fb }
    eq("E1 fallback: send succeeds when ConditionPercentage throws", TurretAmmoOrders.send(helper_b.ID, 1), true)
    eq("E1 fallback: falls back to Condition (40 < 80)", constructed_moves[#constructed_moves].box, b_fb)
    round_end_cb()

    -- E2: 80% loaded pick box + 60% spare pick box -> no move (gunner and Send).
    start()
    cab = make_cab()
    local loaded_80 = make_box("physicoriumammobox", 80, { condition_pct = 80 })
    local spare_60 = make_box("physicoriumammobox", 60, { container = cab, condition_pct = 60 })
    cg = make_coil("Coilgun", { loaded_80 })
    items = { cg.turret, cg.loader, loaded_80, cab, spare_60 }
    run_cmd({ "set", "1", "physicoriumammobox" })
    do_think(10)
    op = make_operate_objective(gunner_bot)
    local moves_before = #constructed_moves
    n = do_crew(cg, op)
    eq("E2 gunner: 80% loaded pick + 60% spare -> no move", tostring(n) .. tostring(#constructed_moves - moves_before),
        "00")
    local ok_e2, msg_e2 = TurretAmmoOrders.send(helper_b.ID, 1)
    eq("E2 send: 80% loaded pick + 60% spare -> refused", ok_e2, false)
    check("E2 send: reason already_loaded", string.find(msg_e2, "already_loaded", 1, true) ~= nil, tostring(msg_e2))
    eq("E2 send: no move constructed", #constructed_moves, moves_before)

    -- E3: single-slot box of pick runs dry -> dry-loader watch fires in that exact frame and picks 60% over 100%;
    -- turret with no pick is NOT watched.
    local spare_100 = make_box("physicoriumammobox", 100, { container = cab, condition_pct = 100, x = 5 })
    items[#items + 1] = spare_100
    clock = clock + 20.0 -- > 15 s triggers keep_watched_pool_fresh
    do_crew(cg, op)
    do_think(10)
    local cg_no_pick = make_coil("Coilgun NoPick", { make_box("coilgunammobox", 80) })
    local np_count_reads = 0
    setmetatable(cg_no_pick.container, {
        __index = function(_, key)
            if key ~= "ContainedNonBrokenItemCount" then return nil end
            np_count_reads = np_count_reads + 1
            return 1
        end,
    })
    local op_np = make_operate_objective(helper_b)
    do_crew(cg_no_pick, op_np, helper_b)
    clock = clock + 0.05
    do_crew(cg_no_pick, op_np, helper_b)
    eq("E3: turret with no pick is not watched (0 count reads)", np_count_reads, 0)
    -- Empty loaded_80 between scheduled 0.25 s checks (+0.05 s): watch fires in this exact frame!
    loaded_80.Condition = 0
    clock = clock + 0.05
    n, first = do_crew(cg, op)
    eq("E3: single-slot pick runs dry -> fetch starts in that exact frame",
        tostring(n) .. tostring(first), "1false")
    eq("E3: single-slot dry reload picks 60% spare over closer 100% spare",
        constructed_moves[#constructed_moves].box, spare_60)
    eq("E3: single-slot dry reload sets StoreRemovedItems false for empty box",
        constructed_moves[#constructed_moves].StoreRemovedItems, false)
    round_end_cb()

    -- E4 & F4 & F6 & T7: Load Items helpers — lowest ConditionPercentage, tolerance, HasItem, targetItem,
    -- unreadable targetItem, reserved, never reject lowest, CurrentHull/IsInteractable, one-way link, re-entrancy!
    start()
    cab = make_cab()
    local cg_ow = make_coil("Coilgun", {}, sub, true) -- one-way link: loader.linkedTo = {} (F6!)
    local p_60 = make_box("physicoriumammobox", 60, { container = cab, condition_pct = 60 })
    local p_60_eps = make_box("physicoriumammobox", 60.005, { container = cab, condition_pct = 60.005 })
    local p_60_over = make_box("physicoriumammobox", 60.02, { container = cab, condition_pct = 60.02 })
    local p_80 = make_box("physicoriumammobox", 80, { container = cab, condition_pct = 80 })
    local p_100 = make_box("physicoriumammobox", 100, { container = cab, condition_pct = 100 })
    local p_std = make_box("coilgunammobox", 50, { container = cab, condition_pct = 50 })
    items = { cg_ow.turret, cg_ow.loader, cab, p_60, p_60_eps, p_60_over, p_80, p_100, p_std }
    do_think(10) -- populates turret cache for F6
    run_cmd({ "set", "1", "physicoriumammobox" })
    local lo = make_load_obj(helper_b, cg_ow.loader, cg_ow.container)
    local nl, vl
    nl, vl = lo.call_patch(p_std, true)
    eq("F6: one-way link turret found via turret cache -> rejects non-pick", tostring(nl) .. tostring(vl), "1false")
    nl = lo.call_patch(p_60, true)
    eq("E4: 60% (lowest) pick box accepted", nl, 0)
    nl = lo.call_patch(p_60_eps, true)
    eq("E4: 60.005% (within 0.01 tolerance) accepted", nl, 0)
    nl, vl = lo.call_patch(p_60_over, true)
    eq("E4: 60.02% (> lowest + 0.01) rejected", tostring(nl) .. tostring(vl), "1false")
    nl, vl = lo.call_patch(p_80, true)
    eq("E4: 80% pick box rejected when 60% spare exists", tostring(nl) .. tostring(vl), "1false")
    nl, vl = lo.call_patch(p_100, true)
    eq("E4: 100% pick box rejected when 60% spare exists", tostring(nl) .. tostring(vl), "1false")
    -- Never reject the item that is itself the cached lowest even if its percentage nudges slightly.
    p_60.ConditionPercentage = 60.5
    nl = lo.call_patch(p_60, true)
    eq("E4: never rejects the item that is itself the cached lowest", nl, 0)
    p_60.ConditionPercentage = 60
    -- Accept-if-held: bot already carries 80% box -> accepted!
    helper_b.HasItem = function(it) return it == p_80 end
    nl = lo.call_patch(p_80, true)
    eq("E4: 80% box already held by bot (HasItem) is accepted", nl, 0)
    helper_b.HasItem = nil
    -- Accept-if-target: objective's targetItem is 80% box -> accepted!
    lo.targetItem = p_80
    nl = lo.call_patch(p_80, true)
    eq("E4: 80% box that is objective.targetItem is accepted", nl, 0)
    -- Reserved pick item is STILL rejected even when held and targetItem!
    eq("E4/reserved: send starts swap reserving 60% box", TurretAmmoOrders.send(helper_b.ID, 1), true)
    eq("E4/reserved: send reserved 60% box", constructed_moves[#constructed_moves].box, p_60)
    helper_b.HasItem = function(it) return it == p_60 end
    lo.targetItem = p_60
    nl, vl = lo.call_patch(p_60, true)
    eq("E4: reserved pick item rejected even if held/target", tostring(nl) .. tostring(vl), "1false")
    helper_b.HasItem = nil
    lo.targetItem = nil
    -- Unreadable targetItem throws safely -> treated as not target, no error logged!
    local lo_bad_tgt = make_load_obj(helper_b, cg_ow.loader, cg_ow.container, { throw_target_item = true })
    printed = {}
    nl, vl = lo_bad_tgt.call_patch(p_100, true)
    eq("E4: unreadable targetItem rejects higher pct (100% > 60.005%)", tostring(nl) .. tostring(vl), "1false")
    eq("E4: unreadable targetItem logs no error", #printed, 0)
    -- T7: re-entrancy guard exercised on a pick item (without guard, call_patch(p_60_eps) calls IsValidContainable
    -- which re-invokes load_cb -> infinite recursion / stack overflow!).
    local lo_re = make_load_obj(helper_b, cg_ow.loader, cg_ow.container)
    printed = {}
    nl = lo_re.call_patch(p_60_eps, true)
    eq("T7: re-entrancy guard prevents recursion on pick item", nl, 0)
    eq("T7: no error logged during re-entrant IsValidContainable", #printed, 0)
    eq("T7: inner IsValidContainable ran once without recursing", lo_re.inner_calls, 1)
    round_end_cb()

    -- E4 distance: the game never picks a box whose distance score is 0 (|dx| + 5 * |dy| of 10000 or more), so such a
    -- box must not hold back nearer ones. Measured to the outermost holder of the box.
    do
        local function first_calls(far_opts, owner_pos)
            start()
            local dcab = make_cab()
            local dcg = make_coil("Coilgun", {})
            far_opts.condition_pct = 20
            local far = make_box("physicoriumammobox", 20, far_opts)
            if owner_pos ~= nil then
                far.GetRootInventoryOwner = function() return { WorldPosition = owner_pos } end
            end
            local near = make_box("physicoriumammobox", 80, { container = dcab, condition_pct = 80 })
            local std = make_box("coilgunammobox", 50, { container = dcab, condition_pct = 50 })
            items = { dcg.turret, dcg.loader, dcab, far, near, std }
            do_think(10)
            run_cmd({ "set", "1", "physicoriumammobox" })
            helper_b.WorldPosition = { X = 0, Y = 0 }
            local dlo = make_load_obj(helper_b, dcg.loader, dcg.container)
            local out = tostring((dlo.call_patch(near, true))) .. tostring((dlo.call_patch(far, true)))
                .. tostring((dlo.call_patch(std, true)))
            helper_b.WorldPosition = nil
            round_end_cb()
            return out
        end
        -- near / far / other type: 0 = left to the game, 1 = rejected.
        eq("E4 distance: far lowest box (x) does not hold back a nearer one", first_calls({ x = 10000 }), "001")
        eq("E4 distance: height counts five times", first_calls({ x = 100, y = -1980 }), "001")
        eq("E4 distance: 1980 to the side is near", first_calls({ x = 1980 }), "101")
        eq("E4 distance: height up to 100 does not count", first_calls({ x = 9950, y = 100 }), "101")
        eq("E4 distance: just inside the limit is still the lowest", first_calls({ x = 9990 }), "101")
        eq("E4 distance: measured to the cabinet holding the box", first_calls({ x = 20 }, { X = 10000, Y = 0 }), "001")
        eq("E4 distance: ... not to the box itself", first_calls({ x = 10000 }, { X = 20, Y = 0 }), "101")
    end

    -- E4 taken: the remembered lowest box is checked again each frame; once gone it does not hold back the others.
    do
        local function after_loss(lose)
            start()
            local tcab = make_cab()
            local tcg = make_coil("Coilgun", {})
            local other = make_coil("Other Coilgun", {})
            local low = make_box("physicoriumammobox", 20, { container = tcab, condition_pct = 20 })
            local high = make_box("physicoriumammobox", 80, { container = tcab, condition_pct = 80 })
            items = { tcg.turret, tcg.loader, other.turret, other.loader, tcab, low, high }
            do_think(10)
            run_cmd({ "set", "1", "physicoriumammobox" })
            local gone = {}
            local tlo = make_load_obj(helper_b, tcg.loader, tcg.container, {
                reject_fn = function(it) return gone[it] == true end,
            })
            local before = (tlo.call_patch(high, true))
            local checks = tlo.inner_calls
            tlo.call_patch(high, true)
            eq("E4 taken: checked once per frame", tlo.inner_calls, checks)
            clock = clock + 0.1
            tlo.call_patch(high, true)
            tlo.call_patch(high, true)
            eq("E4 taken: ... and in the next frame once more", tlo.inner_calls, checks + 1)
            lose(low, gone, other)
            clock = clock + 0.1
            local after = (tlo.call_patch(high, true))
            round_end_cb()
            return tostring(before) .. tostring(after)
        end
        eq("E4 taken: control, box still there", after_loss(function() end), "11")
        eq("E4 taken: another character holds it", after_loss(function(low, gone) gone[low] = true end), "10")
        eq("E4 taken: removed", after_loss(function(low) low.Removed = true end), "10")
        eq("E4 taken: emptied", after_loss(function(low) low.Condition = 0 end), "10")
        eq("E4 taken: loaded in another turret", after_loss(function(low, _, other)
            low.Container = other.loader
            other.loader.ContainedItems = { low }
        end), "10")
        eq("E4 taken: reserved by a swap", after_loss(function(low)
            local ok_send = TurretAmmoOrders.send(gunner_bot.ID, 1)
            eq("E4 taken: Send reserved it", tostring(ok_send)
                .. tostring(constructed_moves[#constructed_moves].box == low), "truetrue")
        end), "10")
    end

    -- E4 search: the game's own search (Character.FindItem from AIObjectiveLoadItem.Act), which offers each item once
    -- per pass, a few per frame, keeps the best and abandons the objective when a pass ends with nothing.
    do
        local function search(opts)
            start()
            local scab = make_cab()
            local scg = make_coil("Coilgun", {})
            local list = {}
            for i = 1, 40 do
                list[i] = scab
            end
            local boxes = {}
            for index, def in pairs(opts.boxes) do
                local box = make_box(def.pid or "physicoriumammobox", def.pct, {
                    container = def.x == nil and scab or nil, condition_pct = def.pct, x = def.x,
                })
                list[index], boxes[index] = box, box
            end
            items = { scg.turret, scg.loader, scab }
            for _, box in pairs(boxes) do
                items[#items + 1] = box
            end
            do_think(10)
            run_cmd({ "set", "1", "physicoriumammobox" })
            helper_b.WorldPosition = { X = 0, Y = 0 }
            local gone = {}
            local slo = make_load_obj(helper_b, scg.loader, scg.container, {
                reject_fn = function(it) return gone[it] == true or it == scab end,
                throw_target_item = opts.throw_target_item,
            })
            local index, best, best_score, resets, frame = 0, nil, 0, 0, 0
            slo.Reset = function()
                resets = resets + 1
                index, slo.Abandon = 0, false
            end
            local found = nil
            while found == nil and not slo.Abandon and frame < 100 do
                frame = frame + 1
                clock = clock + 1 / 60
                if opts.on_frame ~= nil then
                    opts.on_frame(frame, boxes, gone, helper_b)
                end
                do_think(1)
                if opts.after_think ~= nil then
                    opts.after_think(frame, boxes, gone)
                end
                if index == 0 then
                    best, best_score = nil, 0
                end
                for _ = 1, 4 do
                    index = index + 1
                    local it = list[index]
                    if it ~= nil and slo.IsValidContainable(it) then
                        local dist = math.abs(it.WorldPosition.X - helper_b.WorldPosition.X)
                        local score = it.ConditionPercentage / 100 * math.max(0, 1 - dist / 10000)
                        if score > best_score then
                            best, best_score = it, score
                        end
                    end
                end
                if index >= #list then
                    found, slo.Abandon = best, best == nil
                    if not opts.throw_target_item then
                        slo.targetItem = best
                    end
                end
            end
            if found ~= nil and opts.on_found ~= nil then
                opts.on_found(boxes, gone)
            end
            do_think(1)
            helper_b.WorldPosition = nil
            local name = "nothing"
            for i, box in pairs(boxes) do
                if box == found then
                    name = tostring(i)
                end
            end
            round_end_cb()
            return name .. " resets " .. resets
        end
        local two = { [5] = { pct = 80 }, [35] = { pct = 60 } }
        eq("E4 search: takes the emptiest box", search({ boxes = two }), "35 resets 0")
        local function take_35(frame, boxes, gone)
            if frame == 5 then
                gone[boxes[35]] = true
            end
        end
        eq("E4 search: emptiest box taken after the other was passed -> searched again",
            search({ boxes = two, on_frame = take_35 }), "5 resets 1")
        eq("E4 search: same with only another type left",
            search({
                boxes = { [5] = { pid = "coilgunammobox", pct = 50 }, [35] = { pct = 60 } }, on_frame = take_35,
            }),
            "5 resets 1")
        eq("E4 search: emptiest box reserved by Send after the other was passed", search({
            boxes = two,
            on_frame = function(frame, boxes)
                if frame == 5 then
                    eq("E4 search: Send took it", tostring((TurretAmmoOrders.send(gunner_bot.ID, 1)))
                        .. tostring(constructed_moves[#constructed_moves].box == boxes[35]), "truetrue")
                end
            end,
        }), "5 resets 1")
        eq("E4 search: the choice is cleared after another type was passed", search({
            boxes = { [5] = { pid = "coilgunammobox", pct = 90 }, [35] = { pct = 60 } },
            on_frame = function(frame)
                if frame == 5 then
                    run_cmd({ "clear", "1" })
                end
            end,
        }), "5 resets 1")
        eq("E4 search: box lost between think and the search, next lowest already passed", search({
            boxes = { [5] = { pct = 70 }, [18] = { pct = 80 }, [35] = { pct = 60 } },
            after_think = take_35,
        }), "5 resets 1")
        eq("E4 search: box lost once the bot goes for it -> no restart, the trip is the game's", search({
            boxes = two,
            on_found = function(boxes, gone) gone[boxes[35]] = true end,
        }), "35 resets 0")
        eq("E4 search: target cannot be read -> never restarted (it could cut off a trip)",
            search({ boxes = two, on_frame = take_35, throw_target_item = true }), "nothing resets 0")
        eq("E4 search: a box that comes and goes restarts the search 3 times at most", search({
            boxes = two,
            on_frame = function(frame, boxes, gone)
                gone[boxes[35]] = frame % 4 == 3 or nil
            end,
        }):match("resets %d+"), "resets 3")
        eq("E4 distance: the only box of the pick, 9500 away, still keeps another type out",
            search({ boxes = { [5] = { pid = "coilgunammobox", pct = 50 }, [35] = { pct = 60, x = 9500 } } }),
            "35 resets 0")
        eq("E4 distance: 10000 away the game cannot fetch it, so another type goes in",
            search({ boxes = { [5] = { pid = "coilgunammobox", pct = 50 }, [35] = { pct = 60, x = 10000 } } }),
            "5 resets 0")
    end

    -- E4 search: what was held back is forgotten when the search is over, so nothing is restarted later.
    do
        local function resets_after(prepare)
            start()
            local wcab = make_cab()
            local wcg = make_coil("Coilgun", {})
            local low = make_box("physicoriumammobox", 20, { container = wcab, condition_pct = 20 })
            local high = make_box("physicoriumammobox", 80, { container = wcab, condition_pct = 80 })
            items = { wcg.turret, wcg.loader, wcab, low, high }
            do_think(10)
            run_cmd({ "set", "1", "physicoriumammobox" })
            local resets = 0
            local function searching()
                local wlo = make_load_obj(helper_b, wcg.loader, wcg.container)
                wlo.Reset = function() resets = resets + 1 end
                wlo.call_patch(high, true)
                return wlo
            end
            prepare(searching, low)
            low.Removed = true
            clock = clock + 0.1
            do_think(1)
            round_end_cb()
            return resets
        end
        eq("E4 forget: control, still searching", resets_after(function(searching) searching() end), 1)
        eq("E4 forget: an objective the game gave up is left alone",
            resets_after(function(searching) searching().Abandon = true end), 0)
        eq("E4 forget: a finished one too", resets_after(function(searching) searching().IsCompleted = true end), 0)
        eq("E4 forget: after 30 s", resets_after(function(searching)
            searching()
            clock = clock + 31.0
            do_think(1)
        end), 0)
        eq("E4 forget: at the end of the round", resets_after(function(searching)
            searching()
            round_end_cb()
        end), 0)
        eq("E4 forget: 200 finished searches leave room for the next", resets_after(function(searching, low)
            for _ = 1, 200 do
                searching().targetItem = low
                do_think(1)
            end
            searching()
        end), 1)
    end

    -- E3 list age: a single-slot gun satisfied for over 2 minutes still reloads the pick in the frame it runs dry
    -- (its list is renewed meanwhile); a gun still holding another usable type sees a new box of the pick soon.
    do
        start()
        local acab = make_cab()
        local loaded = make_box("physicoriumammobox", 80, { condition_pct = 80 })
        local acg = make_coil("Coilgun", { loaded })
        loaded.Container = acg.loader
        local spare = make_box("physicoriumammobox", 60, { container = acab, condition_pct = 60 })
        items = { acg.turret, acg.loader, acab, loaded, spare }
        do_think(10)
        run_cmd({ "set", "1", "physicoriumammobox" })
        local aop = make_operate_objective(gunner_bot)
        for _ = 1, 26 do
            clock = clock + 5.0
            do_crew(acg, aop)
            do_think(5)
        end
        loaded.Condition = 0
        clock = clock + 0.05
        local an, afirst = do_crew(acg, aop)
        eq("E3 list age: satisfied over 2 min, runs dry -> fetch in that frame",
            tostring(an) .. tostring(afirst), "1false")
        eq("E3 list age: ... for the spare", constructed_moves[#constructed_moves].box, spare)
        round_end_cb()

        start()
        acab = make_cab()
        loaded = make_box("coilgunammobox", 80, { condition_pct = 80 })
        acg = make_coil("Coilgun", { loaded })
        loaded.Container = acg.loader
        items = { acg.turret, acg.loader, acab, loaded }
        do_think(10)
        run_cmd({ "set", "1", "physicoriumammobox" })
        aop = make_operate_objective(gunner_bot)
        local moves = #constructed_moves
        do_crew(acg, aop)
        items[#items + 1] = make_box("physicoriumammobox", 100, { container = acab, condition_pct = 100 })
        local waited = 0
        while #constructed_moves == moves and waited < 20 do
            clock = clock + 0.5
            waited = waited + 0.5
            do_crew(acg, aop)
            do_think(5)
        end
        check("E3 list age: another usable type loaded, new box of the pick fetched within 6 s", waited <= 6,
            tostring(waited))
        round_end_cb()

        -- The same with an empty box of the other type in the loader.
        start()
        acab = make_cab()
        loaded = make_box("coilgunammobox", 0, { condition_pct = 0 })
        acg = make_coil("Coilgun", { loaded })
        loaded.Container = acg.loader
        items = { acg.turret, acg.loader, acab, loaded }
        do_think(10)
        run_cmd({ "set", "1", "physicoriumammobox" })
        aop = make_operate_objective(gunner_bot)
        moves = #constructed_moves
        clock = clock + 3.0
        do_crew(acg, aop)
        items[#items + 1] = make_box("physicoriumammobox", 100, { container = acab, condition_pct = 100 })
        waited = 0
        while #constructed_moves == moves and waited < 20 do
            clock = clock + 0.5
            waited = waited + 0.5
            do_crew(acg, aop)
            do_think(5)
        end
        check("E3 list age: empty box of another type loaded, new box of the pick fetched within 6 s", waited <= 6,
            tostring(waited))
        round_end_cb()

        -- A railgun loader still holding another shell type acts on a 30 s old list at once: its next shot matters.
        start()
        acab = make_cab()
        local reg = make_box("railgunshell", 100, { condition_pct = 100 })
        local arg = make_rail("Railgun", { reg })
        reg.Container = arg.loader
        spare = make_box("nuclearshell", 100, { container = acab, condition_pct = 100 })
        items = { arg.turret, arg.loader, acab, reg, spare }
        do_think(10)
        clock = clock + 30.0
        run_cmd({ "set", "1", "nuclearshell" })
        aop = make_operate_objective(gunner_bot)
        an, afirst = do_crew(arg, aop)
        eq("E3 list age: railgun with another shell loaded uses a 30 s old list at once",
            tostring(an) .. tostring(afirst), "1false")
        eq("E3 list age: ... for the shell of the pick", constructed_moves[#constructed_moves].box, spare)
        round_end_cb()
    end

    -- F4: CurrentHull == nil and IsInteractable(bot) == false exclude spares; throwing reads count as passing.
    start()
    cab = make_cab()
    cg = make_coil("Coilgun", {})
    local hull_nil = make_box("physicoriumammobox", 50, { container = cab, current_hull = false })
    local no_int = make_box("physicoriumammobox", 60, { container = cab, interactable = false })
    local std_b = make_box("coilgunammobox", 100, { container = cab })
    items = { cg.turret, cg.loader, cab, hull_nil, no_int, std_b }
    do_think(10)
    run_cmd({ "set", "1", "physicoriumammobox" })
    local lo_f4 = make_load_obj(helper_b, cg.loader, cg.container)
    eq("F4: spares with nil CurrentHull or IsInteractable false are not counted -> non-pick accepted",
        lo_f4.call_patch(std_b, true), 0)
    -- Throwing CurrentHull and IsInteractable count as passing!
    local throw_f4 = make_box("physicoriumammobox", 70, { container = cab })
    throw_f4.CurrentHull = nil
    throw_f4.IsInteractable = function() error("int boom") end
    setmetatable(throw_f4, {
        __index = function(_, key)
            if key == "CurrentHull" then error("hull boom") end
            return nil
        end,
    })
    items[#items + 1] = throw_f4
    clock = clock + 5.0
    lo_f4.call_patch(std_b, true) -- old list (> 2 s) requests refresh scan
    do_think(10)
    local lo_f4_ok = make_load_obj(helper_b, cg.loader, cg.container)
    nl, vl = lo_f4_ok.call_patch(std_b, true)
    eq("F4: throwing CurrentHull / IsInteractable counts as passing -> rejects non-pick",
        tostring(nl) .. tostring(vl), "1false")
    round_end_cb()

    -- F1: loader ignored/unusable by one bot must NOT make mod forget the gun in reorder.known_turrets.
    start()
    local r1, nk1 = make_box("railgunshell", 100), make_box("nuclearshell", 100)
    local rg = make_rail("Railgun", { r1, nk1 })
    items = { rg.turret, rg.loader, r1, nk1 }
    run_cmd({ "set", "1", "nuclearshell" })
    do_think(10)
    -- Put pick behind r1, then have a bot that ignores the loader run CrewAIOperate.
    rg.container.Inventory.set_slots({ [0] = r1, [1] = nk1 })
    gunner_bot.AIController.IgnoredItems = { rg.loader }
    clock = clock + 0.5
    do_crew(rg, make_operate_objective(gunner_bot), gunner_bot)
    gunner_bot.AIController.IgnoredItems = {}
    -- Think pass after >= 1 s MUST still remember rg and reorder nk1 to slot 0!
    clock = clock + 2.0
    do_think(1)
    eq("F1: ignored loader by one bot did not forget gun -> think still reorders pick to slot 0",
        rg.container.Inventory.GetItemAt(0), nk1)
    round_end_cb()

    -- F2 slow-call log + T5 (get_pick_spares branches) + F9 (thrown GetItems reaches core_scan handler) +
    -- F10 (failed direct search) + T8 (clear all cache drop).
    start()
    cab = make_cab()
    rg = make_rail("Railgun", {})
    local other_rg = make_rail("Railgun 2", {})
    local s_reg = make_box("railgunshell", 100, { container = cab })
    local s_nuke = make_box("nuclearshell", 100, { container = cab })
    items = { rg.turret, rg.loader, other_rg.turret, other_rg.loader, cab, s_reg, s_nuke }
    do_think(10)
    run_cmd({ "set", "1", "nuclearshell" })
    -- Slow-call log for "load items" (F2).
    local fake_t = 0.0
    TurretAmmoOrders.clock = function()
        fake_t = fake_t + 0.020
        return fake_t
    end
    local lo_slow = make_load_obj(helper_b, rg.loader, rg.container)
    printed = {}
    lo_slow.call_patch(s_reg, true)
    check("F2: slow load items call logged", has_line(printed, "slow load items: "), table.concat(printed, "|"))
    TurretAmmoOrders.clock = function() return 0 end
    -- T5(a): old published list (> 2 s) used with 0 GetItems reads.
    clock = clock + 10.0
    sub_reads = 0
    local lo_t5a = make_load_obj(helper_b, rg.loader, rg.container)
    nl, vl = lo_t5a.call_patch(s_reg, true)
    eq("T5(a): old published list rejects non-pick", tostring(nl) .. tostring(vl), "1false")
    eq("T5(a): 0 GetItems reads when using old published list", sub_reads, 0)
    -- T5(b): spare moved into another turret loader is NOT counted.
    s_nuke.Container = other_rg.loader
    local lo_t5b = make_load_obj(helper_b, rg.loader, rg.container)
    eq("T5(b): spare moved into a turret loader is not counted -> returns nothing",
        lo_t5b.call_patch(s_reg, true), 0)
    s_nuke.Container = cab
    -- T8: clear all drops load_item.cache.
    local block_nuke = false
    local lo_t8 = make_load_obj(helper_b, rg.loader, rg.container, {
        reject_fn = function(it) return block_nuke and it == s_nuke end,
    })
    eq("T8 setup: rejects non-pick before clear all", (lo_t8.call_patch(s_reg, true)), 1)
    block_nuke = true
    run_cmd({ "clear", "all" })
    rg.turret.AddTag("ammowant:nuclearshell")
    eq("T8: clear all dropped load_item cache (now accepts non-pick)", lo_t8.call_patch(s_reg, true), 0)
    block_nuke = false
    -- F9 + T5(c): thrown GetItems in core scan reaches step_core_scan handler (logs error in core_scan, starts 30 s
    -- fallback, does NOT publish empty list), and T5(c) scan-failure fallback searches directly!
    local real_get_items = sub.GetItems
    local pub_before_f9 = select(2, TurretAmmoOrders.panel_snapshot())
    clock = clock + 10.0
    local lo_req = make_load_obj(helper_b, rg.loader, rg.container)
    lo_req.call_patch(s_reg, true) -- requests refresh pass because list is > 2 s old
    sub.GetItems = function() error("core getitems boom") end
    printed = {}
    do_think(1)
    check("F9: thrown GetItems reached core_scan handler and logged error",
        has_line(printed, "error in core_scan: ") and has_line(printed, "core getitems boom"),
        table.concat(printed, "|"))
    eq("F9: thrown GetItems did NOT publish empty list",
        select(2, TurretAmmoOrders.panel_snapshot()), pub_before_f9)
    -- Now core scan is in 30 s fallback, and old list has s_nuke removed while a new s_nuke2 is aboard:
    -- T5(c) must search directly!
    sub.GetItems = real_get_items
    s_nuke.Removed = true
    local s_nuke2 = make_box("nuclearshell", 100, { container = cab })
    items[#items + 1] = s_nuke2
    sub_reads = 0
    local lo_t5c = make_load_obj(helper_b, rg.loader, rg.container)
    nl, vl = lo_t5c.call_patch(s_reg, true)
    eq("T5(c): scan-failure fallback searches directly and finds new spare", tostring(nl) .. tostring(vl), "1false")
    eq("T5(c): direct search called GetItems once", sub_reads, 1)
    -- F10: failed direct search logs error, keeps 1 s limit, and does NOT cache "no ammo aboard" longer than that 1 s!
    round_end_cb() -- no published list -> direct search
    items = { rg.turret, rg.loader, cab, s_reg, s_nuke2 }
    local f10_reads = 0
    sub.GetItems = function()
        f10_reads = f10_reads + 1
        error("direct search boom")
    end
    local lo_f10 = make_load_obj(helper_b, rg.loader, rg.container)
    clock = 3500.0
    printed = {}
    eq("F10: failed direct search returns nothing", lo_f10.call_patch(s_reg, true), 0)
    check("F10: failed direct search reported through patch error path",
        has_line(printed, "error in AIObjectiveLoadItem.IsValidContainable: "), table.concat(printed, "|"))
    eq("F10: called GetItems once", f10_reads, 1)
    -- Call at +0.9 s (within 1 s limit) by a second objective, which has no cache entry of its own: does NOT call
    -- GetItems again, and does NOT cache "nothing aboard" for it!
    clock = 3500.9
    local lo_f10b = make_load_obj(helper_b, rg.loader, rg.container)
    eq("F10: within 1 s limit returns nothing without retrying", lo_f10b.call_patch(s_reg, true), 0)
    eq("F10: still 1 GetItems call within 1 s", f10_reads, 1)
    -- At +1.05 s (past the 1 s search limit, though only 0.15 s after the +0.9 s call!): retries immediately!
    sub.GetItems = real_get_items
    clock = 3501.05
    nl, vl = lo_f10.call_patch(s_reg, true)
    eq("F10: not blocked by cached 'no ammo aboard' past 1 s -> finds spare and rejects non-pick",
        tostring(nl) .. tostring(vl), "1false")
    nl, vl = lo_f10b.call_patch(s_reg, true)
    eq("F10: ... nor is the objective that asked at +0.9 s", tostring(nl) .. tostring(vl), "1false")
    round_end_cb()

    -- F3: multi-slot callout tracks every type that has been first; nuclear ahead of regular calls out nuclear when
    -- fired, and regular still gets its callout later; memory is bounded.
    do
        local mem = {}
        local reg_desc = { { identifier = "railgunshell", name = "Railgun Shell", condition = 100 } }
        local nuke_reg = {
            { identifier = "nuclearshell", name = "Nuclear Railgun Shell", condition = 100 },
            { identifier = "railgunshell", name = "Railgun Shell", condition = 100 },
        }
        eq("F3 pure: initial [regular] -> nil", logic.observe_loaded_ammo(mem, 1, reg_desc, 10, 10), nil)
        eq("F3 pure: nuclear moved first [nuclear, regular] -> nil",
            logic.observe_loaded_ammo(mem, 1, nuke_reg, 11, 11), nil)
        local rec_f3 = logic.observe_loaded_ammo(mem, 1, reg_desc, 12, 12)
        check("F3 pure: nuclear fired leaving [regular] -> reports nuclear",
            rec_f3 ~= nil and rec_f3.id == "nuclearshell" and rec_f3.change.id == "railgunshell")
        logic.finish_ammo_change(rec_f3)
        eq("F3 pure: nuclear settled, [regular] silent", logic.observe_loaded_ammo(mem, 1, reg_desc, 13, 13), nil)
        local can_desc = { { identifier = "railguncanistershell", name = "Canister Shell", condition = 100 } }
        local rec_reg = logic.observe_loaded_ammo(mem, 1, can_desc, 14, 14)
        check("F3 pure: regular later replaced by canister -> reports regular",
            rec_reg ~= nil and rec_reg.id == "railgunshell" and rec_reg.change.id == "railguncanistershell")
        logic.finish_ammo_change(rec_reg)
        -- Bounded memory check.
        local mem_b = {}
        for i = 1, 25 do
            logic.observe_loaded_ammo(mem_b, 1, { { identifier = "t" .. i, name = "T" .. i, condition = 100 } },
                100 + i, 100 + i)
        end
        check("F3 pure: tracked types per loader bounded by CALLOUT_MAX_TYPES",
            mem_b[1].type_count <= logic.CALLOUT_MAX_TYPES, tostring(mem_b[1].type_count))
    end
    -- F3 integration: [regular, regular] -> nuclear moved first -> fired -> callout for nuclear; then canister ->
    -- callout for regular!
    start()
    local r_a, r_b = make_box("railgunshell", 100), make_box("railgunshell", 100)
    local nk_last = make_box("nuclearshell", 100)
    local can_later = make_box("railguncanistershell", 100)
    rg = make_rail("Railgun", { r_a, r_b })
    items = { rg.turret, rg.loader, r_a, r_b, nk_last, can_later }
    local op_f3 = make_operate_objective(gunner_bot)
    do_crew(rg, op_f3)
    rg.container.Inventory.set_slots({ [0] = nk_last, [1] = r_a, [2] = r_b })
    clock = clock + 2.0
    do_crew(rg, op_f3)
    eq("F3 int: silent when nuclear moved ahead of regular", #spoken, 0)
    -- Fire the last nuclear shell (removed from sub too), leaving [regular, regular].
    nk_last.Removed = true
    rg.container.Inventory.set_slots({ [0] = r_a, [1] = r_b })
    clock = clock + 2.0
    do_crew(rg, op_f3)
    clock = clock + 2.0
    do_think(10)
    clock = clock + 2.0
    do_crew(rg, op_f3)
    eq("F3 int: one callout for fired last nuclear shell", #spoken, 1)
    check("F3 int: callout names nuclear -> railgun shell",
        string.find(spoken[1], "Nuclear Railgun Shell", 1, true) ~= nil
            and string.find(spoken[1], "Railgun Shell", 1, true) ~= nil,
        tostring(spoken[1]))
    -- Later, regular shells are used up and canister is loaded -> second callout for regular!
    r_a.Removed = true
    r_b.Removed = true
    rg.container.Inventory.set_slots({ [0] = can_later })
    clock = clock + 2.0
    do_crew(rg, op_f3)
    clock = clock + 2.0
    do_think(10)
    clock = clock + 2.0
    do_crew(rg, op_f3)
    eq("F3 int: regular shells still get their callout later", #spoken, 2)
    check("F3 int: second callout names railgun shell -> canister",
        string.find(spoken[2], "Railgun Shell", 1, true) ~= nil
            and string.find(spoken[2], "Canister", 1, true) ~= nil,
        tostring(spoken[2]))
    round_end_cb()

    -- F5: new sub with same numeric ID after (a) late scan on old sub with 0 turrets, and (b) unfinished pass.
    start()
    local old_sub = { ID = 555, GetItems = function() return {} end }
    Submarine.MainSub = old_sub
    do_think(10) -- late scan on old sub finds 0 turrets and publishes!
    local nr1, nnk = make_box("railgunshell", 100), make_box("nuclearshell", 100)
    local new_sub_items = {}
    local new_sub = { ID = 555, GetItems = function() return new_sub_items end }
    local new_rg = make_rail("NewRailgun", { nr1, nnk }, new_sub)
    new_rg.turret.AddTag("ammowant:nuclearshell")
    new_sub_items = { new_rg.turret, new_rg.loader, nr1, nnk }
    Submarine.MainSub = new_sub
    do_think(10)
    eq("F5 (0-turret old sub, same ID): new sub scanned and pick reordered to slot 0",
        new_rg.container.Inventory.GetItemAt(0), nnk)
    -- (b) Unfinished pass on old sub with same ID:
    round_end_cb()
    local big_old_items = {}
    for i = 1, 500 do
        big_old_items[i] = make_item({ id = 30000 + i, name = "wire", prefab_id = "wire", submarine = old_sub })
    end
    old_sub.GetItems = function() return big_old_items end
    Submarine.MainSub = old_sub
    do_think(1) -- starts pass on old_sub, unfinished (500 > FIRST_SCAN_ITEM_CAP 300)
    new_rg.container.Inventory.set_slots({ [0] = nr1, [1] = nnk })
    Submarine.MainSub = new_sub
    do_think(10)
    eq("F5 (unfinished pass on old sub, same ID): pass reset and new sub scanned & reordered",
        new_rg.container.Inventory.GetItemAt(0), nnk)
    Submarine.MainSub = sub
    round_end_cb()

    -- F8: Gunner and Send with unreadable ContainedItems and pick in slot 0 -> NO move!
    start()
    cab = make_cab()
    local nk_slot0 = make_box("nuclearshell", 100)
    local nk_spare = make_box("nuclearshell", 100, { container = cab })
    rg = make_rail("Railgun", { nk_slot0 })
    items = { rg.turret, rg.loader, nk_slot0, cab, nk_spare }
    run_cmd({ "mode", "1", "one" })
    run_cmd({ "set", "1", "nuclearshell" })
    do_think(10)
    -- Make ContainedItems throw while Inventory.GetItemAt(0) still returns nk_slot0 (as in real Barotrauma)!
    rg.container.Inventory.GetItemAt = function(slot)
        return slot == 0 and nk_slot0 or nil
    end
    rg.loader.ContainedItems = nil
    setmetatable(rg.loader, {
        __index = function(_, key)
            if key == "ContainedItems" then error("contained boom") end
            return nil
        end,
    })
    local mv_f8 = #constructed_moves
    do_crew(rg, make_operate_objective(gunner_bot))
    eq("F8 gunner: unreadable ContainedItems with pick in slot 0 -> no move", #constructed_moves, mv_f8)
    local ok_f8, msg_f8 = TurretAmmoOrders.send(helper_b.ID, 1)
    eq("F8 send: unreadable ContainedItems with pick in slot 0 -> false", ok_f8, false)
    check("F8 send: already_loaded message", string.find(msg_f8, "already_loaded", 1, true) ~= nil, tostring(msg_f8))
    eq("F8 send: no move constructed", #constructed_moves, mv_f8)
    -- Also when GetItemAt throws ("failed"): gunner and send both start no fetch!
    rg.container.Inventory.GetItemAt = function() error("slots boom") end
    do_crew(rg, make_operate_objective(gunner_bot))
    eq("F8 gunner: failed reorder starts no fetch", #constructed_moves, mv_f8)
    local ok_f8_fail = TurretAmmoOrders.send(helper_b.ID, 1)
    eq("F8 send: failed reorder returns false with no move",
        tostring(ok_f8_fail) .. tostring(#constructed_moves - mv_f8), "false0")
    round_end_cb()

    -- F11: finished refill swap whose reorder failed logs ", not yet the next shot".
    start()
    cab = make_cab()
    r1 = make_box("railgunshell", 100)
    nk1 = make_box("nuclearshell", 100, { container = cab })
    rg = make_rail("Railgun", { r1 })
    items = { rg.turret, rg.loader, r1, cab, nk1 }
    run_cmd({ "set", "1", "nuclearshell" })
    do_think(10)
    eq("F11 setup: send started", TurretAmmoOrders.send(helper_b.ID, 1), true)
    local mv_f11 = constructed_moves[#constructed_moves]
    rg.container.Inventory.set_slots({ [0] = r1, [1] = nk1 })
    rg.container.Inventory.TryPutItem = function() return false end
    mv_f11.IsCompleted = true
    clock = clock + 0.05
    printed = {}
    do_think(1)
    check("F11: failed reorder after completed swap logs ', not yet the next shot'",
        has_line(printed, "swap completed: Railgun (#" .. tostring(rg.turret.ID)
            .. ") loaded nuclearshell, not yet the next shot"),
        table.concat(printed, "|"))
    round_end_cb()

    -- F13 & T2: throwing GetItemAt and throwing Inventory -> 1 log line, round active, 5 s wait, retry after 5 s;
    -- unsupported loader (Inventory == nil) returns skip silently.
    for _, err_kind in ipairs({ "GetItemAt", "Inventory" }) do
        start()
        r1 = make_box("railgunshell", 100)
        nk1 = make_box("nuclearshell", 100)
        rg = make_rail("Railgun", { r1, nk1 })
        items = { rg.turret, rg.loader, r1, nk1 }
        local read_attempts = 0
        local should_throw = true
        local real_inv = rg.container.Inventory
        local real_get = real_inv.GetItemAt
        if err_kind == "GetItemAt" then
            real_inv.GetItemAt = function(slot)
                if slot == 0 then read_attempts = read_attempts + 1 end
                if should_throw then error("get_item_at boom") end
                return real_get(slot)
            end
        else
            rg.container.Inventory = nil
            setmetatable(rg.container, {
                __index = function(_, key)
                    if key == "Inventory" then
                        read_attempts = read_attempts + 1
                        if should_throw then error("inventory boom") end
                        return real_inv
                    end
                    return nil
                end,
            })
        end
        printed = {}
        print = function(line) printed[#printed + 1] = tostring(line) end
        TurretAmmoOrders.set(1, "nuclearshell")
        print = real_print
        eq("T2/F13 (" .. err_kind .. "): 1 error line logged", #printed, 1)
        check("T2/F13 (" .. err_kind .. "): error mentions reorder",
            has_line(printed, "error in reorder:"), table.concat(printed, "|"))
        eq("T2/F13 (" .. err_kind .. "): round stays active",
            select(2, TurretAmmoOrders.status_data()).mode, "active")
        -- Within 5 s: no retry!
        local attempts_after_first = read_attempts
        clock = clock + 2.0
        do_think(1)
        clock = clock + 2.5
        do_think(1)
        eq("T2/F13 (" .. err_kind .. "): no retry within 5 s", read_attempts, attempts_after_first)
        -- After 5 s: retries and reorders!
        should_throw = false
        clock = clock + 1.0
        do_think(1)
        eq("T2/F13 (" .. err_kind .. "): retried after 5 s and reordered pick to slot 0",
            real_get(0), nk1)
        round_end_cb()
    end
    -- Unsupported loader (Inventory == nil): silent skip, 0 error lines.
    start()
    r1 = make_box("railgunshell", 100)
    nk1 = make_box("nuclearshell", 100)
    rg = make_rail("Railgun", { r1, nk1 })
    rg.container.Inventory = nil
    items = { rg.turret, rg.loader, r1, nk1 }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    TurretAmmoOrders.set(1, "nuclearshell")
    print = real_print
    eq("F13: Inventory == nil returns skip silently (0 error lines)", #printed, 0)
    round_end_cb()

    -- T1: fired pick with other shells left leads to a new fetch (within 1 s decision cache window, T:1757).
    start()
    cab = make_cab()
    nk1 = make_box("nuclearshell", 100)
    r1 = make_box("railgunshell", 100)
    local nk2 = make_box("nuclearshell", 100, { container = cab })
    rg = make_rail("Railgun", { nk1, r1 })
    items = { rg.turret, rg.loader, nk1, r1, cab, nk2 }
    run_cmd({ "set", "1", "nuclearshell" })
    do_think(10)
    local op_t1 = make_operate_objective(gunner_bot)
    do_crew(rg, op_t1) -- caches already_loaded for 1 s
    -- Within 0.3 s (decision cache still valid!), nk1 is fired leaving [r1] (loader NOT dry!).
    nk1.Removed = true
    rg.container.Inventory.set_slots({ [0] = r1 })
    clock = clock + 0.3
    n, first = do_crew(rg, op_t1)
    eq("T1: fired pick with other shells left invalidates cache and starts fetch",
        tostring(n) .. tostring(first), "1false")
    eq("T1: fetched spare nuclear shell", constructed_moves[#constructed_moves].box, nk2)
    round_end_cb()

    -- T3 & F15: send with failing TryPutItem returns false + message + no move;
    -- F15: backed-off railgun holding pick behind another shell reorders before back-off refusal; pending stays first.
    start()
    cab = make_cab()
    r1 = make_box("railgunshell", 100)
    nk1 = make_box("nuclearshell", 100)
    nk2 = make_box("nuclearshell", 100, { container = cab })
    rg = make_rail("Railgun", { r1, nk1 })
    items = { rg.turret, rg.loader, r1, nk1, cab, nk2 }
    local real_try_put = rg.container.Inventory.TryPutItem
    rg.container.Inventory.TryPutItem = function() return false end
    rg.turret.AddTag("ammowant:nuclearshell")
    local mv_t3 = #constructed_moves
    local ok_t3, msg_t3 = TurretAmmoOrders.send(helper_b.ID, 1)
    eq("T3: send with failing TryPutItem returns false", ok_t3, false)
    eq("T3: send returns exact message", msg_t3,
        "could not reorder [1] Railgun (nuclearshell is already in the loader)")
    eq("T3: send constructed no move", #constructed_moves, mv_t3)
    -- F15: trigger back-off on rg, then put nk1 in slot 1 behind r1, fix TryPutItem -> send reorders before back-off!
    rg.container.Inventory.TryPutItem = real_try_put
    rg.container.Inventory.set_slots({ [0] = r1 })
    clock = clock + 10.0
    eq("F15 setup: send starts fetch", TurretAmmoOrders.send(helper_b.ID, 1), true)
    -- Pending-swap refusal stays first even if pick arrives before polling!
    rg.container.Inventory.set_slots({ [0] = r1, [1] = nk1 })
    -- Keep loader without nk1 briefly to trigger back-off, first test pending refusal with nk1 absent:
    rg.container.Inventory.set_slots({ [0] = r1 })
    local ok_pend, msg_pend = TurretAmmoOrders.send(helper_b.ID, 1)
    eq("F15: pending-swap refusal stays first", ok_pend, false)
    check("F15: pending message", string.find(msg_pend, "swap already pending", 1, true) ~= nil, tostring(msg_pend))
    constructed_moves[#constructed_moves].Abandon = true
    clock = clock + 0.05
    do_think(1) -- settles abandoned -> 30 s back-off!
    eq("F15 setup: turret is backed off", #select(2, TurretAmmoOrders.status_data()).backoffs, 1)
    rg.container.Inventory.set_slots({ [0] = r1, [1] = nk1 })
    local ok_f15, msg_f15 = TurretAmmoOrders.send(helper_b.ID, 1)
    eq("F15: backed-off railgun with pick in loader reorders instead of refusing", ok_f15, true)
    eq("F15: exact reorder message", msg_f15, "reordered [1] Railgun: nuclearshell is now the next shot")
    eq("F15: pick moved to slot 0", rg.container.Inventory.GetItemAt(0), nk1)
    round_end_cb()

    -- T6: shuttle railgun with a pick is left alone by the think pass (both never on main sub and moved off main sub).
    start()
    local shuttle_sub = { ID = 12999, GetItems = function() return {} end }
    local sr1, snk = make_box("railgunshell", 100, { sub = shuttle_sub }),
        make_box("nuclearshell", 100, { sub = shuttle_sub })
    local shuttle_rg = make_rail("ShuttleRail", { sr1, snk }, shuttle_sub)
    shuttle_rg.turret.AddTag("ammowant:nuclearshell")
    do_think(10)
    -- Gunner check runs on shuttle railgun (T:1282 must not remember it).
    do_crew(shuttle_rg, make_operate_objective(gunner_bot))
    shuttle_rg.container.Inventory.set_slots({ [0] = sr1, [1] = snk })
    clock = clock + 2.0
    do_think(1)
    eq("T6 (shuttle): think pass leaves off-main-sub railgun alone",
        shuttle_rg.container.Inventory.GetItemAt(0), sr1)
    -- Detaching a previously remembered main-sub railgun to a shuttle (T:1409 prunes it).
    local mr1, mnk = make_box("railgunshell", 100), make_box("nuclearshell", 100)
    rg = make_rail("MainRail", { mr1, mnk })
    items = { rg.turret, rg.loader, mr1, mnk }
    run_cmd({ "set", "1", "nuclearshell" })
    rg.turret.Submarine = shuttle_sub
    rg.container.Inventory.set_slots({ [0] = mr1, [1] = mnk })
    clock = clock + 2.0
    do_think(1)
    eq("T6 (detached to shuttle): think pass prunes and leaves it alone",
        rg.container.Inventory.GetItemAt(0), mr1)
    round_end_cb()

    -- F14 & T8: once-a-second reorder pass held back for at most one think by scan work, then runs on the next think.
    start()
    r1 = make_box("railgunshell", 100)
    nk1 = make_box("nuclearshell", 100)
    rg = make_rail("Railgun", { r1, nk1 })
    items = { rg.turret, rg.loader, r1, nk1 }
    for i = 1, 500 do
        items[#items + 1] = make_item({ id = 40000 + i, name = "wire", prefab_id = "wire", submarine = sub })
    end
    run_cmd({ "set", "1", "nuclearshell" })
    do_think(20) -- finish round-start scan
    -- Trigger a multi-think steady scan (500 > STEADY_ITEM_CAP 120 -> takes >= 5 thinks with did_scan_work == true)
    -- by requesting a pass via Load Items on an old list (> 2 s), with reorder interval also due!
    clock = clock + 5.0
    rg.container.Inventory.set_slots({ [0] = r1, [1] = nk1 })
    local lo_f14 = make_load_obj(helper_b, rg.loader, rg.container)
    lo_f14.call_patch(r1, true) -- old list (> 2 s) -> requests multi-think core scan
    do_think(1) -- Think 1: did_scan_work == true -> reorder held back!
    eq("F14/T8: reorder held back on first think with scan work", rg.container.Inventory.GetItemAt(0), r1)
    do_think(1) -- Think 2: did_scan_work STILL true -> reorder runs now!
    eq("F14/T8: reorder runs on second think even while scan work continues",
        rg.container.Inventory.GetItemAt(0), nk1)
    round_end_cb()

    -- F16: searching answer carries watch_container so loader running dry while searching triggers immediate recheck!
    start()
    cab = make_cab()
    local loaded_cg = make_box("coilgunammobox", 80)
    local spare_p = make_box("physicoriumammobox", 60, { container = cab })
    cg = make_coil("Coilgun", { loaded_cg })
    items = { cg.turret, cg.loader, loaded_cg, cab, spare_p }
    cg.turret.AddTag("ammowant:physicoriumammobox")
    local op_f16 = make_operate_objective(gunner_bot)
    -- No published scan yet -> evaluate_turret returns searching WITH watch_container!
    eq("F16: initial check returns searching (0 values)", do_crew(cg, op_f16), 0)
    do_think(10) -- finish scan
    -- Loader runs dry 0.05 s later (< 0.25 s interval): watch from searching catches it in this exact frame!
    loaded_cg.Condition = 0
    clock = clock + 0.05
    n, first = do_crew(cg, op_f16)
    eq("F16: watch armed by searching catches loader running dry in exact frame",
        tostring(n) .. tostring(first), "1false")
    round_end_cb()
end)()

-- Railgun Fill (default) and Load one mode (v0.6.0) -------------------------------------------
;(function()
    -- 1. Pure logic: mode tags, commands, top-up decisions, top-up waits, poll rules.
    eq("load mode: normalize", tostring(logic.normalize_load_mode(" FILL ")) .. " "
        .. tostring(logic.normalize_load_mode("One")) .. " " .. tostring(logic.normalize_load_mode("two")),
        "fill one nil")
    eq("load mode: default without tag is fill", logic.get_load_mode_from_tags("turret,ammowant:nuclearshell"), "fill")
    eq("load mode: ammoload:one tag", logic.get_load_mode_from_tags("turret,ammoload:one"), "one")
    local t_one, r_one, a_one = logic.replace_load_mode_in_tags({ "turret", "ammowant:nuclearshell" }, "one")
    eq("load mode: setting one adds ammoload:one and keeps ammowant",
        table.concat(t_one, ",") .. "|" .. #r_one .. "|" .. tostring(a_one),
        "turret,ammowant:nuclearshell,ammoload:one|0|ammoload:one")
    local t_keep = logic.replace_wanted_in_tags(t_one, "railguncanistershell")
    eq("load mode: changing wanted keeps ammoload:one",
        logic.get_load_mode_from_tags(t_keep) .. " " .. logic.get_wanted_from_tags(t_keep),
        "one railguncanistershell")
    local t_clr = logic.replace_wanted_in_tags(t_keep, nil)
    eq("load mode: clearing wanted keeps ammoload:one",
        logic.get_load_mode_from_tags(t_clr) .. " " .. tostring(logic.get_wanted_from_tags(t_clr)),
        "one nil")
    local t_fill, r_fill, a_fill = logic.replace_load_mode_in_tags(t_one, "fill")
    eq("load mode: setting fill writes no tag and removes ammoload:one",
        table.concat(t_fill, ",") .. "|" .. table.concat(r_fill, ",") .. "|" .. tostring(a_fill),
        "turret,ammowant:nuclearshell|ammoload:one|nil")

    local p_mode = logic.parse_command({ "mode", "5", "ONE" })
    eq("parse_command mode one", p_mode.cmd .. ":" .. tostring(p_mode.index) .. ":" .. tostring(p_mode.mode),
        "mode:5:one")
    local p_mode_f = logic.parse_command({ "mode", "2", "fill" })
    eq("parse_command mode fill", p_mode_f.cmd .. ":" .. tostring(p_mode_f.index) .. ":" .. tostring(p_mode_f.mode),
        "mode:2:fill")
    eq("parse_command mode bad mode -> error", logic.parse_command({ "mode", "1", "bogus" }).cmd, "error")
    eq("parse_command mode bad index -> error", logic.parse_command({ "mode", "0", "fill" }).cmd, "error")
    eq("parse_command mode missing arg -> error", logic.parse_command({ "mode", "1" }).cmd, "error")

    -- Fill vs Load one on both cap 6 (railgunloadersmall) and cap 5 (railgunloader).
    local one_nuke = {
        { identifier = "nuclearshell", condition = 100 },
        { identifier = "railgunshell", condition = 100 },
    }
    local five_nukes = {}
    local six_nukes = {}
    for i = 1, 5 do five_nukes[i] = { identifier = "nuclearshell", condition = 100 } end
    for i = 1, 6 do six_nukes[i] = { identifier = "nuclearshell", condition = 100 } end
    local mm, mr = logic.is_loader_mismatched("nuclearshell", 6, one_nuke, "refill")
    eq("Fill default: 1/6 needs top_up", tostring(mm) .. " " .. mr, "true top_up")
    mm, mr = logic.is_loader_mismatched("nuclearshell", 6, five_nukes, "refill", "fill")
    eq("Fill cap 6: 5/6 still needs top_up", tostring(mm) .. " " .. mr, "true top_up")
    mm, mr = logic.is_loader_mismatched("nuclearshell", 6, six_nukes, "refill", "fill")
    eq("Fill cap 6: 6/6 is already_loaded", tostring(mm) .. " " .. mr, "false already_loaded")
    mm, mr = logic.is_loader_mismatched("nuclearshell", 5, five_nukes, "refill", "fill")
    eq("Fill cap 5 (railgunloader): 5/5 is already_loaded", tostring(mm) .. " " .. mr, "false already_loaded")
    mm, mr = logic.is_swap_needed("nuclearshell", 6, one_nuke, { id = 1 }, "refill", "fill")
    eq("Fill is_swap_needed: needs_top_up", tostring(mm) .. " " .. mr, "true needs_top_up")
    mm, mr = logic.is_swap_needed("nuclearshell", 6, one_nuke, nil, "refill", "fill")
    eq("Fill is_swap_needed without spare: no_candidate", tostring(mm) .. " " .. mr, "false no_candidate")

    -- Poll rules for top-ups.
    local tst = logic.new_state()
    logic.start_pending_swap(tst, 50, 10.0, {
        wanted = "nuclearshell", bot_name = "Bob", turret_name = "Railgun",
        box_id = 701, is_refill = true, is_top_up = true,
    })
    local te = tst.pending[50]
    eq("B6: loader_has_wanted alone does NOT end top-up",
        logic.classify_pending_swap(te, 12.0, true, false, false, true, true, false, false), "pending")
    eq("B6: own shell in loader completes top-up",
        logic.classify_pending_swap(te, 12.0, true, true, false, true, true, true, false), "completed")
    eq("B6: full loader satisfies top-up early",
        logic.classify_pending_swap(te, 12.0, true, false, false, true, true, false, true), "externally_satisfied")
    eq("B6: completed without own shell and not full -> completed_lost",
        logic.classify_pending_swap(te, 12.0, true, true, false, true, true, false, false), "completed_lost")
    eq("B7: abandoned top-up classified as abandoned",
        logic.classify_pending_swap(te, 15.0, true, false, true, true, true, false, false), "abandoned")
    logic.set_topup_wait(tst, 50, 15.0, logic.TOPUP_WAIT_SECONDS)
    eq("B7: topup_wait active before 30 s", logic.is_topup_waiting(tst, 50, 44.9), true)
    eq("B7: topup_wait expires at 30 s", logic.is_topup_waiting(tst, 50, 45.0), false)
    eq("B7: topup_wait does NOT set turret backoff", logic.is_backed_off(tst, 50, 16.0), false)

    eq("format_list_entry Load one", logic.format_list_entry({
        index = 5, turret_name = "Railgun", loader_name = "Railgun Loader", capacity = 6,
        loader_mode = "refill", load_mode = "one", contained = {}, wanted = "nuclearshell", aboard_text = "none",
    }), "[5] Railgun | loader: Railgun Loader (cap 6, mode: Load one) | loaded: empty | wanted: nuclearshell"
        .. " | aboard: none")

    -- 2. Pure panel_model tests for Fill vs Load one.
    local pm = require("TurretAmmoOrders.panel_model")
    local function mk_rail_entry(overrides)
        local e = {
            index = 5, turret_id = 500, turret_name = "Railgun",
            loader_name = "Railgun Loader", capacity = 6, loader_mode = "refill", load_mode = "fill",
            contained = {
                { identifier = "nuclearshell", name = "Nuclear Railgun Shell", condition = 100, condition_pct = 100 },
                { identifier = "railgunshell", name = "Railgun Shell", condition = 100, condition_pct = 100 },
            },
            wanted = "nuclearshell", wanted_name = "Nuclear Railgun Shell",
            aboard = { { identifier = "nuclearshell", name = "Nuclear Railgun Shell", count = 4 } },
            manned_by = { kind = "unmanned" },
        }
        for k, v in pairs(overrides or {}) do e[k] = v end
        return e
    end
    local bots_one = { { id = 1, name = "Bob", label = "Bob" } }
    local r_part = pm.build_row(mk_rail_entry(), bots_one)
    eq("E1: Fill part-full Ready shows (n/cap)", r_part.status_text .. "|" .. r_part.status_color,
        "Ready: Nuclear Railgun Shell (1/6)|green")
    eq("D1: Fill part-full offers Send", tostring(r_part.show_send) .. tostring(r_part.send_enabled), "truetrue")
    eq("A4: refill row has Mode: Fill button", r_part.show_mode_btn and r_part.mode_btn_text, "Mode: Fill")
    check("A4: mode button tooltip explains Fill and Load one",
        type(r_part.mode_btn_tooltip) == "string"
            and string.find(r_part.mode_btn_tooltip, "Fill", 1, true) ~= nil
            and string.find(r_part.mode_btn_tooltip, "Load one", 1, true) ~= nil)
    local r_cap5 = pm.build_row(mk_rail_entry({ capacity = 5 }), bots_one)
    eq("E1: Fill cap 5 shows (1/5)", r_cap5.status_text, "Ready: Nuclear Railgun Shell (1/5)")
    local r_full = pm.build_row(mk_rail_entry({ contained = six_nukes }), bots_one)
    eq("E1: Fill full Ready omits (n/cap)", r_full.status_text .. "|" .. r_full.status_color,
        "Ready: Nuclear Railgun Shell|green")
    eq("D1: Fill full does not offer Send", r_full.show_send, false)
    local r_job = pm.build_row(mk_rail_entry({ send_job_bot = "Bob", aboard = {} }), bots_one)
    eq("D4: Send job shows is filling (n/cap) orange even between trips",
        r_job.status_text .. "|" .. r_job.status_color, "Bob is filling Nuclear Railgun Shell (1/6)|orange")
    eq("D4: Send stays shown and disabled while job runs",
        tostring(r_job.show_send) .. tostring(r_job.send_enabled), "truefalse")
    local r_topup = pm.build_row(mk_rail_entry({
        manned_by = { kind = "bot", name = "Artie" }, pending_bot = "Artie", pending_is_top_up = true,
    }), bots_one)
    eq("E1: gunner top-up shows is filling (n/cap) orange",
        r_topup.status_text .. "|" .. r_topup.status_color, "Artie is filling Nuclear Railgun Shell (1/6)|orange")
    local r_first = pm.build_row(mk_rail_entry({
        manned_by = { kind = "bot", name = "Artie" }, pending_bot = "Artie", pending_is_top_up = false,
        contained = { { identifier = "railgunshell", name = "Railgun Shell", condition = 100 } },
    }), bots_one)
    eq("E1: gunner first trip still shows is swapping to",
        r_first.status_text .. "|" .. r_first.status_color, "Artie is swapping to Nuclear Railgun Shell|orange")
    local row_one = pm.build_row(mk_rail_entry({ load_mode = "one" }), bots_one)
    eq("A4: Load one button text", row_one.mode_btn_text, "Mode: Load one")
    eq("A4: non-refill single-slot row has no mode button",
        pm.build_row({
            index = 1, turret_id = 100, turret_name = "Coilgun", loader_name = "Coilgun Loader",
            capacity = 1, loader_mode = "single", contained = {}, aboard = {}, manned_by = { kind = "unmanned" },
        }, bots_one).show_mode_btn, false)

    -- 3. Realistic game-behaving integration harness (MoveItem + Inventory + Drop + StoreItem).
    local next_id = 50000
    local function nid()
        next_id = next_id + 1
        return next_id
    end

    local function make_realistic_env(env_opts)
        env_opts = env_opts or {}
        local items = {}
        local sub = { ID = 777, GetItems = function() return items end }
        local spoken = {}
        local store_item_calls = {}
        local dropped_with_dropper = 0
        local drop_fail_mode = false

        local function make_sim_bot(name)
            local b = make_bot(name, true, true)
            b._held = {}
            b._standing_order = false
            b.Submarine = sub
            b.Inventory = { Owner = b }
            b.HasItem = function(it) return b._held[it] == true end
            b.Speak = function(_, msg) spoken[#spoken + 1] = tostring(msg) end
            b.AIController.StoreItem = function(it)
                -- Cleanup objectives cap at priority 59; bots with a standing order (60-70) never run them.
                store_item_calls[#store_item_calls + 1] = {
                    bot = b, item = it, ran = b._standing_order ~= true,
                }
            end
            return b
        end

        local gunner_b = make_sim_bot("Gina Gunner")
        local helper_b = make_sim_bot("Hank Helper")
        local extra_b = make_sim_bot("Ivan Idle")

        local function make_sim_container(name, prefab_id, tags, cap, accept_tag, cx, cy)
            local item, cont = make_loader(nid(), name, prefab_id, tags, cap, accept_tag, sub, cx or 50, cy or 0, {})
            cont.Inventory.CanBePut = function(it)
                if not cont.CanBeContained(it) then
                    return false
                end
                for s = 0, cap - 1 do
                    if cont.Inventory.GetItemAt(s) == nil then
                        return true
                    end
                end
                return false
            end
            return item, cont
        end

        local function make_sim_shell(pid, cond, container_item)
            local sh = make_ammo_box(nid(), pid, cond or 100, sub, 50, 0, { condition_pct = cond or 100 })
            sh.IsOwnedBy = function(ch)
                return ch ~= nil and ch._held ~= nil and ch._held[sh] == true
            end
            sh.Drop = function(dropper)
                if drop_fail_mode then
                    return
                end
                if dropper ~= nil then
                    dropped_with_dropper = dropped_with_dropper + 1
                end
                local prev_inv = sh.ParentInventory
                if prev_inv ~= nil and prev_inv._remove_item ~= nil then
                    prev_inv._remove_item(sh)
                end
                if dropper ~= nil and dropper._held ~= nil then
                    sh.Container = nil
                    sh.ParentInventory = dropper.Inventory
                    dropper._held[sh] = true
                else
                    if prev_inv ~= nil and prev_inv.Owner ~= nil and prev_inv.Owner._held ~= nil then
                        prev_inv.Owner._held[sh] = nil
                    end
                    sh.Container = nil
                    sh.ParentInventory = nil
                end
            end
            if container_item ~= nil then
                local c = container_item.GetComponentString("ItemContainer")
                for s = 0, c.Capacity - 1 do
                    if c.Inventory.GetItemAt(s) == nil then
                        c.Inventory._set_slot(s, sh)
                        break
                    end
                end
            end
            return sh
        end

        local function make_sim_railgun(name, cap, loaded_shells)
            local pref = cap == 5 and "railgunloader" or "railgunloadersmall"
            local l_item, l_cont = make_sim_container(
                name .. " Loader", pref,
                { "railgunequipment", "railgunammosource", "turretammosource", "railgunammoloader" },
                cap or 6, "railgunammo"
            )
            for idx, sh in ipairs(loaded_shells or {}) do
                l_cont.Inventory._set_slot(idx - 1, sh)
            end
            local t_item, t_comp = make_turret(
                nid(), name, "railgun", { "turret", "slowturret", "largeturret" }, sub, { l_item }
            )
            t_comp.currentTarget = nil
            return { turret = t_item, comp = t_comp, loader = l_item, container = l_cont }
        end

        setup_stubs({
            client = true,
            is_multiplayer = false,
            main_sub = sub,
            characters = { gunner_b, helper_b, extra_b },
            fail_turret_target = env_opts.fail_turret_target,
        })

        -- Realistic AIObjectiveMoveItem stub:
        --   - throws when a Lua function is assigned to RemoveExistingPredicate;
        --   - step_pickup moves box into bot's hands;
        --   - step_put inserts into lowest free slot; when full:
        --       RemoveExistingWhenNecessary == true  -> removes LOWEST slot (slot 0), drops it, calls StoreItem;
        --       RemoveExistingWhenNecessary == false -> refuses shell and abandons!
        local all_moves = {}
        local failing_target = nil
        local real_create_static = LuaUserData.CreateStatic
        LuaUserData.CreateStatic = function(type_name)
            if type_name == "Barotrauma.AIObjectiveMoveItem" then
                return {
                    __new = function(character, box, objective_manager, source_container, target_container)
                        if failing_target ~= nil and target_container == failing_target then
                            error("move_item ctor boom")
                        end
                        local backing = {
                            character = character,
                            box = box,
                            objectiveManager = objective_manager,
                            sourceContainer = source_container,
                            targetContainer = target_container,
                            IsCompleted = false,
                            Abandon = false,
                            DropIfFails = true,
                            Equip = false,
                            RemoveExistingWhenNecessary = false,
                            RemoveExistingMax = nil,
                            StoreRemovedItems = false,
                            Identifier = { Value = "move item" },
                            _clr_type = "Barotrauma.AIObjectiveMoveItem",
                            _picked_up = false,
                        }
                        local move_obj = setmetatable({}, {
                            __index = backing,
                            __newindex = function(_, key, val)
                                if key == "RemoveExistingPredicate" and type(val) == "function" then
                                    error("cannot convert Lua function to System.Func`2"
                                        .. "[Barotrauma.Item,System.Boolean]")
                                end
                                if key == "Abandon" and val == true and not backing.Abandon then
                                    if backing.DropIfFails == true and character._held ~= nil
                                        and character._held[box] == true then
                                        character._held[box] = nil
                                        box.Container = nil
                                        box.ParentInventory = nil
                                    end
                                end
                                backing[key] = val
                            end,
                        })
                        function move_obj._step_pickup()
                            if backing.IsCompleted or backing.Abandon then
                                return false
                            end
                            local prev_inv = box.ParentInventory
                            if prev_inv ~= nil and prev_inv._remove_item ~= nil then
                                prev_inv._remove_item(box)
                            end
                            box.Container = nil
                            box.ParentInventory = character.Inventory
                            character._held[box] = true
                            backing._picked_up = true
                            return true
                        end
                        function move_obj._step_put()
                            if backing.IsCompleted or backing.Abandon then
                                return false
                            end
                            local inv = target_container.Inventory
                            local cap = target_container.Capacity
                            local free_slot = nil
                            for s = 0, cap - 1 do
                                if inv.GetItemAt(s) == nil then
                                    free_slot = s
                                    break
                                end
                            end
                            if free_slot == nil then
                                if backing.RemoveExistingWhenNecessary == true then
                                    -- Mirror UnequipContainedItems: removes LOWEST slot (slot 0)!
                                    local victim = inv.GetItemAt(0)
                                    if victim ~= nil then
                                        inv._remove_item(victim)
                                        victim.Container = nil
                                        victim.ParentInventory = nil
                                        if backing.StoreRemovedItems == true and character.AIController ~= nil
                                            and character.AIController.StoreItem ~= nil then
                                            character.AIController.StoreItem(victim)
                                        end
                                        free_slot = 0
                                    end
                                else
                                    -- Full and RemoveExistingWhenNecessary == false -> refuse & abandon!
                                    character._held[box] = nil
                                    box.Container = nil
                                    box.ParentInventory = nil
                                    backing.Abandon = true
                                    return false
                                end
                            end
                            character._held[box] = nil
                            inv._set_slot(free_slot, box)
                            backing.IsCompleted = true
                            return true
                        end
                        all_moves[#all_moves + 1] = move_obj
                        return move_obj
                    end,
                }
            end
            return real_create_static(type_name)
        end

        load_autorun()
        local env = {
            sub = sub,
            items = items,
            gunner = gunner_b,
            helper = helper_b,
            extra = extra_b,
            moves = all_moves,
            spoken = spoken,
            store_item_calls = store_item_calls,
            make_container = make_sim_container,
            make_shell = make_sim_shell,
            make_railgun = make_sim_railgun,
            crew_cb = patches["turretammo.crewaioperate.before"].callback,
            think_cb = hook_adds["think/turretammo.think"],
            round_end_cb = hook_adds["roundEnd/turretammo.roundend"],
            stop_cb = hook_adds["stop/turretammo.stop"],
            cmd_fn = commands["turretammo"].fn,
            get_dropped_with_dropper = function() return dropped_with_dropper end,
            set_drop_fail = function(v) drop_fail_mode = v end,
            fail_moves_to = function(item)
                failing_target = item ~= nil and item.GetComponentString("ItemContainer") or nil
            end,
            run_cmd = function(args)
                printed = {}
                print = function(line) printed[#printed + 1] = tostring(line) end
                commands["turretammo"].fn(args)
                print = real_print
                return printed
            end,
            do_think = function(n, capture)
                local out = {}
                if not capture then
                    print = function(line) out[#out + 1] = tostring(line) end
                else
                    printed = {}
                    print = function(line) printed[#printed + 1] = tostring(line); out[#out + 1] = tostring(line) end
                end
                for _ = 1, (n or 1) do
                    hook_adds["think/turretammo.think"]()
                end
                print = real_print
                return out
            end,
            do_crew = function(rg, op, bot)
                local pt = { character = bot or gunner_b, objective = op, PreventExecution = false }
                print = function(line) printed[#printed + 1] = tostring(line) end
                local r = patches["turretammo.crewaioperate.before"].callback(rg.comp, pt)
                print = real_print
                return r, pt
            end,
        }
        return env
    end

    -- Verify stub itself enforces RemoveExistingPredicate and RemoveExistingWhenNecessary rules.
    do
        local env = make_realistic_env()
        local rack = env.make_container("Rack", "railgunammocontainer", { "railgunammocontainer" }, 6, "railgunammo")
        local old0 = env.make_shell("railgunshell", 100)
        local old1 = env.make_shell("railgunshell", 100)
        local rg = env.make_railgun("Railgun", 2, { old0, old1 })
        local spare = env.make_shell("nuclearshell", 100, rack)
        local ctor = LuaUserData.CreateStatic("Barotrauma.AIObjectiveMoveItem")
        local m1 = ctor.__new(env.helper, spare, env.helper.AIController.ObjectiveManager, nil, rg.container)
        local ok_pred = pcall(function() m1.RemoveExistingPredicate = function() return true end end)
        eq("stub: assigning Lua function to RemoveExistingPredicate throws", ok_pred, false)
        m1.RemoveExistingWhenNecessary = false
        m1._step_pickup()
        m1._step_put()
        eq("stub: full + RemoveExistingWhenNecessary=false refuses and abandons",
            tostring(m1.Abandon) .. tostring(m1.IsCompleted), "truefalse")
        -- With RemoveExistingWhenNecessary=true, removes LOWEST slot (slot 0 = old0).
        local m2 = ctor.__new(env.helper, spare, env.helper.AIController.ObjectiveManager, nil, rg.container)
        m2.RemoveExistingWhenNecessary = true
        m2._step_pickup()
        m2._step_put()
        eq("stub: full + RemoveExistingWhenNecessary=true removes slot 0",
            tostring(m2.IsCompleted) .. tostring(old0.Container == nil)
                .. tostring(rg.container.Inventory.GetItemAt(0) == spare)
                .. tostring(rg.container.Inventory.GetItemAt(1) == old1),
            "truetruetruetrue")
        env.round_end_cb()
    end

    -- Helper: run one realistic gunner simulation step (complete active sub-objective in 2 frames with think between).
    local function sim_gunner_fill(env, rg, op, max_cycles)
        local choice_removed = false
        local wanted_id = "nuclearshell"
        for _ = 1, (max_cycles or 40) do
            -- Advance 2.0 s of idle gunner checks so the 1.5 s clear window passes when no target.
            for _ = 1, 9 do
                if #op.SubObjectives > 0 then
                    break
                end
                clock = clock + 0.25
                env.do_crew(rg, op)
                env.do_think(1)
            end
            if #op.SubObjectives == 0 then
                break
            end
            local step_mv = op.SubObjectives[1]
            step_mv._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops highest non-choice slot if full while bot holds shell
            -- Verify no usable choice shell was ever dropped from loader!
            for _, it in ipairs(env.items) do
                if it.Prefab.Identifier.Value == wanted_id and it.Container == nil
                    and it.ParentInventory == nil and it.Condition > 0 then
                    choice_removed = true
                end
            end
            step_mv._step_put()
            table.remove(op.SubObjectives, 1)
            clock = clock + 0.05
            env.do_think(1) -- settles swap/store!
        end
        return choice_removed
    end

    -- Helper: run one realistic Send simulation loop.
    local function sim_send_fill(env, max_steps)
        local choice_removed = false
        local wanted_id = "nuclearshell"
        local last_idx = 0
        for _ = 1, (max_steps or 40) do
            if #env.moves == last_idx then
                clock = clock + 0.1
                env.do_think(2)
                if #env.moves == last_idx then
                    break
                end
            end
            last_idx = #env.moves
            local send_mv = env.moves[last_idx]
            if not send_mv.IsCompleted and not send_mv.Abandon then
                send_mv._step_pickup()
                clock = clock + 0.05
                env.do_think(1) -- top-up drop runs here
                for _, it in ipairs(env.items) do
                    if it.Prefab.Identifier.Value == wanted_id and it.Container == nil
                        and it.ParentInventory == nil and it.Condition > 0 then
                        choice_removed = true
                    end
                end
                send_mv._step_put()
                clock = clock + 0.05
                env.do_think(2) -- settles and starts next store/top-up trip!
            end
        end
        return choice_removed
    end

    -- Helper: advance thinks and execute active top-level MoveItem objectives on bots.
    -- Bots with a standing order (priority 60-70) only execute moves with BasePriority > 70 (and never StoreItem).
    local function sim_top_level_moves(env, max_ticks, step_dt)
        local dt = step_dt or 0.5
        local executed = 0
        local bots_all = { env.gunner, env.helper, env.extra }
        for _ = 1, (max_ticks or 30) do
            clock = clock + dt
            env.do_think(1)
            for _, bot in ipairs(bots_all) do
                if bot ~= nil and not bot.IsDead and not bot.Removed then
                    local objs = bot.AIController.ObjectiveManager.Objectives
                    for _, obj in ipairs(objs) do
                        if obj ~= nil and obj._step_pickup ~= nil and not obj.IsCompleted and not obj.Abandon then
                            local prio = obj.BasePriority or 0
                            if not bot._standing_order or prio > 70 then
                                obj._step_pickup()
                                clock = clock + 0.05
                                env.do_think(1)
                                obj._step_put()
                                executed = executed + 1
                                clock = clock + 0.05
                                env.do_think(1)
                                break
                            end
                        end
                    end
                end
            end
        end
        return executed
    end

    -- 4. Full mixed loader [old x6] -> [choice x6], for a gunner (cap 6 + callout silence + cap 5 railgunloader).
    for _, cap in ipairs({ 6, 5 }) do
        local env = make_realistic_env()
        local rack = env.make_container("Railgun Shell Rack", "railgunammocontainer",
            { "railgunammocontainer" }, cap, "railgunammo")
        local olds = {}
        local spares = {}
        for i = 1, cap do
            olds[i] = env.make_shell("railgunshell", 100)
            spares[i] = env.make_shell("nuclearshell", 100, rack)
        end
        local rg = env.make_railgun("Railgun", cap, olds)
        env.items[#env.items + 1] = rg.turret
        env.items[#env.items + 1] = rg.loader
        env.items[#env.items + 1] = rack
        for i = 1, cap do
            env.items[#env.items + 1] = olds[i]
            env.items[#env.items + 1] = spares[i]
        end
        env.do_think(10) -- initial scan
        local op = make_operate_objective(env.gunner)
        -- Observe initial [old x cap] for callout memory.
        clock = clock + 1.0
        env.do_crew(rg, op)
        env.run_cmd({ "set", "1", "nuclearshell" })
        local choice_removed = sim_gunner_fill(env, rg, op, 40)
        eq("Fill gunner (cap " .. cap .. "): choice was never removed", choice_removed, false)
        eq("Fill gunner (cap " .. cap .. "): Drop(nil) always used (never with dropper)",
            env.get_dropped_with_dropper(), 0)
        local loaded_nukes = 0
        for s = 0, cap - 1 do
            local it = rg.container.Inventory.GetItemAt(s)
            if it ~= nil and it.Prefab.Identifier.Value == "nuclearshell" then
                loaded_nukes = loaded_nukes + 1
            end
        end
        eq("Fill gunner (cap " .. cap .. "): all slots hold choice", loaded_nukes, cap)
        local returned_olds = 0
        for i = 1, cap do
            if olds[i].Container == rack then
                returned_olds = returned_olds + 1
            end
        end
        eq("Fill gunner (cap " .. cap .. "): every usable old shell back in rack", returned_olds, cap)
        -- Verify top-up moves used RemoveExistingWhenNecessary = false while first move used true!
        eq("B1: first trip used RemoveExistingWhenNecessary=true", env.moves[1].RemoveExistingWhenNecessary, true)
        local saw_topup_false = false
        for idx = 2, #env.moves do
            if env.moves[idx].targetContainer == rg.container then
                eq("B3: top-up move #" .. idx .. " has RemoveExistingWhenNecessary=false",
                    env.moves[idx].RemoveExistingWhenNecessary, false)
                saw_topup_false = true
            end
        end
        eq("B3: saw top-up moves", saw_topup_false, true)
        -- Advance callout checks & fresh scans -> out-of-ammo callout must NOT fire!
        clock = clock + 2.0
        env.do_crew(rg, op)
        clock = clock + 2.0
        env.do_think(10)
        clock = clock + 2.0
        env.do_crew(rg, op)
        eq("E2 (cap " .. cap .. "): no out-of-ammo callout when old shells were removed and are aboard",
            #env.spoken, 0)
        env.round_end_cb()
    end

    -- 5. Full mixed loader [old x6] -> [choice x6], for ONE Send (cap 6 and cap 5).
    for _, cap in ipairs({ 6, 5 }) do
        local env = make_realistic_env()
        local rack = env.make_container("Railgun Shell Rack", "railgunammocontainer",
            { "railgunammocontainer" }, cap, "railgunammo")
        local olds = {}
        local spares = {}
        for i = 1, cap do
            olds[i] = env.make_shell("railgunshell", 100)
            spares[i] = env.make_shell("nuclearshell", 100, rack)
        end
        local rg = env.make_railgun("Railgun", cap, olds)
        env.items[#env.items + 1] = rg.turret
        env.items[#env.items + 1] = rg.loader
        env.items[#env.items + 1] = rack
        for i = 1, cap do
            env.items[#env.items + 1] = olds[i]
            env.items[#env.items + 1] = spares[i]
        end
        env.do_think(10)
        env.run_cmd({ "set", "1", "nuclearshell" })
        local ok_s, msg_s = TurretAmmoOrders.send(env.helper.ID, 1)
        eq("Fill Send (cap " .. cap .. "): started", ok_s, true)
        check("Fill Send (cap " .. cap .. "): reply", string.find(msg_s, "sent Hank Helper", 1, true) ~= nil)
        -- While job is running, a second Send to the same turret is refused.
        local ok_dup, msg_dup = TurretAmmoOrders.send(env.extra.ID, 1)
        eq("D3: second Send to same turret refused", ok_dup, false)
        check("D3: refusal has clear message", type(msg_dup) == "string" and #msg_dup > 0)
        local choice_removed = sim_send_fill(env, 40)
        eq("Fill Send (cap " .. cap .. "): choice never removed", choice_removed, false)
        local loaded_nukes = 0
        for s = 0, cap - 1 do
            local it = rg.container.Inventory.GetItemAt(s)
            if it ~= nil and it.Prefab.Identifier.Value == "nuclearshell" then
                loaded_nukes = loaded_nukes + 1
            end
        end
        eq("Fill Send (cap " .. cap .. "): all slots hold choice", loaded_nukes, cap)
        local returned_olds = 0
        for i = 1, cap do
            if olds[i].Container == rack then
                returned_olds = returned_olds + 1
            end
        end
        eq("Fill Send (cap " .. cap .. "): every usable old shell back in rack", returned_olds, cap)
        local _, st_data = TurretAmmoOrders.status_data()
        local saw_finish = false
        for _, ev in ipairs(st_data.events) do
            if string.find(ev.message, "send finished: Railgun holds " .. cap .. " of " .. cap .. " nuclearshell",
                1, true) ~= nil then
                saw_finish = true
            end
        end
        eq("D2 (cap " .. cap .. "): logged exact send finished line", saw_finish, true)
        env.round_end_cb()
    end

    -- 6. Only three spares: three loaded, first, other shells stay, no more trips (gunner + Send).
    for _, mode_kind in ipairs({ "gunner", "send" }) do
        local env = make_realistic_env()
        local rack = env.make_container("Rack", "railgunammocontainer", { "railgunammocontainer" }, 6, "railgunammo")
        local olds = {}
        for i = 1, 6 do olds[i] = env.make_shell("railgunshell", 100) end
        local spares = {}
        for i = 1, 3 do spares[i] = env.make_shell("nuclearshell", 100, rack) end
        local rg = env.make_railgun("Railgun", 6, olds)
        env.items[#env.items + 1] = rg.turret
        env.items[#env.items + 1] = rg.loader
        env.items[#env.items + 1] = rack
        for i = 1, 6 do env.items[#env.items + 1] = olds[i] end
        for i = 1, 3 do env.items[#env.items + 1] = spares[i] end
        env.do_think(10)
        env.run_cmd({ "set", "1", "nuclearshell" })
        if mode_kind == "gunner" then
            local op = make_operate_objective(env.gunner)
            sim_gunner_fill(env, rg, op, 30)
            local moves_done = #env.moves
            for _ = 1, 10 do
                clock = clock + 0.5
                env.do_crew(rg, op)
                env.do_think(1)
            end
            eq("3 spares (gunner): no more trips after 3", #env.moves, moves_done)
        else
            eq("3 spares (send): started", TurretAmmoOrders.send(env.helper.ID, 1), true)
            sim_send_fill(env, 30)
            local moves_done = #env.moves
            clock = clock + 2.0
            env.do_think(5)
            eq("3 spares (send): no more trips after 3", #env.moves, moves_done)
        end
        local nuke_cnt, old_cnt, rack_old_cnt = 0, 0, 0
        for s = 0, 5 do
            local it = rg.container.Inventory.GetItemAt(s)
            if it ~= nil then
                if it.Prefab.Identifier.Value == "nuclearshell" then nuke_cnt = nuke_cnt + 1
                elseif it.Prefab.Identifier.Value == "railgunshell" then old_cnt = old_cnt + 1 end
            end
        end
        for i = 1, 6 do if olds[i].Container == rack then rack_old_cnt = rack_old_cnt + 1 end end
        eq("3 spares (" .. mode_kind .. "): 3 choice loaded, 3 old stay, 3 old back in rack",
            nuke_cnt .. "/" .. old_cnt .. "/" .. rack_old_cnt, "3/3/3")
        eq("3 spares (" .. mode_kind .. "): choice is first (slot 0)",
            rg.container.Inventory.GetItemAt(0).Prefab.Identifier.Value, "nuclearshell")
        env.round_end_cb()
    end

    -- 7. Target rules: no top-up/store with target, 1.5 s clear wait, stale field after trip / >1 s gap,
    --    first trip ignores target, started trip is NOT called off when target appears.
    do
        local env = make_realistic_env()
        local rack = env.make_container("Rack", "railgunammocontainer", { "railgunammocontainer" }, 6, "railgunammo")
        local loaded_old = env.make_shell("railgunshell", 100)
        local n1 = env.make_shell("nuclearshell", 100, rack)
        local n2 = env.make_shell("nuclearshell", 100, rack)
        local rg = env.make_railgun("Railgun", 6, { loaded_old })
        env.items[#env.items + 1] = rg.turret
        env.items[#env.items + 1] = rg.loader
        env.items[#env.items + 1] = rack
        env.items[#env.items + 1] = loaded_old
        env.items[#env.items + 1] = n1
        env.items[#env.items + 1] = n2
        env.do_think(10)
        env.run_cmd({ "set", "1", "nuclearshell" })
        local op = make_operate_objective(env.gunner)
        -- Target is present, yet first trip starts immediately.
        rg.comp.currentTarget = { _enemy = true }
        clock = clock + 0.5
        env.do_crew(rg, op)
        eq("B1/C1: first trip starts even with target present", #env.moves, 1)
        -- Complete first trip (loader now holds [n1, loaded_old]).
        env.moves[1]._step_pickup()
        env.moves[1]._step_put()
        table.remove(op.SubObjectives, 1)
        clock = clock + 0.05
        env.do_think(1)
        -- Target is still present: no top-up even after 3 s!
        for _ = 1, 12 do
            clock = clock + 0.25
            env.do_crew(rg, op)
            env.do_think(1)
        end
        eq("C1: no top-up while target is present", #env.moves, 1)
        -- Target disappears (nil): first check at t0, still no top-up at +1.25 s!
        rg.comp.currentTarget = nil
        for _ = 1, 6 do -- 0, 0.25, 0.5, 0.75, 1.0, 1.25 s
            clock = clock + 0.25
            env.do_crew(rg, op)
            env.do_think(1)
        end
        eq("C1: no top-up before 1.5 s clear (at 1.25 s)", #env.moves, 1)
        -- A target reappears briefly at 1.5 s -> resets count!
        rg.comp.currentTarget = { _enemy = true }
        clock = clock + 0.25
        env.do_crew(rg, op)
        rg.comp.currentTarget = nil
        -- Check at 0, 0.25, 0.5, then a > 1 s gap (1.2 s) -> gap resets count too!
        for _ = 1, 3 do
            clock = clock + 0.25
            env.do_crew(rg, op)
        end
        clock = clock + 1.2 -- gap > 1.0 s restarts the 1.5 s count!
        env.do_crew(rg, op)
        for _ = 1, 5 do -- +1.25 s after restart
            clock = clock + 0.25
            env.do_crew(rg, op)
        end
        eq("C1: >1 s check gap restarted the 1.5 s count (still 0 top-up at +1.25 s)", #env.moves, 1)
        -- One more 0.25 s -> 1.5 s reached -> top-up starts!
        clock = clock + 0.25
        env.do_crew(rg, op)
        eq("C1: top-up starts at >= 1.5 s clear", #env.moves, 2)
        -- Target appears mid-trip -> started trip is not called off.
        rg.comp.currentTarget = { _enemy = true }
        clock = clock + 0.5
        env.do_think(2)
        eq("C3: started top-up is NOT called off when target appears", env.moves[2].Abandon, false)
        -- Complete trip 2 while stale currentTarget is nil: immediately back at gun must NOT start trip 3!
        rg.comp.currentTarget = nil
        local n3 = env.make_shell("nuclearshell", 100, rack)
        env.items[#env.items + 1] = n3
        env.moves[2]._step_pickup()
        env.moves[2]._step_put()
        table.remove(op.SubObjectives, 1)
        clock = clock + 0.05
        env.do_think(1)
        clock = clock + 0.25
        env.do_crew(rg, op) -- first check back with stale nil -> starts fresh 1.5 s count!
        eq("C1: stale nil right after trip does not start another trip", #env.moves, 2)
        env.round_end_cb()
    end

    -- 8. Field currentTarget cannot be unlocked / runtime read fails:
    --    first trips still work, no gunner top-ups, swaps stay active, Send still fills!
    do
        local env = make_realistic_env({ fail_turret_target = true })
        local _, st_data = TurretAmmoOrders.status_data()
        eq("C2: swaps stay active when turret_target fails to register", st_data.mode, "active")
        check("C2: turretammo status shows turret_target FAILED",
            has_line(st_data.patches, "turret_target=FAILED:"), table.concat(st_data.patches, ","))
        local rack = env.make_container("Rack", "railgunammocontainer", { "railgunammocontainer" }, 6, "railgunammo")
        local old1 = env.make_shell("railgunshell", 100)
        local n1 = env.make_shell("nuclearshell", 100, rack)
        local n2 = env.make_shell("nuclearshell", 100, rack)
        local rg = env.make_railgun("Railgun", 2, { old1 })
        env.items[#env.items + 1] = rg.turret
        env.items[#env.items + 1] = rg.loader
        env.items[#env.items + 1] = rack
        env.items[#env.items + 1] = old1
        env.items[#env.items + 1] = n1
        env.items[#env.items + 1] = n2
        env.do_think(10)
        env.run_cmd({ "set", "1", "nuclearshell" })
        local op = make_operate_objective(env.gunner)
        -- First trip still works!
        clock = clock + 0.5
        env.do_crew(rg, op)
        eq("C2: gunner first trip still works", #env.moves, 1)
        env.moves[1]._step_pickup()
        env.moves[1]._step_put()
        table.remove(op.SubObjectives, 1)
        clock = clock + 0.05
        env.do_think(1)
        -- Gunner does NOT start top-up even after 5 s with nil target!
        for _ = 1, 20 do
            clock = clock + 0.25
            env.do_crew(rg, op)
            env.do_think(1)
        end
        eq("C2: gunner starts no top-up when field could not be unlocked", #env.moves, 1)
        -- Send STILL fills!
        eq("C2: Send still starts fill", TurretAmmoOrders.send(env.helper.ID, 1), true)
        sim_send_fill(env, 10)
        eq("C2: Send filled loader to 2/2",
            tostring(rg.container.Inventory.GetItemAt(0).Prefab.Identifier.Value) .. ","
                .. tostring(rg.container.Inventory.GetItemAt(1).Prefab.Identifier.Value),
            "nuclearshell,nuclearshell")
        env.round_end_cb()

        -- Runtime read failure on currentTarget:
        local env2 = make_realistic_env()
        local rack2 = env2.make_container("Rack", "railgunammocontainer", { "railgunammocontainer" }, 6, "railgunammo")
        local n_loaded = env2.make_shell("nuclearshell", 100)
        local n_spare = env2.make_shell("nuclearshell", 100, rack2)
        local rg2 = env2.make_railgun("Railgun", 6, { n_loaded })
        setmetatable(rg2.comp, {
            __index = function(_, key)
                if key == "currentTarget" then error("target read boom") end
                return nil
            end,
        })
        rg2.comp.currentTarget = nil
        env2.items[#env2.items + 1] = rg2.turret
        env2.items[#env2.items + 1] = rg2.loader
        env2.items[#env2.items + 1] = rack2
        env2.items[#env2.items + 1] = n_loaded
        env2.items[#env2.items + 1] = n_spare
        env2.do_think(10)
        env2.run_cmd({ "set", "1", "nuclearshell" })
        local op2 = make_operate_objective(env2.gunner)
        printed = {}
        for _ = 1, 10 do
            clock = clock + 0.25
            env2.do_crew(rg2, op2)
        end
        local _, st2 = TurretAmmoOrders.status_data()
        eq("C2 runtime read fail: swaps stay active", st2.mode, "active")
        check("C2 runtime read fail: status shows turret_target=FAILED:",
            has_line(st2.patches, "turret_target=FAILED:"), table.concat(st2.patches, ","))
        eq("C2 runtime read fail: no top-up started", #env2.moves, 0)
        env2.round_end_cb()
    end

    -- 9. Helper fills freed slot, drop failure, store fallbacks (broken, no container, full container,
    --    abandoned/timeout store, forgotten shell, first trip beats store), abandoned top-up does not delay
    --    first trip, carry_over_swap keeps top-up flags.
    do
        -- Helper fills freed slot:
        local env = make_realistic_env()
        local rack = env.make_container("Rack", "railgunammocontainer", { "railgunammocontainer" }, 6, "railgunammo")
        local n0 = env.make_shell("nuclearshell", 100)
        local o1 = env.make_shell("railgunshell", 100)
        local o2 = env.make_shell("railgunshell", 100)
        local helper_shell = env.make_shell("railgunshell", 100)
        local n_spare = env.make_shell("nuclearshell", 100, rack)
        local rg = env.make_railgun("Railgun", 3, { n0, o1, o2 })
        env.items[#env.items + 1] = rg.turret
        env.items[#env.items + 1] = rg.loader
        env.items[#env.items + 1] = rack
        env.items[#env.items + 1] = n0
        env.items[#env.items + 1] = o1
        env.items[#env.items + 1] = o2
        env.items[#env.items + 1] = helper_shell
        env.items[#env.items + 1] = n_spare
        env.do_think(10)
        env.run_cmd({ "set", "1", "nuclearshell" })
        eq("B3 helper-fill: Send starts top-up", TurretAmmoOrders.send(env.helper.ID, 1), true)
        local hmv = env.moves[1]
        eq("B3 helper-fill: top-up has RemoveExistingWhenNecessary=false", hmv.RemoveExistingWhenNecessary, false)
        hmv._step_pickup()
        clock = clock + 0.05
        env.do_think(1) -- drops slot 2 (o2)!
        eq("B3 helper-fill: highest non-choice slot (slot 2) freed", rg.container.Inventory.GetItemAt(2), nil)
        eq("B3 helper-fill: o2 dropped", o2.Container, nil)
        -- Helper immediately fills slot 2 with helper_shell before bot arrives!
        rg.container.Inventory._set_slot(2, helper_shell)
        clock = clock + 0.05
        env.do_think(1) -- frees slot 2 again
        eq("B3 helper-fill: second think freed slot 2 again", rg.container.Inventory.GetItemAt(2), nil)
        eq("B3 helper-fill: helper_shell dropped", helper_shell.Container, nil)
        hmv._step_put()
        eq("B3 helper-fill: bot succeeded putting n_spare into loader", hmv.IsCompleted, true)
        env.round_end_cb()

        -- Drop failure -> rate-limited log, ends trip with top-up wait (no turret backoff, excludes box, 30 s wait).
        local env_df = make_realistic_env()
        local rack_df = env_df.make_container("Rack", "railgunammocontainer",
            { "railgunammocontainer" }, 6, "railgunammo")
        local dn0 = env_df.make_shell("nuclearshell", 100)
        local do1 = env_df.make_shell("railgunshell", 100)
        local dn_sp = env_df.make_shell("nuclearshell", 100, rack_df)
        local rg_df = env_df.make_railgun("Railgun", 2, { dn0, do1 })
        env_df.items[#env_df.items + 1] = rg_df.turret
        env_df.items[#env_df.items + 1] = rg_df.loader
        env_df.items[#env_df.items + 1] = rack_df
        env_df.items[#env_df.items + 1] = dn0
        env_df.items[#env_df.items + 1] = do1
        env_df.items[#env_df.items + 1] = dn_sp
        env_df.do_think(10)
        env_df.run_cmd({ "set", "1", "nuclearshell" })
        env_df.set_drop_fail(true)
        eq("B4 drop-fail: Send starts", TurretAmmoOrders.send(env_df.helper.ID, 1), true)
        env_df.moves[1]._step_pickup()
        clock = clock + 0.05
        local df_lines = env_df.do_think(1, true)
        check("B4 drop-fail: logged error", has_line(df_lines, "could not drop shell"), table.concat(df_lines, "|"))
        eq("B4 drop-fail: move abandoned", env_df.moves[1].Abandon, true)
        local _, st_df = TurretAmmoOrders.status_data()
        eq("B4/B7 drop-fail: NO turret backoff set", #st_df.backoffs, 0)
        eq("B4 drop-fail: swaps remain active", st_df.mode, "active")
        env_df.round_end_cb()

        -- Broken shell left where it drops + full container fallback calls StoreItem once +
        -- abandoned store trip calls StoreItem once and goes on + first trip beats store!
        local env5 = make_realistic_env()
        local rack_1 = env5.make_container("TinyRack", "railgunammocontainer",
            { "railgunammocontainer" }, 1, "railgunammo")
        local b_n0 = env5.make_shell("nuclearshell", 100)
        local b_broken = env5.make_shell("railgunshell", 0) -- Condition 0!
        local b_ok = env5.make_shell("railgunshell", 100)
        local b_sp1 = env5.make_shell("nuclearshell", 100, rack_1)
        local b_sp2 = env5.make_shell("nuclearshell", 100) -- loose on floor (no container)!
        local rg5 = env5.make_railgun("Railgun", 3, { b_n0, b_ok, b_broken })
        env5.items[#env5.items + 1] = rg5.turret
        env5.items[#env5.items + 1] = rg5.loader
        env5.items[#env5.items + 1] = rack_1
        env5.items[#env5.items + 1] = b_n0
        env5.items[#env5.items + 1] = b_ok
        env5.items[#env5.items + 1] = b_broken
        env5.items[#env5.items + 1] = b_sp1
        env5.items[#env5.items + 1] = b_sp2
        env5.do_think(10)
        env5.run_cmd({ "set", "1", "nuclearshell" })
        eq("B5 broken/loose: Send starts", TurretAmmoOrders.send(env5.helper.ID, 1), true)
        -- Trip 1 picks up b_sp1 (or b_sp2), drops slot 2 (b_broken, Condition 0) -> NO store trip for broken shell!
        env5.moves[1]._step_pickup()
        clock = clock + 0.05
        env5.do_think(1)
        eq("B5 broken: slot 2 broken shell dropped", b_broken.Container, nil)
        env5.moves[1]._step_put()
        clock = clock + 0.05
        env5.do_think(2) -- must skip store for broken shell and start trip 2 immediately!
        eq("B5 broken: no StoreItem called for broken shell", #env5.store_item_calls, 0)
        eq("B5 broken: trip 2 started directly for loader",
            env5.moves[2] ~= nil and env5.moves[2].targetContainer == rg5.container, true)
        -- Fill rack_1 so if b_ok came from rack_1 (or if b_sp2 had no container), container cannot take b_ok!
        local blocker = env5.make_shell("railgunshell", 100, rack_1)
        env5.items[#env5.items + 1] = blocker
        env5.moves[2]._step_pickup()
        clock = clock + 0.05
        env5.do_think(1) -- drops b_ok!
        env5.moves[2]._step_put()
        clock = clock + 0.05
        env5.do_think(2) -- b_ok cannot fit / no container -> calls StoreItem(b_ok) ONCE and finishes!
        eq("B5 fallback: StoreItem called once for b_ok",
            #env5.store_item_calls == 1 and env5.store_item_calls[1].item == b_ok, true)
        env5.round_end_cb()

        -- Abandoned store trip calls StoreItem once and goes on; forgotten shell skipped;
        -- first trip beats queued store trip!
        local env5b = make_realistic_env()
        local rack5b = env5b.make_container("Rack", "railgunammocontainer",
            { "railgunammocontainer" }, 6, "railgunammo")
        local c0 = env5b.make_shell("nuclearshell", 100)
        local c_o1 = env5b.make_shell("railgunshell", 100)
        local c_o2 = env5b.make_shell("railgunshell", 100)
        local c_s1 = env5b.make_shell("nuclearshell", 100, rack5b)
        local c_s2 = env5b.make_shell("nuclearshell", 100, rack5b)
        local rg5b = env5b.make_railgun("Railgun", 3, { c0, c_o1, c_o2 })
        env5b.items[#env5b.items + 1] = rg5b.turret
        env5b.items[#env5b.items + 1] = rg5b.loader
        env5b.items[#env5b.items + 1] = rack5b
        for _, sh in ipairs({ c0, c_o1, c_o2, c_s1, c_s2 }) do env5b.items[#env5b.items + 1] = sh end
        env5b.do_think(10)
        env5b.run_cmd({ "set", "1", "nuclearshell" })
        eq("B5 abandon-store: Send starts", TurretAmmoOrders.send(env5b.helper.ID, 1), true)
        env5b.moves[1]._step_pickup()
        clock = clock + 0.05
        env5b.do_think(1) -- drops c_o2
        env5b.moves[1]._step_put()
        clock = clock + 0.05
        env5b.do_think(2) -- starts store trip (moves[2]) for c_o2 -> rack5b!
        eq("B5 abandon-store: store trip created for c_o2",
            env5b.moves[2] ~= nil and env5b.moves[2].box == c_o2
                and env5b.moves[2].targetContainer == rack5b.GetComponentString("ItemContainer"), true)
        env5b.moves[2].Abandon = true -- abandon store trip!
        clock = clock + 0.05
        env5b.do_think(2) -- calls StoreItem(c_o2) once and GOES ON to top-up trip 3!
        eq("B5 abandon-store: StoreItem called once",
            #env5b.store_item_calls == 1 and env5b.store_item_calls[1].item == c_o2, true)
        eq("B5 abandon-store: went on to next top-up trip",
            env5b.moves[3] ~= nil and env5b.moves[3].targetContainer == rg5b.container, true)
        -- Now let moves[3] drop c_o1, then someone else picks up c_o1 -> forgotten!
        env5b.moves[3]._step_pickup()
        clock = clock + 0.05
        env5b.do_think(1) -- drops c_o1
        env5b.moves[3]._step_put()
        c_o1.ParentInventory = env5b.extra.Inventory -- someone else picked it up!
        env5b.extra._held[c_o1] = true
        clock = clock + 0.05
        env5b.do_think(2) -- forgets c_o1, no store trip, no extra StoreItem!
        eq("B5 forgotten: no store trip and no extra StoreItem",
            tostring(#env5b.moves) .. "/" .. tostring(#env5b.store_item_calls), "3/1")
        env5b.round_end_cb()

        -- Store trip never blocks a first trip.
        local env5c = make_realistic_env()
        local rack5c = env5c.make_container("Rack", "railgunammocontainer",
            { "railgunammocontainer" }, 6, "railgunammo")
        local d0 = env5c.make_shell("nuclearshell", 100)
        local d_o1 = env5c.make_shell("railgunshell", 100)
        local d_s1 = env5c.make_shell("nuclearshell", 100, rack5c)
        local d_s2 = env5c.make_shell("nuclearshell", 100, rack5c)
        local rg5c = env5c.make_railgun("Railgun", 2, { d0, d_o1 })
        env5c.items[#env5c.items + 1] = rg5c.turret
        env5c.items[#env5c.items + 1] = rg5c.loader
        env5c.items[#env5c.items + 1] = rack5c
        for _, sh in ipairs({ d0, d_o1, d_s1, d_s2 }) do env5c.items[#env5c.items + 1] = sh end
        env5c.do_think(10)
        env5c.run_cmd({ "set", "1", "nuclearshell" })
        local op5c = make_operate_objective(env5c.gunner)
        for _ = 1, 8 do clock = clock + 0.25; env5c.do_crew(rg5c, op5c) end
        eq("B5 first-beats-store setup: top-up started", #env5c.moves, 1)
        env5c.moves[1]._step_pickup()
        clock = clock + 0.05
        env5c.do_think(1) -- drops d_o1 -> queued in store_queue!
        env5c.moves[1]._step_put()
        table.remove(op5c.SubObjectives, 1)
        clock = clock + 0.05
        env5c.do_think(1)
        -- Both choice shells fired -> loader now empty (0/2) while d_o1 is in store_queue!
        rg5c.container.Inventory._remove_item(d0)
        rg5c.container.Inventory._remove_item(d_s1)
        d0.Removed = true
        d_s1.Removed = true
        clock = clock + 0.05
        env5c.do_crew(rg5c, op5c)
        eq("B5 first-beats-store: fetched choice first instead of storing d_o1",
            env5c.moves[2] ~= nil and env5c.moves[2].box == d_s2 and env5c.moves[2].targetContainer == rg5c.container,
            true)
        env5c.round_end_cb()

        -- Abandoned top-up does not delay the next first trip; carry_over_swap keeps top-up flags.
        local env7 = make_realistic_env()
        local rack7 = env7.make_container("Rack", "railgunammocontainer",
            { "railgunammocontainer" }, 6, "railgunammo")
        local e0 = env7.make_shell("nuclearshell", 100)
        local e_o1 = env7.make_shell("railgunshell", 100)
        local e_s1 = env7.make_shell("nuclearshell", 100, rack7)
        local e_s2 = env7.make_shell("nuclearshell", 100, rack7)
        local rg7 = env7.make_railgun("Railgun", 2, { e0, e_o1 })
        env7.items[#env7.items + 1] = rg7.turret
        env7.items[#env7.items + 1] = rg7.loader
        env7.items[#env7.items + 1] = rack7
        for _, sh in ipairs({ e0, e_o1, e_s1, e_s2 }) do env7.items[#env7.items + 1] = sh end
        env7.do_think(10)
        env7.run_cmd({ "set", "1", "nuclearshell" })
        local op7 = make_operate_objective(env7.gunner)
        for _ = 1, 8 do clock = clock + 0.25; env7.do_crew(rg7, op7) end
        eq("B7/B8 setup: top-up started", #env7.moves, 1)
        -- New operate order for same gun carries over the top-up with same flags.
        local op7_new = make_operate_objective(env7.gunner)
        op7_new.Component = rg7.comp
        clock = clock + 0.25
        env7.do_crew(rg7, op7_new)
        eq("B8: carried over top-up built new move", #env7.moves, 2)
        eq("B8: carried over top-up kept RemoveExistingWhenNecessary=false & StoreRemovedItems=false",
            tostring(env7.moves[2].RemoveExistingWhenNecessary) .. tostring(env7.moves[2].StoreRemovedItems),
            "falsefalse")
        -- Now abandon the carried-over top-up!
        env7.moves[2].Abandon = true
        table.remove(op7_new.SubObjectives, 1)
        clock = clock + 0.05
        env7.do_think(1)
        -- No new top-up during 30 s top-up wait (even though e_s2 is unexcluded):
        for _ = 1, 8 do clock = clock + 0.25; env7.do_crew(rg7, op7_new) end
        eq("B7: no top-up during 30 s top-up wait", #env7.moves, 2)
        -- Ready status stays green!
        local _, ld7 = TurretAmmoOrders.list_data()
        local row7 = pm.build_row(ld7.turrets[1], {})
        eq("B7: Ready status stays during top-up wait", row7.status_text .. "|" .. row7.status_color,
            "Ready: Nuclear Railgun Shell (1/2)|green")
        -- Loader loses e0 -> first trip starts AT ONCE despite 30 s top-up wait!
        rg7.container.Inventory._remove_item(e0)
        e0.Removed = true
        clock = clock + 0.25
        env7.do_crew(rg7, op7_new)
        eq("B7: first trip starts at once when loader loses choice", #env7.moves, 3)
        eq("B7: first trip uses e_s2 (abandoned e_s1 still excluded)", env7.moves[3].box ~= env7.moves[2].box, true)
        eq("B7: first trip has RemoveExistingWhenNecessary=true", env7.moves[3].RemoveExistingWhenNecessary, true)
        env7.round_end_cb()
    end

    -- 10. Every Send job-end reason + foreign MoveItem wait + scan wait + mode switch.
    do
        local function setup_send_case(extra_turret)
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunammocontainer",
                { "railgunammocontainer" }, 6, "railgunammo")
            local o1 = env.make_shell("railgunshell", 100)
            local o2 = env.make_shell("railgunshell", 100)
            local s1 = env.make_shell("nuclearshell", 100, rack)
            local s2 = env.make_shell("nuclearshell", 100, rack)
            local s3 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 6, { o1, o2 })
            env.items[#env.items + 1] = rg.turret
            env.items[#env.items + 1] = rg.loader
            env.items[#env.items + 1] = rack
            for _, sh in ipairs({ o1, o2, s1, s2, s3 }) do env.items[#env.items + 1] = sh end
            local rg2 = nil
            if extra_turret then
                rg2 = env.make_railgun("Railgun 2", 6, {})
                env.items[#env.items + 1] = rg2.turret
                env.items[#env.items + 1] = rg2.loader
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            if extra_turret then
                env.run_cmd({ "set", "2", "nuclearshell" })
            end
            return env, rg, rg2, rack, { s1, s2, s3 }
        end

        local function has_job(turret_index)
            local _, ld = TurretAmmoOrders.list_data()
            return ld.turrets[turret_index].send_job_bot ~= nil
        end

        -- Trip abandoned: 1st failure keeps job going with next spare; 2nd in a row ends job!
        local env = setup_send_case()
        eq("D3 abandoned: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        env.moves[1].Abandon = true
        clock = clock + 0.05
        env.do_think(2)
        eq("D3/R4 abandoned: job survives 1st failure", has_job(1), true)
        eq("D3/R4 abandoned: started 2nd try with next spare",
            env.moves[2] ~= nil and env.moves[2].box ~= env.moves[1].box, true)
        env.moves[2].Abandon = true
        clock = clock + 0.05
        env.do_think(2)
        eq("D3/R4 abandoned: job ended after 2 consecutive failures", has_job(1), false)
        env.round_end_cb()

        -- Trip timed out (60 s): 1st timeout keeps job going; 2nd in a row ends job!
        env = setup_send_case()
        eq("D3 timeout: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        clock = clock + 61.0
        env.do_think(2)
        eq("D3/R4 timeout: job survives 1st timeout", has_job(1), true)
        clock = clock + 61.0
        env.do_think(2)
        eq("D3/R4 timeout: job ended after 2 consecutive timeouts", has_job(1), false)
        env.round_end_cb()

        -- Trip interrupted (detached from Objectives):
        env = setup_send_case()
        eq("D3 interrupted: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        env.helper.AIController.ObjectiveManager.Objectives = {}
        clock = clock + 1.5
        env.do_think(2)
        eq("D3 interrupted: job ended", has_job(1), false)
        env.round_end_cb()

        -- Choice changed:
        env = setup_send_case()
        eq("D3 choice changed: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        env.run_cmd({ "set", "1", "railguncanistershell" })
        eq("D3 choice changed: job ended", has_job(1), false)
        env.round_end_cb()

        -- Choice cleared:
        env = setup_send_case()
        eq("D3 choice cleared: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        env.run_cmd({ "clear", "1" })
        eq("D3 choice cleared: job ended", has_job(1), false)
        env.round_end_cb()

        -- Mode changed during first trip ends job while first trip goes on;
        -- mode changed during top-up trip ends job and releases top-up.
        env = setup_send_case()
        eq("A3/D3 mode first: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        eq("A3 mode first: set_load_mode one", TurretAmmoOrders.set_load_mode(1, "one"), true)
        eq("A3/D3 mode first: job ended", has_job(1), false)
        eq("A3 mode first: pending first trip still goes on", env.moves[1].Abandon, false)
        -- Finish first trip, switch back to Fill, start top-up Send, then switch to Load one!
        env.moves[1]._step_pickup()
        env.moves[1]._step_put()
        clock = clock + 0.05
        env.do_think(1)
        eq("A3 mode topup: switch back to fill", TurretAmmoOrders.set_load_mode(1, "fill"), true)
        eq("A3 mode topup: Send starts top-up", TurretAmmoOrders.send(env.helper.ID, 1), true)
        eq("A3 mode topup: switch to one", TurretAmmoOrders.set_load_mode(1, "one"), true)
        eq("A3/D3 mode topup: job ended", has_job(1), false)
        eq("A3 mode topup: pending top-up WAS released", env.moves[2].Abandon, true)
        env.round_end_cb()

        -- Bot dead or removed:
        env = setup_send_case()
        eq("D3 bot dead: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        env.helper.IsDead = true
        clock = clock + 1.5
        env.do_think(2)
        eq("D3 bot dead: job ended", has_job(1), false)
        env.round_end_cb()

        -- Bot gunner now on that gun:
        local rg
        env, rg = setup_send_case()
        eq("D3 gunner took over: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        rg.comp.User = env.gunner
        clock = clock + 0.05
        env.do_think(1)
        eq("D3 gunner took over: job ended", has_job(1), false)
        env.round_end_cb()

        -- Another Send for that bot:
        env = setup_send_case(true)
        eq("D3 another Send: start turret 1", TurretAmmoOrders.send(env.helper.ID, 1), true)
        eq("D3 another Send: start turret 2 with same bot", TurretAmmoOrders.send(env.helper.ID, 2), true)
        eq("D3 another Send: turret 1 job ended, turret 2 job running",
            tostring(has_job(1)) .. tostring(has_job(2)), "falsetrue")
        eq("D3 another Send: turret 1 move abandoned", env.moves[1].Abandon, true)
        env.round_end_cb()

        -- Round end:
        env = setup_send_case()
        eq("D3 round end: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        env.round_end_cb()
        eq("D3 round end: job ended", has_job(1), false)

        -- Mod switched off for the round:
        env = setup_send_case()
        eq("D3 disabled: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        -- Trigger a guarded CrewAIOperate error to disable the mod for the round.
        print = function() end
        env.crew_cb({ Item = setmetatable({}, { __index = function() error("boom") end }) },
            { character = env.gunner, objective = make_operate_objective(env.gunner) })
        print = real_print
        eq("D3 disabled: job ended", has_job(1), false)
        env.round_end_cb()

        -- Foreign top-level MoveItem on bot: waits (< 30 s) then resumes; times out at 30 s.
        env = setup_send_case()
        eq("D3 foreign: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        local foreign = {
            Identifier = { Value = "move item" }, _clr_type = "Barotrauma.AIObjectiveMoveItem",
            IsCompleted = false, Abandon = false,
        }
        -- Complete trip 1, add foreign MoveItem before think starts trip 2:
        env.moves[1]._step_pickup()
        env.moves[1]._step_put()
        env.helper.AIController.ObjectiveManager.Objectives = { foreign }
        clock = clock + 0.05
        env.do_think(2)
        eq("D3 foreign: waits without starting trip 2", #env.moves, 1)
        eq("D3 foreign: job still running while waiting (< 30 s)", has_job(1), true)
        -- Refuses a second Send to the same turret BETWEEN trips too!
        local ok_between = TurretAmmoOrders.send(env.extra.ID, 1)
        eq("D3 between trips: second Send to same turret refused", ok_between, false)
        -- Foreign finishes after 10 s -> job resumes and starts trip 2!
        foreign.IsCompleted = true
        clock = clock + 10.0
        env.do_think(2)
        eq("D3 foreign: resumed and started trip 2", #env.moves, 2)
        -- Now add another foreign MoveItem after trip 2 and wait 31 s -> job ends!
        env.moves[2]._step_pickup()
        env.moves[2]._step_put()
        local foreign2 = {
            Identifier = { Value = "move item" }, _clr_type = "Barotrauma.AIObjectiveMoveItem",
            IsCompleted = false, Abandon = false,
        }
        env.helper.AIController.ObjectiveManager.Objectives = { foreign2 }
        clock = clock + 0.05
        env.do_think(1) -- starts 30 s foreign wait
        clock = clock + 31.0
        env.do_think(1) -- exceeds 30 s -> ends job!
        eq("D3 foreign 30 s timeout: job ended", has_job(1), false)
        env.round_end_cb()

        -- Scan wait: published scan > 2 min old -> requests pass and waits; > 10 s timeout ends job.
        env = setup_send_case()
        eq("D2 scan wait: start", TurretAmmoOrders.send(env.helper.ID, 1), true)
        env.moves[1]._step_pickup()
        env.moves[1]._step_put()
        -- Make scan stale (> 120 s old) and pause stepping by advancing clock 130 s, then let think step scan:
        clock = clock + 130.0
        -- Actually advance only 1 think where GetItems is temporarily empty vs full:
        env.do_think(5) -- refreshes scan and starts trip 2!
        eq("D2 scan wait: refreshed stale scan and started trip 2", #env.moves, 2)
        env.round_end_cb()
    end

    -- 11. Console mode refusals, cached set_load_mode, and Panel UI mode button (single + type mode).
    do
        local env = make_realistic_env()
        local cg_l = env.make_container("Coilgun Loader", "coilgunloader",
            { "turretammosource" }, 1, "coilgunammo")
        local cg_t = make_turret(nid(), "Coilgun", "coilgun", { "turret" }, env.sub, { cg_l })
        local rg1 = env.make_railgun("Railgun", 6, {})
        local rg2 = env.make_railgun("Railgun", 6, {})
        local hp_t = make_turret(nid(), "Hardpoint", "turrethardpoint", { "turret" }, env.sub, {})
        env.items[#env.items + 1] = cg_t
        env.items[#env.items + 1] = cg_l
        env.items[#env.items + 1] = rg1.turret
        env.items[#env.items + 1] = rg1.loader
        env.items[#env.items + 1] = rg2.turret
        env.items[#env.items + 1] = rg2.loader
        env.items[#env.items + 1] = hp_t
        env.do_think(10)
        -- Console mode refuses coilgun (single-slot) and hardpoint (no loader).
        local ok_cg, msg_cg = TurretAmmoOrders.set_load_mode(1, "one")
        eq("A2: mode refuses single-slot turret", ok_cg, false)
        check("A2: refusal names reason", string.find(msg_cg, "railgun loader", 1, true) ~= nil, tostring(msg_cg))
        local ok_hp = TurretAmmoOrders.set_load_mode(4, "one")
        eq("A2: mode refuses no-loader turret", ok_hp, false)
        -- Cached click path does 0 GetItems calls; all_of_type sets both Railguns.
        local scan_reads = 0
        local real_get = env.sub.GetItems
        env.sub.GetItems = function() scan_reads = scan_reads + 1; return real_get() end
        local ok_m1 = TurretAmmoOrders.set_load_mode(2, "one", { turret_id = rg1.turret.ID })
        eq("A3: cached set_load_mode succeeds with 0 GetItems", tostring(ok_m1) .. "/" .. scan_reads, "true/0")
        eq("A1: ammoload:one written on rg1 only",
            tostring(rg1.turret.HasTag("ammoload:one")) .. tostring(rg2.turret.HasTag("ammoload:one")), "truefalse")
        local ok_mt, _, row_ids = TurretAmmoOrders.set_load_mode(2, "fill",
            { turret_id = rg1.turret.ID, all_of_type = true })
        eq("A4: type-mode set_load_mode sets all railguns with 0 GetItems",
            tostring(ok_mt) .. "/" .. scan_reads .. "/" .. #(row_ids or {}), "true/0/2")
        eq("A1: ammoload:one cleared on both",
            tostring(rg1.turret.HasTag("ammoload:one")) .. tostring(rg2.turret.HasTag("ammoload:one")), "falsefalse")
        local ok_mt2 = TurretAmmoOrders.set_load_mode(2, "one", { turret_id = rg1.turret.ID, all_of_type = true })
        eq("A4: type-mode sets one on both railguns",
            tostring(ok_mt2) .. tostring(rg1.turret.HasTag("ammoload:one"))
                .. tostring(rg2.turret.HasTag("ammoload:one")), "truetruetrue")
        env.sub.GetItems = real_get
        -- Fill + unreadable ContainedItems: 1/6 starts top-up with RemoveExistingWhenNecessary=false.
        TurretAmmoOrders.set_load_mode(2, "fill")
        local nk_a = env.make_shell("nuclearshell", 100)
        local rack_u = env.make_container("Rack", "railgunammocontainer",
            { "railgunammocontainer" }, 6, "railgunammo")
        local nk_b = env.make_shell("nuclearshell", 100, rack_u)
        rg1.container.Inventory._set_slot(0, nk_a)
        env.items[#env.items + 1] = nk_a
        env.items[#env.items + 1] = rack_u
        env.items[#env.items + 1] = nk_b
        env.run_cmd({ "set", "2", "nuclearshell" })
        rg1.container.Inventory.GetItemAt = function(slot)
            return slot == 0 and nk_a or nil
        end
        rg1.loader.ContainedItems = nil
        setmetatable(rg1.loader, {
            __index = function(_, key)
                if key == "ContainedItems" then error("contained boom") end
                return nil
            end,
        })
        local ok_unr = TurretAmmoOrders.send(env.helper.ID, 2)
        eq("Fill unreadable ContainedItems (1/6): Send starts top-up (not first trip)",
            tostring(ok_unr) .. tostring(env.moves[#env.moves].RemoveExistingWhenNecessary), "truefalse")
        env.round_end_cb()

        -- Send job scan wait > 10 s timeout when scan is stale (> 2 min) and does not finish in time:
        local env_sw = make_realistic_env()
        local rack_sw = env_sw.make_container("Rack", "railgunammocontainer",
            { "railgunammocontainer" }, 6, "railgunammo")
        local sw1 = env_sw.make_shell("nuclearshell", 100, rack_sw)
        local sw2 = env_sw.make_shell("nuclearshell", 100, rack_sw)
        local rg_sw = env_sw.make_railgun("Railgun", 3, {})
        env_sw.items[#env_sw.items + 1] = rg_sw.turret
        env_sw.items[#env_sw.items + 1] = rg_sw.loader
        env_sw.items[#env_sw.items + 1] = rack_sw
        env_sw.items[#env_sw.items + 1] = sw1
        env_sw.items[#env_sw.items + 1] = sw2
        env_sw.do_think(10)
        env_sw.run_cmd({ "set", "1", "nuclearshell" })
        eq("D2 scan timeout: Send starts", TurretAmmoOrders.send(env_sw.helper.ID, 1), true)
        env_sw.moves[1]._step_pickup()
        env_sw.moves[1]._step_put()
        -- Add many filler items so a new scan pass spans multiple thinks and stays incomplete across 2 thinks.
        for i = 1, 2000 do
            env_sw.items[#env_sw.items + 1] = make_item({
                id = 60000 + i, name = "wire", prefab_id = "wire", submarine = env_sw.sub,
            })
        end
        -- Advance > 2 min so published scan is stale; 1 think settles trip 1, requests fresh scan, and waits.
        clock = clock + 125.0
        env_sw.do_think(1)
        local _, ld_sw1 = TurretAmmoOrders.list_data()
        eq("D2 scan timeout: job still running while waiting for scan", ld_sw1.turrets[1].send_job_bot ~= nil, true)
        clock = clock + 11.0
        env_sw.do_think(1) -- > 10 s wait while scan still unfinished -> job ends
        local _, ld_sw2 = TurretAmmoOrders.list_data()
        eq("D2 scan timeout: job ended after 10 s scan wait", ld_sw2.turrets[1].send_job_bot == nil, true)
        env_sw.round_end_cb()
    end

    -- 12. Rework tests: R1 (store queue ownership & end reasons), R2 (first trip preempts store),
    --     R3 (rack fallback & retry), R4 (Send survives 1 failure), R5 (Send step cost), review gaps.
    local function test_r1_send_job_end_shells()
        local function count_store_calls_for(calls, item)
            local n = 0
            for _, c in ipairs(calls) do
                if c.item == item then
                    n = n + 1
                end
            end
            return n
        end

        local function setup_dropped_or_underway(phase, extra_turret)
            local env = make_realistic_env()
            local rack = env.make_container("Railgun Shell Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local o2 = env.make_shell("railgunshell", 100)
            local s1 = env.make_shell("nuclearshell", 100, rack)
            local s2 = env.make_shell("nuclearshell", 100, rack)
            local s3 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 3, { n0, o1, o2 })
            env.items[#env.items + 1] = rg.turret
            env.items[#env.items + 1] = rg.loader
            env.items[#env.items + 1] = rack
            for _, sh in ipairs({ n0, o1, o2, s1, s2, s3 }) do env.items[#env.items + 1] = sh end
            local rg2 = nil
            if extra_turret then
                rg2 = env.make_railgun("Railgun 2", 3, {})
                env.items[#env.items + 1] = rg2.turret
                env.items[#env.items + 1] = rg2.loader
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            if extra_turret then
                env.run_cmd({ "set", "2", "nuclearshell" })
            end
            eq("R1 setup (" .. phase .. "): Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            -- Top-up 1 picks up s1 -> think drops o2 into store_queue!
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o2 into store_queue
            eq("R1 setup (" .. phase .. "): o2 dropped", o2.Container == nil, true)
            if phase == "store_underway" then
                env.moves[1]._step_put()
                clock = clock + 0.05
                env.do_think(2) -- starts store trip (moves[2]) for o2
                eq("R1 setup (store_underway): store trip started for o2",
                    env.moves[2] ~= nil and env.moves[2].box == o2, true)
                env.moves[2]._step_pickup() -- bot is now carrying o2!
            end
            return env, rg, rg2, rack, o2
        end

        local end_reasons = { "other_choice", "clear", "load_one", "gunner_takes_over", "bot_dead", "another_send" }
        for _, standing in ipairs({ false, true }) do
            for _, phase in ipairs({ "dropped", "store_underway" }) do
                for _, end_reason in ipairs(end_reasons) do
                    if not standing or (end_reason ~= "gunner_takes_over" and end_reason ~= "bot_dead") then
                        local env, rg, _, rack, o2 = setup_dropped_or_underway(phase, end_reason == "another_send")
                        if standing then
                            env.helper._standing_order = true
                            env.helper.AIController.ObjectiveManager.CurrentOrders = {
                                { Identifier = { Value = "operatereactor" } },
                            }
                        end
                        if end_reason == "other_choice" then
                            env.run_cmd({ "set", "1", "railguncanistershell" })
                        elseif end_reason == "clear" then
                            env.run_cmd({ "clear", "1" })
                        elseif end_reason == "load_one" then
                            TurretAmmoOrders.set_load_mode(1, "one")
                        elseif end_reason == "gunner_takes_over" then
                            rg.comp.User = env.gunner
                            clock = clock + 0.30
                            env.do_think(2)
                        elseif end_reason == "bot_dead" then
                            env.helper.IsDead = true
                            clock = clock + 1.5
                            env.do_think(2)
                        elseif end_reason == "another_send" then
                            eq("Send another_send (" .. phase .. "): Send 2 starts",
                                TurretAmmoOrders.send(env.helper.ID, 2), true)
                        end
                        local tag = "Send end (" .. end_reason .. ", " .. phase
                            .. (standing and ", standing" or "") .. ")"
                        if end_reason == "gunner_takes_over" then
                            eq(tag .. ": 0 StoreItem calls (left to gunner)",
                                count_store_calls_for(env.store_item_calls, o2), 0)
                            local op = make_operate_objective(env.gunner)
                            sim_gunner_fill(env, rg, op, 20)
                            eq(tag .. ": gunner carried o2 to rack", o2.Container == rack, true)
                        elseif end_reason == "bot_dead" then
                            eq(tag .. ": 0 StoreItem calls (bot dead, kept in queue)",
                                count_store_calls_for(env.store_item_calls, o2), 0)
                            -- Next gunner takes the gun and carries o2 to the rack.
                            local op = make_operate_objective(env.gunner)
                            sim_gunner_fill(env, rg, op, 20)
                            eq(tag .. ": next gunner carried o2 to rack", o2.Container == rack, true)
                        else
                            eq(tag .. ": 0 StoreItem calls on Send end",
                                count_store_calls_for(env.store_item_calls, o2), 0)
                            if end_reason == "another_send" then
                                -- Finish Send 2 first, then leftover step carries o2 from turret 1 to rack.
                                sim_top_level_moves(env, 25, 0.5)
                            else
                                sim_top_level_moves(env, 15, 0.5)
                            end
                            eq(tag .. ": 0 StoreItem calls after leftover",
                                count_store_calls_for(env.store_item_calls, o2), 0)
                            eq(tag .. ": o2 carried into rack", o2.Container == rack, true)
                        end
                        env.round_end_cb()
                    end
                end
            end
        end

        -- Two failed trips (both with a shell dropped and after a store trip was under way;
        -- both without and with a standing order) -> shell in rack via leftover, 0 StoreItem calls.
        for _, standing in ipairs({ false, true }) do
            for _, phase in ipairs({ "dropped", "store_underway" }) do
                local env2f = make_realistic_env()
                if standing then
                    env2f.helper._standing_order = true
                    env2f.helper.AIController.ObjectiveManager.CurrentOrders = {
                        { Identifier = { Value = "operatereactor" } },
                    }
                end
                local rack2f = env2f.make_container("Railgun Shell Rack", "railgunshellrack",
                    { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
                local n0_2 = env2f.make_shell("nuclearshell", 100)
                local o1_2 = env2f.make_shell("railgunshell", 100)
                local o2_2 = env2f.make_shell("railgunshell", 100)
                local sp1 = env2f.make_shell("nuclearshell", 100, rack2f)
                local sp2 = env2f.make_shell("nuclearshell", 100, rack2f)
                local sp3 = env2f.make_shell("nuclearshell", 100, rack2f)
                local rg2f = env2f.make_railgun("Railgun", 3, { n0_2, o1_2, o2_2 })
                env2f.items[#env2f.items + 1] = rg2f.turret
                env2f.items[#env2f.items + 1] = rg2f.loader
                env2f.items[#env2f.items + 1] = rack2f
                for _, sh in ipairs({ n0_2, o1_2, o2_2, sp1, sp2, sp3 }) do env2f.items[#env2f.items + 1] = sh end
                env2f.do_think(10)
                env2f.run_cmd({ "set", "1", "nuclearshell" })
                local tag2f = "Send 2-failed (" .. phase .. (standing and ", standing" or "") .. ")"
                eq(tag2f .. ": Send starts", TurretAmmoOrders.send(env2f.helper.ID, 1), true)
                env2f.moves[1]._step_pickup()
                clock = clock + 0.05
                env2f.do_think(1) -- drops o2_2 into store_queue
                if phase == "dropped" then
                    rg2f.container.Inventory._remove_item(n0_2)
                    n0_2.Removed = true
                    env2f.moves[1].Abandon = true -- failure 1
                    clock = clock + 0.05
                    env2f.do_think(2) -- starts first trip (moves[2])
                    eq(tag2f .. ": trip 2 started for loader",
                        env2f.moves[2] ~= nil and env2f.moves[2].targetContainer == rg2f.container, true)
                    env2f.moves[2].Abandon = true -- failure 2 in a row -> job ends
                else
                    -- Complete trip 1 so store trip (moves[2]) is under way for o2_2, then fire all nuclear shells
                    -- so first trip preempts store trip, and fail two consecutive first trips!
                    env2f.moves[1]._step_put()
                    clock = clock + 0.05
                    env2f.do_think(2) -- starts store trip (moves[2]) for o2_2
                    eq(tag2f .. ": store trip under way for o2_2",
                        env2f.moves[2] ~= nil and env2f.moves[2].box == o2_2, true)
                    env2f.moves[2]._step_pickup()
                    rg2f.container.Inventory._remove_item(n0_2)
                    rg2f.container.Inventory._remove_item(sp1)
                    n0_2.Removed = true
                    sp1.Removed = true
                    clock = clock + 0.30
                    env2f.do_think(2) -- preempts store trip, requeues o2_2, starts first trip (moves[3])
                    eq(tag2f .. ": preempted store trip and started first trip",
                        env2f.moves[3] ~= nil and env2f.moves[3].targetContainer == rg2f.container, true)
                    env2f.moves[3].Abandon = true -- failure 1
                    clock = clock + 0.05
                    env2f.do_think(2) -- starts second try (moves[4])
                    eq(tag2f .. ": started second try",
                        env2f.moves[4] ~= nil and env2f.moves[4].targetContainer == rg2f.container, true)
                    env2f.moves[4].Abandon = true -- failure 2 in a row -> job ends
                end
                clock = clock + 0.05
                env2f.do_think(2)
                eq(tag2f .. ": 0 StoreItem calls on Send end",
                    count_store_calls_for(env2f.store_item_calls, o2_2), 0)
                sim_top_level_moves(env2f, 15, 0.5)
                eq(tag2f .. ": 0 StoreItem calls after leftover",
                    count_store_calls_for(env2f.store_item_calls, o2_2), 0)
                eq(tag2f .. ": o2_2 carried into rack", o2_2.Container == rack2f, true)
                env2f.round_end_cb()
            end
        end
    end

    local function test_r1_gunner_store_after_changes()
        for _, case in ipairs({ "clear", "load_one", "other_gunner", "no_spare" }) do
            local env = make_realistic_env()
            local rack = env.make_container("Railgun Shell Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local s1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            env.items[#env.items + 1] = rg.turret
            env.items[#env.items + 1] = rg.loader
            env.items[#env.items + 1] = rack
            for _, sh in ipairs({ n0, o1, s1 }) do env.items[#env.items + 1] = sh end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            local op = make_operate_objective(env.gunner)
            for _ = 1, 8 do clock = clock + 0.25; env.do_crew(rg, op) end
            eq("R1 gunner (" .. case .. "): top-up started", #env.moves, 1)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1 into store_queue
            env.moves[1]._step_put()
            table.remove(op.SubObjectives, 1)
            clock = clock + 0.05
            env.do_think(1)
            eq("R1 gunner (" .. case .. "): o1 loose in queue", o1.Container == nil, true)
            local active_bot = env.gunner
            local active_op = op
            if case == "clear" then
                env.run_cmd({ "clear", "1" })
            elseif case == "load_one" then
                TurretAmmoOrders.set_load_mode(1, "one")
            elseif case == "other_gunner" then
                active_bot = env.extra
                active_op = make_operate_objective(env.extra)
            elseif case == "no_spare" then
                -- Loader has 0 of choice and 0 spares aboard (no_candidate) -> gunner still stores o1!
                rg.container.Inventory._remove_item(n0)
                rg.container.Inventory._remove_item(s1)
                n0.Removed = true
                s1.Removed = true
            end
            -- Must respect the 1.5 s no-target rule (with target present, no store trip starts):
            rg.comp.currentTarget = { _enemy = true }
            for _ = 1, 8 do clock = clock + 0.25; env.do_crew(rg, active_op, active_bot) end
            eq("R1 gunner (" .. case .. "): no store while target present", #env.moves, 1)
            -- Clear target -> after 1.5 s gunner carries o1 to rack!
            rg.comp.currentTarget = nil
            for _ = 1, 10 do
                if #active_op.SubObjectives > 0 then break end
                clock = clock + 0.25
                env.do_crew(rg, active_op, active_bot)
            end
            eq("R1 gunner (" .. case .. "): store trip started",
                #env.moves == 2 and env.moves[2].box == o1, true)
            if env.moves[2] ~= nil then
                env.moves[2]._step_pickup()
                env.moves[2]._step_put()
                table.remove(active_op.SubObjectives, 1)
                clock = clock + 0.05
                env.do_think(1)
            end
            eq("R1 gunner (" .. case .. "): o1 carried into rack", o1.Container == rack, true)
            -- For "clear" with empty queue now: further checks must stay cheap (0 GetTags within cache TTL).
            if case == "clear" then
                clock = clock + 1.1
                env.do_crew(rg, active_op, active_bot) -- caches fresh no_want
                local tag_reads = 0
                local orig_get_tags = rg.turret.GetTags
                rg.turret.GetTags = function()
                    tag_reads = tag_reads + 1
                    return orig_get_tags()
                end
                for _ = 1, 3 do
                    clock = clock + 0.25
                    env.do_crew(rg, active_op, active_bot)
                end
                eq("R1 gunner (clear empty queue): 0 tag reads on cached checks", tag_reads, 0)
            end
            env.round_end_cb()
        end
    end

    local function test_r3_loose_spares_and_racks()
        -- 6 loose spares + empty 6-slot railgunshellrack -> all 6 old shells end in rack (gunner & Send).
        for _, mode_kind in ipairs({ "gunner", "send" }) do
            local env = make_realistic_env()
            local rack = env.make_container("Railgun Shell Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local olds, spares = {}, {}
            for i = 1, 6 do
                olds[i] = env.make_shell("railgunshell", 100)
                spares[i] = env.make_shell("nuclearshell", 100) -- loose! no source container!
            end
            local rg = env.make_railgun("Railgun", 6, olds)
            env.items[#env.items + 1] = rg.turret
            env.items[#env.items + 1] = rg.loader
            env.items[#env.items + 1] = rack
            for i = 1, 6 do
                env.items[#env.items + 1] = olds[i]
                env.items[#env.items + 1] = spares[i]
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            if mode_kind == "gunner" then
                local op = make_operate_objective(env.gunner)
                sim_gunner_fill(env, rg, op, 40)
            else
                eq("R3 loose+rack (send): start", TurretAmmoOrders.send(env.helper.ID, 1), true)
                sim_send_fill(env, 40)
            end
            local in_rack = 0
            for i = 1, 6 do
                if olds[i].Container == rack then in_rack = in_rack + 1 end
            end
            eq("R3 loose+rack (" .. mode_kind .. "): all 6 old shells end in rack", in_rack, 6)
            env.round_end_cb()
        end

        -- 6 loose spares + NO rack aboard -> one StoreItem call each (6 total, 1 per old shell).
        for _, mode_kind in ipairs({ "gunner", "send" }) do
            local env = make_realistic_env()
            local olds, spares = {}, {}
            for i = 1, 6 do
                olds[i] = env.make_shell("railgunshell", 100)
                spares[i] = env.make_shell("nuclearshell", 100) -- loose!
            end
            local rg = env.make_railgun("Railgun", 6, olds)
            env.items[#env.items + 1] = rg.turret
            env.items[#env.items + 1] = rg.loader
            for i = 1, 6 do
                env.items[#env.items + 1] = olds[i]
                env.items[#env.items + 1] = spares[i]
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            if mode_kind == "gunner" then
                local op = make_operate_objective(env.gunner)
                sim_gunner_fill(env, rg, op, 40)
            else
                eq("R3 loose+no-rack (send): start", TurretAmmoOrders.send(env.helper.ID, 1), true)
                sim_send_fill(env, 40)
            end
            local per_old = {}
            for _, c in ipairs(env.store_item_calls) do
                per_old[c.item] = (per_old[c.item] or 0) + 1
            end
            local exact_once = 0
            for i = 1, 6 do
                if per_old[olds[i]] == 1 then exact_once = exact_once + 1 end
            end
            eq("R3 loose+no-rack (" .. mode_kind .. "): exactly 1 StoreItem call per old shell", exact_once, 6)
            eq("R3 loose+no-rack (" .. mode_kind .. "): total StoreItem calls = 6", #env.store_item_calls, 6)
            env.round_end_cb()
        end

        -- Nearest usable rack (skips hidden, ignored, full), and abandoned store tries next rack once then StoreItem.
        local env = make_realistic_env()
        local rack_hidden = env.make_container("Hidden Rack", "railgunshellrack3",
            { "container", "railgunammocontainer" }, 3, "railgunammo", 52, 0)
        rack_hidden.HiddenInGame = true
        rack_hidden.IsHidden = true
        local rack_ignored = env.make_container("Ignored Rack", "railgunshellrack3",
            { "container", "railgunammocontainer" }, 3, "railgunammo", 53, 0)
        rack_ignored._ignored_by_ai = true
        local rack_near = env.make_container("Near Rack", "railgunshellrack3",
            { "container", "railgunammocontainer" }, 3, "railgunammo", 60, 0)
        local rack_mid = env.make_container("Mid Rack", "railgunshellrack3",
            { "container", "railgunammocontainer" }, 3, "railgunammo", 120, 0)
        local rack_far = env.make_container("Far Rack", "railgunshellrack3",
            { "container", "railgunammocontainer" }, 3, "railgunammo", 200, 0)
        local n0 = env.make_shell("nuclearshell", 100)
        local o1 = env.make_shell("railgunshell", 100)
        local sp1 = env.make_shell("nuclearshell", 100) -- loose!
        local rg = env.make_railgun("Railgun", 2, { n0, o1 })
        for _, it in ipairs({ rg.turret, rg.loader, rack_hidden, rack_ignored, rack_near, rack_mid, rack_far,
            n0, o1, sp1 }) do
            env.items[#env.items + 1] = it
        end
        env.do_think(10)
        env.run_cmd({ "set", "1", "nuclearshell" })
        eq("R3 rack-select: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
        env.moves[1]._step_pickup()
        clock = clock + 0.05
        env.do_think(1) -- drops o1
        env.moves[1]._step_put()
        clock = clock + 0.05
        env.do_think(2) -- starts store trip to rack_near (skips hidden and ignored!)
        eq("R3 rack-select: picked nearest usable rack (rack_near)",
            env.moves[2] ~= nil and env.moves[2].targetContainer == rack_near.GetComponentString("ItemContainer"), true)
        -- Abandon store trip 1 -> tries next rack (rack_mid) ONCE (no StoreItem yet)!
        env.moves[2].Abandon = true
        clock = clock + 0.05
        env.do_think(2)
        eq("R3 retry: 0 StoreItem calls after first store abandon", #env.store_item_calls, 0)
        eq("R3 retry: tries next rack (rack_mid) once",
            env.moves[3] ~= nil and env.moves[3].targetContainer == rack_mid.GetComponentString("ItemContainer"), true)
        -- Abandon store trip 2 -> calls StoreItem ONCE and does NOT try rack_far!
        env.moves[3].Abandon = true
        clock = clock + 0.05
        env.do_think(2)
        eq("R3 retry: StoreItem called once after retry failed", #env.store_item_calls, 1)
        eq("R3 retry: did not try a third rack (rack_far)", #env.moves, 3)
        env.round_end_cb()
    end

    local function test_r2_first_trip_preempts_store()
        -- (a) Gunner: new choice during a store trip -> first trip starts within 1 s, old shell stored later.
        local env = make_realistic_env()
        local rack = env.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
        local n0 = env.make_shell("nuclearshell", 100)
        local o1 = env.make_shell("railgunshell", 100)
        local n1 = env.make_shell("nuclearshell", 100, rack)
        local can1 = env.make_shell("railguncanistershell", 100, rack)
        local rg = env.make_railgun("Railgun", 2, { n0, o1 })
        for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, n1, can1 }) do env.items[#env.items + 1] = it end
        env.do_think(10)
        env.run_cmd({ "set", "1", "nuclearshell" })
        local op = make_operate_objective(env.gunner)
        for _ = 1, 8 do clock = clock + 0.25; env.do_crew(rg, op) end
        env.moves[1]._step_pickup()
        clock = clock + 0.05
        env.do_think(1) -- drops o1
        env.moves[1]._step_put()
        table.remove(op.SubObjectives, 1)
        clock = clock + 0.05
        env.do_think(1)
        -- Start gunner store trip for o1:
        for _ = 1, 8 do
            if #op.SubObjectives > 0 then break end
            clock = clock + 0.25
            env.do_crew(rg, op)
        end
        eq("R2 gunner setup: store trip started for o1",
            env.moves[2] ~= nil and env.moves[2].box == o1, true)
        env.moves[2]._step_pickup() -- gunner is carrying o1
        -- Player switches choice to railguncanistershell (not in loader, can1 is aboard!):
        env.run_cmd({ "set", "1", "railguncanistershell" })
        eq("R2 gunner: running store trip abandoned at once", env.moves[2].Abandon, true)
        table.remove(op.SubObjectives, 1)
        -- Within 1 s (0.25 s), gunner starts first trip for can1!
        clock = clock + 0.25
        env.do_crew(rg, op)
        eq("R2 gunner: first trip started within 1 s for can1",
            env.moves[3] ~= nil and env.moves[3].box == can1
                and env.moves[3].targetContainer == rg.container, true)
        -- Finish first trip, then o1 is put away into rack later!
        env.moves[3]._step_pickup()
        env.moves[3]._step_put()
        table.remove(op.SubObjectives, 1)
        clock = clock + 0.05
        env.do_think(1)
        for _ = 1, 10 do
            if #op.SubObjectives > 0 then break end
            clock = clock + 0.25
            env.do_crew(rg, op)
        end
        eq("R2 gunner: o1 store trip restarted after first trip",
            env.moves[4] ~= nil and env.moves[4].box == o1, true)
        env.moves[4]._step_pickup()
        env.moves[4]._step_put()
        eq("R2 gunner: o1 ends up in rack", o1.Container == rack, true)
        env.round_end_cb()

        -- (b) Gunner: new choice during store trip with NO spare -> store trip goes on (and spare check <= 1/s).
        local env_ns = make_realistic_env()
        local rack_ns = env_ns.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
        local ns_n0 = env_ns.make_shell("nuclearshell", 100)
        local ns_o1 = env_ns.make_shell("railgunshell", 100)
        local ns_n1 = env_ns.make_shell("nuclearshell", 100, rack_ns)
        local ns_can_ign = env_ns.make_shell("railguncanistershell", 100, rack_ns)
        ns_can_ign._ignored_by_ai = true -- untakeable spare so find_candidate_box evaluates it!
        local rg_ns = env_ns.make_railgun("Railgun", 2, { ns_n0, ns_o1 })
        for _, it in ipairs({ rg_ns.turret, rg_ns.loader, rack_ns, ns_n0, ns_o1, ns_n1, ns_can_ign }) do
            env_ns.items[#env_ns.items + 1] = it
        end
        env_ns.do_think(10)
        env_ns.run_cmd({ "set", "1", "nuclearshell" })
        local op_ns = make_operate_objective(env_ns.gunner)
        for _ = 1, 8 do clock = clock + 0.25; env_ns.do_crew(rg_ns, op_ns) end
        env_ns.moves[1]._step_pickup()
        clock = clock + 0.05
        env_ns.do_think(1)
        env_ns.moves[1]._step_put()
        table.remove(op_ns.SubObjectives, 1)
        clock = clock + 0.05
        env_ns.do_think(1)
        for _ = 1, 8 do
            if #op_ns.SubObjectives > 0 then break end
            clock = clock + 0.25
            env_ns.do_crew(rg_ns, op_ns)
        end
        eq("R2 no-spare setup: store trip running", env_ns.moves[2] ~= nil and env_ns.moves[2].box == ns_o1, true)
        env_ns.run_cmd({ "set", "1", "railguncanistershell" }) -- 0 canister spares aboard!
        -- Verify spare search runs at most once per second while store trip continues.
        local spare_checks = 0
        local orig_pos = rg_ns.loader.WorldPosition
        setmetatable(rg_ns.loader, {
            __index = function(_, key)
                if key == "WorldPosition" then
                    spare_checks = spare_checks + 1
                    return orig_pos
                end
                return nil
            end,
        })
        rg_ns.loader.WorldPosition = nil
        for _ = 1, 10 do
            clock = clock + 0.25
            env_ns.do_think(1)
        end
        eq("R2 no-spare: store trip goes on when no spare can be taken", env_ns.moves[2].Abandon, false)
        check("R2 no-spare: spare lookup ran 1..3 times over 2.5 s (got " .. spare_checks .. ")",
            spare_checks >= 1 and spare_checks <= 3, tostring(spare_checks))
        env_ns.round_end_cb()

        -- (c) Send: player fires the last chosen shell during a Send store trip -> first trip starts within 1 s,
        --     old shell stored later.
        local env_s = make_realistic_env()
        local rack_s = env_s.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
        local sn0 = env_s.make_shell("nuclearshell", 100)
        local so1 = env_s.make_shell("railgunshell", 100)
        local sn1 = env_s.make_shell("nuclearshell", 100, rack_s)
        local sn2 = env_s.make_shell("nuclearshell", 100, rack_s)
        local rg_s = env_s.make_railgun("Railgun", 2, { sn0, so1 })
        for _, it in ipairs({ rg_s.turret, rg_s.loader, rack_s, sn0, so1, sn1, sn2 }) do
            env_s.items[#env_s.items + 1] = it
        end
        env_s.do_think(10)
        env_s.run_cmd({ "set", "1", "nuclearshell" })
        eq("R2 Send setup: Send starts", TurretAmmoOrders.send(env_s.helper.ID, 1), true)
        env_s.moves[1]._step_pickup()
        clock = clock + 0.05
        env_s.do_think(1) -- drops so1
        env_s.moves[1]._step_put()
        clock = clock + 0.05
        env_s.do_think(2) -- starts store trip (moves[2]) for so1
        eq("R2 Send setup: store trip running for so1", env_s.moves[2] ~= nil and env_s.moves[2].box == so1, true)
        env_s.moves[2]._step_pickup()
        -- Player fires both nuclear shells so loader now holds 0 of choice!
        rg_s.container.Inventory._remove_item(sn0)
        rg_s.container.Inventory._remove_item(sn1)
        sn0.Removed = true
        sn1.Removed = true
        -- Within 1 s of thinks, store trip is preempted and first trip starts for sn2!
        for _ = 1, 4 do
            clock = clock + 0.25
            env_s.do_think(1)
            if #env_s.moves >= 3 then break end
        end
        eq("R2 Send: running store trip abandoned", env_s.moves[2].Abandon, true)
        eq("R2 Send: first trip started within 1 s for sn2",
            env_s.moves[3] ~= nil and env_s.moves[3].box == sn2
                and env_s.moves[3].targetContainer == rg_s.container, true)
        -- Finish first trip -> so1 is carried back to rack afterwards!
        env_s.moves[3]._step_pickup()
        env_s.moves[3]._step_put()
        clock = clock + 0.05
        env_s.do_think(2)
        eq("R2 Send: so1 store trip restarted after first trip",
            env_s.moves[4] ~= nil and env_s.moves[4].box == so1, true)
        env_s.moves[4]._step_pickup()
        env_s.moves[4]._step_put()
        eq("R2 Send: so1 ends up in rack", so1.Container == rack_s, true)
        env_s.round_end_cb()
    end

    local function test_r4_send_survives_one_failure()
        -- (a) 1 failed first trip (abandoned, sets backoff + nuclear hint) + 6 spares -> fills 6/6!
        local env = make_realistic_env()
        local rack = env.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 10, "railgunammo", 60, 0)
        local olds, spares = {}, {}
        for i = 1, 6 do olds[i] = env.make_shell("railgunshell", 100) end
        for i = 1, 7 do spares[i] = env.make_shell("nuclearshell", 100, rack) end
        local rg = env.make_railgun("Railgun", 6, olds)
        env.items[#env.items + 1] = rg.turret
        env.items[#env.items + 1] = rg.loader
        env.items[#env.items + 1] = rack
        for i = 1, 6 do env.items[#env.items + 1] = olds[i] end
        for i = 1, 7 do env.items[#env.items + 1] = spares[i] end
        env.do_think(10)
        env.run_cmd({ "set", "1", "nuclearshell" })
        eq("R4 first-fail: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
        local failed_box = env.moves[1].box
        env.moves[1].Abandon = true -- fails first trip (sets 30 s back-off & nuclear hint!)
        clock = clock + 0.05
        env.do_think(2) -- must NOT stop on back-off; starts trip 2 with a different spare!
        eq("R4 first-fail: started 2nd try with next spare",
            env.moves[2] ~= nil and env.moves[2].box ~= failed_box, true)
        local _, st_nuke = TurretAmmoOrders.status_data()
        local saw_nuke_hint = false
        for _, ev in ipairs(st_nuke.events) do
            if ev.kind == "nuclear" then saw_nuke_hint = true end
        end
        eq("R4 first-fail: nuclear hint line kept", saw_nuke_hint, true)
        sim_send_fill(env, 40)
        local loaded = 0
        for s = 0, 5 do
            local it = rg.container.Inventory.GetItemAt(s)
            if it ~= nil and it.Prefab.Identifier.Value == "nuclearshell" then loaded = loaded + 1 end
        end
        eq("R4 first-fail: loader filled to 6/6 despite 1 failed first trip", loaded, 6)
        env.round_end_cb()

        -- (b) 1 failed top-up trip (sets 30 s top-up wait) + 5 good spares -> fills 6/6!
        local env_tu = make_realistic_env()
        local rack_tu = env_tu.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 10, "railgunammo", 60, 0)
        local tu_loaded = env_tu.make_shell("nuclearshell", 100)
        local tu_spares = {}
        for i = 1, 6 do tu_spares[i] = env_tu.make_shell("nuclearshell", 100, rack_tu) end
        local rg_tu = env_tu.make_railgun("Railgun", 6, { tu_loaded })
        env_tu.items[#env_tu.items + 1] = rg_tu.turret
        env_tu.items[#env_tu.items + 1] = rg_tu.loader
        env_tu.items[#env_tu.items + 1] = rack_tu
        env_tu.items[#env_tu.items + 1] = tu_loaded
        for i = 1, 6 do env_tu.items[#env_tu.items + 1] = tu_spares[i] end
        env_tu.do_think(10)
        env_tu.run_cmd({ "set", "1", "nuclearshell" })
        eq("R4 topup-fail: Send starts", TurretAmmoOrders.send(env_tu.helper.ID, 1), true)
        -- Fail top-up trip 1 (abandoned -> sets 30 s top-up wait) -> must continue immediately!
        env_tu.moves[1].Abandon = true
        clock = clock + 0.05
        env_tu.do_think(2)
        eq("R4 topup-fail: started 2nd try immediately despite 30 s top-up wait",
            env_tu.moves[2] ~= nil and env_tu.moves[2].box ~= env_tu.moves[1].box, true)
        -- Succeed trip 2 (resets consecutive failure count to 0!), then fail trip 3 (only 1 in a row -> survives!)
        env_tu.moves[2]._step_pickup()
        env_tu.moves[2]._step_put()
        clock = clock + 0.05
        env_tu.do_think(2)
        -- Add 1 more spare so we still have enough to fill to 6 after a second non-consecutive failure!
        local extra_sp = env_tu.make_shell("nuclearshell", 100, rack_tu)
        env_tu.items[#env_tu.items + 1] = extra_sp
        clock = clock + 125.0
        env_tu.do_think(5) -- refresh scan if needed
        env_tu.moves[3].Abandon = true -- 1 failure after a success -> must NOT stop!
        clock = clock + 0.05
        env_tu.do_think(2)
        local _, ld_mid = TurretAmmoOrders.list_data()
        eq("R4 non-consecutive failure: job stays alive (count reset on success)",
            ld_mid.turrets[1].send_job_bot ~= nil, true)
        sim_send_fill(env_tu, 40)
        local tu_count = 0
        for s = 0, 5 do
            local it = rg_tu.container.Inventory.GetItemAt(s)
            if it ~= nil and it.Prefab.Identifier.Value == "nuclearshell" then tu_count = tu_count + 1 end
        end
        eq("R4 topup-fail: filled to 6/6", tu_count, 6)
        env_tu.round_end_cb()

        -- (c) Two failures in a row (timeout + completed_lost) -> stops with exact message!
        local env_2 = make_realistic_env()
        local rack_2 = env_2.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
        local f_sp1 = env_2.make_shell("nuclearshell", 100, rack_2)
        local f_sp2 = env_2.make_shell("nuclearshell", 100, rack_2)
        local f_sp3 = env_2.make_shell("nuclearshell", 100, rack_2)
        local rg_2 = env_2.make_railgun("Railgun", 6, {})
        for _, it in ipairs({ rg_2.turret, rg_2.loader, rack_2, f_sp1, f_sp2, f_sp3 }) do
            env_2.items[#env_2.items + 1] = it
        end
        env_2.do_think(10)
        env_2.run_cmd({ "set", "1", "nuclearshell" })
        eq("R4 2-in-a-row: Send starts", TurretAmmoOrders.send(env_2.helper.ID, 1), true)
        -- Failure 1: 60 s timeout -> survives and starts trip 2!
        clock = clock + 61.0
        env_2.do_think(2)
        local _, ld_f1 = TurretAmmoOrders.list_data()
        eq("R4 2-in-a-row: survives 1st timeout", ld_f1.turrets[1].send_job_bot ~= nil, true)
        eq("R4 2-in-a-row: started trip 2 with next spare",
            env_2.moves[2] ~= nil and env_2.moves[2].box ~= env_2.moves[1].box, true)
        -- Failure 2: completed_lost (IsCompleted=true without shell in loader) -> stops!
        env_2.moves[2].IsCompleted = true
        clock = clock + 0.05
        env_2.do_think(2)
        local _, ld_f2 = TurretAmmoOrders.list_data()
        eq("R4 2-in-a-row: job stopped after 2 consecutive failures", ld_f2.turrets[1].send_job_bot == nil, true)
        local _, st_f2 = TurretAmmoOrders.status_data()
        local saw_2_failed = false
        for _, ev in ipairs(st_f2.events) do
            if string.find(ev.message, "send stopped (2 trips failed)", 1, true) ~= nil then
                saw_2_failed = true
            end
        end
        eq("R4 2-in-a-row: logged exact 'send stopped (2 trips failed)'", saw_2_failed, true)
        env_2.round_end_cb()
    end

    local function test_r5_send_step_cost()
        local env = make_realistic_env()
        local rack = env.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
        local s1 = env.make_shell("nuclearshell", 100, rack)
        local rg = env.make_railgun("Railgun", 6, {})
        for _, it in ipairs({ rg.turret, rg.loader, rack, s1 }) do env.items[#env.items + 1] = it end
        env.do_think(10)
        env.run_cmd({ "set", "1", "nuclearshell" })
        eq("R5 cost: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
        -- Wrap Character.CharacterList and rg.turret.GetTags to count bot collections and tag reads over 60 thinks!
        local bot_collects = 0
        local tag_reads = 0
        local real_char_list = Character.CharacterList
        local orig_char_mt = getmetatable(Character)
        Character.CharacterList = nil
        setmetatable(Character, {
            __index = function(_, key)
                if key == "CharacterList" then
                    bot_collects = bot_collects + 1
                    return real_char_list
                end
                return nil
            end,
        })
        local orig_get_tags = rg.turret.GetTags
        rg.turret.GetTags = function()
            tag_reads = tag_reads + 1
            return orig_get_tags()
        end
        for _ = 1, 60 do
            clock = clock + (1.0 / 60.0)
            env.do_think(1)
        end
        setmetatable(Character, orig_char_mt)
        Character.CharacterList = real_char_list
        check("R5 cost: at most 5 bot collections over 60 thinks in 1 s (got " .. bot_collects .. ")",
            bot_collects <= 5, tostring(bot_collects))
        check("R5 cost: at most 5 tag reads over 60 thinks in 1 s (got " .. tag_reads .. ")",
            tag_reads <= 5, tostring(tag_reads))
        env.round_end_cb()
    end

    local function test_review_gaps()
        -- (a) 60 s store limit -> tries next rack once, then StoreItem.
        local env_t = make_realistic_env()
        local r1 = env_t.make_container("Rack 1", "railgunshellrack3",
            { "container", "railgunammocontainer" }, 3, "railgunammo", 60, 0)
        local r2 = env_t.make_container("Rack 2", "railgunshellrack3",
            { "container", "railgunammocontainer" }, 3, "railgunammo", 120, 0)
        local n0 = env_t.make_shell("nuclearshell", 100)
        local o1 = env_t.make_shell("railgunshell", 100)
        local s1 = env_t.make_shell("nuclearshell", 100, r1)
        local rg_t = env_t.make_railgun("Railgun", 2, { n0, o1 })
        for _, it in ipairs({ rg_t.turret, rg_t.loader, r1, r2, n0, o1, s1 }) do
            env_t.items[#env_t.items + 1] = it
        end
        env_t.do_think(10)
        env_t.run_cmd({ "set", "1", "nuclearshell" })
        eq("gap 60s-store: Send starts", TurretAmmoOrders.send(env_t.helper.ID, 1), true)
        env_t.moves[1]._step_pickup()
        clock = clock + 0.05
        env_t.do_think(1) -- drops o1
        env_t.moves[1]._step_put()
        clock = clock + 0.05
        env_t.do_think(2) -- starts store trip (moves[2]) to r1
        clock = clock + 59.0
        env_t.do_think(1)
        eq("gap 60s-store: still running at 59 s", env_t.moves[2].Abandon, false)
        clock = clock + 2.0 -- >= 60 s -> times out, tries r2!
        env_t.do_think(2)
        eq("gap 60s-store: timed out at 60 s", env_t.moves[2].Abandon, true)
        eq("gap 60s-store: retries next rack (r2)",
            env_t.moves[3] ~= nil and env_t.moves[3].targetContainer == r2.GetComponentString("ItemContainer"), true)
        clock = clock + 61.0 -- retry also times out at 60 s -> StoreItem once!
        env_t.do_think(2)
        eq("gap 60s-store: retry timed out and called StoreItem once",
            env_t.moves[3].Abandon == true and #env_t.store_item_calls == 1, true)
        env_t.round_end_cb()

        -- (b) carry_over_store to a new order (including fallback rack when source was nil!).
        local env_cs = make_realistic_env()
        local r_cs = env_cs.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
        local cs_n0 = env_cs.make_shell("nuclearshell", 100)
        local cs_o1 = env_cs.make_shell("railgunshell", 100)
        local cs_s1 = env_cs.make_shell("nuclearshell", 100) -- loose -> fallback rack!
        local rg_cs = env_cs.make_railgun("Railgun", 2, { cs_n0, cs_o1 })
        for _, it in ipairs({ rg_cs.turret, rg_cs.loader, r_cs, cs_n0, cs_o1, cs_s1 }) do
            env_cs.items[#env_cs.items + 1] = it
        end
        env_cs.do_think(10)
        env_cs.run_cmd({ "set", "1", "nuclearshell" })
        local op1 = make_operate_objective(env_cs.gunner)
        op1.Component = rg_cs.comp
        for _ = 1, 8 do clock = clock + 0.25; env_cs.do_crew(rg_cs, op1) end
        env_cs.moves[1]._step_pickup()
        clock = clock + 0.05
        env_cs.do_think(1) -- drops cs_o1
        env_cs.moves[1]._step_put()
        table.remove(op1.SubObjectives, 1)
        clock = clock + 0.05
        env_cs.do_think(1)
        for _ = 1, 8 do
            if #op1.SubObjectives > 0 then break end
            clock = clock + 0.25
            env_cs.do_crew(rg_cs, op1)
        end
        eq("gap carry_over_store: store trip started", env_cs.moves[2] ~= nil and env_cs.moves[2].box == cs_o1, true)
        env_cs.moves[2]._step_pickup() -- bot carries cs_o1
        local op2 = make_operate_objective(env_cs.gunner)
        op2.Component = rg_cs.comp
        clock = clock + 0.25
        env_cs.do_crew(rg_cs, op2) -- follow_new_order carries store trip over!
        eq("gap carry_over_store: carried over onto new order",
            env_cs.moves[3] ~= nil and env_cs.moves[3].box == cs_o1
                and env_cs.moves[3].targetContainer == r_cs.GetComponentString("ItemContainer"), true)
        eq("gap carry_over_store: bot kept holding cs_o1 (DropIfFails=false)",
            env_cs.gunner._held[cs_o1] == true, true)
        env_cs.round_end_cb()

        -- (c) Send fetches first while a store is queued.
        local env_sf = make_realistic_env()
        local r_sf = env_sf.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
        local sf_n0 = env_sf.make_shell("nuclearshell", 100)
        local sf_o1 = env_sf.make_shell("railgunshell", 100)
        local sf_s1 = env_sf.make_shell("nuclearshell", 100, r_sf)
        local sf_s2 = env_sf.make_shell("nuclearshell", 100, r_sf)
        local rg_sf = env_sf.make_railgun("Railgun", 2, { sf_n0, sf_o1 })
        for _, it in ipairs({ rg_sf.turret, rg_sf.loader, r_sf, sf_n0, sf_o1, sf_s1, sf_s2 }) do
            env_sf.items[#env_sf.items + 1] = it
        end
        env_sf.do_think(10)
        env_sf.run_cmd({ "set", "1", "nuclearshell" })
        eq("gap Send-first: Send starts", TurretAmmoOrders.send(env_sf.helper.ID, 1), true)
        env_sf.moves[1]._step_pickup()
        clock = clock + 0.05
        env_sf.do_think(1) -- drops sf_o1 into store_queue!
        env_sf.moves[1]._step_put()
        -- Before next think runs store trip, loader loses both nuclear shells -> 0 choice loaded!
        rg_sf.container.Inventory._remove_item(sf_n0)
        rg_sf.container.Inventory._remove_item(sf_s1)
        sf_n0.Removed = true
        sf_s1.Removed = true
        clock = clock + 0.05
        env_sf.do_think(2) -- must start first trip for sf_s2 BEFORE storing sf_o1!
        eq("gap Send-first: fetched sf_s2 before storing queued sf_o1",
            env_sf.moves[2] ~= nil and env_sf.moves[2].box == sf_s2
                and env_sf.moves[2].targetContainer == rg_sf.container, true)
        env_sf.round_end_cb()

        -- (d) Timed-out top-up sets NO turret back-off; (e) new gunner resets 1.5 s count;
        -- (f) new choice clears top-up wait.
        local env_g = make_realistic_env()
        local r_g = env_g.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
        local g_n0 = env_g.make_shell("nuclearshell", 100)
        local g_s1 = env_g.make_shell("nuclearshell", 100, r_g)
        local g_s2 = env_g.make_shell("nuclearshell", 100, r_g)
        local g_can = env_g.make_shell("railguncanistershell", 100, r_g)
        local rg_g = env_g.make_railgun("Railgun", 3, { g_n0 })
        for _, it in ipairs({ rg_g.turret, rg_g.loader, r_g, g_n0, g_s1, g_s2, g_can }) do
            env_g.items[#env_g.items + 1] = it
        end
        env_g.do_think(10)
        env_g.run_cmd({ "set", "1", "nuclearshell" })
        local op_a = make_operate_objective(env_g.gunner)
        local op_b = make_operate_objective(env_g.extra)
        -- (e) Gunner A checks 1.25 s clear (6 checks: 0..1.25 s), then Gunner B takes over!
        for _ = 1, 6 do clock = clock + 0.25; env_g.do_crew(rg_g, op_a, env_g.gunner) end
        eq("gap new-gunner: no top-up at 1.25 s", #env_g.moves, 0)
        -- Gunner B's 1st, 2nd, 3rd checks (+0.25, +0.50, +0.75 s) must NOT fire yet!
        for _ = 1, 3 do clock = clock + 0.25; env_g.do_crew(rg_g, op_b, env_g.extra) end
        eq("gap new-gunner: new gunner restarted 1.5 s count (0 moves at +0.75 s)", #env_g.moves, 0)
        -- Advance 4 more checks (+1.0, +1.25, +1.50 s for Gunner B) -> starts top-up!
        for _ = 1, 4 do clock = clock + 0.25; env_g.do_crew(rg_g, op_b, env_g.extra) end
        eq("gap new-gunner: starts after full 1.5 s for new gunner", #env_g.moves, 1)
        -- (d) Time out this top-up (60 s) -> NO turret back-off, 30 s top-up wait set!
        clock = clock + 61.0
        env_g.do_think(1)
        table.remove(op_b.SubObjectives, 1)
        local _, st_g = TurretAmmoOrders.status_data()
        eq("gap timeout-topup: 0 turret backoffs set", #st_g.backoffs, 0)
        for _ = 1, 8 do clock = clock + 0.25; env_g.do_crew(rg_g, op_b, env_g.extra) end
        eq("gap timeout-topup: top-up wait blocks next top-up", #env_g.moves, 1)
        -- (f) New choice clears top-up wait! (Set nuclearshell again -> clears topup_wait & exclusions!)
        env_g.run_cmd({ "set", "1", "nuclearshell" })
        for _ = 1, 8 do clock = clock + 0.25; env_g.do_crew(rg_g, op_b, env_g.extra) end
        eq("gap new-choice: cleared top-up wait so top-up starts within 2 s", #env_g.moves, 2)
        env_g.round_end_cb()

        -- (g) Queue is empty after round end (and stop / disabled: no StoreItem, no leftover store trip).
        local env_re = make_realistic_env()
        local r_re = env_re.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
        local re_n0 = env_re.make_shell("nuclearshell", 100)
        local re_o1 = env_re.make_shell("railgunshell", 100)
        local re_s1 = env_re.make_shell("nuclearshell", 100, r_re)
        local rg_re = env_re.make_railgun("Railgun", 2, { re_n0, re_o1 })
        for _, it in ipairs({ rg_re.turret, rg_re.loader, r_re, re_n0, re_o1, re_s1 }) do
            env_re.items[#env_re.items + 1] = it
        end
        env_re.do_think(10)
        env_re.run_cmd({ "set", "1", "nuclearshell" })
        eq("gap round-end: Send starts", TurretAmmoOrders.send(env_re.helper.ID, 1), true)
        env_re.moves[1]._step_pickup()
        clock = clock + 0.05
        env_re.do_think(1) -- drops re_o1 into store_queue
        env_re.round_end_cb()
        eq("gap round-end: 0 StoreItem calls on round end", #env_re.store_item_calls, 0)
        -- Next round: gunner on rg_re with re_o1 still loose must NOT start a leftover store trip!
        local op_re = make_operate_objective(env_re.gunner)
        local moves_before_re = #env_re.moves
        for _ = 1, 10 do clock = clock + 0.25; env_re.do_crew(rg_re, op_re) end
        local saw_leftover = false
        for i = moves_before_re + 1, #env_re.moves do
            if env_re.moves[i].box == re_o1 then saw_leftover = true end
        end
        eq("gap round-end: store queue is empty after round end", saw_leftover, false)
        env_re.round_end_cb()

        -- (h) Job's own store trip is not taken for a foreign MoveItem.
        local env_fm = make_realistic_env()
        local r_fm = env_fm.make_container("Rack", "railgunshellrack",
            { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
        local fm_n0 = env_fm.make_shell("nuclearshell", 100)
        local fm_o1 = env_fm.make_shell("railgunshell", 100)
        local fm_s1 = env_fm.make_shell("nuclearshell", 100, r_fm)
        local fm_s2 = env_fm.make_shell("nuclearshell", 100, r_fm)
        local rg_fm1 = env_fm.make_railgun("Railgun 1", 2, { fm_n0, fm_o1 })
        local rg_fm2 = env_fm.make_railgun("Railgun 2", 2, {})
        for _, it in ipairs({ rg_fm1.turret, rg_fm1.loader, rg_fm2.turret, rg_fm2.loader,
            r_fm, fm_n0, fm_o1, fm_s1, fm_s2 }) do
            env_fm.items[#env_fm.items + 1] = it
        end
        env_fm.do_think(10)
        env_fm.run_cmd({ "set", "1", "nuclearshell" })
        env_fm.run_cmd({ "set", "2", "nuclearshell" })
        eq("gap own-store-not-foreign: Send 1 starts", TurretAmmoOrders.send(env_fm.helper.ID, 1), true)
        env_fm.moves[1]._step_pickup()
        clock = clock + 0.05
        env_fm.do_think(1) -- drops fm_o1
        env_fm.moves[1]._step_put()
        clock = clock + 0.05
        env_fm.do_think(2) -- starts store trip (moves[2]) on helper.Objectives!
        eq("gap own-store-not-foreign: store trip running",
            env_fm.moves[2] ~= nil and env_fm.moves[2].box == fm_o1, true)
        -- Sending the same bot to Railgun 2 must NOT refuse with "already has another MoveItem objective active"!
        local ok_s2, msg_s2 = TurretAmmoOrders.send(env_fm.helper.ID, 2)
        eq("gap own-store-not-foreign: Send 2 succeeds (own store trip not treated as foreign)", ok_s2, true)
        check("gap own-store-not-foreign: no foreign error",
            string.find(tostring(msg_s2), "another MoveItem", 1, true) == nil, tostring(msg_s2))
        env_fm.round_end_cb()
    end

    local function test_leftovers_gunner_and_panel()
        -- (a) Gunner gone after a drop; gone mid store trip; gone on the last store trip with a full loader.
        for _, case in ipairs({ "after_drop", "mid_store", "last_store_full" }) do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local cap = case == "last_store_full" and 2 or 3
            local loaded = {}
            loaded[1] = env.make_shell("nuclearshell", 100)
            local old_target = env.make_shell("railgunshell", 100)
            if cap == 3 then
                loaded[2] = env.make_shell("railgunshell", 100)
                loaded[3] = old_target
            else
                loaded[2] = old_target
            end
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", cap, loaded)
            env.items[#env.items + 1] = rg.turret
            env.items[#env.items + 1] = rg.loader
            env.items[#env.items + 1] = rack
            for _, sh in ipairs(loaded) do env.items[#env.items + 1] = sh end
            env.items[#env.items + 1] = sp1
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            local op = make_operate_objective(env.gunner)
            op.Component = rg.comp
            local mgr = env.gunner.AIController.ObjectiveManager
            local order_live = true
            mgr.IsOrder = function(o) return o == op and order_live end
            mgr.CurrentObjective = op
            rg.comp.User = env.gunner
            for _ = 1, 8 do clock = clock + 0.25; env.do_crew(rg, op) end
            eq("leftover gunner (" .. case .. "): top-up started", #env.moves, 1)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops old_target
            env.moves[1]._step_put()
            table.remove(op.SubObjectives, 1)
            clock = clock + 0.05
            env.do_think(1)
            if case == "mid_store" or case == "last_store_full" then
                for _ = 1, 8 do
                    if #op.SubObjectives > 0 then break end
                    clock = clock + 0.25
                    env.do_crew(rg, op)
                end
                eq("leftover gunner (" .. case .. "): gunner store trip started",
                    env.moves[2] ~= nil and env.moves[2].box == old_target, true)
                env.moves[2]._step_pickup() -- gunner carrying old_target mid store trip
            end
            -- Gunner leaves the gun (order dismissed, User cleared) and takes a standing order elsewhere.
            order_live = false
            mgr.CurrentObjective = nil
            rg.comp.User = nil
            env.gunner._standing_order = true
            -- Must wait 3 s before leftover starts (check at 2 s -> not started yet).
            clock = clock + 1.1
            env.do_think(1) -- polls/detaches old store trip if any; starts 3 s idle clock if after_drop
            local moves_before_wait = #env.moves
            clock = clock + 2.0
            env.do_think(1)
            eq("leftover gunner (" .. case .. "): waits full 3 s before starting", #env.moves, moves_before_wait)
            -- Advance past 3 s -> leftover store trip starts with SEND_BASE_PRIORITY (75)!
            clock = clock + 2.0
            env.do_think(1)
            local lo_mv = env.moves[#env.moves]
            eq("leftover gunner (" .. case .. "): leftover store trip started for old_target",
                #env.moves > moves_before_wait and lo_mv.box == old_target and lo_mv.BasePriority == 75, true)
            -- Panel row must NOT say that the bot is filling while leftover trip runs!
            local _, ld = TurretAmmoOrders.list_data()
            local row = pm.build_row(ld.turrets[1], ld.bots)
            eq("leftover panel (" .. case .. "): row does not say is filling",
                string.find(row.status_text, "is filling", 1, true) == nil, true)
            -- Complete leftover trip under standing order -> shell ends in rack, 0 StoreItem!
            sim_top_level_moves(env, 6, 0.5)
            eq("leftover gunner (" .. case .. "): old_target in rack", old_target.Container == rack, true)
            eq("leftover gunner (" .. case .. "): 0 StoreItem calls", #env.store_item_calls, 0)
            env.round_end_cb()
        end

        -- (b) First trip removal sets removed_by (detect_first_trip_removed): gunner leaves after first trip -> rack!
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local o0 = env.make_shell("railgunshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { o0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, o0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            local op = make_operate_objective(env.gunner)
            env.gunner._standing_order = true
            clock = clock + 0.5
            env.do_crew(rg, op)
            eq("leftover first-trip: first trip started", #env.moves, 1)
            env.moves[1]._step_pickup()
            env.moves[1]._step_put() -- removes o0 from slot 0 (game calls StoreItem once on gunner)
            table.remove(op.SubObjectives, 1)
            clock = clock + 0.05
            env.do_think(1) -- detect_first_trip_removed enqueues o0 with removed_by = gunner!
            -- Gunner leaves gun immediately -> after 3 s gunner carries o0 to rack via leftover trip!
            sim_top_level_moves(env, 12, 0.5)
            eq("leftover first-trip: o0 carried to rack by removing gunner", o0.Container == rack, true)
            env.round_end_cb()
        end

        -- (c) Bot on another submarine does not start leftover until back on turret's sub.
        do
            local env = make_realistic_env()
            local alt_sub = { ID = 9999, GetItems = function() return {} end }
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("leftover sub-check: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            env.helper.Submarine = alt_sub
            for _ = 1, 8 do clock = clock + 1.0; env.do_think(1) end
            eq("leftover sub-check: no trip while bot is on another sub", #env.moves, 1)
            env.helper.Submarine = env.sub
            sim_top_level_moves(env, 10, 0.5)
            eq("leftover sub-check: shell carried to rack once bot returns", o1.Container == rack, true)
            env.round_end_cb()
        end
    end

    local function test_leftovers_edges_and_interruption()
        -- (a) No rack takes it -> one StoreItem call and entry dropped.
        do
            local env = make_realistic_env()
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100) -- loose, no rack aboard
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("leftover no-rack: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            eq("leftover no-rack: 0 StoreItem immediately on Send end", #env.store_item_calls, 0)
            for _ = 1, 10 do clock = clock + 1.0; env.do_think(1) end
            eq("leftover no-rack: StoreItem called exactly once after 3 s", #env.store_item_calls, 1)
            eq("leftover no-rack: StoreItem called for helper and o1",
                env.store_item_calls[1].bot == env.helper and env.store_item_calls[1].item == o1, true)
            env.round_end_cb()
        end

        -- (b) Removing bot dead -> waits; then a second bot's Send puts the shell away (and per-bot StoreItem).
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local sp2 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1, sp2 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("leftover dead-bot: Send 1 starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.helper.IsDead = true
            for _ = 1, 8 do clock = clock + 1.0; env.do_think(1) end
            eq("leftover dead-bot: 0 leftover trips and 0 StoreItem while removing bot dead",
                #env.moves .. "/" .. #env.store_item_calls, "1/0")
            -- Second bot's Send runs -> puts o1 away in rack!
            eq("leftover dead-bot: Send 2 by extra starts", TurretAmmoOrders.send(env.extra.ID, 1), true)
            sim_send_fill(env, 20)
            eq("leftover dead-bot: o1 carried to rack by second bot's Send", o1.Container == rack, true)
            env.round_end_cb()

            -- Per-bot StoreItem tracking: first trip called StoreItem on bot 1 -> bot 1 dies ->
            -- no rack aboard -> second bot's Send still asks bot 2 once!
            local env_pb = make_realistic_env()
            local pb_o0 = env_pb.make_shell("railgunshell", 100)
            local pb_o1 = env_pb.make_shell("railgunshell", 100)
            local pb_sp1 = env_pb.make_shell("nuclearshell", 100) -- loose, no rack aboard
            local pb_sp2 = env_pb.make_shell("nuclearshell", 100)
            local rg_pb = env_pb.make_railgun("Railgun", 2, { pb_o0, pb_o1 })
            for _, it in ipairs({ rg_pb.turret, rg_pb.loader, pb_o0, pb_o1, pb_sp1, pb_sp2 }) do
                env_pb.items[#env_pb.items + 1] = it
            end
            env_pb.do_think(10)
            env_pb.run_cmd({ "set", "1", "nuclearshell" })
            eq("per-bot StoreItem: Send 1 starts", TurretAmmoOrders.send(env_pb.helper.ID, 1), true)
            env_pb.moves[1]._step_pickup()
            env_pb.moves[1]._step_put() -- removes pb_o0, game calls StoreItem(pb_o0) on helper!
            env_pb.helper.IsDead = true -- helper dies before storing pb_o0
            clock = clock + 0.05
            env_pb.do_think(2) -- detect_first_trip_removed enqueues pb_o0 with store_item_called_by[helper]=true
            eq("per-bot StoreItem: 1 call so far (on helper)", #env_pb.store_item_calls, 1)
            eq("per-bot StoreItem: Send 2 by extra starts", TurretAmmoOrders.send(env_pb.extra.ID, 1), true)
            env_pb.moves[2]._step_pickup()
            clock = clock + 0.05
            env_pb.do_think(1) -- drops pb_o1
            env_pb.moves[2]._step_put()
            clock = clock + 0.05
            env_pb.do_think(2) -- no rack takes pb_o0 -> asks extra ONCE!
            local extra_asked = 0
            for _, c in ipairs(env_pb.store_item_calls) do
                if c.bot == env_pb.extra and c.item == pb_o0 then extra_asked = extra_asked + 1 end
            end
            eq("per-bot StoreItem: second bot asked once for pb_o0", extra_asked, 1)
            env_pb.round_end_cb()
        end

        -- (c) Gunner takes the gun during a leftover trip -> leftover ended, requeued, gunner puts it away.
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("leftover gunner-takeover: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            -- Wait 4 s so leftover trip starts (moves[2]).
            for _ = 1, 5 do clock = clock + 1.0; env.do_think(1) end
            eq("leftover gunner-takeover: leftover trip started",
                env.moves[2] ~= nil and env.moves[2].box == o1, true)
            env.moves[2]._step_pickup() -- helper carrying o1
            -- Gunner takes the gun -> leftover trip ended & o1 requeued!
            local op = make_operate_objective(env.gunner)
            rg.comp.User = env.gunner
            clock = clock + 0.25
            env.do_crew(rg, op)
            eq("leftover gunner-takeover: leftover trip abandoned", env.moves[2].Abandon, true)
            sim_gunner_fill(env, rg, op, 20)
            eq("leftover gunner-takeover: gunner carried o1 to rack", o1.Container == rack, true)
            eq("leftover gunner-takeover: 0 StoreItem calls", #env.store_item_calls, 0)
            env.round_end_cb()
        end

        -- (d) Send to that bot (and Send to that turret) during a leftover trip -> accepted, shell put away later.
        for _, target_turret in ipairs({ 2, 1 }) do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local sp2 = env.make_shell("nuclearshell", 100, rack)
            local rg1 = env.make_railgun("Railgun 1", 2, { n0, o1 })
            local rg2 = env.make_railgun("Railgun 2", 2, {})
            for _, it in ipairs({ rg1.turret, rg1.loader, rg2.turret, rg2.loader, rack, n0, o1, sp1, sp2 }) do
                env.items[#env.items + 1] = it
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            env.run_cmd({ "set", "2", "nuclearshell" })
            eq("leftover send-during (" .. target_turret .. "): Send 1 starts",
                TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            if target_turret == 1 then
                env.run_cmd({ "set", "1", "nuclearshell" })
            end
            -- Wait 4 s so leftover trip starts on turret 1 (moves[2]).
            for _ = 1, 5 do clock = clock + 1.0; env.do_think(1) end
            eq("leftover send-during (" .. target_turret .. "): leftover trip started",
                env.moves[2] ~= nil and env.moves[2].box == o1, true)
            env.moves[2]._step_pickup()
            local send_bot = target_turret == 2 and env.helper.ID or env.extra.ID
            local ok_s, msg_s = TurretAmmoOrders.send(send_bot, target_turret)
            eq("leftover send-during (" .. target_turret .. "): Send accepted (" .. tostring(msg_s) .. ")", ok_s, true)
            eq("leftover send-during (" .. target_turret .. "): leftover trip ended", env.moves[2].Abandon, true)
            sim_top_level_moves(env, 30, 0.5)
            eq("leftover send-during (" .. target_turret .. "): o1 put away in rack later", o1.Container == rack, true)
            eq("leftover send-during (" .. target_turret .. "): 0 StoreItem calls", #env.store_item_calls, 0)
            env.round_end_cb()
        end

        -- (e) Leftover trip interrupted 3 times -> requeues, waits 30 s, then 60 s, then StoreItem once & stays queued.
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("leftover 3-int: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            for attempt = 1, 3 do
                local before_n = #env.moves
                local max_wait = ({ 5, 35, 65 })[attempt]
                for _ = 1, max_wait do
                    if #env.moves > before_n then break end
                    clock = clock + 1.0
                    env.do_think(1)
                end
                eq("leftover 3-int attempt " .. attempt .. ": started",
                    #env.moves == before_n + 1 and env.moves[#env.moves].box == o1, true)
                -- Detach objective from ObjectiveManager.Objectives -> interrupted!
                env.helper.AIController.ObjectiveManager.Objectives = {}
                clock = clock + 1.1
                env.do_think(1) -- poll_store detects not attached -> interrupted!
                if attempt < 3 then
                    eq("leftover 3-int attempt " .. attempt .. ": 0 StoreItem yet", #env.store_item_calls, 0)
                    local after_int = #env.moves
                    for _ = 1, 25 do clock = clock + 1.0; env.do_think(1) end
                    eq("leftover 3-int attempt " .. attempt .. ": waits (not started at 25 s)",
                        #env.moves, after_int)
                end
            end
            eq("leftover 3-int: StoreItem called once after 3rd interruption", #env.store_item_calls, 1)
            local final_moves = #env.moves
            for _ = 1, 35 do clock = clock + 1.0; env.do_think(1) end
            eq("leftover 3-int: no 4th leftover trip", #env.moves, final_moves)
            eq("leftover 3-int: still only 1 StoreItem call", #env.store_item_calls, 1)
            -- Entry stayed in the queue: a later gunner carries o1 to the rack!
            local op = make_operate_objective(env.gunner)
            rg.comp.User = env.gunner
            sim_gunner_fill(env, rg, op, 20)
            eq("leftover 3-int: later gunner carries o1 to rack", o1.Container == rack, true)
            env.round_end_cb()
        end

        -- (f) Two turrets with leftovers of the same bot: one trip at a time, both cleared.
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n1 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local n2 = env.make_shell("nuclearshell", 100)
            local o2 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local sp2 = env.make_shell("nuclearshell", 100, rack)
            local rg1 = env.make_railgun("Railgun 1", 2, { n1, o1 })
            local rg2 = env.make_railgun("Railgun 2", 2, { n2, o2 })
            for _, it in ipairs({ rg1.turret, rg1.loader, rg2.turret, rg2.loader, rack, n1, o1, n2, o2, sp1, sp2 }) do
                env.items[#env.items + 1] = it
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            env.run_cmd({ "set", "2", "nuclearshell" })
            -- Drop o1 on Railgun 1 with helper, switch helper to Railgun 2 and drop o2, then clear both!
            eq("leftover 2-turrets: Send 1 starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            eq("leftover 2-turrets: Send 2 starts", TurretAmmoOrders.send(env.helper.ID, 2), true)
            env.moves[2]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o2
            env.run_cmd({ "clear", "1" })
            env.run_cmd({ "clear", "2" })
            -- Advance until first leftover trip starts: MUST start ONLY ONE (not two simultaneous trips)!
            local started_before = #env.moves
            for _ = 1, 5 do
                if #env.moves > started_before then break end
                clock = clock + 1.0
                env.do_think(1)
            end
            eq("leftover 2-turrets: only one leftover trip started at a time", #env.moves - started_before, 1)
            -- Even after 5 more seconds while trip 1 is still active, trip 2 must NOT start!
            for _ = 1, 5 do clock = clock + 1.0; env.do_think(1) end
            eq("leftover 2-turrets: second turret waits while first leftover runs", #env.moves - started_before, 1)
            -- Complete both trips via sim_top_level_moves -> both o1 and o2 end in rack!
            sim_top_level_moves(env, 15, 0.5)
            eq("leftover 2-turrets: both o1 and o2 in rack",
                o1.Container == rack and o2.Container == rack, true)
            eq("leftover 2-turrets: 0 StoreItem calls", #env.store_item_calls, 0)
            env.round_end_cb()
        end

        -- (g) Round end, stop (reload), and disabled clear active leftover trips and queues;
        --     empty queues cost 0 bot collections and 0 GetItems over 60 thinks.
        for _, clear_kind in ipairs({ "round_end", "stop", "disabled" }) do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("leftover " .. clear_kind .. ": Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            for _ = 1, 5 do clock = clock + 1.0; env.do_think(1) end
            eq("leftover " .. clear_kind .. ": leftover trip active",
                env.moves[2] ~= nil and env.moves[2].box == o1, true)
            if clear_kind == "round_end" then
                env.round_end_cb()
            elseif clear_kind == "stop" then
                env.stop_cb()
            else
                print = function() end
                env.crew_cb({ Item = setmetatable({}, { __index = function() error("boom") end }) },
                    { character = env.gunner, objective = make_operate_objective(env.gunner) })
                print = real_print
            end
            eq("leftover " .. clear_kind .. ": active leftover trip abandoned", env.moves[2].Abandon, true)
            eq("leftover " .. clear_kind .. ": 0 StoreItem calls", #env.store_item_calls, 0)
            if clear_kind == "round_end" then
                -- Empty queue cost: 60 thinks over 2 s -> 0 CharacterList reads and 0 GetItems calls!
                env.do_think(10) -- finish round-start scan first
                local bot_reads, item_reads = 0, 0
                local real_chars = Character.CharacterList
                local orig_cmt = getmetatable(Character)
                Character.CharacterList = nil
                setmetatable(Character, {
                    __index = function(_, key)
                        if key == "CharacterList" then
                            bot_reads = bot_reads + 1
                            return real_chars
                        end
                        return nil
                    end,
                })
                local real_get_items = env.sub.GetItems
                env.sub.GetItems = function()
                    item_reads = item_reads + 1
                    return real_get_items()
                end
                for _ = 1, 60 do
                    clock = clock + (2.0 / 60.0)
                    env.do_think(1)
                end
                setmetatable(Character, orig_cmt)
                Character.CharacterList = real_chars
                env.sub.GetItems = real_get_items
                eq("leftover empty queue: 0 CharacterList reads over 60 thinks", bot_reads, 0)
                eq("leftover empty queue: 0 GetItems reads over 60 thinks", item_reads, 0)
            end
            env.round_end_cb()
        end
    end

    local function test_review_gaps_2()
        -- (1) Requeue goes to the FRONT of the queue (not the tail).
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local o2 = env.make_shell("railgunshell", 100)
            local helper_shell = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 3, { n0, o1, o2 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, o2, helper_shell, sp1 }) do
                env.items[#env.items + 1] = it
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("gap requeue-front: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o2 (1st in queue)
            rg.container.Inventory._set_slot(2, helper_shell) -- helper refills freed slot
            clock = clock + 0.05
            env.do_think(1) -- drops helper_shell (2nd in queue -> queue is [o2, helper_shell])
            env.moves[1]._step_put()
            clock = clock + 0.05
            env.do_think(2) -- starts store trip (moves[2]) for o2!
            eq("gap requeue-front: first store trip popped o2",
                env.moves[2] ~= nil and env.moves[2].box == o2, true)
            -- End Send by clearing -> releases store trip and requeues o2 at FRONT ([o2, helper_shell])!
            env.run_cmd({ "clear", "1" })
            -- Next store trip (via gunner) MUST pick o2 first, NOT helper_shell!
            local op = make_operate_objective(env.gunner)
            for _ = 1, 10 do
                if #op.SubObjectives > 0 then break end
                clock = clock + 0.25
                env.do_crew(rg, op)
            end
            eq("gap requeue-front: requeued o2 picked first (front of queue)",
                env.moves[3] ~= nil and env.moves[3].box == o2, true)
            env.round_end_cb()
        end

        -- (2) Guard runs right before a trip starts even when check_due is false (< 0.25 s).
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local sp2 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 3, {})
            for _, it in ipairs({ rg.turret, rg.loader, rack, sp1, sp2 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("gap guard-before-trip: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            -- Run one think so job.last_check_at is set to current clock!
            clock = clock + 0.30
            env.do_think(1)
            -- Within 0.05 s (< 0.25 s, so check_due == false): complete trip 1 AND assign a bot gunner!
            env.moves[1]._step_pickup()
            env.moves[1]._step_put()
            rg.comp.User = env.gunner
            clock = clock + 0.05
            env.do_think(1) -- settles trip 1, step_one_send_job has check_due=false -> MUST run guard before trip 2!
            eq("gap guard-before-trip: did NOT start trip 2 when gunner took over within 0.25 s", #env.moves, 1)
            local _, ld = TurretAmmoOrders.list_data()
            eq("gap guard-before-trip: Send job stopped", ld.turrets[1].send_job_bot == nil, true)
            env.round_end_cb()
        end

        -- (3) Send that finds no spare (0 loaded, no spare aboard) still runs store trips before ending!
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("gap no-spare-store: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1 into store_queue
            env.moves[1]._step_put()
            -- Remove both nuclear shells from loader -> 0 choice loaded AND 0 spares aboard!
            rg.container.Inventory._remove_item(n0)
            rg.container.Inventory._remove_item(sp1)
            n0.Removed = true
            sp1.Removed = true
            clock = clock + 0.05
            env.do_think(1) -- settles trip 1, finds no spare, MUST start store trip for o1 BEFORE ending!
            local _, ld = TurretAmmoOrders.list_data()
            eq("gap no-spare-store: Send job started store trip for o1 immediately",
                env.moves[2] ~= nil and env.moves[2].box == o1 and ld.turrets[1].send_job_bot ~= nil, true)
            env.moves[2]._step_pickup()
            env.moves[2]._step_put()
            clock = clock + 0.05
            env.do_think(2) -- finishes store trip and then ends job with no spare!
            local _, ld2 = TurretAmmoOrders.list_data()
            eq("gap no-spare-store: o1 in rack and job ended",
                o1.Container == rack and ld2.turrets[1].send_job_bot == nil, true)
            env.round_end_cb()
        end

        -- (4) Lost first trip of a Send excludes its shell so the second try picks a different spare.
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local sp1 = env.make_shell("nuclearshell", 80, rack) -- lower condition -> picked first
            local sp2 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, {})
            for _, it in ipairs({ rg.turret, rg.loader, rack, sp1, sp2 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("gap lost-first: Send starts with sp1",
                TurretAmmoOrders.send(env.helper.ID, 1) and env.moves[1].box == sp1, true)
            -- Mark first trip IsCompleted = true WITHOUT putting sp1 in loader (completed_lost)!
            env.moves[1].IsCompleted = true
            clock = clock + 0.05
            env.do_think(2) -- excludes sp1 and starts trip 2 with sp2!
            eq("gap lost-first: trip 2 picked sp2 (lost sp1 was excluded)",
                env.moves[2] ~= nil and env.moves[2].box == sp2, true)
            env.round_end_cb()
        end

        -- (5) A success in a Send job clears the turret back-off set by an earlier failed first trip.
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local sp2 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, {})
            for _, it in ipairs({ rg.turret, rg.loader, rack, sp1, sp2 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("gap clear-backoff: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1].Abandon = true -- fails first trip -> sets 30 s turret back-off!
            clock = clock + 0.05
            env.do_think(2) -- Send survives and starts trip 2 (sp2)
            local _, st_before = TurretAmmoOrders.status_data()
            eq("gap clear-backoff: back-off was active before success", #st_before.backoffs, 1)
            env.moves[2]._step_pickup()
            env.moves[2]._step_put()
            clock = clock + 0.05
            env.do_think(1) -- trip 2 completes -> clears turret back-off!
            local _, st_after = TurretAmmoOrders.status_data()
            eq("gap clear-backoff: back-off cleared immediately after success", #st_after.backoffs, 0)
            env.round_end_cb()
        end

        -- (6) A rack on another submarine is never used (both off-main-sub turret and moved source rack).
        do
            local env = make_realistic_env()
            local alt_sub = { ID = 8888, GetItems = function() return {} end }
            local rack_main = env.make_container("Main Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack_main)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack_main, n0, o1, sp1 }) do
                env.items[#env.items + 1] = it
            end
            env.do_think(10) -- publishes rack_main on main sub
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("gap other-sub-rack: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.moves[1]._step_put()
            -- Move rack_main to alt_sub -> neither source container nor published rack may be used!
            rack_main.Submarine = alt_sub
            clock = clock + 0.05
            env.do_think(2) -- cannot use rack_main -> calls StoreItem(o1), 0 store moves to rack_main!
            eq("gap other-sub-rack (moved rack): no store trip to other-sub rack", #env.moves, 1)
            eq("gap other-sub-rack (moved rack): fell back to StoreItem", #env.store_item_calls, 1)
            env.round_end_cb()

            -- Also test an off-main-sub turret (shuttle) with a loose spare and a published main-sub rack.
            local env2 = make_realistic_env()
            local shuttle_items = {}
            local shuttle = { ID = 8889, GetItems = function() return shuttle_items end }
            local main_rack = env2.make_container("Main Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            env2.items[#env2.items + 1] = main_rack
            local s_n0 = env2.make_shell("nuclearshell", 100)
            local s_o1 = env2.make_shell("railgunshell", 100)
            local s_sp1 = env2.make_shell("nuclearshell", 100) -- loose on shuttle
            local s_rg = env2.make_railgun("Shuttle Railgun", 2, { s_n0, s_o1 })
            s_rg.turret.Submarine = shuttle
            s_rg.loader.Submarine = shuttle
            s_n0.Submarine = shuttle
            s_o1.Submarine = shuttle
            s_sp1.Submarine = shuttle
            s_rg.turret.AddTag("ammowant:nuclearshell")
            for _, it in ipairs({ s_rg.turret, s_rg.loader, s_n0, s_o1, s_sp1 }) do
                shuttle_items[#shuttle_items + 1] = it
            end
            env2.do_think(10) -- publishes main_rack on main sub
            local op_s = make_operate_objective(env2.gunner)
            env2.gunner.Submarine = shuttle
            for _ = 1, 8 do clock = clock + 0.25; env2.do_crew(s_rg, op_s) end
            eq("gap other-sub-rack (shuttle): gunner top-up started", #env2.moves, 1)
            env2.moves[1]._step_pickup()
            clock = clock + 0.05
            env2.do_think(1) -- drops s_o1
            env2.moves[1]._step_put()
            table.remove(op_s.SubObjectives, 1)
            clock = clock + 0.05
            env2.do_think(1)
            for _ = 1, 10 do clock = clock + 0.25; env2.do_crew(s_rg, op_s) end
            eq("gap other-sub-rack (shuttle): main-sub rack not used", #env2.moves, 1)
            eq("gap other-sub-rack (shuttle): fell back to StoreItem", #env2.store_item_calls, 1)
            env2.round_end_cb()
        end
    end

    local function test_leftovers_f1_to_f5()
        -- F1: Reserved shell never starts a store trip (leftover, gunner, Send), keeps its place with no StoreItem,
        -- next entry is taken instead, and a full loader with only reserved entries ends the Send job.
        for _, mode in ipairs({ "leftover", "gunner", "send" }) do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o2 = env.make_shell("railgunshell", 50) -- lower cond -> gun 2 picks o2
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local sp2 = env.make_shell("nuclearshell", 100, rack)
            local rg1 = env.make_railgun("Railgun 1", 3, { n0, o1, o2 })
            local rg2 = env.make_railgun("Railgun 2", 2, {})
            for _, it in ipairs({ rg1.turret, rg1.loader, rg2.turret, rg2.loader, rack, n0, o1, o2, sp1, sp2 }) do
                env.items[#env.items + 1] = it
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            env.run_cmd({ "mode", "2", "one" })
            env.run_cmd({ "set", "2", "railgunshell" })
            -- Drop both o2 (head) and o1 (second) into gun 1's queue by refilling the freed slot once.
            eq("F1 (" .. mode .. "): Send 1 starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o2 (queue = [o2])
            -- Fill slot 1 with sp2 and move o1 to slot 2 so loader is full again and drop_for_pending_topups drops o1!
            rg1.container.Inventory._remove_item(o1)
            rg1.container.Inventory._set_slot(1, sp2)
            rg1.container.Inventory._set_slot(2, o1)
            clock = clock + 0.05
            env.do_think(1) -- drops o1 (queue = [o2, o1])
            if mode == "send" then
                env.moves[1]._step_put() -- rg1 is now FULL (3/3 nuclearshell)
            else
                env.run_cmd({ "clear", "1" })
            end
            -- Gun 2 reserves o2 via Ivan!
            local ok_s2, msg_s2 = TurretAmmoOrders.send(env.extra.ID, 2)
            local mv_rg2 = env.moves[#env.moves]
            eq("F1 (" .. mode .. "): Send Ivan to gun 2 reserves o2 (" .. tostring(msg_s2) .. ")",
                ok_s2 and mv_rg2 ~= nil and mv_rg2.box == o2, true)
            if mode == "leftover" then
                for _ = 1, 6 do clock = clock + 1.0; env.do_think(1) end
                local mv_lo = env.moves[#env.moves]
                eq("F1 (leftover): skipped reserved o2 and started trip for o1",
                    mv_lo ~= nil and mv_lo.box == o1, true)
                mv_lo._step_pickup()
                mv_lo._step_put()
                for _ = 1, 6 do clock = clock + 1.0; env.do_think(1) end
                eq("F1 (leftover): o1 in rack, no store trip for reserved o2, 0 StoreItem",
                    tostring(o1.Container == rack) .. "/" .. tostring(#env.moves)
                        .. "/" .. tostring(#env.store_item_calls),
                    "true/3/0")
                -- Abandon Ivan's swap on gun 2 -> o2 kept its place in gun 1's queue and now goes to rack!
                mv_rg2.Abandon = true
                sim_top_level_moves(env, 12, 0.5)
                eq("F1 (leftover): after unreserve o2 kept its place and went to rack", o2.Container == rack, true)
                eq("F1 (leftover): 0 StoreItem calls", #env.store_item_calls, 0)
            elseif mode == "gunner" then
                local op = make_operate_objective(env.gunner)
                rg1.comp.User = env.gunner
                for _ = 1, 10 do
                    if #op.SubObjectives > 0 then break end
                    clock = clock + 0.25
                    env.do_crew(rg1, op)
                end
                local mv_g = op.SubObjectives[1]
                eq("F1 (gunner): skipped reserved o2 and started store trip for o1",
                    mv_g ~= nil and mv_g.box == o1, true)
                mv_g._step_pickup()
                mv_g._step_put()
                table.remove(op.SubObjectives, 1)
                for _ = 1, 10 do clock = clock + 0.25; env.do_crew(rg1, op); env.do_think(1) end
                eq("F1 (gunner): o1 in rack, no store trip for reserved o2, 0 StoreItem",
                    tostring(o1.Container == rack) .. "/" .. tostring(#op.SubObjectives)
                        .. "/" .. tostring(#env.store_item_calls),
                    "true/0/0")
                -- Complete Ivan's swap on gun 2 -> o2 lands in rg2's loader!
                mv_rg2._step_pickup()
                mv_rg2._step_put()
                clock = clock + 0.1
                env.do_think(1)
                eq("F1 (gunner): o2 ended in gun 2 loader", o2.Container == rg2.loader, true)
            else
                -- Send mode: rg1 is full (3/3 nuclearshell) with queue [o2 (reserved), o1].
                clock = clock + 0.05
                env.do_think(2) -- settles trip 1, skips reserved o2, starts Send store trip for o1!
                local mv_s = env.moves[#env.moves]
                eq("F1 (send): skipped reserved o2 and started store trip for o1",
                    mv_s ~= nil and mv_s.box == o1, true)
                mv_s._step_pickup()
                mv_s._step_put()
                clock = clock + 0.05
                env.do_think(2) -- settles o1 store; only reserved o2 left -> Send job MUST END!
                local _, ld = TurretAmmoOrders.list_data()
                eq("F1 (send): o1 in rack, 0 StoreItem, Send job ended on full loader",
                    tostring(o1.Container == rack) .. "/" .. tostring(#env.store_item_calls)
                        .. "/" .. tostring(ld.turrets[1].send_job_bot == nil),
                    "true/0/true")
                -- Complete Ivan's swap -> o2 lands in gun 2 loader!
                mv_rg2._step_pickup()
                mv_rg2._step_put()
                clock = clock + 0.1
                env.do_think(1)
                eq("F1 (send): o2 ended in gun 2 loader", o2.Container == rg2.loader, true)
            end
            env.round_end_cb()
        end

        -- F2: api_send ends a leftover trip carrying a usable shell of the wanted type and accepts Send
        -- (both console path and cached panel path); queued entry is forgotten once shell sits in loader.
        for _, use_cached in ipairs({ false, true }) do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("F2 (cached=" .. tostring(use_cached) .. "): Send 1 starts",
                TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.moves[1]._step_put()
            env.run_cmd({ "clear", "1" })
            -- Wait 4 s so Hank starts leftover trip for o1 and picks o1 up.
            for _ = 1, 5 do clock = clock + 1.0; env.do_think(1) end
            local mv_lo = env.moves[#env.moves]
            eq("F2 (cached=" .. tostring(use_cached) .. "): leftover trip started for o1",
                mv_lo ~= nil and mv_lo.box == o1, true)
            mv_lo._step_pickup() -- Hank is carrying o1 now!
            env.run_cmd({ "set", "1", "railgunshell" })
            local opts = use_cached and { turret_id = rg.turret.ID } or nil
            local ok_s, msg_s = TurretAmmoOrders.send(env.extra.ID, 1, opts)
            eq("F2 (cached=" .. tostring(use_cached) .. "): Send accepted (" .. tostring(msg_s) .. ")", ok_s, true)
            eq("F2 (cached=" .. tostring(use_cached) .. "): leftover trip ended", mv_lo.Abandon, true)
            local mv_send = env.moves[#env.moves]
            eq("F2 (cached=" .. tostring(use_cached) .. "): Send picked o1", mv_send.box == o1, true)
            -- Complete Ivan's Send -> o1 sits in rg.loader!
            mv_send._step_pickup()
            mv_send._step_put()
            local after_send = #env.moves
            for _ = 1, 8 do clock = clock + 1.0; env.do_think(1) end
            local o1_moved_again = false
            for i = after_send + 1, #env.moves do
                if env.moves[i].box == o1 then o1_moved_again = true end
            end
            local o1_store_calls = 0
            for _, c in ipairs(env.store_item_calls) do
                if c.item == o1 then o1_store_calls = o1_store_calls + 1 end
            end
            eq("F2 (cached=" .. tostring(use_cached) .. "): o1 ended in loader and entry forgotten",
                tostring(o1.Container == rg.loader) .. "/" .. tostring(o1_moved_again)
                    .. "/" .. tostring(o1_store_calls),
                "true/false/0")
            env.round_end_cb()
        end

        -- F3: Head entry whose removing bot is dead, on another sub, or busy keeps its place and does not block behind.
        for _, block_kind in ipairs({ "dead", "other_sub", "busy" }) do
            local env = make_realistic_env()
            local alt_sub = { ID = 9991, GetItems = function() return {} end }
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local o2 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local sp2 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 3, { n0, o1, o2 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, o2, sp1, sp2 }) do
                env.items[#env.items + 1] = it
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            -- Hank drops o2 (head of queue).
            eq("F3 (" .. block_kind .. "): Send Hank starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o2 (removed_by = Hank)
            env.moves[1]._step_put()
            env.run_cmd({ "clear", "1" })
            -- Ivan drops o1 (second in queue).
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("F3 (" .. block_kind .. "): Send Ivan starts", TurretAmmoOrders.send(env.extra.ID, 1), true)
            env.moves[2]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1 (removed_by = Ivan)
            env.moves[2]._step_put()
            env.run_cmd({ "clear", "1" })
            -- Block head entry's bot (Hank).
            local foreign_mv = {
                _clr_type = "Barotrauma.AIObjectiveMoveItem",
                Identifier = { Value = "move item" },
                IsCompleted = false,
                Abandon = false,
            }
            if block_kind == "dead" then
                env.helper.IsDead = true
            elseif block_kind == "other_sub" then
                env.helper.Submarine = alt_sub
            else
                env.helper.AIController.ObjectiveManager.Objectives = { foreign_mv }
            end
            -- Ivan's entry (o1, behind o2) MUST go to the rack while Hank's o2 stays queued!
            sim_top_level_moves(env, 12, 0.5)
            eq("F3 (" .. block_kind .. "): o1 carried to rack despite blocked head o2",
                o1.Container == rack, true)
            eq("F3 (" .. block_kind .. "): blocked head o2 stays on floor (not lost, 0 StoreItem)",
                tostring(o2.Container == nil) .. "/" .. tostring(#env.store_item_calls), "true/0")
            -- Now unblock head (or send a gunner if dead) -> o2 goes to rack too!
            if block_kind == "dead" then
                local op = make_operate_objective(env.gunner)
                rg.comp.User = env.gunner
                sim_gunner_fill(env, rg, op, 20)
            elseif block_kind == "other_sub" then
                env.helper.Submarine = env.sub
                sim_top_level_moves(env, 12, 0.5)
            else
                env.helper.AIController.ObjectiveManager.Objectives = {}
                sim_top_level_moves(env, 12, 0.5)
            end
            eq("F3 (" .. block_kind .. "): head o2 also carried to rack once unblocked",
                o2.Container == rack, true)
            eq("F3 (" .. block_kind .. "): 0 StoreItem calls", #env.store_item_calls, 0)
            env.round_end_cb()
        end

        -- F4(a): Bot with a standing order held up for 62 s with ONE rack -> shell still queued, retry puts it in rack.
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.helper._standing_order = true
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("F4 62s: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            -- Wait 4 s so try 1 starts.
            for _ = 1, 5 do clock = clock + 1.0; env.do_think(1) end
            eq("F4 62s: try 1 started", env.moves[2] ~= nil and env.moves[2].box == o1, true)
            -- Hold bot up for 62 s -> try 1 times out, 0 StoreItem, entry requeued with 30 s wait and cleared racks!
            for _ = 1, 62 do clock = clock + 1.0; env.do_think(1) end
            eq("F4 62s: try 1 timed out and abandoned, 0 StoreItem",
                tostring(env.moves[2].Abandon) .. "/" .. tostring(#env.store_item_calls), "true/0")
            -- Still waiting during 30 s cooldown (at +20 s -> no try 2 yet).
            for _ = 1, 20 do clock = clock + 1.0; env.do_think(1) end
            eq("F4 62s: no try 2 before 30 s wait", #env.moves, 2)
            -- Advance past 30 s and complete try 2 -> o1 ends in the SAME single rack!
            sim_top_level_moves(env, 30, 0.5)
            eq("F4 62s: try 2 put o1 into the single rack", o1.Container == rack, true)
            eq("F4 62s: 0 StoreItem calls", #env.store_item_calls, 0)
            env.round_end_cb()
        end

        -- F4(b): Bot with a standing order held up for 230 s (and past 3rd try) with ONE rack ->
        -- shell stays queued and a later gunner puts it in the rack!
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.helper._standing_order = true
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("F4 230s: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            -- Hold bot up for 230 s -> 3rd try is under way after about 220 s, 0 StoreItem yet!
            for _ = 1, 230 do clock = clock + 1.0; env.do_think(1) end
            eq("F4 230s: 3rd leftover try started, shell not lost",
                #env.moves == 4 and env.moves[4].box == o1, true)
            -- Hold bot up another 70 s so try 3 also times out -> StoreItem once (did not run under order), no 4th try.
            for _ = 1, 70 do clock = clock + 1.0; env.do_think(1) end
            eq("F4 230s: 1 StoreItem call after 3 tries (did not run under order)",
                tostring(#env.store_item_calls) .. "/" .. tostring(env.store_item_calls[1].ran), "1/false")
            local moves_after_3 = #env.moves
            for _ = 1, 40 do clock = clock + 1.0; env.do_think(1) end
            eq("F4 230s: no 4th leftover try after giving up", #env.moves, moves_after_3)
            -- Later gunner takes the gun -> puts o1 in the single rack!
            local op = make_operate_objective(env.gunner)
            rg.comp.User = env.gunner
            sim_gunner_fill(env, rg, op, 20)
            eq("F4 230s: later gunner puts o1 into the single rack", o1.Container == rack, true)
            env.round_end_cb()
        end

        -- F4(c): Bot without a standing order after 3 abandoned leftover tries -> one StoreItem call.
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.helper._standing_order = false
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("F4 no-order: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            for attempt = 1, 3 do
                local before_n = #env.moves
                local max_w = ({ 5, 35, 65 })[attempt]
                for _ = 1, max_w do
                    if #env.moves > before_n then break end
                    clock = clock + 1.0
                    env.do_think(1)
                end
                eq("F4 no-order attempt " .. attempt .. ": started",
                    #env.moves == before_n + 1 and env.moves[#env.moves].box == o1, true)
                env.moves[#env.moves].Abandon = true
                clock = clock + 1.1
                env.do_think(1)
            end
            eq("F4 no-order: 1 StoreItem call after 3 tries (ran=true)",
                tostring(#env.store_item_calls) .. "/" .. tostring(env.store_item_calls[1].ran), "1/true")
            local after_3 = #env.moves
            for _ = 1, 40 do clock = clock + 1.0; env.do_think(1) end
            eq("F4 no-order: no 4th leftover try and still 1 StoreItem call",
                tostring(#env.moves == after_3) .. "/" .. tostring(#env.store_item_calls), "true/1")
            env.round_end_cb()
        end

        -- F5: Target on bot's new gun -> no trip; target gone -> trip (not called off if target returns);
        -- target field unavailable -> no trip while bot mans a gun, starts once off the gun.
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg1 = env.make_railgun("Railgun 1", 2, { n0, o1 })
            local rg2 = env.make_railgun("Railgun 2", 2, {})
            for _, it in ipairs({ rg1.turret, rg1.loader, rg2.turret, rg2.loader, rack, n0, o1, sp1 }) do
                env.items[#env.items + 1] = it
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("F5 target: Send starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            -- Hank now mans Railgun 2 which has a target!
            rg2.comp.User = env.helper
            rg2.comp.currentTarget = { ID = 555 }
            for _ = 1, 8 do clock = clock + 1.0; env.do_think(1) end
            eq("F5 target: no leftover trip while bot's new gun has a target", #env.moves, 1)
            -- Target gone -> leftover trip starts!
            rg2.comp.currentTarget = nil
            for _ = 1, 3 do
                if #env.moves > 1 then break end
                clock = clock + 1.0
                env.do_think(1)
            end
            eq("F5 target: leftover trip starts once target is gone",
                #env.moves == 2 and env.moves[2].box == o1, true)
            -- Target reappears after trip started -> NOT called off, shell ends in rack!
            rg2.comp.currentTarget = { ID = 556 }
            clock = clock + 1.1
            env.do_think(1)
            eq("F5 target: started trip not called off when target reappears", env.moves[2].Abandon, false)
            sim_top_level_moves(env, 6, 0.5)
            eq("F5 target: o1 ended in rack", o1.Container == rack, true)
            env.round_end_cb()

            -- Field not available (fail_turret_target = true): no trip while manning a gun, trip once off the gun.
            local env_nf = make_realistic_env({ fail_turret_target = true })
            local rack_nf = env_nf.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local nf_n0 = env_nf.make_shell("nuclearshell", 100)
            local nf_o1 = env_nf.make_shell("railgunshell", 100)
            local nf_sp1 = env_nf.make_shell("nuclearshell", 100, rack_nf)
            local nf_rg1 = env_nf.make_railgun("Railgun 1", 2, { nf_n0, nf_o1 })
            local nf_rg2 = env_nf.make_railgun("Railgun 2", 2, {})
            for _, it in ipairs({
                nf_rg1.turret, nf_rg1.loader, nf_rg2.turret, nf_rg2.loader, rack_nf, nf_n0, nf_o1, nf_sp1,
            }) do
                env_nf.items[#env_nf.items + 1] = it
            end
            env_nf.do_think(10)
            env_nf.run_cmd({ "set", "1", "nuclearshell" })
            eq("F5 no-field: Send starts", TurretAmmoOrders.send(env_nf.helper.ID, 1), true)
            env_nf.moves[1]._step_pickup()
            clock = clock + 0.05
            env_nf.do_think(1) -- drops nf_o1
            env_nf.run_cmd({ "clear", "1" })
            nf_rg2.comp.User = env_nf.helper -- mans gun 2 (no target set, but field unavailable -> treat as target)
            for _ = 1, 8 do clock = clock + 1.0; env_nf.do_think(1) end
            eq("F5 no-field: no leftover trip while bot mans a gun", #env_nf.moves, 1)
            nf_rg2.comp.User = nil
            sim_top_level_moves(env_nf, 10, 0.5)
            eq("F5 no-field: o1 carried to rack once bot leaves gun", nf_o1.Container == rack_nf, true)
            env_nf.round_end_cb()
        end

        -- Review gaps N1, N2, N4, N6, N7 (refuter-tao-fill-3.md).
        -- N1: turret has a pending swap (Load one -> no Send job) -> no leftover trip starts until swap ends.
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local sp_can = env.make_shell("railguncanistershell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1, sp_can }) do
                env.items[#env.items + 1] = it
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("gap N1: Send Hank drops o1", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1 (removed_by = Hank)
            env.moves[1]._step_put()
            env.run_cmd({ "mode", "1", "one" }) -- ends Send job; Load one creates NO Send job
            env.run_cmd({ "set", "1", "railguncanistershell" })
            eq("gap N1: Load-one Send Ivan creates pending swap only",
                TurretAmmoOrders.send(env.extra.ID, 1), true)
            for _ = 1, 8 do clock = clock + 1.0; env.do_think(1) end
            eq("gap N1: Hank starts no leftover while turret has pending swap", #env.moves, 2)
            env.moves[2]._step_pickup()
            env.moves[2]._step_put()
            sim_top_level_moves(env, 12, 0.5)
            eq("gap N1: o1 carried to rack once pending swap finishes", o1.Container == rack, true)
            env.round_end_cb()
        end

        -- N2: turret has an active Send job with no pending swap (waiting on foreign MoveItem) -> no leftover trip!
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local sp2 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 3, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1, sp2 }) do
                env.items[#env.items + 1] = it
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            -- Fill slot 2 so Hank drops o1 into queue, then clear.
            local o2 = env.make_shell("railgunshell", 100)
            env.items[#env.items + 1] = o2
            rg.container.Inventory._set_slot(2, o2)
            eq("gap N2: Send Hank drops o2", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o2 (removed_by = Hank)
            env.run_cmd({ "clear", "1" })
            -- Now Ivan starts a Send job on the same turret, completes trip 1, then gets a foreign MoveItem so
            -- send_jobs[1] stays alive with state.pending[1] == nil and active_store[1] == nil!
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("gap N2: Send Ivan starts", TurretAmmoOrders.send(env.extra.ID, 1), true)
            env.moves[2]._step_pickup()
            env.moves[2]._step_put()
            local foreign_mv = {
                _clr_type = "Barotrauma.AIObjectiveMoveItem",
                Identifier = { Value = "move item" },
                IsCompleted = false,
                Abandon = false,
            }
            env.extra.AIController.ObjectiveManager.Objectives = { foreign_mv }
            for _ = 1, 8 do clock = clock + 1.0; env.do_think(1) end
            eq("gap N2: Hank starts no leftover while Ivan's Send job is active on turret", #env.moves, 2)
            env.extra.AIController.ObjectiveManager.Objectives = {}
            sim_send_fill(env, 20)
            eq("gap N2: o2 carried to rack once Send job resumes", o2.Container == rack, true)
            env.round_end_cb()
        end

        -- N4: removing bot has a pending swap (no Send job) on another turret -> no leftover trip!
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local sp2 = env.make_shell("nuclearshell", 100, rack)
            local rg1 = env.make_railgun("Railgun 1", 2, { n0, o1 })
            local rg2 = env.make_railgun("Railgun 2", 2, {})
            for _, it in ipairs({ rg1.turret, rg1.loader, rg2.turret, rg2.loader, rack, n0, o1, sp1, sp2 }) do
                env.items[#env.items + 1] = it
            end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("gap N4: Send Hank drops o1 on rg1", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.moves[1]._step_put()
            env.run_cmd({ "clear", "1" })
            env.run_cmd({ "mode", "2", "one" }) -- Load one -> NO Send job on rg2!
            env.run_cmd({ "set", "2", "nuclearshell" })
            eq("gap N4: Load-one Send Hank to rg2", TurretAmmoOrders.send(env.helper.ID, 2), true)
            for _ = 1, 8 do clock = clock + 1.0; env.do_think(1) end
            eq("gap N4: Hank starts no leftover while pending swap runs on rg2", #env.moves, 2)
            env.moves[2]._step_pickup()
            env.moves[2]._step_put()
            sim_top_level_moves(env, 12, 0.5)
            eq("gap N4: o1 carried to rack once pending swap ends", o1.Container == rack, true)
            env.round_end_cb()
        end

        -- N6: removing bot has a foreign top-level MoveItem -> no leftover trip until it finishes!
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("gap N6: Send Hank drops o1", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            env.helper.AIController.ObjectiveManager.Objectives = {
                {
                    _clr_type = "Barotrauma.AIObjectiveMoveItem",
                    Identifier = { Value = "move item" },
                    IsCompleted = false,
                    Abandon = false,
                },
            }
            for _ = 1, 8 do clock = clock + 1.0; env.do_think(1) end
            eq("gap N6: no leftover trip while bot has foreign MoveItem", #env.moves, 1)
            env.helper.AIController.ObjectiveManager.Objectives = {}
            sim_top_level_moves(env, 12, 0.5)
            eq("gap N6: o1 carried to rack once foreign MoveItem ends", o1.Container == rack, true)
            env.round_end_cb()
        end

        -- N7: bot gunner on the turret blocks leftover trips until gunner leaves!
        do
            local env = make_realistic_env()
            local rack = env.make_container("Rack", "railgunshellrack",
                { "container", "railgunammocontainer" }, 6, "railgunammo", 60, 0)
            local n0 = env.make_shell("nuclearshell", 100)
            local o1 = env.make_shell("railgunshell", 100)
            local sp1 = env.make_shell("nuclearshell", 100, rack)
            local rg = env.make_railgun("Railgun", 2, { n0, o1 })
            for _, it in ipairs({ rg.turret, rg.loader, rack, n0, o1, sp1 }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "nuclearshell" })
            eq("gap N7: Send Hank drops o1", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1) -- drops o1
            env.run_cmd({ "clear", "1" })
            rg.comp.User = env.gunner
            for _ = 1, 8 do clock = clock + 1.0; env.do_think(1) end
            eq("gap N7: no leftover trip while a bot gunner is on the gun", #env.moves, 1)
            rg.comp.User = nil
            sim_top_level_moves(env, 12, 0.5)
            eq("gap N7: o1 carried to rack once gunner leaves", o1.Container == rack, true)
            env.round_end_cb()
        end
    end

    -- Shells that could not be put away stay queued, wait, and are tried again.
    local RACK_TAGS = { "container", "railgunammocontainer" }

    -- One railgun and one rack: the loader holds one chosen shell and olds_n old ones, the spares lie loose. The rack
    -- has room for rack_room shells; blockers fill the rest. more_racks_x: where further, empty racks stand.
    local function make_put_away_env(olds_n, spares_n, rack_room, more_racks_x)
        local env = make_realistic_env()
        env.rack = env.make_container("Rack", "railgunshellrack", RACK_TAGS, 6, "railgunammo", 60, 0)
        env.olds, env.blockers = {}, {}
        local loaded = { env.make_shell("nuclearshell", 100) }
        for i = 1, olds_n do
            env.olds[i] = env.make_shell("railgunshell", 100)
            loaded[i + 1] = env.olds[i]
        end
        for i = 1, 6 - rack_room do
            env.blockers[i] = env.make_shell("railguncanistershell", 100, env.rack)
        end
        env.rg = env.make_railgun("Railgun", olds_n + 1, loaded)
        local function add(it) env.items[#env.items + 1] = it end
        add(env.rg.turret)
        add(env.rg.loader)
        add(env.rack)
        env.more_racks = {}
        for i, x in ipairs(more_racks_x or {}) do
            env.more_racks[i] = env.make_container("Rack " .. (i + 1), "railgunshellrack", RACK_TAGS, 6,
                "railgunammo", x, 0)
            add(env.more_racks[i])
        end
        for _, sh in ipairs(loaded) do add(sh) end
        for _, sh in ipairs(env.blockers) do add(sh) end
        for _ = 1, spares_n do add(env.make_shell("nuclearshell", 100)) end
        env.do_think(10)
        env.run_cmd({ "set", "1", "nuclearshell" })
        function env.count_in_rack()
            local n = 0
            for i = 1, olds_n do
                if env.olds[i].Container == env.rack then n = n + 1 end
            end
            return n
        end
        function env.count_trips(shell)
            local n = 0
            for _, move in ipairs(env.moves) do
                if move.box == shell then n = n + 1 end
            end
            return n
        end
        function env.count_loaded()
            local n = 0
            for s = 0, olds_n do
                local it = env.rg.container.Inventory.GetItemAt(s)
                if it ~= nil and it.Prefab.Identifier.Value == "nuclearshell" then n = n + 1 end
            end
            return n
        end
        return env
    end

    -- A gunner on the gun for so many seconds. A move for which is_blocked(move) is true is abandoned, others work.
    local function run_gunner(env, op, seconds, is_blocked)
        for _ = 1, math.ceil(seconds / 0.25) do
            clock = clock + 0.25
            env.do_crew(env.rg, op)
            local move = op.SubObjectives[1]
            if move ~= nil then
                if is_blocked ~= nil and is_blocked(move) then
                    move.Abandon = true
                else
                    move._step_pickup()
                    env.do_think(1)
                    move._step_put()
                end
                table.remove(op.SubObjectives, 1)
            end
            env.do_think(1)
        end
    end

    local function wait_seconds(env, seconds)
        for _ = 1, seconds do
            clock = clock + 1.0
            env.do_think(1)
        end
    end

    local function test_put_away_retries()
        -- (a) Gunner, one rack, one failed trip: top-ups go on meanwhile, and the retry works.
        do
            local env = make_put_away_env(2, 2, 6)
            local op = make_operate_objective(env.gunner)
            local fails = 0
            local function block_first_store(move)
                if move.box == env.olds[2] and fails == 0 then
                    fails = 1
                    return true
                end
                return false
            end
            run_gunner(env, op, 20, block_first_store)
            eq("retry gunner: the first carry failed", fails, 1)
            eq("retry gunner: the waiting shell does not hold up the top-ups", env.count_loaded(), 3)
            eq("retry gunner: both old shells wait, no second trip meanwhile",
                env.count_trips(env.olds[2]) .. "/" .. env.count_trips(env.olds[1]), "1/0")
            run_gunner(env, op, 20, block_first_store)
            eq("retry gunner: both are in the only rack after the wait", env.count_in_rack(), 2)
            local moves_done = #env.moves
            run_gunner(env, op, 120)
            eq("retry gunner: nothing is left to carry", #env.moves, moves_done)
            env.round_end_cb()
        end

        -- (b) Send, one rack, the carry times out: the job goes on and ends, then the same bot tries again.
        do
            local env = make_put_away_env(2, 2, 6)
            eq("retry Send: starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1)
            env.moves[1]._step_put()
            clock = clock + 0.05
            env.do_think(2)
            eq("retry Send: carries the old shell", env.moves[2] ~= nil and env.moves[2].box == env.olds[2], true)
            clock = clock + 61.0
            env.do_think(2)
            eq("retry Send: the next top-up starts at once", env.moves[3] ~= nil
                and env.moves[3].targetContainer == env.rg.container, true)
            sim_send_fill(env, 10)
            eq("retry Send: the loader is full while the old shell waits",
                env.count_loaded() .. "/" .. tostring(env.olds[2].Container == nil), "3/true")
            sim_top_level_moves(env, 40, 1.0)
            eq("retry Send: both old shells are in the rack", env.count_in_rack(), 2)
            env.round_end_cb()
        end

        -- (c) Every rack full: the loader still fills, nothing is tried or logged over and over, and once a rack has
        -- room the old shells go there, with a gunner on the gun.
        do
            local env = make_put_away_env(5, 5, 0)
            local op = make_operate_objective(env.gunner)
            run_gunner(env, op, 40)
            eq("full racks gunner: the loader fills", env.count_loaded(), 6)
            local moves_full = #env.moves
            printed = {}
            run_gunner(env, op, 300)
            eq("full racks gunner: no trips while no rack has room", #env.moves, moves_full)
            eq("full racks gunner: no log lines", #printed, 0)
            eq("full racks gunner: StoreItem once per shell", #env.store_item_calls, 5)
            for i = 1, 3 do env.blockers[i].Drop(nil) end
            run_gunner(env, op, 60)
            eq("full racks gunner: three shells fill the three free places", env.count_in_rack(), 3)
            for i = 4, 6 do env.blockers[i].Drop(nil) end
            run_gunner(env, op, 60)
            eq("full racks gunner: all old shells end in the rack", env.count_in_rack(), 5)
            env.round_end_cb()
        end

        -- (d) Every rack full after a Send, and no gunner: the bot that took the shells out carries them later.
        do
            local env = make_put_away_env(2, 2, 0)
            eq("full racks Send: starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            sim_send_fill(env, 20)
            eq("full racks Send: the loader fills", env.count_loaded(), 3)
            local moves_full = #env.moves
            wait_seconds(env, 300)
            eq("full racks Send: no trips while no rack has room", #env.moves, moves_full)
            -- Two shells were fired: another Send is not held up by the waiting shells.
            for slot = 1, 2 do
                env.rg.container.Inventory._remove_item(env.rg.container.Inventory.GetItemAt(slot))
                env.items[#env.items + 1] = env.make_shell("nuclearshell", 100)
            end
            clock = clock + 130.0
            env.do_think(10)
            eq("full racks Send: a second Send starts", TurretAmmoOrders.send(env.extra.ID, 1), true)
            sim_send_fill(env, 10)
            eq("full racks Send: and fills the loader with two trips",
                env.count_loaded() .. "/" .. (#env.moves - moves_full), "3/2")
            for i = 1, 6 do env.blockers[i].Drop(nil) end
            sim_top_level_moves(env, 45, 1.0)
            eq("full racks Send: both old shells end in the rack", env.count_in_rack(), 2)
            env.round_end_cb()
        end

        -- (e) A rack nobody can reach: the waits grow, so the gunner is not sent away all the time.
        do
            local env = make_put_away_env(1, 1, 6)
            local op = make_operate_objective(env.gunner)
            run_gunner(env, op, 900, function(move) return move.box == env.olds[1] end)
            local trips = env.count_trips(env.olds[1])
            check("unreachable rack: 4 to 7 trips in 15 minutes", trips >= 4 and trips <= 7, tostring(trips))
            eq("unreachable rack: StoreItem once", #env.store_item_calls, 1)
            env.round_end_cb()
            local moves_end = #env.moves
            wait_seconds(env, 300)
            eq("unreachable rack: the round end clears the queue", #env.moves, moves_end)
        end

        -- (f) The move could not be built: the shell stays queued.
        do
            local env = make_put_away_env(1, 1, 6)
            local op = make_operate_objective(env.gunner)
            env.fail_moves_to(env.rack)
            run_gunner(env, op, 10)
            eq("no move object: the loader fills, the old shell is on the floor",
                env.count_loaded() .. "/" .. tostring(env.olds[1].Container == nil), "2/true")
            env.fail_moves_to(nil)
            run_gunner(env, op, 35)
            eq("no move object: the shell is carried later", env.count_in_rack(), 1)
            env.round_end_cb()
        end

        -- (g) A waiting shell that is loaded into another gun and taken out there is queued once, not twice.
        do
            local env = make_put_away_env(1, 1, 0)
            local rg2 = env.make_railgun("Railgun 2", 2, { env.make_shell("nuclearshell", 100) })
            local spare2 = env.make_shell("nuclearshell", 90)
            for _, it in ipairs({ rg2.turret, rg2.loader, rg2.container.Inventory.GetItemAt(0), spare2 }) do
                env.items[#env.items + 1] = it
            end
            env.do_think(10)
            env.items[#env.items + 1] = env.make_shell("nuclearshell", 80)
            clock = clock + 20.0
            env.do_think(10)
            env.run_cmd({ "set", "2", "nuclearshell" })
            eq("two queues: Send 1 starts", TurretAmmoOrders.send(env.helper.ID, 1), true)
            sim_send_fill(env, 10)
            rg2.container.Inventory._set_slot(1, env.olds[1])
            eq("two queues: Send 2 starts", TurretAmmoOrders.send(env.extra.ID, 2), true)
            sim_send_fill(env, 10)
            eq("two queues: the old shell is out again", env.olds[1].Container == nil, true)
            for i = 1, 6 do env.blockers[i].Drop(nil) end
            wait_seconds(env, 40)
            eq("two queues: one bot goes for it, not two", env.count_trips(env.olds[1]), 1)
            env.round_end_cb()
        end
    end

    -- The same with trips that take time: 6 s for a new shell, carry_time for an old one. Returns the seconds away from
    -- the gun, the seconds until the loader was full, and the number of carry trips.
    local function run_timed_gunner(env, op, seconds, carry_time, is_blocked)
        local begun, trip_start = clock, clock
        local away, full_after, carries = 0, nil, 0
        while clock - begun < seconds do
            clock = clock + 0.25
            local move = op.SubObjectives[1]
            if move == nil then
                env.do_crew(env.rg, op)
                trip_start = clock
            else
                away = away + 0.25
                local is_old = move.box.Prefab.Identifier.Value == "railgunshell"
                if clock - trip_start >= (is_old and carry_time or 6) then
                    carries = carries + (is_old and 1 or 0)
                    if is_old and is_blocked(move) then
                        move.Abandon = true
                    else
                        move._step_pickup()
                        env.do_think(1)
                        move._step_put()
                    end
                    table.remove(op.SubObjectives, 1)
                end
            end
            env.do_think(1)
            if full_after == nil and env.count_loaded() == #env.olds + 1 then
                full_after = clock - begun
            end
        end
        return away, full_after, carries
    end

    local function count_in(rack, shells)
        local n = 0
        for _, shell in ipairs(shells) do
            if shell.Container == rack then n = n + 1 end
        end
        return n
    end

    -- The wait after a failed round is one per gun, however many old shells it has.
    local function test_shared_put_away_wait()
        local function is_carry(move) return move.box.Prefab.Identifier.Value == "railgunshell" end

        -- (a) Five old shells and a rack nobody can reach, 30 minutes, for short and long failing trips. When the rack
        -- can be reached again, all five go there one after the other.
        for _, case in ipairs({ { 3, 5, 60 }, { 15, 10, 70 }, { 60, 30, 120 } }) do
            local carry_time, max_away_pct, max_full = case[1], case[2], case[3]
            local env = make_put_away_env(5, 5, 6)
            local op = make_operate_objective(env.gunner)
            local away, full_after, carries = run_timed_gunner(env, op, 1800, carry_time, is_carry)
            local label = "five shells, " .. carry_time .. " s trips"
            check(label .. ": the gunner is away at most " .. max_away_pct .. " % of the time",
                away / 18 <= max_away_pct, tostring(away / 18))
            check(label .. ": the loader is full within " .. max_full .. " s",
                full_after ~= nil and full_after <= max_full, tostring(full_after))
            check(label .. ": 7 to 11 trips", carries >= 7 and carries <= 11, tostring(carries))
            for _ = 1, 1000 do
                if env.count_in_rack() > 0 then break end
                run_gunner(env, op, 0.25)
            end
            eq(label .. ": the first is carried once the rack can be reached", env.count_in_rack(), 1)
            run_gunner(env, op, 15)
            eq(label .. ": the others follow without a new wait", env.count_in_rack(), 5)
            env.round_end_cb()
        end

        -- (b) A carry that works resets the count: the next failure waits 30 s again, not 4 minutes.
        do
            local env = make_put_away_env(2, 2, 6)
            local op = make_operate_objective(env.gunner)
            run_gunner(env, op, 215, is_carry)
            local before = #env.moves
            eq("count reset: three failed rounds in 215 s",
                env.count_trips(env.olds[1]) + env.count_trips(env.olds[2]), 3)
            local done = false
            local function is_blocked_after_one(move)
                if not is_carry(move) then return false end
                if done then return true end
                done = true
                return false
            end
            for _ = 1, 200 do
                if #env.moves >= before + 2 then break end
                run_gunner(env, op, 0.25, is_blocked_after_one)
            end
            eq("count reset: one carry works, the next one fails", env.count_in_rack(), 1)
            run_gunner(env, op, 25)
            eq("count reset: it waits", env.count_in_rack(), 1)
            run_gunner(env, op, 10)
            eq("count reset: but only 30 s", env.count_in_rack(), 2)
            env.round_end_cb()
        end

        -- (c) The two nearest racks cannot be reached, a third one can: every shell gets there, for a gunner and, with
        -- nobody on the gun, for the bot that took the shells out. The bad racks are tried once each.
        for _, via in ipairs({ "gunner", "leftover" }) do
            local env = make_put_away_env(5, 5, 6, { 120, 200 })
            local mid, far = env.more_racks[1], env.more_racks[2]
            local far_container = far.GetComponentString("ItemContainer")
            local bad = 0
            local function is_bad(move)
                if not is_carry(move) or move.targetContainer == far_container then
                    return false
                end
                bad = bad + 1
                return true
            end
            if via == "gunner" then
                run_gunner(env, make_operate_objective(env.gunner), 90, is_bad)
            else
                -- Fill with every rack full, then make room.
                local blockers = {}
                for _, rack in ipairs({ env.rack, mid, far }) do
                    for _ = 1, 6 do blockers[#blockers + 1] = env.make_shell("railguncanistershell", 100, rack) end
                end
                TurretAmmoOrders.send(env.helper.ID, 1)
                sim_send_fill(env, 20)
                for _, shell in ipairs(blockers) do shell.Drop(nil) end
                local seen = #env.moves
                for _ = 1, 200 do
                    clock = clock + 1.0
                    env.do_think(1)
                    local move = env.moves[#env.moves]
                    if #env.moves > seen then
                        seen = #env.moves
                        if is_bad(move) then
                            move.Abandon = true
                        else
                            move._step_pickup()
                            move._step_put()
                        end
                    end
                end
            end
            eq("three racks (" .. via .. "): all old shells are in the one that works", count_in(far, env.olds), 5)
            eq("three racks (" .. via .. "): the others were tried once each", bad, 2)
            env.round_end_cb()
        end

        -- (d) The near rack cannot be reached and the far one has room for two: those two get there, the rest wait
        -- without wearing the gunner out, and follow once there is room, or once the near rack can be reached.
        for _, change in ipairs({ "room", "near rack" }) do
            local env = make_put_away_env(5, 5, 0, { 200 })
            local far = env.more_racks[1]
            local far_container = far.GetComponentString("ItemContainer")
            local blockers = {}
            for i = 1, 6 do blockers[i] = env.make_shell("railguncanistershell", 100, far) end
            local op = make_operate_objective(env.gunner)
            run_gunner(env, op, 40)
            eq("little room: all five shells wait", env.count_loaded() .. "/" .. #env.moves, "6/5")
            for i = 1, 6 do env.blockers[i].Drop(nil) end
            for i = 5, 6 do blockers[i].Drop(nil) end
            local bad = 0
            local function is_bad(move)
                if not is_carry(move) or move.targetContainer == far_container then
                    return false
                end
                bad = bad + 1
                return true
            end
            run_gunner(env, op, 900, is_bad)
            eq("little room: two shells are in the far rack", count_in(far, env.olds), 2)
            check("little room: at most 8 trips to the bad rack in 15 minutes", bad <= 8, tostring(bad))
            if change == "room" then
                for i = 1, 4 do blockers[i].Drop(nil) end
                run_gunner(env, op, 300, is_bad)
                eq("little room: the others follow once there is room", count_in(far, env.olds), 5)
            else
                run_gunner(env, op, 300)
                eq("little room: the others follow once the near rack can be reached", env.count_in_rack(), 3)
            end
            env.round_end_cb()
        end

        -- Every rack full, shells taken out at different times: once there is room they go one after the other.
        do
            local env = make_put_away_env(5, 5, 0)
            local op = make_operate_objective(env.gunner)
            run_timed_gunner(env, op, 60, 6, is_carry)
            for i = 1, 6 do env.blockers[i].Drop(nil) end
            for _ = 1, 160 do
                if env.count_in_rack() > 0 then break end
                run_gunner(env, op, 0.25)
            end
            eq("room again: the first shell is carried", env.count_in_rack(), 1)
            run_gunner(env, op, 12)
            eq("room again: the others follow without a wait between them", env.count_in_rack(), 5)
            env.round_end_cb()
        end

        -- With nobody on the gun a shell is given up after three failed tries, until a carry for that gun works.
        do
            local env = make_put_away_env(2, 2, 0)
            TurretAmmoOrders.send(env.helper.ID, 1)
            sim_send_fill(env, 20)
            for i = 1, 6 do env.blockers[i].Drop(nil) end
            local seen, tries = #env.moves, 0
            for _ = 1, 2000 do
                clock = clock + 1.0
                env.do_think(1)
                if #env.moves > seen then
                    seen = #env.moves
                    tries = tries + 1
                    if tries <= 5 then
                        env.moves[seen].Abandon = true
                    else
                        env.moves[seen]._step_pickup()
                        env.moves[seen]._step_put()
                    end
                end
            end
            eq("given up: the sixth try works, and the shell given up before follows",
                env.count_in_rack() .. "/" .. tries, "2/7")
            env.round_end_cb()
        end

        -- (e) One shell that nobody can reach does not keep the others on the floor.
        do
            local env = make_put_away_env(5, 5, 6)
            local op = make_operate_objective(env.gunner)
            run_gunner(env, op, 120, function(move) return move.box == env.olds[5] end)
            eq("one bad shell: the other four are in the rack", env.count_in_rack(), 4)
            env.round_end_cb()
        end

        -- (f) The count goes with the queue: at the round end, when the mod stops, and when the turret is gone.
        for _, how in ipairs({ "round end", "stop", "turret gone" }) do
            local env = make_put_away_env(1, 3, 6)
            local op = make_operate_objective(env.gunner)
            run_gunner(env, op, 215, is_carry)
            eq("clearing (" .. how .. "): three failed rounds", env.count_trips(env.olds[1]), 3)
            if how == "round end" then
                env.round_end_cb()
            elseif how == "stop" then
                env.stop_cb()
            else
                env.rg.turret.Removed = true
                wait_seconds(env, 125)
                env.rg.turret.Removed = false
            end
            run_gunner(env, op, 300)
            eq("clearing (" .. how .. "): the shell is no longer queued", env.count_trips(env.olds[1]), 3)
            -- The old shell is loaded again by hand and comes out again.
            local inv = env.rg.container.Inventory
            inv._remove_item(inv.GetItemAt(1))
            inv._set_slot(1, env.olds[1])
            clock = clock + 20.0
            env.do_think(10)
            local fails = 0
            run_gunner(env, op, 20, function(move)
                if move.box == env.olds[1] and fails == 0 then
                    fails = 1
                    return true
                end
                return false
            end)
            eq("clearing (" .. how .. "): a new carry failed", fails, 1)
            run_gunner(env, op, 20)
            eq("clearing (" .. how .. "): and is tried again after 30 s", env.count_in_rack(), 1)
            env.round_end_cb()
        end
    end

    -- A player takes a bot over, and leaves it again.
    local function take_over(bot)
        bot.IsBot = false
        bot.IsPlayer = true
        Character.Controlled = bot
    end
    local function leave(bot)
        bot.IsBot = true
        bot.IsPlayer = false
        Character.Controlled = nil
    end

    -- The player holds the item: it stays there right after the takeover, past the 60 s limit and at the round end,
    -- nothing is pending, and once the bot is itself again it is not sent for that item.
    local function check_player_keeps(label, env, bot, item)
        eq(label .. ": it is in hand at the takeover", bot._held[item], true)
        take_over(bot)
        clock = clock + 0.02
        env.do_think(1)
        eq(label .. ": it stays in hand", bot._held[item], true)
        local _, status = TurretAmmoOrders.status_data()
        eq(label .. ": no swap is pending", #status.pending, 0)
        eq(label .. ": no back-off", #status.backoffs, 0)
        local n = #env.moves
        eq(label .. ": the trip has ended", env.moves[n].Abandon, true)
        wait_seconds(env, 70)
        eq(label .. ": it stays in hand past the time limit", bot._held[item], true)
        eq(label .. ": the player is sent nowhere", #env.moves, n)
        local calls = #env.store_item_calls
        env.stop_cb()
        eq(label .. ": it stays in hand when the mod stops", bot._held[item], true)
        eq(label .. ": no StoreItem for the player", #env.store_item_calls, calls)
    end

    local function test_player_takeover_fill()
        -- (a) An old shell on its way to the rack.
        for _, via in ipairs({ "gunner", "send", "leftover" }) do
            local env = make_put_away_env(1, 1, 6)
            local op = make_operate_objective(env.gunner)
            local bot = via == "gunner" and env.gunner or env.helper
            if via == "gunner" then
                for _ = 1, 8 do clock = clock + 0.25; env.do_crew(env.rg, op) end
            else
                TurretAmmoOrders.send(bot.ID, 1)
            end
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1)
            if via == "leftover" then
                env.run_cmd({ "clear", "1" })
                wait_seconds(env, 5)
            else
                env.moves[1]._step_put()
                op.SubObjectives = {}
                clock = clock + 0.05
                env.do_think(2)
                for _ = 1, 8 do
                    if via == "send" or #op.SubObjectives > 0 then break end
                    clock = clock + 0.25
                    env.do_crew(env.rg, op)
                end
            end
            local label = "takeover, old shell (" .. via .. ")"
            eq(label .. ": carry trip started", env.moves[2] ~= nil and env.moves[2].box == env.olds[1], true)
            env.moves[2]._step_pickup()
            check_player_keeps(label, env, bot, env.olds[1])
            env.round_end_cb()
        end

        -- (b) Taken over before the trip starts, and the player picks the shell up: no trip, also not after leaving.
        do
            local env = make_put_away_env(1, 1, 6)
            TurretAmmoOrders.send(env.helper.ID, 1)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1)
            env.run_cmd({ "clear", "1" })
            take_over(env.helper)
            wait_seconds(env, 20)
            eq("takeover before the trip: the player is not sent", env.count_trips(env.olds[1]), 0)
            env.olds[1].ParentInventory = env.helper.Inventory
            env.helper._held[env.olds[1]] = true
            wait_seconds(env, 70)
            eq("takeover before the trip: the shell stays in hand", env.helper._held[env.olds[1]], true)
            leave(env.helper)
            wait_seconds(env, 20)
            eq("takeover before the trip: the shell is forgotten", env.count_trips(env.olds[1]), 0)
            env.round_end_cb()
        end

        -- (c) Taken over before the bot reached the shell: it stays queued, and the bot carries it once it is a bot.
        do
            local env = make_put_away_env(1, 1, 6)
            TurretAmmoOrders.send(env.helper.ID, 1)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1)
            env.run_cmd({ "clear", "1" })
            wait_seconds(env, 5)
            eq("takeover on the way there: trip started", env.count_trips(env.olds[1]), 1)
            take_over(env.helper)
            env.do_think(1)
            eq("takeover on the way there: the trip ends at once", env.moves[2].Abandon, true)
            wait_seconds(env, 100)
            eq("takeover on the way there: the trip ended, no other starts",
                tostring(env.moves[2].Abandon) .. "/" .. env.count_trips(env.olds[1]), "true/1")
            leave(env.helper)
            sim_top_level_moves(env, 10, 1.0)
            eq("takeover on the way there: carried after the player left", env.count_in_rack(), 1)
            env.round_end_cb()
        end
    end

    local function test_player_takeover_swap()
        -- (a) Filling: the new shell in hand, the loader full. Nothing may leave the loader for the player.
        for _, via in ipairs({ "gunner", "send" }) do
            local env = make_put_away_env(1, 1, 6)
            local op = make_operate_objective(env.gunner)
            local bot = via == "gunner" and env.gunner or env.helper
            if via == "gunner" then
                for _ = 1, 8 do clock = clock + 0.25; env.do_crew(env.rg, op) end
            else
                TurretAmmoOrders.send(bot.ID, 1)
            end
            env.moves[1]._step_pickup()
            local label = "takeover, new shell (" .. via .. ")"
            check_player_keeps(label, env, bot, env.moves[1].box)
            eq(label .. ": the loader is left alone", env.olds[1].Container == env.rg.loader, true)
            env.round_end_cb()
        end

        -- A Send job between two trips, waiting for another mod's move: it ends, and starts nothing for the player.
        do
            local env = make_put_away_env(1, 1, 6)
            TurretAmmoOrders.send(env.helper.ID, 1)
            env.moves[1]._step_pickup()
            clock = clock + 0.05
            env.do_think(1)
            env.helper.AIController.ObjectiveManager.Objectives = { env.moves[1], {
                Identifier = { Value = "move item" }, _clr_type = "Barotrauma.AIObjectiveMoveItem",
                IsCompleted = false, Abandon = false,
            } }
            env.moves[1]._step_put()
            clock = clock + 0.05
            env.do_think(2)
            take_over(env.helper)
            env.do_think(1, true)
            check("takeover between trips: the Send job ends", has_line(printed, "send stopped (player took over)"),
                table.concat(printed, "|"))
            eq("takeover between trips: no trip starts", #env.moves, 1)
            env.round_end_cb()
        end

        -- (b) An ordinary swap on a single-slot loader.
        for _, via in ipairs({ "gunner", "send", "replaced order" }) do
            local env = make_realistic_env()
            local loader, cont = env.make_container("Coilgun Loader", "coilgunloader",
                { "coilgunequipment", "coilgunammosource", "turretammosource", "coilgunammoloader" }, 1, "coilgunammo")
            local old_box = env.make_shell("coilgunammobox", 100)
            cont.Inventory._set_slot(0, old_box)
            local new_box = env.make_shell("physicoriumammobox", 100)
            local gun, comp = make_turret(nid(), "Coilgun", "coilgun", { "turret" }, env.sub, { loader })
            local rg = { turret = gun, comp = comp, loader = loader, container = cont }
            for _, it in ipairs({ gun, loader, old_box, new_box }) do env.items[#env.items + 1] = it end
            env.do_think(10)
            env.run_cmd({ "set", "1", "physicoriumammobox" })
            local op = make_operate_objective(env.gunner)
            local bot = via == "send" and env.helper or env.gunner
            local mgr = bot.AIController.ObjectiveManager
            local is_live = true
            mgr.IsOrder = function(o) return o == op and is_live end
            mgr.CurrentObjective = op
            if via == "send" then
                TurretAmmoOrders.send(bot.ID, 1)
            else
                clock = clock + 0.5
                env.do_crew(rg, op)
            end
            local label = "takeover, ordinary swap (" .. via .. ")"
            eq(label .. ": started", env.moves[1] ~= nil and env.moves[1].box == new_box, true)
            env.moves[1]._step_pickup()
            if via == "replaced order" then
                -- The bot got another order and still runs the old one, so letting go of the move has to wait; the
                -- player takes over in between.
                is_live = false
                env.run_cmd({ "set", "1", "coilgunammobox" })
                eq(label .. ": the release waits", env.moves[1].Abandon, false)
                take_over(bot)
                env.do_think(1)
                mgr.CurrentObjective = nil
                env.do_think(1)
                eq(label .. ": released", env.moves[1].Abandon, true)
                eq(label .. ": it stays in hand", bot._held[new_box], true)
            else
                check_player_keeps(label, env, bot, new_box)
            end
            eq(label .. ": the loader is left alone", old_box.Container == loader, true)
            env.round_end_cb()
        end

        -- (c) A bot nobody took over still lets go of its shell on a timeout.
        do
            local env = make_put_away_env(1, 1, 6)
            TurretAmmoOrders.send(env.helper.ID, 1)
            local box = env.moves[1].box
            env.moves[1]._step_pickup()
            wait_seconds(env, 61)
            eq("no takeover: a timed-out bot lets go of the shell", env.helper._held[box], nil)
            env.round_end_cb()
        end
    end

    test_r1_send_job_end_shells()
    test_r1_gunner_store_after_changes()
    test_r3_loose_spares_and_racks()
    test_r2_first_trip_preempts_store()
    test_r4_send_survives_one_failure()
    test_r5_send_step_cost()
    test_review_gaps()
    test_leftovers_gunner_and_panel()
    test_leftovers_edges_and_interruption()
    test_review_gaps_2()
    test_leftovers_f1_to_f5()
    test_put_away_retries()
    test_shared_put_away_wait()
    test_player_takeover_fill()
    test_player_takeover_swap()
end)()

real_print(string.format("OK: %d passed, %d failed", passed, failed))
if failed > 0 then
    os.exit(1)
end
