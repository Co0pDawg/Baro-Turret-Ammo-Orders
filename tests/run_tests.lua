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

-- Real game XML data (Barotrauma 1.15.38.1, Content/Items/Weapons/*.xml).
local REAL_PREFABS = {
    -- Coilgun (coilgun.xml): coilgunloader cap=1, Containable items="coilgunammo"
    coilgunammobox = { id = "coilgunammobox", tags = { "coilgunequipment", "coilgunammo", "ammobox" } },
    physicoriumammobox = { id = "physicoriumammobox", tags = { "coilgunequipment", "coilgunammo", "ammobox" } },
    coilgunammoboxexplosive = {
        id = "coilgunammoboxexplosive", tags = { "coilgunequipment", "coilgunammo", "ammobox" },
    },
    coilgunammoboxpiercing = {
        id = "coilgunammoboxpiercing", tags = { "coilgunequipment", "coilgunammo", "ammobox" },
    },
    coilgunharpoonbox = {
        id = "coilgunharpoonbox", tags = { "coilgunequipment", "coilgunammo", "ammobox", "noammobelt" },
    },
    -- Chaingun (chaingun.xml): chaingunloader cap=1, Containable items="chaingunammo"
    chaingunammobox = { id = "chaingunammobox", tags = { "chaingunequipment", "chaingunammo", "ammobox" } },
    chaingunammoboxphysicorium = {
        id = "chaingunammoboxphysicorium", tags = { "chaingunequipment", "chaingunammo", "ammobox" },
    },
    chaingunammoboxshredder = {
        id = "chaingunammoboxshredder", tags = { "chaingunequipment", "chaingunammo", "ammobox" },
    },
    -- Flak (flakcannon.xml): flakcannonloader cap=1, Containable items="flakcannonammo"
    flakcannonammobox = { id = "flakcannonammobox", tags = { "flakcannonequipment", "flakcannonammo", "ammobox" } },
    flakcannondirectionalammobox = {
        id = "flakcannondirectionalammobox", tags = { "flakcannonequipment", "flakcannonammo", "ammobox" },
    },
    flakcannonammoboxphysicorium = {
        id = "flakcannonammoboxphysicorium", tags = { "flakcannonequipment", "flakcannonammo", "ammobox" },
    },
    flakcannonammoboxexplosive = {
        id = "flakcannonammoboxexplosive", tags = { "flakcannonequipment", "flakcannonammo", "ammobox" },
    },
    -- Pulse laser (pulselaser.xml): pulselaserloader cap=1, Containable items="pulselaserammo"
    pulselaserammobox = { id = "pulselaserammobox", tags = { "pulselaserequipment", "pulselaserammo", "ammobox" } },
    pulselaserammoboxtrilaser = {
        id = "pulselaserammoboxtrilaser", tags = { "pulselaserequipment", "pulselaserammo", "ammobox" },
    },
    pulselaserammobox_emp = {
        id = "pulselaserammobox_emp", tags = { "pulselaserequipment", "pulselaserammo", "ammobox" },
    },
    pulselaserammobox_overcharge = {
        id = "pulselaserammobox_overcharge", tags = { "pulselaserequipment", "pulselaserammo", "ammobox" },
    },
    -- Railgun (railgun.xml): railgunloadersmall cap=6, Containable items="railgunammo"
    railgunshell = { id = "railgunshell", tags = { "railgunequipment", "railgunammo" } },
    nuclearshell = { id = "nuclearshell", tags = { "railgunequipment", "railgunammo", "nuclearexplosive" } },
    alienshell = { id = "alienshell", tags = { "railgunequipment", "railgunammo" } },
    railguncanistershell = {
        id = "railguncanistershell", tags = { "railgunequipment", "railgunammo", "containershell" },
    },
    gravityshell = { id = "gravityshell", tags = { "railgunequipment", "railgunammo" } },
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

mismatched, reason = logic.is_loader_mismatched("nuclearshell", 6,
    { { identifier = "railgunshell", condition = 100 } })
eq("railgun cap 6 (multi-slot): never acted on", mismatched, false)
eq("railgun cap 6 reason is multi_slot", reason, "multi_slot")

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
eq("is_swap_needed railgun cap 6: false even with candidate", need, false)
eq("is_swap_needed railgun reason", need_reason, "multi_slot")

-- StoreRemovedItems (Behaviour 7): true only when replaced box has Condition > 0.
eq("has_usable_item_to_store: part-used box -> true",
    logic.has_usable_item_to_store({ { identifier = "coilgunammobox", condition = 50 } }), true)
eq("has_usable_item_to_store: empty box (Condition == 0) -> false",
    logic.has_usable_item_to_store({ { identifier = "coilgunammobox", condition = 0 } }), false)
eq("has_usable_item_to_store: empty loader -> false",
    logic.has_usable_item_to_store({}), false)

-- Candidate choice (Behaviour 4): filter + highest Condition, then nearest to loader.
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
    box_desc("physicoriumammobox", 60, { id = 16, x = 10, y = 0 }),                                -- lower cond, closer
    box_desc("physicoriumammobox", 90, { id = 17, x = 500, y = 0 }),                               -- higher cond, far
    box_desc("physicoriumammobox", 90, { id = 18, x = 100, y = 0 }),                               -- tied cond, nearer
}
local picked = logic.choose_candidate(candidates, "physicoriumammobox", 0, 0)
eq("choose_candidate: highest Condition wins over nearer lower Condition, then nearest wins tie",
    picked and picked.id, 18)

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
check("railgun list entry marks multi-slot: not yet",
    string.find(rail_line, "multi-slot: not yet", 1, true) ~= nil, rail_line)

-- Part 2: Autorun glue against stub game globals ----------------------------------------------

local clock = 0
local patches = {}
local hook_adds = {}
local commands = {}
local removed_commands = {}
local registered_types = {}
local created_statics = {}
local constructed_moves = {}
local printed = {}
local registration_order = {}

local function make_prefab(id, tags)
    local tag_set = {}
    for _, t in ipairs(tags or {}) do
        tag_set[string.lower(t)] = true
    end
    return {
        Identifier = { Value = id },
        Tags = tags or {},
        _tag_set = tag_set,
    }
end

local prefab_map = {}
for id, spec in pairs(REAL_PREFABS) do
    prefab_map[id] = make_prefab(spec.id, spec.tags)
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
        _interactable = opts.interactable ~= nil and opts.interactable or true,
    }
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
    for _, c in ipairs(loader_item.ContainedItems) do
        c.Container = loader_item
    end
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
    local obj_mgr = {
        added = added_objectives,
        Objectives = active_objectives,
    }
    function obj_mgr.AddObjective(obj)
        -- Mirrors AIObjectiveManager.cs:127-129: Objectives.RemoveAll(o => o.GetType() == type)
        -- for AIObjectiveMoveItem (AllowMultipleInstances is false, AIObjective.cs:34).
        local obj_type = obj._type or "AIObjectiveMoveItem"
        local kept = {}
        local k_count = 0
        for _, existing in ipairs(active_objectives) do
            if (existing._type or "AIObjectiveMoveItem") ~= obj_type then
                k_count = k_count + 1
                kept[k_count] = existing
            end
        end
        k_count = k_count + 1
        kept[k_count] = obj
        active_objectives = kept
        obj_mgr.Objectives = active_objectives
        added_objectives[#added_objectives + 1] = obj
    end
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
    function obj.AddSubObjective(sub_obj)
        obj.added_subs[#obj.added_subs + 1] = sub_obj
        obj.SubObjectives[#obj.SubObjectives + 1] = sub_obj
    end
    return obj
end

local function make_move_ctor(direct_call_only, fail_fn)
    local function create(via)
        return function(character, box, objective_manager, source_container, target_container)
            if fail_fn ~= nil and fail_fn(character, box, target_container) then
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
    Game = {
        IsMultiplayer = opts.is_multiplayer == true,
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
            if opts.fail_patch then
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
            registered_types[type_name] = true
            return { type_name = type_name }
        end,
        CreateStatic = function(type_name)
            created_statics[type_name] = true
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
    Character = { CharacterList = opts.characters or {} }
end

local function load_autorun()
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    dofile(mod_lua_dir .. "/Autorun/turretammo.lua")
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
eq("SP load line", table.concat(printed, "|"), "[TurretAmmoOrders] loaded (v0.1.0)")
eq("AIObjectiveMoveItem registered", registered_types["Barotrauma.AIObjectiveMoveItem"], true)
eq("AIObjectiveMoveItem static created", created_statics["Barotrauma.AIObjectiveMoveItem"], true)
eq("AIObjectiveManager registered", registered_types["Barotrauma.AIObjectiveManager"], true)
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

-- Command: list shows all turrets, marks railgun multi-slot: not yet, shows hardpoint loader: none.
local lines = run_cmd({ "list" })
eq("list prints 7 turrets", #lines, 7)
check("list [1] shows coilgun loaded and aboard counts (excluding loader & other sub)",
    has_line(lines, "[1] Coilgun | loader: Coilgun Loader | loaded: coilgunammobox (80) | wanted: none"),
    table.concat(lines, "\n"))
check("list [1] excludes box inside loader (4 non-loader physicorium boxes aboard on sub)",
    has_line(lines, "physicoriumammobox x 4"), lines[1])
check("list [5] marks railgun multi-slot: not yet",
    has_line(lines, "[5] Railgun | loader: Railgun Loader (cap 6, multi-slot: not yet)"), lines[5])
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
eq("non-empty SubObjectives: returns nothing", ret_count, 0)
eq("non-empty SubObjectives: PreventExecution false", ptable.PreventExecution, false)
eq("non-empty SubObjectives: no MoveItem constructed", #constructed_moves, 0)
eq("decision evaluated once", get_items_calls, 1)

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
eq("MoveItem chooses highest-condition nearest eligible box (#403)", mv.box, phys_box_near)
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
local ptable2 = { character = gunner, objective = chain_op2, PreventExecution = false }
clock = 12.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
local ret_val = crew_patch.callback(chain_comp, ptable2)
print = real_print
eq("chaingun gunner swap: returns false", ret_val, false)
eq("chaingun gunner swap: PreventExecution true", ptable2.PreventExecution, true)
eq("chaingun picked shredder box", constructed_moves[2].box, shred_box)

-- Flak and Pulse Laser (capacity 1) also trigger swaps cleanly.
run_cmd({ "set", "3", "flakcannonammoboxexplosive" })
local flak_op = make_operate_objective(gunner)
local flak_pt = { character = gunner, objective = flak_op, PreventExecution = false }
clock = 13.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("flak gunner swap returns false", crew_patch.callback(flak_comp, flak_pt), false)
print = real_print
eq("flak picked explosive box", constructed_moves[3].box, flak_exp_box)

run_cmd({ "set", "4", "pulselaserammobox_emp" })
local laser_op = make_operate_objective(gunner)
local laser_pt = { character = gunner, objective = laser_op, PreventExecution = false }
clock = 14.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("pulse laser gunner swap returns false", crew_patch.callback(laser_comp, laser_pt), false)
print = real_print
eq("pulse laser picked EMP box", constructed_moves[4].box, laser_emp_box)

-- Railgun (capacity 6): set writes R1 tag, but CrewAIOperate NEVER acts on it.
lines = run_cmd({ "set", "5", "nuclearshell" })
check("railgun set notes multi-slot", has_line(lines, "multi-slot"), table.concat(lines, "|"))
local rail_op = make_operate_objective(gunner)
local rail_pt = { character = gunner, objective = rail_op, PreventExecution = false }
clock = 15.0
get_items_calls = 0
eq("railgun cap 6: returns 0 values", select("#", crew_patch.callback(rail_comp, rail_pt)), 0)
eq("railgun cap 6: PreventExecution false", rail_pt.PreventExecution, false)
eq("railgun cap 6: no candidate search run", get_items_calls, 0)
eq("railgun cap 6: no MoveItem built", #constructed_moves, 4)

-- Self-loading turret (Behaviour 2: turretammosource + ItemContainer on turret itself).
run_cmd({ "set", "6", "physicoriumammobox" })
local self_op = make_operate_objective(gunner)
local self_pt = { character = gunner, objective = self_op, PreventExecution = false }
clock = 16.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("self-loading turret swaps", crew_patch.callback(self_comp, self_pt), false)
print = real_print
eq("self-loading turret targetContainer is self_container", constructed_moves[5].targetContainer, self_container)
eq("self-loading turret skips box #403 reserved by coilgun and picks #402", constructed_moves[5].box, phys_box_far)

-- Behaviour 7: one swap objective per turret at a time.
local coil_op_second = make_operate_objective(gunner)
local pt_dup = { character = gunner, objective = coil_op_second, PreventExecution = false }
clock = 16.5
eq("pending swap blocks second objective on coilgun",
    select("#", crew_patch.callback(coil_comp, pt_dup)), 0)
eq("still 5 total MoveItems", #constructed_moves, 5)

-- Completion logged via think when loader now holds wanted box (Condition > 0).
coil_loader.ContainedItems = { phys_box_near }
phys_box_near.Container = coil_loader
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
-- During 30 s back-off (21..51), chaingun gets no new objective.
clock = 40.0
local pt_bo = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
eq("during back-off: returns 0 values", select("#", crew_patch.callback(chain_comp, pt_bo)), 0)
eq("during back-off: still 5 MoveItems", #constructed_moves, 5)
-- After 30 s back-off expires (at 51.0), chaingun swaps again and skips excluded shred_box (#407) for shred_box_2.
clock = 51.0
local pt_after_bo = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("after back-off expires: swaps again", crew_patch.callback(chain_comp, pt_after_bo), false)
print = real_print
eq("6th MoveItem built after back-off", #constructed_moves, 6)
eq("after back-off, abandoned box #407 excluded and shred_box_2 (#411) picked",
    constructed_moves[6].box, shred_box_2)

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

-- Behaviour 6: turretammo send <bot name> <turret index> adds objective via ObjectiveManager.AddObjective.
coil_loader.ContainedItems = { coil_box_loaded }
coil_box_loaded.Container = coil_loader
phys_box_near.Container = nil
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
-- chaingun still has pending move #6; clear all must abandon and log it too.
eq("chaingun move #6 not yet abandoned before clear all", constructed_moves[6].Abandon, false)
lines = run_cmd({ "clear", "all" })
check("clear all confirmed", has_line(lines, "cleared wanted ammo on"), table.concat(lines, "|"))
check("clear all logs swap abandoned (clear all)",
    has_line(lines, "swap abandoned (clear all): Chaingun"), table.concat(lines, "|"))
eq("clear all abandons pending chaingun objective", constructed_moves[6].Abandon, true)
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

-- Think hook throttles pending-swap polling to once per second.
clock = 120.0
local pt_think = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("start swap for think throttle test", crew_patch.callback(coil_comp, pt_think), false)
think_hook() -- polls at 120.0 (sets last_poll_time)
print = real_print
coil_loader.ContainedItems = { phys_box_near }
phys_box_near.Container = coil_loader
constructed_moves[#constructed_moves].IsCompleted = true
clock = 120.5
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
think_hook()
print = real_print
eq("think throttled at +0.5 s: no completion logged yet", #printed, 0)
clock = 121.0
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
think_hook()
print = real_print
check("think polls at +1.0 s and logs completion",
    has_line(printed, "[TurretAmmoOrders] swap completed: Coilgun"), table.concat(printed, "|"))
coil_loader.ContainedItems = { coil_box_loaded }
coil_box_loaded.Container = coil_loader
phys_box_near.Container = nil

-- Cached-box recheck invalidates a cached box that becomes empty within 1 s.
clock = 130.0
local busy_empty_recheck = make_operate_objective(gunner)
busy_empty_recheck.SubObjectives[1] = { dummy = true }
crew_patch.callback(coil_comp, { character = gunner, objective = busy_empty_recheck, PreventExecution = false })
-- Cache now holds phys_box_near (#403). Make #403 empty before 1 s passes.
phys_box_near.Condition = 0
clock = 130.3
local pt_empty_recheck = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("cached box re-check still swaps after invalidating empty cached box",
    crew_patch.callback(coil_comp, pt_empty_recheck), false)
print = real_print
eq("cached box re-check picked next eligible box (#402) instead of empty #403",
    constructed_moves[#constructed_moves].box, phys_box_far)
phys_box_near.Condition = 100
round_end_hook()

-- Living other character's inventory (direct and nested crate) excluded; own & dead char eligible.
local dead_crew = make_bot("Corpse", true, true, {}, true)
local cap_crate = make_item({
    id = 450, name = "Metal Crate", prefab_id = "metalcrate", tags = { "crate" },
    submarine = main_sub, parent_inventory = { Owner = human_player },
})
phys_box_near.ParentInventory = { Owner = human_player } -- living other character direct
phys_box_far.Container = cap_crate
phys_box_far.RootContainer = cap_crate
phys_box_far.ParentInventory = { Owner = cap_crate } -- nested in crate held by living other character
clock = 140.0
local pt_char_excl = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("living-character exclusion swaps with remaining eligible box",
    crew_patch.callback(coil_comp, pt_char_excl), false)
print = real_print
eq("living-character direct & nested boxes excluded, picked #401 (cond 50)",
    constructed_moves[#constructed_moves].box, phys_box_low)
round_end_hook()

-- Own inventory is eligible; dead character's inventory is eligible.
phys_box_near.ParentInventory = { Owner = gunner } -- bot's own inventory
clock = 145.0
local pt_own_inv = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("box in bot's own inventory is eligible", crew_patch.callback(coil_comp, pt_own_inv), false)
print = real_print
eq("bot picked box in its own inventory (#403)", constructed_moves[#constructed_moves].box, phys_box_near)
round_end_hook()

phys_box_near.ParentInventory = { Owner = dead_crew } -- dead character's inventory
clock = 150.0
local pt_dead_inv = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
printed = {}
print = function(line) printed[#printed + 1] = tostring(line) end
eq("box in dead character's inventory is eligible", crew_patch.callback(coil_comp, pt_dead_inv), false)
print = real_print
eq("bot picked box in dead character's inventory (#403)", constructed_moves[#constructed_moves].box, phys_box_near)
phys_box_near.ParentInventory = nil
phys_box_far.Container = nil
phys_box_far.RootContainer = nil
phys_box_far.ParentInventory = nil
round_end_hook()

-- Prefab identifier checked before GetComponentString/HasTag, and no_candidate cached 5 s.
run_cmd({ "set", "1", "coilgunharpoonbox" }) -- no coilgunharpoonbox aboard
get_items_calls = 0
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
clock = 160.0
local pt_nocand = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
eq("no_candidate returns 0 values", select("#", crew_patch.callback(coil_comp, pt_nocand)), 0)
eq("no_candidate called GetItems once", get_items_calls, 1)
eq("no_candidate: zero GetComponentString calls on non-matching items", non_match_comp_calls, 0)
eq("no_candidate: zero HasTag calls on non-matching items", non_match_tag_calls, 0)
chain_turret.GetComponentString = orig_chain_get_comp
chain_turret.HasTag = orig_chain_has_tag

clock = 164.5
crew_patch.callback(coil_comp, pt_nocand)
eq("no_candidate still cached at +4.5 s (GetItems still 1)", get_items_calls, 1)
clock = 165.0
crew_patch.callback(coil_comp, pt_nocand)
eq("no_candidate cache expires at +5.0 s (GetItems now 2)", get_items_calls, 2)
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
    eq("AddObjective called once for turret 1", #bob_mgr.added, bob_added_before + 1)
    local bob_mv_t1 = bob_mgr.added[#bob_mgr.added]
    eq("Bob's active Objectives holds turret 1 swap", bob_mgr.Objectives[1], bob_mv_t1)

    clock = 181.0
    lines = run_cmd({ "send", "Bob", "Security", "2" })
    check("second send Bob 2 refused naming turret [1] Coilgun",
        has_line(lines, "Bob Security") and has_line(lines, "[1] Coilgun"), table.concat(lines, "|"))
    eq("stub AddObjective not called on refused send", #bob_mgr.added, bob_added_before + 1)
    eq("turret 1 objective still intact in Bob's active Objectives", bob_mgr.Objectives[1], bob_mv_t1)
    eq("turret 1 objective not abandoned", bob_mv_t1.Abandon, false)
    lines = run_cmd({ "status" })
    check("turret 1 pending entry stays in status", has_line(lines, "#101 Coilgun"), table.concat(lines, "|"))
    check("turret 2 has no pending entry in status", not has_line(lines, "#102 Chaingun"), table.concat(lines, "|"))

    -- Another bot can still be sent to turret 2 while Bob is sent to turret 1.
    local artie_added_before = #gunner.AIController.ObjectiveManager.added
    lines = run_cmd({ "send", "Artie", "Dolittle", "2" })
    check("different bot Artie can be sent to turret 2", has_line(lines, "via send"), table.concat(lines, "|"))
    eq("Artie's AddObjective called once", #gunner.AIController.ObjectiveManager.added, artie_added_before + 1)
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
    eq("AddObjective called for turret 2 after turret 1 completed", #bob_mgr.added, bob_added_after_t1 + 1)
    coil_loader.ContainedItems = { coil_box_loaded }
    coil_box_loaded.Container = coil_loader
    phys_box_near.Container = nil
    round_end_hook()

    -- send also refuses when the bot has a pending gunner swap on another turret.
    clock = 187.0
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

-- CrewAIOperate returns at once while pending without polling (1 s think hook polls).
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 190.0
    local pt_pending_start = {
        character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
    }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local pending_start_ret = crew_patch.callback(coil_comp, pt_pending_start)
    print = real_print
    eq("start pending swap on coilgun", pending_start_ret, false)
    local mv_pending = constructed_moves[#constructed_moves]
    -- Mark loader as holding wanted box and objective completed, then run CrewAIOperate before think.
    coil_loader.ContainedItems = { phys_box_near }
    phys_box_near.Container = coil_loader
    mv_pending.IsCompleted = true
    clock = 190.2
    local pt_pending_frame = {
        character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
    }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local pending_frame_n = select("#", crew_patch.callback(coil_comp, pt_pending_frame))
    print = real_print
    eq("CrewAIOperate while pending returns 0 values", pending_frame_n, 0)
    eq("CrewAIOperate while pending did not poll or log completion", #printed, 0)
    eq("CrewAIOperate while pending PreventExecution false", pt_pending_frame.PreventExecution, false)
    -- Think hook performs the poll and logs completion.
    clock = 191.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    check("think hook polls and logs completion",
        has_line(printed, "[TurretAmmoOrders] swap completed: Coilgun"), table.concat(printed, "|"))
    coil_loader.ContainedItems = { coil_box_loaded }
    coil_box_loaded.Container = coil_loader
    phys_box_near.Container = nil
    round_end_hook()
end

-- cmd_set invalidates cached needs-swap decision within 1 s.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 200.0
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
    local busy_res = make_operate_objective(gunner)
    busy_res.SubObjectives[1] = { dummy = true }
    crew_patch.callback(coil_comp, { character = gunner, objective = busy_res, PreventExecution = false })
    -- Cache for turret 1 now holds phys_box_near (#403). Turret 6 starts a swap and reserves #403.
    clock = 230.2
    local pt_res_other = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local res_other_ret = crew_patch.callback(self_comp, pt_res_other)
    print = real_print
    eq("turret 6 starts swap", res_other_ret, false)
    eq("turret 6 reserved #403 (phys_box_near)", constructed_moves[#constructed_moves].box, phys_box_near)
    -- Within 1 s, turret 1 must re-search instead of reusing reserved #403, and pick #402 (phys_box_far).
    clock = 230.4
    local pt_res_coil = { character = gunner, objective = make_operate_objective(gunner), PreventExecution = false }
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    local res_coil_ret = crew_patch.callback(coil_comp, pt_res_coil)
    print = real_print
    eq("turret 1 swaps within 1 s", res_coil_ret, false)
    eq("turret 1 invalidated reserved cached #403 and picked #402",
        constructed_moves[#constructed_moves].box, phys_box_far)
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
    eq("interrupted release did not exclude #403", constructed_moves[#constructed_moves].box, phys_box_near)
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
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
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
    eq("foreign MoveItem refused without calling AddObjective", #bob_mgr.added, before_foreign)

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

    -- Unreadable Objectives property allows send to proceed.
    local saved_mgr = helper_bot.AIController.ObjectiveManager
    local added_unreadable = 0
    helper_bot.AIController.ObjectiveManager = setmetatable({
        AddObjective = function() added_unreadable = added_unreadable + 1 end,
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
    check("send proceeds when Objectives is unreadable", has_line(lines, "via send"), table.concat(lines, "|"))
    eq("unreadable Objectives still called AddObjective", added_unreadable, 1)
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

    -- AddObjective throwing leaves no pending entry.
    local orig_add = helper_bot.AIController.ObjectiveManager.AddObjective
    helper_bot.AIController.ObjectiveManager.AddObjective = function() error("add boom") end
    lines = run_cmd({ "send", "Bob", "1" })
    check("send AddObjective error reported",
        has_line(lines, "could not add objective"), table.concat(lines, "|"))
    helper_bot.AIController.ObjectiveManager.AddObjective = orig_add
    lines = run_cmd({ "status" })
    check("failed AddObjective leaves no pending entry",
        has_line(lines, "pending swaps: none"), table.concat(lines, "\n"))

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
    gunner.AIController.IgnoredItems = { phys_box_near }
    clock = 620.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("IgnoredItems fallback swaps",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("bot whose IgnoredItems holds #403 picked next box #402",
        constructed_moves[#constructed_moves].box, phys_box_far)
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
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("exclusion test: swap 1 starts",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("exclusion test: swap 1 picked #403", constructed_moves[#constructed_moves].box, phys_box_near)
    -- Timeout at +60 s (700.0): backs off 30 s (until 730) and excludes #403 for 180 s (until 880).
    clock = 700.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    -- At 731.0 (back-off expired, #403 still excluded until 880): picks #402 instead.
    clock = 731.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("after timeout back-off, turret 1 swaps again",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("timed-out box #403 excluded for 180 s, picked #402", constructed_moves[#constructed_moves].box, phys_box_far)
    -- Meanwhile another turret (self_turret #6) can still pick #403.
    run_cmd({ "set", "6", "physicoriumammobox" })
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("other turret swaps while #403 excluded on turret 1",
        crew_patch.callback(self_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("other turret not affected by turret 1 exclusion, picked #403",
        constructed_moves[#constructed_moves].box, phys_box_near)
    run_cmd({ "clear", "6" })
    -- Release turret 1's swap via interrupted, then verify #403 is STILL excluded at 879.0 and eligible at 880.0.
    constructed_moves[#constructed_moves - 1].IsCompleted = true
    clock = 879.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    eq("at +179 s exclusion still active",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("at +179 s still skips #403 and picks #402", constructed_moves[#constructed_moves].box, phys_box_far)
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
    eq("at +180 s #403 eligible again", constructed_moves[#constructed_moves].box, phys_box_near)
    -- Abandon #403 again, then clear exclusions immediately via set.
    constructed_moves[#constructed_moves].Abandon = true
    clock = 881.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    think_hook()
    print = real_print
    run_cmd({ "set", "1", "physicoriumammobox" })
    clock = 882.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    eq("set clears box exclusion immediately",
        crew_patch.callback(coil_comp, {
            character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
        }), false)
    print = real_print
    eq("after set, #403 picked again immediately", constructed_moves[#constructed_moves].box, phys_box_near)
    -- Abandon #403 again, then clear exclusions via clear + set.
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
    eq("after clear, #403 picked again immediately", constructed_moves[#constructed_moves].box, phys_box_near)
    round_end_hook()
end

-- Decision cache is keyed per bot: Bot A's no_candidate cache does not block Bot B on the same turret.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    gunner.AIController.IgnoredItems = { phys_box_near, phys_box_far, phys_box_low, phys_box_ignored }
    clock = 900.0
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
    eq("Bot B picked #403", constructed_moves[#constructed_moves].box, phys_box_near)
    gunner.AIController.IgnoredItems = {}
    round_end_hook()
end

-- status with both an expired back-off and an active back-off clears expired without error and prints active.
do
    run_cmd({ "set", "1", "physicoriumammobox" })
    run_cmd({ "set", "2", "chaingunammoboxshredder" })
    clock = 920.0
    printed = {}
    print = function(line) printed[#printed + 1] = tostring(line) end
    crew_patch.callback(coil_comp, {
        character = gunner, objective = make_operate_objective(gunner), PreventExecution = false,
    })
    local mv_bo1 = constructed_moves[#constructed_moves]
    mv_bo1.Abandon = true
    clock = 921.0
    think_hook() -- turret #101 backed off until 951.0
    clock = 940.0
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
    -- Mod is NOT disabled: chaingun (turret 2) swaps cleanly right away.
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

-- Registration failure: logs one line and stops further registrations.
setup_stubs({ client = true, is_multiplayer = false, main_sub = main_sub, fail_patch = true })
load_autorun()
eq("patch registration failure: prints one line", #printed, 1)
check("patch registration failure: names crew_ai_operate and says mod is off",
    has_line(printed, "could not register crew_ai_operate") and has_line(printed, "mod is off"),
    table.concat(printed, "|"))
eq("patch registration failure: think hook never registered", hook_adds["think/turretammo.think"], nil)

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

real_print(string.format("OK: %d passed, %d failed", passed, failed))
if failed > 0 then
    os.exit(1)
end
